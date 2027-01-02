import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpHeaders, HttpStatus;

import 'package:authpass/cloud_storage/account_sign_in.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_authorization.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_chosen_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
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
class GoogleDriveAndroidProvider extends GoogleDriveChosenProvider {
  GoogleDriveAndroidProvider({
    required super.helper,
    super.id,
    this.authorization = const GoogleAuthorization(),
  });

  final GoogleAuthorization authorization;

  @override
  GoogleDriveAndroidProvider providerOfAccount(
    String id, {
    CloudStorageHelperBase? helper,
  }) => GoogleDriveAndroidProvider(
    helper: helper ?? this.helper,
    id: id,
    authorization: authorization,
  );

  /// The email address, so that AuthPass stays with this account if there are
  /// others on the device. Versions before 2.0.1 could store null.
  @NonNls
  static const _KEY_ACCOUNT = 'account';
  @NonNls
  static const _KEY_ACCOUNT_ID = 'accountId';

  @override
  bool isSupported() => true;

  @override
  bool get supportsEnteringCode => false;

  @override
  Future<({AccountClient client, List<String> files})?> askGoogle<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    required bool choose,
    required CloudStorageEntity? again,
    required StorageAccount? known,
  }) async {
    final access = choose
        ? await authorization.choose(file: again?.id)
        : await authorization.signIn();
    if (access == null) {
      _logger.fine('The user did not finish the sign-in.');
      return null;
    }
    return (client: _createClient(first: access.token), files: access.files);
  }

  AccountClient _createClient({
    StorageAccount? account,
    String? email,
    String? first,
  }) {
    late final _GooglePlayClient client;
    return client = _GooglePlayClient(
      authorization,
      account: account,
      email: email,
      first: first,
      onAccessLost: () => forgetAccess(client),
    );
  }

  @override
  AccountClient clientWithStoredCredentials(String stored) {
    final data = json.decode(stored) as Map<String, dynamic>;
    if (!data.containsKey(_KEY_ACCOUNT)) {
      throw const FormatException('Stored by another kind of sign-in.');
    }
    final email = data[_KEY_ACCOUNT] as String?;
    return _createClient(
      email: email,
      account: switch (data[_KEY_ACCOUNT_ID]) {
        final String identity when email != null => StorageAccount(
          identity: identity,
          name: email,
        ),
        _ => null,
      },
    );
  }
}

/// Gets its tokens from Google Play services.
class _GooglePlayClient extends BaseClient implements AccountClient {
  _GooglePlayClient(
    this.authorization, {
    required this.account,
    required String? email,
    required String? first,
    required this.onAccessLost,
  }) : _email = email,
       _first = first {
    if (first != null) {
      _token = Future.value(first);
      _since = DateTime.now();
    }
  }

  @NonNls
  static const _METHOD_GET = 'GET';

  /// Google Play services renew a token in time, so never keep it for long.
  static const _keep = Duration(minutes: 1);

  /// An empty page on the server which also has the vaults.
  @NonNls
  static final _reachable = Uri.https('www.googleapis.com', '/generate_204');
  static const _reachTimeout = Duration(seconds: 5);

  final GoogleAuthorization authorization;

  @override
  StorageAccount? account;

  /// From a version which only stored this.
  final String? _email;

  /// The token after signing in. Google Play services don't tell which account
  /// the user chose, and would take any for another token. So until somebody
  /// found that out with this one, there is no other.
  final String? _first;

  final Future<Never> Function() onAccessLost;
  final _inner = Client();

  Future<String>? _token;
  DateTime? _since;

  String? get _accountName => account?.name ?? _email;

  @override
  String toStored() => json.encode(<String, String?>{
    GoogleDriveAndroidProvider._KEY_ACCOUNT: _accountName,
    GoogleDriveAndroidProvider._KEY_ACCOUNT_ID: ?account?.identity,
  });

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
      return await authorization.token(_accountName);
    } on StorageSignInRequiredException {
      await _reachGoogle();
    }
    // The connection can just have come back.
    return await authorization.token(_accountName);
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
    if (_first case final first? when account == null) {
      return await _send(request, first);
    }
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
