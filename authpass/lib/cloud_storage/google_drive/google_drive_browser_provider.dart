import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpStatus;

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_chosen_provider.dart';
import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/cloud_storage/oauth_loopback.dart';
import 'package:authpass/cloud_storage/oauth_sign_in_window.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:googleapis/drive/v3.dart';
import 'package:http/http.dart';
import 'package:logging/logging.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.google_drive_browser_provider');

/// Google Drive on iPhones and computers. The user signs in and chooses vaults
/// on pages of Google, in their browser. See
/// https://developers.google.com/workspace/drive/picker/guides/overview-desktop
///
/// On computers, the browser returns to [OAuthLoopbackRedirect], which needs an
/// OAuth client of the type "Desktop app". iPhones have a window for the
/// sign-in, see [OAuthSignInWindow], which needs a client of the type "iOS".
///
/// Not for Android, see `GoogleDriveAndroidProvider`: Google no longer lets the
/// browser return to an app there.
class GoogleDriveBrowserProvider
    extends GoogleDriveChosenProvider<OAuthClient> {
  GoogleDriveBrowserProvider({
    required this.env,
    required super.helper,
    @visibleForTesting bool? isIOS,
  }) : _isIOS = isIOS ?? AuthPassPlatform.isIOS;

  final Env env;
  final bool _isIOS;

  static const _scopes = [DriveApi.driveFileScope];

  static final _oauthEndpoint = Uri.parse(
    'https://accounts.google.com/o/oauth2/v2/auth', // NON-NLS
  );
  static final _oauthToken = Uri.parse(
    'https://oauth2.googleapis.com/token', // NON-NLS
  );

  @NonNls
  static const _KEY_CLIENT_ID = 'clientId';
  @NonNls
  static const _KEY_REFRESH_TOKEN = 'refreshToken';

  static const _loginTimeout = Duration(seconds: 30);

  String? get _clientId =>
      _isIOS ? env.googleIosClientId : env.secrets?.googleDesktopClientId;

  /// Google calls it a secret, but expects desktop apps to contain it. Clients
  /// of the type "iOS" have none. Nobody else can use the answer to a sign-in,
  /// because of its PKCE code verifier.
  String? get _clientSecret =>
      _isIOS ? null : env.secrets?.googleDesktopClientSecret;

  /// The only kind of link Google allows for an iPhone app. Info.plist has to
  /// contain its scheme, which is the client ID backwards. The path must not be
  /// the one the Google Sign-In plugin waits for, `/oauth2callback`.
  @NonNls
  static Uri _iosRedirectUri(String clientId) => Uri(
    scheme: clientId.split('.').reversed.join('.'),
    path: '/oauth2redirect',
  );

  @override
  bool isSupported() => _clientId != null;

  @override
  bool get supportsEnteringCode => false;

  @override
  Future<({OAuthClient client, List<String> files})?> signIn<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(
    PromptUserForCode<TF, UF> prompt, {
    bool choose = false,
    CloudStorageEntity? again,
  }) async {
    final clientId = _clientId;
    if (clientId == null) {
      throw UnsupportedError('No client for Google Drive.'); // NON-NLS
    }
    final redirect = _isIOS
        ? OAuthSignInWindow(_iosRedirectUri(clientId))
        : await OAuthLoopbackRedirect.bind();
    try {
      final grant = oauth2.AuthorizationCodeGrant(
        clientId,
        _oauthEndpoint,
        _oauthToken,
        secret: _clientSecret,
      );
      final url = grant.getAuthorizationUrl(
        redirect.redirectUri,
        scopes: _scopes,
        state: redirect.state,
      );
      @NonNls
      final page = url.replace(
        queryParameters: {
          ...url.queryParameters,
          // Otherwise there is no refresh token for somebody who signed in
          // before.
          'access_type': 'offline',
          'prompt': 'consent',
          if (choose) ...{'trigger_onepick': 'true'},
          if (again != null) ...{'file_ids': again.id},
        },
      );
      final result =
          await promptUser<OAuthBrowserResult, OAuthBrowserPromptData>(
            prompt
                as PromptUserForCode<
                  OAuthBrowserResult,
                  OAuthBrowserPromptData
                >,
            OAuthBrowserPromptData(page.toString(), redirect),
          );
      final answer = result?.answer;
      if (answer == null) {
        _logger.fine('The user did not finish the sign-in.');
        grant.close();
        return null;
      }
      final credentials = await OAuthClient.login(grant, answer.code).timeout(
        _loginTimeout,
        onTimeout: () =>
            throw OAuthTokenException('The login server did not answer.'),
      );
      await _store(credentials);
      return (client: _createClient(credentials), files: answer.files);
    } finally {
      await redirect.close();
    }
  }

  OAuthClient _createClient(oauth2.Credentials credentials) =>
      _GoogleDriveClient(
        credentials,
        identifier: _clientId,
        secret: _clientSecret,
        onAccessLost: forgetAccess,
        onCredentialsRefreshed: (updated) {
          if (updated.refreshToken != credentials.refreshToken) {
            unawaited(_store(updated));
          }
        },
      );

  /// Keeps only what is needed to sign in after a restart. The access token
  /// lasts for an hour at most and can be large, which is a problem for the
  /// Windows credential store.
  Future<void> _store(oauth2.Credentials credentials) async {
    final refreshToken = credentials.refreshToken;
    if (refreshToken == null) {
      _logger.warning('Google sent no refresh token.');
      return;
    }
    try {
      await storeCredentials(
        json.encode(<String, String?>{
          _KEY_CLIENT_ID: _clientId,
          _KEY_REFRESH_TOKEN: refreshToken,
        }),
      );
    } on Exception catch (e) {
      // For example a locked keyring. The user can work until the next start.
      _logger.severe('Unable to store the sign-in (${e.runtimeType}).');
    }
  }

  /// Tokens only work with the client they were made for. Versions before
  /// 1.9.11 stored those of another client under the same [id].
  @override
  OAuthClient clientWithStoredCredentials(String stored) {
    final data = json.decode(stored) as Map<String, dynamic>;
    if (_clientId == null || data[_KEY_CLIENT_ID] != _clientId) {
      throw const FormatException('Tokens of another client.');
    }
    return _createClient(
      oauth2.Credentials(
        CharConstants.empty,
        refreshToken: data[_KEY_REFRESH_TOKEN] as String,
        tokenEndpoint: _oauthToken,
        scopes: _scopes,
        // Gets an access token with the first request.
        expiration: DateTime.fromMillisecondsSinceEpoch(0),
      ),
    );
  }
}

