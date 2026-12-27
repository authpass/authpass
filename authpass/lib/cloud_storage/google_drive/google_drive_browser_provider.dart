import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpStatus;

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_provider.dart';
import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/cloud_storage/oauth_loopback.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/constants.dart';
import 'package:googleapis/drive/v3.dart';
import 'package:http/http.dart';
import 'package:logging/logging.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.google_drive_browser_provider');

/// Google Drive for Windows and Linux, which the Google Sign-In plugin does
/// not support. The user signs in with their browser, which then returns to
/// [OAuthLoopbackRedirect].
///
/// Needs an OAuth client of the type "Desktop app". Others can't redirect to
/// this computer. See
/// https://developers.google.com/identity/protocols/oauth2/native-app
class GoogleDriveBrowserProvider
    extends CloudStorageProviderClientBase<OAuthClient>
    with GoogleDriveFiles {
  GoogleDriveBrowserProvider({required this.env, required super.helper});

  final Env env;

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

  String? get _clientId => env.secrets?.googleDesktopClientId;

  /// Google calls it a secret, but expects desktop apps to contain it.
  String? get _clientSecret => env.secrets?.googleDesktopClientSecret;

  @override
  bool isSupported() => _clientId != null;

  @override
  bool get supportsEnteringCode => false;

  @override
  Future<OAuthClient?> clientFromAuthenticationFlow<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(PromptUserForCode<TF, UF> prompt) async {
    final redirect = await OAuthLoopbackRedirect.bind();
    try {
      final grant = oauth2.AuthorizationCodeGrant(
        _clientId!,
        _oauthEndpoint,
        _oauthToken,
        secret: _clientSecret,
      );
      final url = grant.getAuthorizationUrl(
        redirect.redirectUri,
        scopes: GoogleDriveFiles.scopes,
        state: redirect.state,
      );
      final result = await promptUser<OAuthTokenResult, OAuthBrowserPromptData>(
        prompt as PromptUserForCode<OAuthTokenResult, OAuthBrowserPromptData>,
        OAuthBrowserPromptData(url.toString(), redirect),
      );
      final code = result?.code;
      if (code == null) {
        _logger.fine('The user did not finish the sign-in.');
        grant.close();
        return null;
      }
      final credentials = await OAuthClient.login(grant, code).timeout(
        _loginTimeout,
        onTimeout: () =>
            throw OAuthTokenException('The login server did not answer.'),
      );
      await _store(credentials);
      return _createClient(credentials);
    } finally {
      await redirect.close();
    }
  }

  OAuthClient _createClient(oauth2.Credentials credentials) =>
      _GoogleDriveClient(
        credentials,
        identifier: _clientId,
        secret: _clientSecret,
        onAccessLost: _forgetAccess,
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
    if (data[_KEY_CLIENT_ID] != _clientId) {
      throw const FormatException('Tokens of another client.');
    }
    return _createClient(
      oauth2.Credentials(
        CharConstants.empty,
        refreshToken: data[_KEY_REFRESH_TOKEN] as String,
        tokenEndpoint: _oauthToken,
        scopes: GoogleDriveFiles.scopes,
        // Gets an access token with the first request.
        expiration: DateTime.fromMillisecondsSinceEpoch(0),
      ),
    );
  }

  @override
  Future<Client> driveClient() => requireAuthenticatedClient();

  /// Google can withdraw the access at any time, for example because the user
  /// removed AuthPass from their account. Only a new sign-in helps then, so
  /// forget the tokens. Otherwise AuthPass would never offer to sign in again.
  Future<Never> _forgetAccess() async {
    _logger.info('Google Drive access is no longer valid.');
    try {
      await logout();
    } on Exception catch (e) {
      _logger.severe('Unable to delete the sign-in (${e.runtimeType}).');
    }
    throw StorageSignInRequiredException(
      'Please sign in to Google Drive again.',
    );
  }

  /// Doesn't tell Google. That could also sign out AuthPass on the user's other
  /// devices.
  @override
  Future<void> logout() async {
    // First, so that nothing can load the tokens in between.
    final deleted = helper.deleteCredentials(id);
    await super.logout();
    await deleted;
  }

  @NonNls
  @override
  Future<String?> loadAccountName() async {
    if (!isAuthenticated && !await loadSavedAuth()) {
      return null;
    }
    final about = await DriveApi(
      await driveClient(),
    ).about.get($fields: 'user(emailAddress)');
    return about.user?.emailAddress;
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
