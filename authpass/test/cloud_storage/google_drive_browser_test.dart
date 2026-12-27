import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_browser_provider.dart';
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

  /// Instead of the usual answer of Google Drive.
  http.Response? Function(http.Request request)? driveResponse;

  setUp(() {
    helper = _MemoryHelper();
    requests = [];
    driveResponse = null;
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
          'user': {'emailAddress': 'someone@example.com'},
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

  /// Signs in like the browser of the user. Returns the address of the login
  /// page, or throws what [answer] leads to.
  Future<Uri> signIn(
    GoogleDriveBrowserProvider provider, {
    Map<String, String> answer = const {'code': 'test-code'},
  }) async {
    late Uri loginPage;
    await withGoogle(
      () => provider.startAuth((prompt) async {
        if (prompt
            is UserAuthenticationPrompt<
              OAuthTokenResult,
              OAuthBrowserPromptData
            >) {
          loginPage = Uri.parse(prompt.data.openUri);
          final code = prompt.data.redirect.waitForCode(
            doneMessage: 'done',
            failedMessage: 'failed',
          );
          final client = HttpClient();
          final request = await client.getUrl(
            Uri.parse(loginPage.queryParameters['redirect_uri']!).replace(
              path: '/',
              queryParameters: {
                'state': loginPage.queryParameters['state'],
                ...answer,
              },
            ),
          );
          await (await request.close()).drain<void>();
          client.close();
          prompt.result(OAuthTokenResult(await code));
        } else {
          fail('Unexpected prompt');
        }
      }),
    );
    return loginPage;
  }

  test('is only supported with an OAuth client', () {
    expect(create().isSupported(), isTrue);
    expect(create(null).isSupported(), isFalse);
  });

  test('asks Google for access the way desktop apps have to', () async {
    final provider = create();
    final loginPage = await signIn(provider);

    expect(loginPage.origin, 'https://accounts.google.com');
    final asked = loginPage.queryParameters;
    expect(asked['client_id'], 'test-client');
    expect(asked['response_type'], 'code');
    expect(asked['scope'], 'https://www.googleapis.com/auth/drive');
    expect(asked['code_challenge_method'], 'S256');
    expect(asked['code_challenge'], isNotEmpty);
    expect(asked['redirect_uri'], startsWith('http://127.0.0.1:'));
    expect(asked['state'], hasLength(43));

    final token = requests.single;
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