/// Notices when Google no longer accepts the tokens.
class _GoogleDriveClient extends OAuthClient {
  _GoogleDriveClient(
    super.credentials, {
    super.identifier,
    super.secret,
    super.onCredentialsRefreshed,
    required this.onAccessLost,
  });

  @NonNls
  static const _ERROR_INVALID_GRANT = 'invalid_grant';
  @NonNls
  static const _ERROR_INVALID_TOKEN = 'invalid_token';
  @NonNls
  static const _METHOD_GET = 'GET';

  final Future<Never> Function() onAccessLost;

  /// Also called by [send] when the credentials have expired.
  @override
  Future<oauth2.Client> refreshCredentials([List<String>? newScopes]) async {
    if (!credentials.canRefresh) {
      return await onAccessLost();
    }
    try {
      return await super.refreshCredentials(newScopes);
    } on oauth2.AuthorizationException catch (e) {
      if (e.error != _ERROR_INVALID_GRANT) {
        rethrow;
      }
    }
    return await onAccessLost();
  }

  /// Google can refuse a token before it expires, for example if the clock of
  /// this computer is wrong or the user withdrew the access.
  @override
  Future<StreamedResponse> send(BaseRequest request) async {
    if (credentials.isExpired) {
      await refreshCredentials();
    }
    try {
      final response = await super.send(request);
      if (response.statusCode != HttpStatus.unauthorized) {
        return response;
      }
      await response.stream.drain<void>();
    } on oauth2.AuthorizationException catch (e) {
      if (e.error != _ERROR_INVALID_TOKEN) {
        rethrow;
      }
    }
    _logger.info('Google refused the access token.');
    await refreshCredentials();
    if (request.method != _METHOD_GET) {
      // The content of an upload can't be read twice.
      throw LoadFileException(
        'Unable to reach Google Drive. Please try again.',
      );
    }
    return await super.send(
      Request(request.method, request.url)..headers.addAll(request.headers),
    );
  }
}
