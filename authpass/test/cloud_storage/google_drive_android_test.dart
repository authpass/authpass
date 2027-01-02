import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_authorization.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_android_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemoryHelper extends Fake implements CloudStorageHelperBase {
  final credentials = <String, String>{};

  @override
  Future<String?> loadCredentials(String cloudStorageId) async =>
      credentials[cloudStorageId];

  @override
  Future<void> saveCredentials(String cloudStorageId, String data) async =>
      credentials[cloudStorageId] = data;

  @override
  Future<StorageAccount?> loadAccount(String cloudStorageId) async => null;

  @override
  Future<void> saveSignIn(
    String cloudStorageId,
    String data, {
    required StorageAccount account,
  }) => saveCredentials(cloudStorageId, data);

  @override
  Future<void> deleteCredentials(String cloudStorageId) async {
    credentials.remove(cloudStorageId);
  }
}

const _id = 'GoogleDriveProvider';

http.Response _json(Object body) => http.Response(
  json.encode(body),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('app.authpass/google_authorization');

  late _MemoryHelper helper;
  late List<MethodCall> calls;
  late List<http.Request> requests;

  /// What the user does on the pages of Google.
  late Object? Function() page;

  /// What Google Play services answer without asking the user.
  late String Function() token;

  /// Instead of the usual answer of Google Drive.
  http.Response? Function(http.Request request)? driveResponse;

  setUp(() {
    helper = _MemoryHelper();
    calls = [];
    requests = [];
    driveResponse = null;
    page = () => {'token': 'page-token', 'files': 'chosen'};
    token = () => 'token';
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'choose' || 'signIn' => page(),
        'token' => token(),
        _ => null,
      };
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  GoogleDriveAndroidProvider create() =>
      GoogleDriveAndroidProvider(helper: helper);

  Future<T> withGoogle<T>(Future<T> Function() body) => http.runWithClient(
    body,
    () => MockClient((request) async {
      requests.add(request);
      if (driveResponse?.call(request) case final response?) {
        return response;
      }
      switch (request.url.path) {
        case '/generate_204':
          return http.Response('', 204);
        case '/drive/v3/about':
          return _json({
            'user': {
              'permissionId': '1234',
              'emailAddress': 'someone@example.com',
            },
          });
        case '/drive/v3/files/chosen':
          return request.url.queryParameters['alt'] == 'media'
              ? http.Response.bytes(
                  [0x03, 0xD9, 0xA2, 0x9A, 0x67, 0xFB, 0x4B, 0xB5],
                  206,
                )
              : _json({'id': 'chosen', 'name': 'a.kdbx', 'size': '1000'});
        case '/drive/v3/files':
          return _json({
            'files': [
              {'id': '1', 'name': 'test.kdbx'},
            ],
          });
      }
      return http.Response('', 404);
    }),
  );

  /// Google shows the pages.
  Future<void> noPrompt(
    UserAuthenticationPrompt<
      UserAuthenticationPromptResult,
      UserAuthenticationPromptData<UserAuthenticationPromptResult>
    >
    prompt,
  ) async {
    if (prompt
        is UserAuthenticationPrompt<AccountPromptResult, AccountPromptData>) {
      prompt.result(AccountPromptResult(isSame: true));
    } else {
      fail('Unexpected prompt');
    }
  }

  Future<CloudStorageEntity?> choose(
    GoogleDriveAndroidProvider provider, {
    CloudStorageEntity? again,
  }) => withGoogle(() => provider.chooseFile(noPrompt, again: again));

  String? authorization(http.Request request) =>
      request.headers['authorization'];

  test('lets the user choose a vault', () async {
    final provider = create();
    final file = await choose(provider);
    expect(file!.id, 'chosen');
    expect(file.name, 'a.kdbx');
    expect(provider.isAuthenticated, isTrue);
    expect(calls.first.method, 'choose');
    expect(calls.first.arguments, {'file': null});
    // No token, only the account.
    expect(json.decode(helper.credentials[_id]!), {
      'account': 'someone@example.com',
      'accountId': '1234',
    });
  });

  test('offers only the vault which needs access again', () async {
    final vault = CloudStorageEntity(
      (b) => b
        ..id = 'chosen'
        ..type = CloudStorageEntityType.file,
    );
    await choose(create(), again: vault);
    expect(calls.first.arguments, {'file': 'chosen'});
  });

  test('changes nothing if the user cancels', () async {
    page = () => null;
    final provider = create();
    expect(await choose(provider), isNull);
    expect(provider.isAuthenticated, isFalse);
    expect(helper.credentials, isEmpty);
    expect(requests, isEmpty);
  });

  test('signs in without choosing a vault', () async {
    page = () => {'token': 'page-token', 'files': null};
    final provider = create();
    expect(await withGoogle(() => provider.startAuth(noPrompt)), isTrue);
    expect(calls.single.method, 'signIn');
  });

  test('does not sign in if the account is unknown', () async {
    for (final status in [401, 500]) {
      calls.clear();
      driveResponse = (request) => request.url.path == '/drive/v3/about'
          ? http.Response('', status)
          : null;
      final provider = create();
      await expectLater(choose(provider), throwsA(isA<Exception>()));
      expect(provider.isAuthenticated, isFalse);
      expect(helper.credentials, isEmpty);
      // Another token could be that of another account.
      expect(calls.map((call) => call.method), ['choose']);
    }
  });

  test('a refused sign-in does not sign out the account', () async {
    final provider = create();
    await choose(provider);
    final before = helper.credentials[_id];
    driveResponse = (_) => http.Response('', 401);
    await expectLater(choose(provider), throwsA(isA<Exception>()));
    expect(provider.isAuthenticated, isTrue);
    expect(helper.credentials[_id], before);
  });

  for (final account in ['someone@example.com', null]) {
    test('learns whose sign-in an earlier version stored '
        '(${account == null ? 'without' : 'with'} its name)', () async {
      helper.credentials[_id] = json.encode({'account': account});
      final provider = create();
      await withGoogle(() async {
        expect(await provider.loadAccount(), isNull);
        await provider.list();
        await pumpEventQueue();
      });
      expect(calls.first.arguments, {'account': account});
      expect(json.decode(helper.credentials[_id]!), {
        'account': 'someone@example.com',
        'accountId': '1234',
      });
    });
  }

  test('AutoFill learns whose sign-in it is, but does not store it', () async {
    // The app runs next to it, and can have another sign-in by now.
    const popup = MethodChannel('app.authpass/popup/v1');
    messenger.setMockMethodCallHandler(popup, (_) async => 'legacy');
    await AndroidPopupSession.initialize();
    addTearDown(() async {
      messenger.setMockMethodCallHandler(popup, (_) async => null);
      await AndroidPopupSession.initialize();
      messenger.setMockMethodCallHandler(popup, null);
    });
    final stored = helper.credentials[_id] = json.encode({'account': null});
    final provider = create();
    await withGoogle(() async {
      await provider.list();
      await pumpEventQueue();
      expect((await provider.learnAccount())!.name, 'someone@example.com');
    });
    expect(helper.credentials, {_id: stored});
  });

  test('says why Google Play services failed', () async {
    page = () => throw PlatformException(code: 'failed', message: 'status 10');
    await expectLater(
      choose(create()),
      throwsA(
        isA<LoadFileException>().having(
          (e) => e.toString(),
          'text',
          contains('status 10'),
        ),
      ),
    );
  });

  test('explains missing Google Play services', () async {
    page = () => throw PlatformException(code: 'unavailable');
    await expectLater(
      choose(create()),
      throwsA(
        isA<LoadFileException>().having(
          (e) => e.message,
          'message',
          contains('needs Google Play services'),
        ),
      ),
    );
  });

  test('says if this build has no Google Drive', () async {
    messenger.setMockMethodCallHandler(channel, null);
    await expectLater(
      choose(create()),
      throwsA(
        isA<LoadFileException>().having(
          (e) => e.message,
          'message',
          contains('not available'),
        ),
      ),
    );
  });

  test('reads the IDs of the chosen files', () async {
    const authorization = GoogleAuthorization();
    for (final (answer, files) in [
      (null, <String>[]),
      ('', <String>[]),
      ('one', ['one']),
      ('one, two,', ['one', 'two']),
    ]) {
      page = () => {'token': 'page-token', 'files': answer};
      expect((await authorization.choose())!.files, files);
    }
  });

  group('after a restart', () {
    late GoogleDriveAndroidProvider provider;

    setUp(() async {
      await choose(create());
      calls.clear();
      requests.clear();
      provider = create();
      expect(await withGoogle(provider.loadSavedAuth), isTrue);
    });

    test('stays with the account, and asks for one token', () async {
      final files = await withGoogle(provider.list);
      await withGoogle(provider.list);
      expect(files.results.single!.name, 'test.kdbx');
      expect(calls.single.method, 'token');
      expect(calls.single.arguments, {'account': 'someone@example.com'});
      expect(requests.map(authorization), everyElement('Bearer token'));
    });

    test('gets another token if Google refuses one', () async {
      var count = 0;
      token = () => 'token-${++count}';
      driveResponse = (request) => authorization(request) == 'Bearer token-1'
          ? http.Response('', 401)
          : null;
      final files = await withGoogle(provider.list);
      expect(files.results, hasLength(1));
      expect(calls.map((call) => call.method), [
        'token',
        'clearToken',
        'token',
      ]);
      expect(calls[1].arguments, {'token': 'token-1'});
      expect(requests.map(authorization), [
        'Bearer token-1',
        'Bearer token-2',
      ]);
    });

    test('does not send an upload twice', () async {
      driveResponse = (_) => http.Response('', 401);
      final vault = CloudStorageEntity(
        (b) => b
          ..id = '1'
          ..type = CloudStorageEntityType.file,
      );
      await expectLater(
        withGoogle(() => provider.saveEntity(vault, Uint8List(3), null)),
        throwsA(isA<LoadFileException>()),
      );
      expect(requests, hasLength(1));
      expect(provider.isAuthenticated, isTrue);
    });

    test('signs out if Google refuses each token', () async {
      driveResponse = (_) => http.Response('', 401);
      await expectLater(
        withGoogle(provider.list),
        throwsA(isA<StorageSignInRequiredException>()),
      );
      expect(requests, hasLength(2));
      expect(provider.isAuthenticated, isFalse);
      expect(helper.credentials, isEmpty);
    });

    test('signs out if the user removed the access', () async {
      token = () => throw PlatformException(code: 'access_required');
      await expectLater(
        withGoogle(provider.list),
        throwsA(isA<StorageSignInRequiredException>()),
      );
      // Only asked whether Google can be reached.
      expect(requests.single.url.path, '/generate_204');
      expect(authorization(requests.single), isNull);
      expect(provider.isAuthenticated, isFalse);
      expect(helper.credentials, isEmpty);
    });

    // What Play services say without a connection, once their token expired.
    test('stays signed in if Google can not be reached', () async {
      token = () => throw PlatformException(code: 'access_required');
      driveResponse = (_) => throw const SocketException('No network');
      await expectLater(
        withGoogle(provider.list),
        throwsA(predicate(isConnectionError)),
      );
      expect(provider.isAuthenticated, isTrue);
      expect(helper.credentials, isNotEmpty);
      token = () => 'token';
      driveResponse = null;
      expect((await withGoogle(provider.list)).results, hasLength(1));
    });

    test('stays signed in if something else answers for Google', () async {
      token = () => throw PlatformException(code: 'access_required');
      for (final status in [200, 403]) {
        driveResponse = (_) => http.Response('Please sign in here', status);
        await expectLater(
          withGoogle(provider.list),
          throwsA(predicate(isConnectionError)),
        );
        expect(provider.isAuthenticated, isTrue);
        expect(helper.credentials, isNotEmpty);
      }
    });

    test('asks again if the connection just came back', () async {
      var count = 0;
      token = () => ++count == 1
          ? throw PlatformException(code: 'access_required')
          : 'token';
      expect((await withGoogle(provider.list)).results, hasLength(1));
      expect(count, 2);
      expect(provider.isAuthenticated, isTrue);
    });

    test('stays signed in without a connection', () async {
      token = () => throw PlatformException(code: 'failed');
      await expectLater(
        withGoogle(provider.list),
        throwsA(
          allOf(
            isA<LoadFileException>(),
            isNot(isA<StorageSignInRequiredException>()),
          ),
        ),
      );
      expect(provider.isAuthenticated, isTrue);
      token = () => 'token';
      expect((await withGoogle(provider.list)).results, hasLength(1));
    });

    test('Play services tell that there is no connection', () async {
      token = () => throw PlatformException(code: 'offline');
      await expectLater(
        withGoogle(provider.list),
        throwsA(predicate(isConnectionError)),
      );
      expect(provider.isAuthenticated, isTrue);
    });
  });

  test('does not use what another sign-in stored', () async {
    helper.credentials[_id] = json.encode({'refreshToken': 'refresh-1'});
    expect(await create().loadSavedAuth(), isFalse);
  });
}
