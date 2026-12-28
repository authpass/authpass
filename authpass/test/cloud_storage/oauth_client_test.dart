import 'dart:convert';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_provider.dart';
import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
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

  @override
  final PathUtil pathUtil = _MemoryPathUtil();

  @override
  Future<String?> loadCredentials(String cloudStorageId) async =>
      credentials[cloudStorageId];

  @override
  Future<void> saveCredentials(String cloudStorageId, String data) async {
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
        }
      });

      /// Stores credentials which have to be refreshed before the next request.
      String storeExpiredCredentials() =>
          helper.credentials[provider.id] = oauth2.Credentials(
            _secret,
            refreshToken: _secret,
            tokenEndpoint: Uri.parse('https://example.com/token'),
            expiration: DateTime.utc(2020),
          ).toJson();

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
        final stored = oauth2.Credentials.fromJson(
          helper.credentials[provider.id]!,
        );
        expect(stored.accessToken, _secret);
        expect(stored.refreshToken, _secret);
      });

      test('keeps the reason when the server rejects a refresh', () async {
        tokenResponse = () => _tokenResponse({
          'error': 'invalid_grant',
          'error_description': 'Token was revoked',
        }, status: 400);
        storeExpiredCredentials();

        await expectLater(
          withServer(provider.list),
          throwsA(
            // The file selection asks to sign in again for this one.
            provider is OneDriveProvider
                ? isA<StorageSignInRequiredException>()
                : isA<oauth2.AuthorizationException>()
                      .having((e) => e.error, 'error', 'invalid_grant')
                      .having(
                        (e) => e.description,
                        'description',
                        contains('revoked'),
                      ),
          ),
        );
      });
    });
  }
}
