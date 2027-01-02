import 'dart:async';
import 'dart:convert';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_provider.dart';
import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:oauth2/oauth2.dart' as oauth2;

import '../util/test_util.dart';

/// The only character in [_secret], so that any excerpt of it is detected.
const _marker = '§';

/// Synthetic value for every token.
const _secret = '§§§§§§§§§§§§';

const _validTokens = <String, dynamic>{
  'access_token': _secret,
  'refresh_token': _secret,
  'token_type': 'bearer',
  'expires_in': 3600,
};

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

http.Response _tokenResponse(
  Object? body, {
  int status = 200,
  Map<String, String> headers = _jsonHeaders,
}) => http.Response.bytes(
  utf8.encode(body is String ? body : json.encode(body)),
  status,
  headers: headers,
);

class _MemoryPathUtil extends Fake implements PathUtil {
  final _directory = MemoryFileSystem().directory('/cache')..createSync();

  @override
  Future<Directory> getTemporaryDirectory({String? subNamespace}) async =>
      _directory;
}

class _MemoryHelper extends Fake implements CloudStorageHelperBase {
  final credentials = <String, String>{};
  int writes = 0;

  /// Like a locked keyring, or a record which is too large for Windows.
  bool fails = false;

  /// If set, writing waits for it, like for the password of a keyring.
  Completer<void>? storing;

  /// If set, reading waits for it, and still has what was there before.
  Completer<void>? loading;

  @override
  Future<void> deleteCredentials(String cloudStorageId) async {
    credentials.remove(cloudStorageId);
  }

  @override
  final PathUtil pathUtil = _MemoryPathUtil();

