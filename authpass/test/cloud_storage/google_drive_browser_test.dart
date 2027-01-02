import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_browser_provider.dart';
import 'package:authpass/cloud_storage/oauth_redirect.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oauth2/oauth2.dart' as oauth2;

import '../util/test_util.dart';

class _MemoryHelper extends Fake implements CloudStorageHelperBase {
  final credentials = <String, String>{};
  bool failing = false;

  @override
  Future<String?> loadCredentials(String cloudStorageId) async =>
      credentials[cloudStorageId];

  @override
  Future<void> saveCredentials(String cloudStorageId, String data) async {
    if (failing) {
      throw Exception('locked keyring');
    }
    credentials[cloudStorageId] = data;
  }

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

class _FakePathUtil extends Fake implements PathUtil {}

class _DesktopEnv extends TestEnv {
  _DesktopEnv() : super(EnvSecrets.nullSecrets);

  @override
  bool get oauthRedirectUriSupported => false;
}

class _PhoneEnv extends TestEnv {
  _PhoneEnv() : super(_desktopSecrets);

  @override
  String get googleIosClientId => 'phone-client.apps.example.com';
}

/// Every build has them, also those for phones.
final _desktopSecrets = EnvSecrets.nullSecrets.copyWith(
  googleDesktopClientId: 'desktop-client',
  googleDesktopClientSecret: 'desktop-secret',
);

const _id = 'GoogleDriveProvider';

http.Response _json(Object body, {int status = 200}) => http.Response(
  json.encode(body),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestEnv envWith(String? clientId) => TestEnv(
    EnvSecrets.nullSecrets.copyWith(
      googleDesktopClientId: clientId,
      googleDesktopClientSecret: 'test-secret',
    ),
  );

  late _MemoryHelper helper;
  late List<http.Request> requests;
  late http.Response Function(http.Request request) tokenResponse;

  /// The first bytes of the file the user chooses, and its size.
  late List<int> chosenStart;
  String? chosenSize;

  /// Who is signed in.
  late String account;

  /// What AuthPass asked before it took a sign-in.
  late List<AccountPromptData> asked;
  late bool isSame;

  /// Instead of the usual answer of Google Drive.
  http.Response? Function(http.Request request)? driveResponse;

  setUp(() {
    helper = _MemoryHelper();
    requests = [];
    driveResponse = null;
    account = 'someone@example.com';
    asked = [];
    isSame = true;
    chosenStart = [0x03, 0xD9, 0xA2, 0x9A, 0x67, 0xFB, 0x4B, 0xB5];
    chosenSize = '1000';
    tokenResponse = (_) => _json({
      'access_token': 'access-1',
      'refresh_token': 'refresh-1',
      'token_type': 'Bearer',
      'expires_in': 3600,
    });
  });

  GoogleDriveBrowserProvider create([String? clientId = 'test-client']) =>
      GoogleDriveBrowserProvider(env: envWith(clientId), helper: helper);

  /// Answers everything AuthPass asks Google.
  Future<T> withGoogle<T>(Future<T> Function() body) => http.runWithClient(
    body,
    () => MockClient((request) async {
      requests.add(request);
      if (request.url.host == 'oauth2.googleapis.com') {
        return tokenResponse(request);
      }
      if (driveResponse?.call(request) case final response?) {
        return response;
      }
      if (request.url.path == '/drive/v3/about') {
        return _json({
          'user': {'permissionId': '1234', 'emailAddress': account},
        });
      }
      if (request.url.path == '/drive/v3/files/chosen') {
        if (request.url.queryParameters['alt'] == 'media') {
          expect(request.headers['range'], 'bytes=0-7');
          return http.Response.bytes(chosenStart, 206);
        }
        return _json({
          'id': 'chosen',
          'name': 'chosen.kdbx',
          'size': ?chosenSize,
        });
      }
      if (request.url.path == '/drive/v3/files') {
        return _json({
          'files': [
            {'id': '1', 'name': 'test.kdbx', 'mimeType': 'application/zip'},
          ],
        });
      }
      return http.Response('', 404);
    }),
  );

  late Uri loginPage;

  /// Opens [loginPage] like the browser of the user, which returns [answer].
  PromptUserForCode<
    UserAuthenticationPromptResult,
    UserAuthenticationPromptData<UserAuthenticationPromptResult>
  >
  browser(Map<String, String> answer) => (prompt) async {
    if (prompt
        is UserAuthenticationPrompt<
          OAuthBrowserResult,
          OAuthBrowserPromptData
        >) {
      loginPage = Uri.parse(prompt.data.openUri);
      final code = prompt.data.redirect.waitForAnswer(
        doneMessage: 'done',
        failedMessage: 'failed',
      );
      final redirect = prompt.data.redirect;
      final uri = Uri.parse(loginPage.queryParameters['redirect_uri']!).replace(
        path: '/',
        queryParameters: {
          'state': loginPage.queryParameters['state'],
          ...answer,
        },
      );
      if (redirect is OAuthLinkRedirect) {
        expect(redirect.handleLink(uri), isTrue);
      } else {
        final client = HttpClient();
        final request = await client.getUrl(uri);
        await (await request.close()).drain<void>();
        client.close();
      }
      prompt.result(OAuthBrowserResult(await code));
    } else if (prompt
        is UserAuthenticationPrompt<AccountPromptResult, AccountPromptData>) {
      asked.add(prompt.data);
      prompt.result(AccountPromptResult(isSame: isSame));
    } else {
      fail('Unexpected prompt');
    }
  };

  /// Returns the address of the login page, or throws what [answer] leads to.
  Future<Uri> signIn(
    GoogleDriveBrowserProvider provider, {
    Map<String, String> answer = const {'code': 'test-code'},
  }) async {
    await withGoogle(() => provider.startAuth(browser(answer)));
    return loginPage;
  }

  test('is only supported with an OAuth client', () async {
    expect(create().isSupported(), isTrue);
    final provider = create(null);
    expect(provider.isSupported(), isFalse);
    await expectLater(signIn(provider), throwsA(isA<UnsupportedError>()));
    // Not even with something that was stored without a client.
    helper.credentials[_id] = json.encode({'refreshToken': 'refresh-1'});
    expect(await provider.loadSavedAuth(), isFalse);
  });

  group('lets the user choose a file', () {
    const answer = {'code': 'test-code', 'picked_file_ids': 'chosen'};

    test('and signs in', () async {
      final provider = create();
      final file = await withGoogle(
        () => provider.chooseFile(browser(answer)),
      );
      expect(file!.id, 'chosen');
      expect(file.name, 'chosen.kdbx');
      expect(loginPage.queryParameters['trigger_onepick'], 'true');
      expect(loginPage.queryParameters, isNot(contains('file_ids')));
      expect(provider.isAuthenticated, isTrue);
      expect(helper.credentials[_id], contains('refresh-1'));
      // It can be in a shared drive.
      expect(requests.last.url.queryParameters['supportsAllDrives'], 'true');
    });

    test('even if Google ignores that only the start is needed', () async {
      chosenStart = [...chosenStart, 1, 2, 3];
      final file = await withGoogle(
        () => create().chooseFile(browser(answer)),
      );
      expect(file!.id, 'chosen');
    });

    test('and never lists it if it is not a vault', () async {
      chosenStart = [1, 2, 3, 4, 5, 6, 7, 8];
      final contents = <String, List<int>>{
        'unnamed': [0x03, 0xD9, 0xA2, 0x9A, 0x67, 0xFB, 0x4B, 0xB5],
        'photo': [1, 2, 3, 4, 5, 6, 7, 8],
        'empty': [],
      };
      http.Response? answerDrive(http.Request request) {
        final id = request.url.pathSegments.last;
        if (id == 'files') {
          return _json({
            'files': [
              {'id': 'chosen', 'name': 'chosen.kdbx'},
              {'id': 'named', 'name': 'Named.KDBX'},
              for (final id in [...contents.keys, 'broken']) ...[
                {'id': id, 'name': id},
              ],
            ],
          });
        }
        if (contents[id] case final content?) {
          expect(request.url.queryParameters['alt'], 'media');
          return http.Response.bytes(content, content.isEmpty ? 416 : 206);
        }
        return id == 'broken' ? http.Response('', 500) : null;
      }

      final provider = create();
      driveResponse = answerDrive;
      final (first, second) = await withGoogle(() async {
        await expectLater(
          provider.chooseFile(browser(answer)),
          throwsA(isA<ChosenFileNotAVaultException>()),
        );
        return (await provider.list(), await provider.list());
      });
      // One which can't be read at the moment could be a vault.
      final expected = ['named', 'unnamed', 'broken'];
      expect(first.results.map((file) => file!.id), expected);
      expect(second.results.map((file) => file!.id), expected);
      // Each is only looked into once, unless that failed.
      int downloads(String id) =>
          requests.where((request) => request.url.path.endsWith('/$id')).length;
      expect(downloads('named'), 0);
      expect(downloads('unnamed'), 1);
      expect(downloads('photo'), 1);
      expect(downloads('broken'), 2);
    });

    test('again', () async {
      final file = CloudStorageEntity(
        (b) => b
          ..id = 'chosen'
          ..type = CloudStorageEntityType.file,
      );
      await withGoogle(
        () => create().chooseFile(browser(answer), again: file),
      );
      expect(loginPage.queryParameters['file_ids'], 'chosen');
    });

    test('and refuses anything but a vault', () async {
      Future<void> expectRefused() async {
        final provider = create();
        await expectLater(
          withGoogle(() => provider.chooseFile(browser(answer))),
          throwsA(
            isA<ChosenFileNotAVaultException>()
                .having((e) => e.fileName, 'fileName', 'chosen.kdbx')
                .having((e) => '$e', 'text', isNot(contains('chosen.kdbx'))),
          ),
        );
        // Another one can be chosen.
        expect(provider.isAuthenticated, isTrue);
      }

      // The old format of KeePass 1.
      chosenStart = [0x03, 0xD9, 0xA2, 0x9A, 0x65, 0xFB, 0x4B, 0xB5];
      await expectRefused();
      chosenStart = [1, 2];
      await expectRefused();
      // Too small, and a document of Google. There is nothing to download.
      for (final size in ['5', '0', null]) {
        requests.clear();
        chosenSize = size;
        await expectRefused();
        expect(
          requests.where((r) => r.url.queryParameters['alt'] == 'media'),
          isEmpty,
        );
      }
    });

    test('and stays signed in without one', () async {
      final provider = create();
      final file = await withGoogle(
        () => provider.chooseFile(browser({'code': 'test-code'})),
      );
      expect(file, isNull);
      expect(provider.isAuthenticated, isTrue);
    });

    test('and changes nothing if the user cancels', () async {
      final provider = create();
      await signIn(provider);
      final file = await withGoogle(
        () => provider.chooseFile(browser({'error': 'access_denied'})),
      );
      expect(file, isNull);
      expect(provider.isAuthenticated, isTrue);
      expect(helper.credentials, contains(_id));
    });
  });

  test('knows the name of a new vault', () async {
    final provider = create();
    await signIn(provider);
    // Only what AuthPass asks for.
    driveResponse = (_) => _json({'id': 'new-id', 'version': '1', 'size': '3'});
    final source = await withGoogle(
      () => provider.createEntity(
        CloudStorageSelectorSaveResult(null, 'Test.kdbx'),
        Uint8List.fromList([1, 2, 3]),
      ),
    );
    expect(source.displayPath, 'Test.kdbx');
    expect(source.displayName, 'Test.kdbx');
  });

  test('knows the version of a file without downloading it', () async {
    final provider = create();
    await signIn(provider);
    requests.clear();
    driveResponse = (_) => _json({
      'id': 'chosen',
      'md5Checksum': '5289df737df57326fcdd22597afb1fac',
    });
    final version = await withGoogle(
      () => provider.loadVersion({'id': 'chosen', 'name': 'a.kdbx'}),
    );
    final query = requests.single.url.queryParameters;
    expect(query['alt'], isNot('media'));
    expect(query['fields'], 'id,md5Checksum');
    expect(
      provider.versionOf(FileContent(Uint8List.fromList([1, 2, 3]))),
      version,
    );
    expect(
      provider.versionOf(FileContent(Uint8List.fromList([1, 2, 4]))),
      isNot(version),
    );
  });

  test('says if the user has to choose a file first', () async {
    final provider = create();
    await signIn(provider);
    final file = CloudStorageEntity(
      (b) => b
        ..id = 'other'
        ..name = 'other.kdbx'
        ..type = CloudStorageEntityType.file,
    );
    final requiresChoice = throwsA(isA<StorageFileChoiceRequiredException>());
    await expectLater(
      withGoogle(() => provider.loadEntity(file)),
      requiresChoice,
    );
    await expectLater(
      withGoogle(() => provider.saveEntity(file, Uint8List(1), null)),
      requiresChoice,
    );
    await expectLater(
      withGoogle(() => provider.loadVersion(file.toSimpleFileInfo())),
      requiresChoice,
    );
    driveResponse = (_) => _json({
      'error': {
        'code': 403,
        'message': 'test',
        'errors': [
          {'reason': 'appNotAuthorizedToFile', 'message': 'test'},
        ],
      },
    }, status: 403);
    await expectLater(
      withGoogle(() => provider.loadEntity(file)),
      requiresChoice,
    );
  });

  group('on an iPhone', () {
    const clientId = 'phone-client.apps.example.com';
    const link = 'com.example.apps.phone-client:/oauth2redirect';

    GoogleDriveBrowserProvider createOnPhone() => GoogleDriveBrowserProvider(
      env: _PhoneEnv(),
      helper: helper,
      isIOS: true,
    );

    test('returns with a link, and needs no secret', () async {
      final provider = createOnPhone();
      expect(provider.isSupported(), isTrue);
      final file = await withGoogle(
        () => provider.chooseFile(
          browser({'code': 'test-code', 'picked_file_ids': 'chosen'}),
        ),
      );
      expect(file!.id, 'chosen');
      expect(loginPage.queryParameters['client_id'], clientId);
      expect(loginPage.queryParameters['redirect_uri'], link);
      expect(loginPage.queryParameters['trigger_onepick'], 'true');

      final token = requests.first;
      expect(token.url.path, '/token');
      expect(token.bodyFields['redirect_uri'], link);
      expect(token.bodyFields['client_id'], clientId);
      expect(token.bodyFields['code_verifier'], isNotEmpty);
      expect(token.bodyFields, isNot(contains('client_secret')));
      expect(token.headers, isNot(contains('authorization')));
    });

    test('stays signed in after a restart', () async {
      await signIn(createOnPhone());
      requests.clear();
      final restarted = createOnPhone();
      expect(await withGoogle(restarted.loadSavedAuth), isTrue);
      await withGoogle(restarted.list);
      final token = requests.first;
      expect(token.bodyFields['refresh_token'], 'refresh-1');
      expect(token.bodyFields['client_id'], clientId);
      expect(token.bodyFields, isNot(contains('client_secret')));
      expect(token.headers, isNot(contains('authorization')));
    });

    test('the link opens AuthPass', () {
      final id = TestEnv(EnvSecrets.nullSecrets).googleIosClientId!;
      final scheme = id.split('.').reversed.join('.');
      expect(
        File('ios/Runner/Info.plist').readAsStringSync(),
        contains('<string>$scheme</string>'),
      );
    });
  });

  test('asks Google for access the way desktop apps have to', () async {
    final provider = create();
    final loginPage = await signIn(provider);

    expect(loginPage.origin, 'https://accounts.google.com');
    final asked = loginPage.queryParameters;
    expect(asked['client_id'], 'test-client');
    expect(asked['response_type'], 'code');
    // Everything else needs an approval by Google.
    expect(asked['scope'], 'https://www.googleapis.com/auth/drive.file');
    expect(asked['access_type'], 'offline');
    expect(asked['prompt'], 'select_account consent');
    expect(asked, isNot(contains('login_hint')));
    expect(asked, isNot(contains('trigger_onepick')));
    expect(asked['code_challenge_method'], 'S256');
    expect(asked['code_challenge'], isNotEmpty);
    expect(asked['redirect_uri'], startsWith('http://127.0.0.1:'));
    expect(asked['state'], hasLength(43));

    final token = requests.first;
    expect(token.url.toString(), 'https://oauth2.googleapis.com/token');
    expect(token.bodyFields['code'], 'test-code');
    expect(token.bodyFields['redirect_uri'], asked['redirect_uri']);
    expect(token.bodyFields['code_verifier'], isNotEmpty);
    expect(
      token.headers['authorization'],
      'Basic ${base64.encode(utf8.encode('test-client:test-secret'))}',
    );
    expect(provider.isAuthenticated, isTrue);
  });

  test('stays signed in after a restart', () async {
    await signIn(create());
    // The access token would only be valid for an hour.
    expect(helper.credentials[_id], contains('refresh-1'));
    expect(helper.credentials[_id], isNot(contains('access-1')));
    requests.clear();

    final restarted = create();
    // Also here, because it creates the client for the requests below.
    expect(await withGoogle(restarted.loadSavedAuth), isTrue);
    final files = await withGoogle(restarted.list);
    expect(files.results.single!.name, 'test.kdbx');
    // Everything AuthPass has access to, in all folders and shared drives.
    final listed = requests.last.url.queryParameters;
    expect(
      listed['q'],
      "not mimeType contains 'application/vnd.google-apps' and trashed = false",
    );
    expect(listed['includeItemsFromAllDrives'], 'true');
    expect(requests.first.bodyFields['refresh_token'], 'refresh-1');
    expect(requests.last.headers['authorization'], 'Bearer access-1');
    expect(
      await withGoogle(restarted.loadAccountName),
      'someone@example.com',
    );
    // The token above is still good.
    expect(requests.where((r) => r.url.path == '/token'), hasLength(1));
  });

  test('is signed in even if that can not be stored', () async {
    helper.failing = true;
    final provider = create();
    await signIn(provider);
    expect(provider.isAuthenticated, isTrue);
    expect((await withGoogle(provider.list)).results, hasLength(1));
  });

  test('asks for the same account again', () async {
    final provider = create();
    await signIn(provider);
    expect(asked.single.known, isNull);
    final page = await signIn(provider);
    expect(page.queryParameters['login_hint'], 'someone@example.com');
    expect(page.queryParameters['prompt'], 'consent');
    // It is the same one, so there is nothing to ask.
    expect(asked, hasLength(1));
    expect(
      (await provider.loadAccount())!.identity,
      asked.single.signedIn.account.identity,
    );
  });

  test('takes no sign-in of which nobody knows whose it is', () async {
    final provider = create();
    await signIn(provider);
    final before = helper.credentials[_id];
    for (final answer in [
      () => http.Response('', 500),
      () => throw const SocketException('No network'),
      () => _json({
        'user': {'emailAddress': account},
      }),
    ]) {
      driveResponse = (request) =>
          request.url.path == '/drive/v3/about' ? answer() : null;
      await expectLater(signIn(provider), throwsA(isA<Exception>()));
      expect(provider.isAuthenticated, isTrue);
      expect(helper.credentials[_id], before);
    }
  });

  group('the sign-in of an earlier version', () {
    late GoogleDriveBrowserProvider provider;

    setUp(() async {
      helper.credentials[_id] = json.encode({
        'clientId': 'test-client',
        'refreshToken': 'refresh-1',
      });
      provider = create();
      expect(await withGoogle(provider.loadSavedAuth), isTrue);
    });

    test('tells whose it is with the first request which works', () async {
      expect(await provider.loadAccount(), isNull);
      await withGoogle(() async {
        await provider.list();
        await pumpEventQueue();
        await provider.list();
        await pumpEventQueue();
      });
      expect((await provider.loadAccount())!.name, account);
      expect(
        requests.where((r) => r.url.path == '/drive/v3/about'),
        hasLength(1),
      );
      // Also after a restart, and an older version can still read it.
      expect((await create().loadAccount())!.name, account);
      expect(json.decode(helper.credentials[_id]!), {
        'clientId': 'test-client',
        'refreshToken': 'refresh-1',
        'accountId': '1234',
        'account': account,
      });
    });

    test('works without that', () async {
      driveResponse = (request) =>
          request.url.path == '/drive/v3/about' ? http.Response('', 500) : null;
      final files = await withGoogle(() async {
        final files = await provider.list();
        await pumpEventQueue();
        return files;
      });
      expect(files.results, hasLength(1));
      expect(await provider.loadAccount(), isNull);
      expect(provider.isAuthenticated, isTrue);
    });

    test('does not come back after signing out', () async {
      driveResponse = (request) {
        if (request.url.path == '/drive/v3/about') {
          unawaited(provider.logout());
        }
        return null;
      };
      await withGoogle(provider.learnAccount);
      await pumpEventQueue();
      expect(provider.isAuthenticated, isFalse);
      expect(helper.credentials, isEmpty);
    });
  });

  test('cancelling another sign-in changes nothing', () async {
    final provider = create();
    await signIn(provider);
    await signIn(provider, answer: {'error': 'access_denied'});
    expect(provider.isAuthenticated, isTrue);
    expect(helper.credentials, contains(_id));
  });

  group('when Google refuses a token before it expires', () {
    late GoogleDriveBrowserProvider provider;

    setUp(() async {
      provider = create();
      await signIn(provider);
      requests.clear();
      tokenResponse = (_) => _json({
        'access_token': 'access-2',
        'token_type': 'Bearer',
        'expires_in': 3600,
      });
    });

    for (final MapEntry(key: name, value: headers) in {
      'with a reason': {
        'www-authenticate':
            'Bearer realm="https://accounts.google.com/", '
            'error="invalid_token"',
      },
      'without a reason': <String, String>{},
    }.entries) {
      test('$name, asks for another one', () async {
        driveResponse = (request) =>
            request.headers['authorization'] == 'Bearer access-1'
            ? http.Response('', 401, headers: headers)
            : null;
        final files = await withGoogle(provider.list);
        expect(files.results.single!.name, 'test.kdbx');
        expect(requests.map((r) => r.url.path), [
          '/drive/v3/files',
          '/token',
          '/drive/v3/files',
        ]);
        expect(requests.last.url, requests.first.url);
      });
    }

    test('does not send an upload twice', () async {
      driveResponse = (request) =>
          request.headers['authorization'] == 'Bearer access-1'
          ? http.Response('', 401)
          : _json({'id': '1', 'name': 'test.kdbx', 'version': '2'});
      final entity = CloudStorageEntity(
        (b) => b
          ..id = '1'
          ..name = 'test.kdbx'
          ..type = CloudStorageEntityType.file,
      );
      final bytes = Uint8List.fromList([1, 2, 3]);
      await expectLater(
        withGoogle(() => provider.saveEntity(entity, bytes, null)),
        throwsA(isA<LoadFileException>()),
      );
      expect(requests.map((r) => r.method), ['PATCH', 'POST']);
      expect(provider.isAuthenticated, isTrue);
      // Saving again works.
      await withGoogle(() => provider.saveEntity(entity, bytes, null));
    });

    test('offers to sign in again if the access is gone', () async {
      driveResponse = (_) => http.Response('', 401);
      tokenResponse = (_) => _json({'error': 'invalid_grant'}, status: 400);
      await expectLater(
        withGoogle(provider.list),
        throwsA(isA<StorageSignInRequiredException>()),
      );
      expect(provider.isAuthenticated, isFalse);
      expect(helper.credentials, isEmpty);
    });
  });

  test('stays signed out if the user refuses', () async {
    final provider = create();
    await signIn(provider, answer: {'error': 'access_denied'});
    expect(provider.isAuthenticated, isFalse);
    expect(requests, isEmpty);
    expect(helper.credentials, isEmpty);
  });

  test('forgets the tokens on logout', () async {
    final provider = create();
    await signIn(provider);
    expect(helper.credentials, contains(_id));

    final done = provider.logout();
    // The page rebuilds without waiting.
    expect(provider.isAuthenticated, isFalse);
    await done;
    expect(helper.credentials, isEmpty);
    expect(await create().loadSavedAuth(), isFalse);
    expect(await provider.loadAccountName(), isNull);
  });

  test('does not use tokens of another client', () async {
    await signIn(create('old-client'));
    expect(await create().loadSavedAuth(), isFalse);

    // Written by versions before 1.9.11.
    helper.credentials[_id] = oauth2.Credentials('old-token').toJson();
    expect(await create().loadSavedAuth(), isFalse);
  });

  group('with an expired token', () {
    late GoogleDriveBrowserProvider provider;

    setUp(() async {
      tokenResponse = (_) => _json({
        'access_token': 'access-1',
        'refresh_token': 'refresh-1',
        'token_type': 'Bearer',
        'expires_in': 0,
      });
      provider = create();
      await signIn(provider);
      requests.clear();
    });

    test('gets a new one and keeps it', () async {
      // Google doesn't repeat the refresh token.
      tokenResponse = (_) => _json({
        'access_token': 'access-2',
        'token_type': 'Bearer',
        'expires_in': 3600,
      });
      await withGoogle(provider.list);
      expect(requests.first.bodyFields['refresh_token'], 'refresh-1');
      expect(requests.last.headers['authorization'], 'Bearer access-2');

      expect(helper.credentials[_id], contains('refresh-1'));
    });

    test('offers to sign in again if Google withdrew the access', () async {
      tokenResponse = (_) => _json({'error': 'invalid_grant'}, status: 400);
      await expectLater(
        withGoogle(provider.list),
        throwsA(
          isA<StorageSignInRequiredException>().having(
            (e) => e.message,
            'message',
            contains('sign in to Google Drive again'),
          ),
        ),
      );
      expect(provider.isAuthenticated, isFalse);
      expect(helper.credentials, isEmpty);
    });

    test('tells whoever opens a vault to sign in again', () async {
      tokenResponse = (_) => _json({'error': 'invalid_grant'}, status: 400);
      // The second time, there are no tokens left to try.
      for (var i = 0; i < 2; i++) {
        await expectLater(
          withGoogle(() => provider.loadFile({'id': '1', 'name': 'a.kdbx'})),
          throwsA(isA<StorageSignInRequiredException>()),
        );
      }
    });

    test('stays signed in after other errors', () async {
      tokenResponse = (_) => _json({'error': 'invalid_client'}, status: 401);
      await expectLater(
        withGoogle(provider.list),
        throwsA(isA<oauth2.AuthorizationException>()),
      );
      expect(provider.isAuthenticated, isTrue);
      expect(helper.credentials, contains(_id));
    });
  });

  test('finds storage which is not offered, for recent vaults', () {
    // On a Mac, this starts the Google Sign-In plugin, which tests don't have.
    final bloc = runZonedGuarded(
      () => CloudStorageBloc(
        _DesktopEnv(),
        _FakePathUtil(),
        MockAnalytics() as Analytics,
      ),
      (error, _) => expect(error, isA<UnimplementedError>()),
    )!;
    expect(
      bloc.availableCloudStorage.map((p) => p.id),
      isNot(contains('OneDriveProvider')),
    );
    expect(bloc.providerById('OneDriveProvider'), isNotNull);
    expect(bloc.providerById('unknown'), isNull);
  });
}
