import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:clock/clock.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:oauth2/oauth2.dart' as oauth2;

import '../util/test_util.dart';

/// In the id of the file and in every answer, so nobody should see it.
const _marker = '§';

class _MemoryPathUtil extends Fake implements PathUtil {
  final _files = MemoryFileSystem();

  @override
  Future<Directory> getPersistentDirectory({
    required String subNamespace,
  }) async => _files.directory('/data').create();

  @override
  Future<Directory> getTemporaryDirectory({String? subNamespace}) async =>
      _files.directory('/cache').create();
}

class _Helper extends Fake implements CloudStorageHelperBase {
  String? credentials;

  @override
  final PathUtil pathUtil = _MemoryPathUtil();

  @override
  Future<String?> loadCredentials(String cloudStorageId) async => credentials;

  @override
  Future<void> saveCredentials(String cloudStorageId, String data) async {
    credentials = data;
  }
}

class _Env extends TestEnv {
  _Env()
    : super(
        EnvSecrets.nullSecrets.copyWith(microsoftClientId: 'test-client'),
      );

  @override
  bool get oauthRedirectUriSupported => true;
}

void main() {
  const fileInfo = {'id': 'file$_marker', 'name': 'vault.kdbx'};
  late _Helper helper;
  late OneDriveProvider provider;
  late FileSourceCloudStorage source;
  late http.Response Function(http.Request request) answer;
  late StringBuffer logs;

  void signIn({DateTime? expiration}) {
    helper.credentials = oauth2.Credentials(
      'synthetic',
      refreshToken: 'synthetic',
      tokenEndpoint: Uri.parse('https://login.example/token'),
      expiration: expiration,
    ).toJson();
  }

  setUp(() {
    helper = _Helper();
    provider = OneDriveProvider(env: _Env(), helper: helper);
    source = FileSourceCloudStorage(
      provider: provider,
      fileInfo: fileInfo,
      uuid: 'file-uuid',
    );
    signIn(expiration: clock.now().add(const Duration(hours: 1)));

    logs = StringBuffer();
    final previousLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final subscription = Logger.root.onRecord.listen(
      (record) => logs.writeln(
        const DefaultLogRecordFormatter().format(record),
      ),
    );
    addTearDown(() async {
      await subscription.cancel();
      Logger.root.level = previousLevel;
    });
  });

  http.Response refusal(int status, {Map<String, String> headers = const {}}) =>
      http.Response.bytes(
        utf8.encode('{"error": {"message": "$_marker"}}'),
        status,
        headers: headers,
      );

  Future<T> withServer<T>(Future<T> Function() body) => http.runWithClient(
    body,
    () => MockClient((request) async => answer(request)),
  );

  Future<Object> errorOf(Future<Object?> Function() body) async {
    try {
      await withServer(body);
    } catch (e) {
      return e;
    }
    fail('Nothing was thrown.');
  }

  Future<Object?> load() => provider.loadFile(fileInfo);

  test('loads a vault with its revision', () async {
    answer = (_) => http.Response.bytes(
      [1, 2, 3],
      200,
      headers: {'etag': 'e1', 'ctag': 'c1'},
    );

    final content = await withServer(() => provider.loadFile(fileInfo));

    expect(content.content, [1, 2, 3]);
    expect(content.metadata, {'etag': 'e1', 'ctag': 'c1'});
  });

  for (final status in [304, 400, 403, 429, 500, 503]) {
    test('an answer with status $status is no vault', () async {
      answer = (_) => refusal(status);

      final error = await errorOf(load);

      expect(error, isA<LoadFileException>());
      expect(error, isNot(isA<StorageSignInRequiredException>()));
      expect('$error', contains('$status'));
      expect('$error', isNot(contains(_marker)));
      expect('$error', isNot(contains('graph.microsoft.com')));
      expect('$logs', isNot(contains(_marker)));
    });
  }

  test('says if the file is gone', () async {
    answer = (_) => refusal(404);

    final error = await errorOf(load);

    expect(error, isA<LoadFileNotFoundException>());
    expect('$error', isNot(contains(_marker)));
  });

  test('keeps the copy for reading offline after an error', () async {
    answer = (_) => http.Response.bytes([1, 2, 3], 200);
    await withServer(() => source.content().last);
    await pumpEventQueue();
    answer = (_) => refusal(503);

    await errorOf(() => source.content().last);
    await pumpEventQueue();

    final again = FileSourceCloudStorage(
      provider: provider,
      fileInfo: fileInfo,
      uuid: 'file-uuid',
    );
    final copy = await withServer(() => again.content().first);
    expect(copy.content, [1, 2, 3]);
  });

  final expired = <String, http.Response Function(http.Request)>{
    'refuses the token': (_) => refusal(401),
    'says that the token is invalid': (_) => refusal(
      401,
      headers: {'www-authenticate': 'Bearer error="invalid_token"'},
    ),
    'no longer renews the token': (request) =>
        request.url.host == 'login.example'
        ? http.Response(
            '{"error": "invalid_grant", "error_description": "synthetic"}',
            400,
            headers: {'content-type': 'application/json'},
          )
        : http.Response('', 500),
  };
  for (final MapEntry(key: description, value: response) in expired.entries) {
    group('if the server $description', () {
      setUp(() {
        answer = response;
        if (description.contains('renews')) {
          signIn(expiration: DateTime.utc(2020));
        }
      });

      test('loading asks to sign in again', () async {
        expect(
          await errorOf(() => source.content().last),
          isA<StorageAccessRequiredException>(),
        );
      });

      test('saving asks to sign in again', () async {
        expect(
          await errorOf(
            () => source.write(Uint8List(3), const {'ctag': 'c1'}),
          ),
          isA<StorageAccessRequiredException>(),
        );
      });

      test('listing files asks to sign in again', () async {
        expect(
          await errorOf(provider.list),
          isA<StorageSignInRequiredException>(),
        );
      });
    });
  }

  test('saves a vault without telling the log about it', () async {
    final requests = <String>[];
    answer = (request) {
      requests.add(request.method);
      return http.Response.bytes(
        utf8.encode(
          request.method == 'POST'
              ? '{"uploadUrl": "https://upload.example/$_marker"}'
              : json.encode({
                  'id': 'file$_marker',
                  'name': 'vault$_marker.kdbx',
                  'eTag': 'e2',
                  'cTag': 'c2',
                  'parentReference': {'path': '/$_marker'},
                }),
        ),
        200,
      );
    };

    final metadata = await withServer(
      () => provider.saveFile(fileInfo, Uint8List(3), const {'ctag': 'c1'}),
    );

    expect(requests, ['POST', 'PUT']);
    expect(metadata, {'etag': 'e2', 'ctag': 'c2'});
    expect('$logs', isNot(contains(_marker)));
    expect('$logs', isNot(contains(Uri.encodeComponent(_marker))));
  });

  test('a conflict while saving does not contain the answer', () async {
    answer = (_) => refusal(412);

    final error = await errorOf(
      () => provider.saveFile(fileInfo, Uint8List(3), const {'ctag': 'c1'}),
    );

    expect(error, isA<StorageConflictException>());
    expect('$error', isNot(contains(_marker)));
    expect('$logs', isNot(contains(_marker)));
  });

  test('a login server with a problem does not need a new sign-in', () async {
    signIn(expiration: DateTime.utc(2020));
    answer = (_) => http.Response(
      '{"error": "temporarily_unavailable"}',
      400,
      headers: {'content-type': 'application/json'},
    );

    expect(
      await errorOf(() => source.content().last),
      isA<oauth2.AuthorizationException>(),
    );
  });
}