  @override
  Future<String?> loadCredentials(String cloudStorageId) async {
    final stored = credentials[cloudStorageId];
    await loading?.future;
    return stored;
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
  Future<void> saveCredentials(String cloudStorageId, String data) async {
    writes++;
    await storing?.future;
    if (fails) {
      throw Exception(data);
    }
    credentials[cloudStorageId] = data;
  }
}

typedef _CreateProvider =
    CloudStorageProvider Function(Env env, CloudStorageHelperBase helper);

void main() {
  final loc = AppLocalizationsEn();
  final env = TestEnv(
    EnvSecrets.nullSecrets.copyWith(
      dropboxKey: 'test-key',
      dropboxSecret: 'test-secret',
      microsoftClientId: 'test-client',
    ),
  );
  late List<LogRecord> logRecords;
  late _MemoryHelper helper;

  setUp(() {
    helper = _MemoryHelper();
    logRecords = [];
    final previousLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final subscription = Logger.root.onRecord.listen(logRecords.add);
    addTearDown(() async {
      await subscription.cancel();
      Logger.root.level = previousLevel;
    });
  });

  /// Logs as written by the app, including the chain of causes.
  String formattedLogs() =>
      logRecords.map(const DefaultLogRecordFormatter().format).join('\n');

  /// Logs [error] like the app does for errors it shows to the user.
  void logError(Object error, StackTrace stackTrace) =>
      Logger('test').severe('Error in caller', error, stackTrace);

  final invalidResponses =
      <String, ({http.Response Function() response, String expected})>{
        'a server error': (
          response: () => _tokenResponse(_validTokens, status: 503),
          expected: 'Invalid response from the login server (status 503).',
        ),
        'a missing content type': (
          response: () => _tokenResponse(_validTokens, headers: const {}),
          expected: 'Invalid response from the login server.',
        ),
        'a malformed body': (
          response: () => _tokenResponse('{"access_token": "$_secret", '),
          expected: 'Invalid response from the login server.',
        ),
        'an invalid field': (
          response: () => _tokenResponse({
            ..._validTokens,
            'access_token': [_secret],
          }),
          expected: 'Invalid response from the login server.',
        ),
        'an error response without an error': (
          response: () => _tokenResponse(_validTokens, status: 400),
          expected: 'Invalid response from the login server.',
        ),
        'a body which looks like a status message': (
          response: () => _tokenResponse(
            'OAuth request for "$_secret" failed with status 418',
          ),
          expected: 'Invalid response from the login server.',
        ),
      };

  final providers = <String, _CreateProvider>{
    'Dropbox': (env, helper) => DropboxProvider(env: env, helper: helper),
    'OneDrive': (env, helper) => OneDriveProvider(env: env, helper: helper),
  };

  for (final MapEntry(key: name, value: create) in providers.entries) {
    group(name, () {
      late CloudStorageProvider provider;
      late http.Response Function() tokenResponse;
      late List<http.Request> requests;

      setUp(() {
        provider = create(env, helper);
        requests = [];
      });

      /// Runs [body] with all HTTP requests answered by the test.
      Future<T> withServer<T>(Future<T> Function() body) => http.runWithClient(
        body,
        () => MockClient((request) async {
          if (request.url.path.endsWith('/get_current_account')) {
            // Not every storage asks that.
            return _tokenResponse(const {
              'account_id': 'dbid:1',
              'email': 'anna@example.com',
            });
          }
          requests.add(request);
          if (request.url.path.endsWith('/token')) {
            return tokenResponse();
          }
          return http.Response('', 500);
        }),
      );

      Future<bool> login() => provider.startAuth((prompt) async {
        if (prompt
            is UserAuthenticationPrompt<
              OAuthTokenResult,
              OAuthTokenFlowPromptData
            >) {
          prompt.result(OAuthTokenResult('test-code'));
        } else if (prompt
            is UserAuthenticationPrompt<
              AccountPromptResult,
              AccountPromptData
            >) {
          prompt.result(AccountPromptResult(isSame: true));
        }
      });

      /// Stores credentials which have to be refreshed before the next request.
      String storeExpiredCredentials({String? account}) =>
          helper.credentials[provider.id] = json.encode({
            ...json.decode(
                  oauth2.Credentials(
                    _secret,
                    refreshToken: _secret,
                    tokenEndpoint: Uri.parse('https://example.com/token'),
                    expiration: DateTime.utc(2020),
                  ).toJson(),
                )
                as Map<String, dynamic>,
            'account': ?account,
            'accountId': ?account,
          });

      for (final MapEntry(key: description, value: (:response, :expected))
          in invalidResponses.entries) {
        test('hides $description during login', () async {
          tokenResponse = response;
          String? errorText;
          try {
            await withServer(login);
          } catch (error, stackTrace) {
            logError(error, stackTrace);
            errorText = loc.cloudStorageAuthErrorMessage(
              provider.displayName,
              error,
            );
          }

          expect(requests, hasLength(1));
          expect(errorText, contains(expected));
          expect(errorText, isNot(contains(_marker)));
          expect(formattedLogs(), contains(expected));
          expect(formattedLogs(), isNot(contains(_marker)));
          expect(provider.isAuthenticated, isFalse);
          expect(helper.credentials, isEmpty);
        });

        test('hides $description during refresh', () async {
          tokenResponse = response;
          final stored = storeExpiredCredentials();
          final source = FileSourceCloudStorage(
            provider: provider,
            fileInfo: const {'id': 'file-id', 'name': 'vault.kdbx'},
            uuid: 'file-uuid',
          );
          String? errorText;
          try {
            await withServer(() => source.content().last);
          } catch (error, stackTrace) {
            logError(error, stackTrace);
            errorText = loc.errorLoadFileFromSourceBody(source, error);
          }

          expect(requests, hasLength(1));
          expect(errorText, contains(expected));
          expect(errorText, isNot(contains(_marker)));
          expect(formattedLogs(), contains(expected));
          expect(formattedLogs(), isNot(contains(_marker)));
          // The problem may be temporary, so the user must stay signed in.
          expect(provider.isAuthenticated, isTrue);
          expect(helper.credentials[provider.id], stored);
        });
      }

      test('refreshes again after a failed refresh', () async {
        tokenResponse = invalidResponses.values.first.response;
        final stored = storeExpiredCredentials();
        await withServer(() async {
          await expectLater(
            provider.list(),
            throwsA(isA<OAuthTokenException>()),
          );
          tokenResponse = () => _tokenResponse(_validTokens);
          // Only the token endpoint works in this test.
          await expectLater(
            provider.list(),
            throwsA(isNot(isA<OAuthTokenException>())),
          );
        });

        expect(requests, hasLength(3));
        expect(
          requests.last.headers['authorization'],
          'Bearer $_secret',
        );
        expect(helper.credentials[provider.id], isNot(stored));
      });

      test('keeps the client working after login', () async {
        tokenResponse = () => _tokenResponse(_validTokens);
        await withServer(() async {
          expect(await login(), isTrue);
          // Only the token endpoint works in this test.
          await expectLater(
            provider.list(),
            throwsA(isNot(isA<OAuthTokenException>())),
          );
        });

        expect(requests, hasLength(2));
        expect(
          requests.last.headers['authorization'],
          'Bearer $_secret',
        );
      });

      /// The tokens of a renewal. They expire at once, so that each request
      /// needs a new one.
      http.Response tokens(String refreshToken, {int expiresIn = 0}) =>
          _tokenResponse({
            ..._validTokens,
            'refresh_token': refreshToken,
            'expires_in': expiresIn,
          });

      /// Only the token endpoint works in this test.
      Future<void> request([CloudStorageProvider? of]) async {
        await expectLater(
          (of ?? provider).list(),
          throwsA(isNot(isA<LoadFileException>())),
        );
        await pumpEventQueue();
      }

      oauth2.Credentials stored() =>
          oauth2.Credentials.fromJson(helper.credentials[provider.id]!);

      /// Lets the rest of the test run in the window of AutoFill.
      Future<void> asAutoFill() async {
        final messenger = TestWidgetsFlutterBinding.ensureInitialized()
            .defaultBinaryMessenger;
        const channel = MethodChannel('app.authpass/popup/v1');
        messenger.setMockMethodCallHandler(channel, (_) async => 'picker');
        await AndroidPopupSession.initialize();
        addTearDown(() async {
          messenger.setMockMethodCallHandler(channel, (_) async => null);
          await AndroidPopupSession.initialize();
          messenger.setMockMethodCallHandler(channel, null);
        });
        expect(AndroidPopupSession.isAutofill, isTrue);
      }

      test('stores only the refresh token', () async {
        final accessToken = 'a' * 1300;
        tokenResponse = () => _tokenResponse({
          ..._validTokens,
          'access_token': accessToken,
          'refresh_token': 'r1',
          'id_token': accessToken,
        });
        await withServer(() async {
          expect(await login(), isTrue);
          expect(helper.credentials[provider.id], isNot(contains('aaa')));
          // Like an earlier version, which also has to renew it then.
          expect(stored().refreshToken, 'r1');
          expect(stored().isExpired, isTrue);
          expect(stored().canRefresh, isTrue);

          requests.clear();
          final restarted = create(env, helper);
          expect(await restarted.loadSavedAuth(), isTrue);
          await request(restarted);
          await request(restarted);
        });
        // One renewal is enough for both requests.
        expect(requests, hasLength(3));
        expect(requests.first.bodyFields['refresh_token'], 'r1');
        expect(requests.last.headers['authorization'], 'Bearer $accessToken');
      });

      test('vaults which load at once renew the access once', () async {
        storeExpiredCredentials();
        tokenResponse = () => tokens('r1', expiresIn: 3600);
        await withServer(() => Future.wait([request(), request()]));
        expect(
          requests.where((request) => request.url.path.endsWith('/token')),
          hasLength(1),
        );
      });

      test('uses what an earlier version stored', () async {
        final before = helper.credentials[provider.id] = oauth2.Credentials(
          'earlier',
          refreshToken: 'r1',
          tokenEndpoint: Uri.parse('https://example.com/token'),
          scopes: const ['files'],
          expiration: DateTime.now().add(const Duration(hours: 1)),
        ).toJson();
        await withServer(request);
        expect(requests.single.headers['authorization'], 'Bearer earlier');
        expect(helper.credentials[provider.id], before);

        helper.credentials[provider.id] = oauth2.Credentials(
          'earlier',
          refreshToken: 'r1',
          tokenEndpoint: Uri.parse('https://example.com/token'),
          scopes: const ['files'],
          expiration: DateTime.utc(2020),
        ).toJson();
        tokenResponse = () => tokens('r1');
        await withServer(() => request(create(env, helper)));
        expect(stored().accessToken, isEmpty);
        expect(stored().refreshToken, 'r1');
        expect(stored().scopes, ['files']);
      });

      test('writes only what changed', () async {
        storeExpiredCredentials();
        tokenResponse = () => tokens('r1');
        await withServer(request);
        expect(helper.writes, 1);
        await withServer(request);
        expect(helper.writes, 1);
        tokenResponse = () => tokens('r2');
        await withServer(request);
        expect(helper.writes, 2);
        expect(stored().refreshToken, 'r2');
      });

      test('keeps the access token if there is nothing else', () async {
        tokenResponse = () => _tokenResponse(const {
          'access_token': 'long-lived',
          'token_type': 'bearer',
        });
        await withServer(login);
        expect(stored().accessToken, 'long-lived');
        expect(stored().isExpired, isFalse);
      });

      test('says so if a sign-in could not be stored', () async {
        helper.fails = true;
        tokenResponse = () => _tokenResponse(_validTokens);
        await withServer(() async {
          await expectLater(login(), throwsA(isA<SignInNotStoredException>()));
          expect(provider.isAuthenticated, isTrue);
          // The list of files does this when it opens.
          expect(await provider.loadSavedAuth(), isTrue);
          await request();
        });
        expect(requests.last.headers['authorization'], 'Bearer $_secret');
        expect(formattedLogs(), contains('Unable to store the sign-in'));
        expect(formattedLogs(), isNot(contains(_marker)));
      });

      test('tries again if a renewal could not be stored', () async {
        final before = storeExpiredCredentials();
        helper.fails = true;
        tokenResponse = () => tokens(_secret);
        await withServer(request);
        expect(helper.credentials[provider.id], before);
        expect(formattedLogs(), isNot(contains(_marker)));

        helper.fails = false;
        await withServer(request);
        expect(stored().accessToken, isEmpty);
      });

      test('a late renewal does not bring back a sign-in', () async {
        // The storage is still answering while somebody signs out.
        Future<void> renewDuring(Future<void> Function() change) async {
          final started = Completer<void>();
          final answer = Completer<http.Response>();
          await http.runWithClient(
            () async {
              final done = expectLater(provider.list(), throwsA(anything));
              await started.future;
              await change();
              answer.complete(tokens('late'));
              await done;
              await pumpEventQueue();
            },
            () => MockClient((request) {
              if (request.body.contains('grant_type=refresh_token')) {
                started.complete();
                return answer.future;
              }
              return Future.value(
                request.url.path.endsWith('/token')
                    ? tokens('new', expiresIn: 3600)
                    : _tokenResponse(const {
                        'account_id': 'dbid:1',
                        'email': 'anna@example.com',
                      }),
              );
            }),
          );
        }

        storeExpiredCredentials();
        await renewDuring(provider.logout);
        expect(helper.credentials, isEmpty);
        expect(provider.isAuthenticated, isFalse);

        storeExpiredCredentials(account: 'synthetic');
        await renewDuring(() async => expect(await login(), isTrue));
        expect(stored().refreshToken, 'new');
      });

      test('signing out while a new sign-in is stored wins', () async {
        tokenResponse = () => _tokenResponse(_validTokens);
        for (final fails in [false, true]) {
          final storing = helper.storing = Completer<void>();
          helper.fails = fails;
          final before = helper.writes;
          await withServer(() async {
            final signedIn = login();
            await pumpEventQueue();
            expect(helper.writes, before + 1);
            await provider.logout();
            storing.complete();
            expect(await signedIn, isFalse);
          });
          expect(provider.isAuthenticated, isFalse);
        }
      });

      test('AutoFill does not undo what the app stored', () async {
        await asAutoFill();
        // Somebody who never opens the app needs the renewed one.
        storeExpiredCredentials();
        for (final token in ['r2', 'r3']) {
          tokenResponse = () => tokens(token);
          await withServer(request);
          expect(stored().refreshToken, token);
        }

        // The app signs in again, then out.
        helper.credentials[provider.id] = 'of the app';
        tokenResponse = () => tokens('r4');
        await withServer(request);
        expect(requests.last.headers['authorization'], 'Bearer $_secret');
        expect(helper.credentials[provider.id], 'of the app');
        helper.credentials.clear();
        tokenResponse = () => tokens('r5');
        await withServer(request);
        expect(helper.credentials, isEmpty);
      });

      test('AutoFill tries again if a renewal could not be stored', () async {
        await asAutoFill();
        storeExpiredCredentials();
        helper.fails = true;
        tokenResponse = () => tokens('r2');
        await withServer(request);
        helper.fails = false;
        tokenResponse = () => tokens('r3');
        await withServer(request);
        expect(stored().refreshToken, 'r3');
      });

      test('AutoFill stores no renewal of what it could not store', () async {
        await asAutoFill();
        helper.fails = true;
        tokenResponse = () => tokens('r1');
        await withServer(
          () => expectLater(login(), throwsA(isA<SignInNotStoredException>())),
        );
        helper.fails = false;
        tokenResponse = () => tokens('r2');
        // The app can have signed out in the meantime.
        await withServer(request);
        expect(helper.credentials, isEmpty);
      });

      test('signing out wins while AutoFill looks what is stored', () async {
        await asAutoFill();
        storeExpiredCredentials();
        tokenResponse = () => tokens('r1');
        await withServer(() async {
          await request();
          final loading = helper.loading = Completer<void>();
          tokenResponse = () => tokens('r2');
          await request();
          await provider.logout();
          loading.complete();
          await pumpEventQueue();
        });
        expect(helper.credentials, isEmpty);
      });

      test('needs a new sign-in when the server rejects a refresh', () async {
        tokenResponse = () => _tokenResponse({
          'error': 'invalid_grant',
          'error_description': 'Token was revoked',
        }, status: 400);
        storeExpiredCredentials();

        await expectLater(
          withServer(provider.list),
          // The file selection asks for it.
          throwsA(isA<StorageSignInRequiredException>()),
        );
      });
    });
  }
}
