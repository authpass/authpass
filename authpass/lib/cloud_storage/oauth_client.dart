import 'dart:convert';
import 'dart:io' show HttpStatus;

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/cloud_storage/account_sign_in.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/utils/constants.dart';
import 'package:flutter/foundation.dart' show protected;
import 'package:http/http.dart' show Client, Response;
import 'package:logging/logging.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('oauth_client');

/// The token endpoint returned a response which could not be used.
class OAuthTokenException extends ExceptionWithMessage {
  OAuthTokenException(super.message, {this.status});

  /// The HTTP status, if that is what was wrong.
  final int? status;

  @NonNls
  @override
  String toString() => 'OAuthTokenException{message: $message}';
}

/// OAuth client which keeps token endpoint responses out of its exceptions.
///
/// `package:oauth2` appends the complete response body to the
/// [FormatException] for an invalid response, and that body can contain valid
/// tokens. Use [OAuthClient.login] instead of
/// [oauth2.AuthorizationCodeGrant.handleAuthorizationCode] for the same reason.
class OAuthClient extends oauth2.Client implements AccountClient {
  OAuthClient(
    super.credentials, {
    super.identifier,
    super.secret,
    super.onCredentialsRefreshed,
    this.account,
  });

  /// Also null for a storage which has only one account.
  @override
  StorageAccount? account;

  @override
  String? toStored() => storedWith(credentials);

  /// What to store for these [credentials] of the same sign-in.
  ///
  /// Has the format of earlier versions, which renew the expired access token
  /// and ignore the [account].
  String? storedWith(oauth2.Credentials credentials) {
    final stored = credentials.canRefresh
        ? oauth2.Credentials(
            CharConstants.empty,
            refreshToken: credentials.refreshToken,
            tokenEndpoint: credentials.tokenEndpoint,
            scopes: credentials.scopes,
            expiration: DateTime.fromMillisecondsSinceEpoch(0),
          ).toJson()
        // Without a refresh token, the access token is all there is.
        : credentials.toJson();
    return account == null
        ? stored
        : json.encode({
            ...json.decode(stored) as Map<String, dynamic>,
            ...accountToStored(account),
          });
  }

  /// Exchanges [code] for credentials and closes [grant].
  static Future<oauth2.Credentials> login(
    oauth2.AuthorizationCodeGrant grant,
    String code,
  ) async {
    try {
      final client = await _hideResponse(
        () => grant.handleAuthorizationCode(code),
      );
      return client.credentials;
    } finally {
      grant.close();
    }
  }

  /// Also called by [send] when the credentials have expired.
  @override
  Future<oauth2.Client> refreshCredentials([List<String>? newScopes]) =>
      _hideResponse(() => super.refreshCredentials(newScopes));

  static Future<T> _hideResponse<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on FormatException catch (e, stackTrace) {
      // Neither rethrow `e` nor attach it as a cause, both would be logged.
      final status = _statusPattern.firstMatch(e.message)?.group(1);
      Error.throwWithStackTrace(
        OAuthTokenException(
          'Invalid response from the login server'
          '${status == null ? '' : ' (status $status)'}.',
          status: status == null ? null : int.parse(status),
        ),
        stackTrace,
      );
    }
  }

  /// Matches only the text in front of the response body.
  @NonNls
  static final _statusPattern = RegExp(
    r'^Invalid OAuth response for "[^"]*": '
    r'OAuth request for "[^"]*" failed with status (\d{3})\b',
  );
}

