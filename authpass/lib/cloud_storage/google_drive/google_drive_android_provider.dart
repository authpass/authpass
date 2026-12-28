import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpHeaders, HttpStatus;

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_authorization.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_chosen_provider.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:http/http.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.google_drive_android_provider');

/// Google Drive on Android. Google Play services show the pages for signing in
/// and choosing vaults, see [GoogleAuthorization].
///
/// Google knows AuthPass by its package name and signature. The project at
/// Google needs an OAuth client of the type "Android" for each of them. None of
/// them is needed here.
class GoogleDriveAndroidProvider extends GoogleDriveChosenProvider<Client> {
  GoogleDriveAndroidProvider({
    required super.helper,
    this.authorization = const GoogleAuthorization(),
  });

  final GoogleAuthorization authorization;

  /// The email address, so that AuthPass stays with this account if there are
  /// others on the device. Can be null.
  @NonNls
  static const _KEY_ACCOUNT = 'account';

  @override
  bool isSupported() => true;

  @override
  bool get supportsEnteringCode => false;

  @override
  Future<({Client client, List<String> files})?> signIn<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    bool choose = false,
    CloudStorageEntity? again,
  }) async {
    final access = choose
        ? await authorization.choose(file: again?.id)
        : await authorization.signIn();
    if (access == null) {
      _logger.fine('The user did not finish the sign-in.');
      return null;
    }
    final account = await _accountOf(access.token);
    try {
      await storeCredentials(
        json.encode(<String, String?>{_KEY_ACCOUNT: account}),
      );
    } on Exception catch (e) {
      // The user can work until the next start.
      _logger.severe('Unable to store the sign-in (${e.runtimeType}).');
    }
    return (client: _createClient(account), files: access.files);
  }

  /// Google Play services don't tell which account the user chose.
  Future<String?> _accountOf(String token) async {
    final client = _TokenClient(token);
    try {
      return await accountName(client);
    } on Exception catch (e) {
      _logger.warning('Unable to find out the account (${e.runtimeType}).');
      return null;
    } finally {
      client.close();
    }
  }

  Client _createClient(String? account) => _GooglePlayClient(
    authorization,
    account: account,
    onAccessLost: forgetAccess,
  );

  @override
  Client clientWithStoredCredentials(String stored) {
    final data = json.decode(stored) as Map<String, dynamic>;
    if (!data.containsKey(_KEY_ACCOUNT)) {
      throw const FormatException('Stored by another kind of sign-in.');
    }
    return _createClient(data[_KEY_ACCOUNT] as String?);
  }
}

/// Uses the same token for each request.
class _TokenClient extends BaseClient {
  _TokenClient(this.token);

  final String token;
  final _inner = Client();

  @NonNls
  @override
  Future<StreamedResponse> send(BaseRequest request) {
    request.headers[HttpHeaders.authorizationHeader] = 'Bearer $token';
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

/// Gets its tokens from Google Play services.
class _GooglePlayClient extends BaseClient {
  _GooglePlayClient(
    this.authorization, {
    required this.account,
    required this.onAccessLost,
  });

  @NonNls
  static const _METHOD_GET = 'GET';

  /// Google Play services renew a token in time, so never keep it for long.
  static const _keep = Duration(minutes: 1);

  /// An empty page on the server which also has the vaults.
  @NonNls
  static final _reachable = Uri.https('www.googleapis.com', '/generate_204');
  static const _reachTimeout = Duration(seconds: 5);

  final GoogleAuthorization authorization;
  final String? account;
  final Future<Never> Function() onAccessLost;
  final _inner = Client();

  Future<String>? _token;
  DateTime? _since;

  Future<String> _currentToken() async {
    final now = DateTime.now();
    final since = _since;
    final known = _token;
    // Several requests at the same time share it. The clock can go back.
    final token =
        known != null &&
            since != null &&
            !now.isBefore(since) &&
            now.difference(since) < _keep
        ? known
        : _token = _askForToken();
    if (!identical(token, known)) {
      _since = now;
    }
    try {
      return await token;
    } on StorageSignInRequiredException {
      _forgetToken(token);
      return await onAccessLost();
    } on Exception {
      _forgetToken(token);
      rethrow;
    }
  }

  /// Once their token expired, Google Play services also say without a
  /// connection that the user has to sign in. Believing that would forget the
  /// sign-in, so look first whether Google can be reached.
  Future<String> _askForToken() async {
    try {
      return await authorization.token(account);
    } on StorageSignInRequiredException {
      await _reachGoogle();
    }
    // The connection can just have come back.
    return await authorization.token(account);
  }

  /// Throws if there is no connection to Google. A page of a firewall or of a
  /// wireless network has another status.
  Future<void> _reachGoogle() async {
    final response = await _inner.get(_reachable).timeout(_reachTimeout);
    if (response.statusCode != HttpStatus.noContent) {
      _logger.info('Something else answers (${response.statusCode}).');
      throw const NoConnectionException();
    }
  }

  void _forgetToken(Future<String> token) {
    if (identical(_token, token)) {
      _token = null;
    }
  }

  @NonNls
  Future<StreamedResponse> _send(BaseRequest request, String token) {
    request.headers[HttpHeaders.authorizationHeader] = 'Bearer $token';
    return _inner.send(request);
  }

  @override
  Future<StreamedResponse> send(BaseRequest request) async {
    final token = await _currentToken();
    final response = await _send(request, token);
    if (response.statusCode != HttpStatus.unauthorized) {
      return response;
    }
    await response.stream.drain<void>();
    _logger.info('Google refused the access token.');
    await authorization.clearToken(token);
    _token = null;
    if (request.method != _METHOD_GET) {
      // The content of an upload can't be read twice.
      throw LoadFileException(
        'Unable to reach Google Drive. Please try again.',
      );
    }
    final again = await _send(
      Request(request.method, request.url)..headers.addAll(request.headers),
      await _currentToken(),
    );
    if (again.statusCode != HttpStatus.unauthorized) {
      return again;
    }
    await again.stream.drain<void>();
    return await onAccessLost();
  }

  @override
  void close() => _inner.close();
}
