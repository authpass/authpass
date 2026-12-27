import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpStatus;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_provider.dart';
import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/cloud_storage/oauth_loopback.dart';
import 'package:authpass/cloud_storage/oauth_sign_in_window.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:googleapis/drive/v3.dart';
import 'package:http/http.dart';
import 'package:kdbx/kdbx.dart' show ByteUtils;
import 'package:logging/logging.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.google_drive_browser_provider');

/// Google Drive with access to nothing but the vaults the user chose. The user
/// signs in and chooses them on pages of Google, in their browser. See
/// https://developers.google.com/workspace/drive/picker/guides/overview-desktop
///
/// Asking for all files instead needs an approval by Google. Without it, only
/// 100 people can ever sign in.
///
/// On computers, the browser returns to [OAuthLoopbackRedirect], which needs an
/// OAuth client of the type "Desktop app". iPhones have a window for the
/// sign-in, see [OAuthSignInWindow], which needs a client of the type "iOS".
///
/// Not for Android: Google no longer lets the browser return to an app there.
class GoogleDriveBrowserProvider
    extends CloudStorageProviderClientBase<OAuthClient>
    with GoogleDriveFiles
    implements CloudStorageFileChooser {
  GoogleDriveBrowserProvider({
    required this.env,
    required super.helper,
    @visibleForTesting bool? isIOS,
    @visibleForTesting bool? isAndroid,
  }) : _isIOS = isIOS ?? AuthPassPlatform.isIOS,
       _isAndroid = isAndroid ?? AuthPassPlatform.isAndroid;

  final Env env;
  final bool _isIOS;
  final bool _isAndroid;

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

  String? get _clientId => _isAndroid
      ? null
      : _isIOS
      ? env.googleIosClientId
      : env.secrets?.googleDesktopClientId;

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
  Future<OAuthClient?> clientFromAuthenticationFlow<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(PromptUserForCode<TF, UF> prompt) async => (await _signIn(prompt))?.client;

  @NonNls
  @override
  Future<CloudStorageEntity?> chooseFile<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    CloudStorageEntity? again,
  }) async {
    final signedIn = await _signIn(prompt, {
      'trigger_onepick': 'true',
      if (again != null) ...{'file_ids': again.id},
    });
    if (signedIn == null) {
      return null;
    }
    useClient(signedIn.client);
    final id = signedIn.files.firstOrNull;
    if (id == null) {
      return null;
    }
    final files = DriveApi(signedIn.client).files;
    final (file, isVault) = await _requireChosen(() async {
      final file =
          await files.get(id, $fields: 'id,name,size', supportsAllDrives: true)
              as File;
      // Documents of Google itself have no size.
      final size = int.tryParse(file.size ?? '') ?? 0;
      return (
        file,
        size >= _vaultSignature.length && await _isVault(signedIn.client, id),
      );
    });
    _knownVaults[id] = isVault;
    if (!isVault) {
      throw ChosenFileNotAVaultException(file.name ?? '');
    }
    return CloudStorageEntity(
      (b) => b
        ..id = id
        ..name = file.name
        ..type = CloudStorageEntityType.file,
    );
  }

  /// What every kdbx file starts with. Neither its name nor the type Google
  /// Drive has for it are reliable.
  static const _vaultSignature = [
    0x03, 0xD9, 0xA2, 0x9A, 0x67, 0xFB, 0x4B, 0xB5, //
  ];

  /// Whether a file is a vault, by its id. AuthPass keeps access to everything
  /// the user chose, even if it wasn't one.
  final _knownVaults = <String, bool>{};

  /// Only downloads the start of the file. Not with [DriveApi], which refuses a
  /// partial answer without the exact length, for example if it is compressed.
  @NonNls
  Future<bool> _isVault(Client client, String id) async {
    final request =
        Request(
            'GET',
            Uri.https('www.googleapis.com', '/drive/v3/files/$id', {
              'alt': 'media',
              'supportsAllDrives': 'true',
            }),
          )
          ..headers['range'] = 'bytes=0-${_vaultSignature.length - 1}'
          ..headers['accept-encoding'] = 'identity';
    final response = await client.send(request);
    if (response.statusCode != HttpStatus.ok &&
        response.statusCode != HttpStatus.partialContent) {
      await response.stream.drain<void>();
      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        // It is empty.
        return false;
      }
      throw DetailedApiRequestError(
        response.statusCode,
        'Unable to read the chosen file.',
      );
    }
    final start = <int>[];
    await for (final chunk in response.stream) {
      start.addAll(chunk);
      if (start.length >= _vaultSignature.length) {
        break;
      }
    }
    return ByteUtils.eq(
      Uint8List.fromList(start.take(_vaultSignature.length).toList()),
      Uint8List.fromList(_vaultSignature),
    );
  }

  /// Returns null if the user cancelled.
  Future<({OAuthClient client, List<String> files})?> _signIn<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(
    PromptUserForCode<TF, UF> prompt, [
    @NonNls Map<String, String> parameters = const {},
  ]) async {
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
          ...parameters,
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

  @override
  Future<Client> driveClient() => requireAuthenticatedClient();

  /// The folders of the files aren't accessible, so this has the vaults of all
  /// of them. Leaves out folders and documents of Google itself.
  @NonNls
  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async {
    final found = await query(
      "not mimeType contains 'application/vnd.google-apps' "
      'and trashed = false',
    );
    final client = await driveClient();
    final files = found.results.nonNulls.toList();
    final areVaults = await Future.wait(
      files.map((file) => _isListed(client, file)),
    );
    return found.rebuild(
      (b) => b.results.replace([
        for (final (index, file) in files.indexed) ...[
          if (areVaults[index]) ...[file],
        ],
      ]),
    );
  }

  /// Only looks into files whose name doesn't tell.
  Future<bool> _isListed(Client client, CloudStorageEntity file) async {
    if (_knownVaults[file.id] case final known?) {
      return known;
    }
    if (file.name?.toLowerCase().endsWith(AppConstants.kdbxExtension) ??
        false) {
      return true;
    }
    try {
      return _knownVaults[file.id] = await _isVault(client, file.id);
    } on StorageSignInRequiredException {
      rethrow;
    } on Exception catch (e) {
      _logger.warning('Unable to look into a file (${e.runtimeType}).');
      return true;
    }
  }

  @override
  Future<FileContent> loadEntity(CloudStorageEntity file) =>
      _requireChosen(() => super.loadEntity(file));

  @override
  Future<Map<String, dynamic>> saveEntity(
    CloudStorageEntity file,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) => _requireChosen(() => super.saveEntity(file, bytes, previousMetadata));

  Future<T> _requireChosen<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on DetailedApiRequestError catch (e) {
      if (e.status == HttpStatus.notFound ||
          e.errors.any((error) => error.reason == _ERROR_NOT_CHOSEN)) {
        throw StorageFileChoiceRequiredException(
          'Google Drive has no such file, or AuthPass has no access to it.',
        );
      }
      rethrow;
    }
  }

  @NonNls
  static const _ERROR_NOT_CHOSEN = 'appNotAuthorizedToFile';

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