/// A storage whose sign-in is the refresh token of OAuth.
///
/// Only that is stored. The access token only lasts for a few hours and can be
/// larger than 1 KB, while Windows allows 2560 bytes for the sign-ins of all
/// storages together. So the first request after a start gets a new one.
mixin OAuthSignedIn on CloudStorageProviderClientBase<OAuthClient> {
  /// Creates a client which calls [onCredentialsRefreshed] after each renewal.
  @protected
  OAuthClient createClient(
    oauth2.Credentials credentials,
    oauth2.CredentialsRefreshedCallback onCredentialsRefreshed,
  );

  @override
  OAuthClient clientWithStoredCredentials(String stored) =>
      _clientFor(oauth2.Credentials.fromJson(stored), stored: stored)
        ..account = accountFromStored(
          json.decode(stored) as Map<String, dynamic>,
        );

  /// The client for a new sign-in, see [useNewSignIn]. Not as stored, so that
  /// its first renewal is, even if storing it now fails.
  @protected
  OAuthClient newClient(oauth2.Credentials credentials) =>
      _clientFor(credentials);

  /// Uses the [client] of a new sign-in and stores it. Throws
  /// [SignInNotStoredException] if only the latter failed. Returns null if
  /// somebody signed out in the meantime.
  @protected
  Future<OAuthClient?> useNewSignIn(OAuthClient client) async {
    // First, so that the sign-in from before can no longer replace this one.
    useClient(client);
    var stored = true;
    try {
      final signIn = client.toStored()!;
      if (client.account case final account?) {
        await helper.saveSignIn(id, signIn, account: account);
      } else {
        await storeCredentials(signIn);
      }
    } catch (e) {
      // For example a locked keyring. Without the message, which could have a
      // part of the credentials.
      _logger.severe('Unable to store the sign-in (${e.runtimeType}).');
      stored = false;
    }
    if (!identical(client, signInMarker)) {
      return null;
    }
    if (!stored) {
      throw SignInNotStoredException();
    }
    return client;
  }

  /// [stored] is what the encrypted storage has for [credentials].
  OAuthClient _clientFor(oauth2.Credentials credentials, {String? stored}) {
    var last = stored;
    late final OAuthClient client;
    return client = createClient(credentials, (renewed) async {
      _logger.fine('Received new credentials for $displayName.');
      final before = last;
      final value = client.storedWith(renewed)!;
      // Another client means that somebody signed out or in again.
      if (value == before || !identical(client, signInMarker)) {
        return;
      }
      last = value;
      try {
        // The request doesn't wait for this, as it works without.
        if (AndroidPopupSession.isAutofill &&
            !await _isStillStored(client, before)) {
          return;
        }
        await storeCredentials(value);
      } catch (e) {
        _logger.severe(
          'Unable to store the renewed sign-in (${e.runtimeType}).',
        );
        // Tries again after the next renewal.
        last = before;
      }
    });
  }

  /// AutoFill runs next to the app, which can have signed out, or stored another
  /// sign-in. It must not undo that. Otherwise it has to store a renewal, too:
  /// the refresh token of OneDrive only lasts for 90 days, and somebody may
  /// never open the app.
  Future<bool> _isStillStored(OAuthClient client, String? before) async =>
      before != null &&
      await loadCredentials() == before &&
      identical(client, signInMarker);

  /// What OAuth calls it if only a new sign-in helps.
  @NonNls
  static const _signInErrors = {
    'invalid_grant',
    'invalid_token',
    'interaction_required',
    'consent_required',
  };

  /// Runs a [request]. Throws [StorageSignInRequiredException] if the storage no
  /// longer accepts the sign-in.
  Future<Response> signedIn(
    Future<Response> Function(Client client) request,
  ) async {
    final client = await requireAuthenticatedClient();
    try {
      final response = await request(client);
      if (response.statusCode != HttpStatus.unauthorized) {
        return response;
      }
    } on oauth2.ExpirationException {
      // Can't be renewed.
    } on oauth2.AuthorizationException catch (e) {
      if (!_signInErrors.contains(e.error)) {
        rethrow;
      }
    }
    _logger.info('$displayName access is no longer valid.');
    throw StorageSignInRequiredException(
      'Please sign in to $displayName again.', // NON-NLS
    );
  }
}
