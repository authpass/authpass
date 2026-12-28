import 'dart:convert';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/cloud_storage_helper.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_provider.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';

import '../util/test_util.dart';

/// The only character in [_secret], so that any excerpt of it is detected.
const _marker = '§';

/// Synthetic value for every secret.
const _secret = '§§§§§§§§§§§§';

const _oAuthCredentials = <String, dynamic>{
  'accessToken': _secret,
  'tokenEndpoint': 'https://example.com/token',
  'scopes': <String>[],
  'expiration': null,
  'refreshToken': _secret,
};

const _webDavCredentials = <String, dynamic>{
  'baseUrl': 'https://example.com/',
  'username': _secret,
  'password': _secret,
};

String _truncate(String value) => value.substring(0, value.length - 2);

class _MemoryPathUtil extends Fake implements PathUtil {
  final _directory = MemoryFileSystem().directory('/cache')..createSync();

  @override
  Future<Directory> getTemporaryDirectory({String? subNamespace}) async =>
      _directory;
}

typedef _CreateProvider =
    CloudStorageProvider Function(Env env, CloudStorageHelperBase helper);

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('biometric_storage');
  const credentialsStore = 'CloudProviderCreds';
  const authPassCloudStore = 'AuthPassCloud';

  final env = TestEnv(
    EnvSecrets.nullSecrets.copyWith(
      dropboxKey: 'test-key',
      dropboxSecret: 'test-secret',
      microsoftClientId: 'test-client',
    ),
  );
  late Map<String, String> secureStorage;
  late List<LogRecord> logRecords;
  late CloudStorageHelper helper;

  setUp(() {
    secureStorage = {};
    messenger.setMockMethodCallHandler(channel, (call) async {
      final arguments = call.arguments as Map<dynamic, dynamic>;
      final name = arguments['name'] as String;
      switch (call.method) {
        case 'init':
          return true;
        case 'read':
          return secureStorage[name];
        case 'write':
          secureStorage[name] = arguments['content'] as String;
          return null;
      }
      throw UnimplementedError(call.method);
    });

    logRecords = [];
    final previousLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final subscription = Logger.root.onRecord.listen(logRecords.add);
    addTearDown(() async {
      await subscription.cancel();
      Logger.root.level = previousLevel;
      messenger.setMockMethodCallHandler(channel, null);
    });

    helper = CloudStorageHelper(env, _MemoryPathUtil(), MockAnalytics());
  });

  /// Logs as written by the app, including the chain of causes.
  String formattedLogs() =>
      logRecords.map(const DefaultLogRecordFormatter().format).join('\n');

  /// Opens a file like the file selection does and returns the dialog text.
  Future<String> openFileErrorText(CloudStorageProvider provider) async {
    final source = FileSourceCloudStorage(
      provider: provider,
      fileInfo: const {'id': 'file-id', 'name': 'vault.kdbx'},
      uuid: 'file-uuid',
    );
    try {
      await source.content().last;
    } catch (error, stackTrace) {
      // The start page offers to sign in for this one.
      expect(error, isA<StorageAccessRequiredException>());
      Logger('test').severe('Error in caller', error, stackTrace);
      return AppLocalizationsEn().errorLoadFileFromSourceBody(source, error);
    }
    fail('Opening the file must fail without usable credentials.');
  }

  final providers =
      <String, ({_CreateProvider create, Map<String, dynamic> valid})>{
        'Dropbox': (
          create: (env, helper) => DropboxProvider(env: env, helper: helper),
          valid: _oAuthCredentials,
        ),
        'OneDrive': (
          create: (env, helper) => OneDriveProvider(env: env, helper: helper),
          valid: _oAuthCredentials,
        ),
        'WebDAV': (
          create: (env, helper) => WebDavProvider(helper: helper),
          valid: _webDavCredentials,
        ),
      };

  for (final MapEntry(key: name, value: (:create, :valid))
      in providers.entries) {
    group(name, () {
      final malformed = <String, String>{
        'truncated JSON': _truncate(json.encode(valid)),
        'a JSON list': json.encode([valid]),
        'a field of the wrong type': json.encode({
          for (final key in valid.keys) ...{
            key: {'nested': valid[key] ?? _marker},
          },
        }),
      };

      for (final MapEntry(key: description, value: stored)
          in malformed.entries) {
        test('keeps $description out of errors and logs', () async {
          final provider = create(env, helper);
          await helper.saveCredentials(provider.id, stored);

          expect(await provider.loadSavedAuth(), isFalse);
          expect(provider.isAuthenticated, isFalse);

          final errorText = await openFileErrorText(provider);
          expect(errorText, contains('No access to ${provider.displayName}'));
          expect(errorText, isNot(contains(_marker)));

          final logs = formattedLogs();
          expect(logs, contains('Unable to read stored credentials'));
          expect(logs, isNot(contains(_marker)));
        });
      }

      test('can be used again once valid credentials are stored', () async {
        final provider = create(env, helper);
        await helper.saveCredentials(
          provider.id,
          _truncate(json.encode(valid)),
        );
        expect(await provider.loadSavedAuth(), isFalse);

        await helper.saveCredentials(provider.id, json.encode(valid));
        expect(await provider.loadSavedAuth(), isTrue);
      });

      test('deletes only its own credentials on logout', () async {
        final provider = create(env, helper);
        await helper.saveCredentials(provider.id, json.encode(valid));
        await helper.saveCredentials('another-storage', 'kept');
        expect(await provider.loadSavedAuth(), isTrue);

        final done = provider.logout();
        // The page rebuilds without waiting.
        expect(provider.isAuthenticated, isFalse);
        await done;

        expect(json.decode(secureStorage[credentialsStore]!), {
          'another-storage': 'kept',
        });
        expect(await provider.loadSavedAuth(), isFalse);
        expect(await create(env, helper).loadSavedAuth(), isFalse);
        // An open vault asks to sign in again.
        expect(
          await openFileErrorText(provider),
          contains('No access to ${provider.displayName}'),
        );
      });

      test('ignores stored credentials which are not a string', () async {
        final provider = create(env, helper);
        secureStorage[credentialsStore] = json.encode({provider.id: valid});

        expect(await provider.loadSavedAuth(), isFalse);
        expect(await openFileErrorText(provider), isNot(contains(_marker)));
        final logs = formattedLogs();
        expect(logs, contains('are not a string'));
        expect(logs, isNot(contains(_marker)));
      });

      test('recovers from a malformed credentials store', () async {
        final provider = create(env, helper);
        await helper.saveCredentials(provider.id, json.encode(valid));
        secureStorage[credentialsStore] = _truncate(
          secureStorage[credentialsStore]!,
        );

        expect(await provider.loadSavedAuth(), isFalse);
        expect(await openFileErrorText(provider), isNot(contains(_marker)));
        final logs = formattedLogs();
        expect(
          logs,
          contains('Unable to read stored cloud storage credentials'),
        );
        expect(logs, isNot(contains(_marker)));

        await helper.saveCredentials(provider.id, json.encode(valid));
        expect(await provider.loadSavedAuth(), isTrue);
      });
    });
  }

  test('keeps a malformed AuthPass Cloud token out of logs', () async {
    secureStorage[authPassCloudStore] = _truncate(
      json.encode({
        'isConfirmed': true,
        'createdAt': '2026-01-01T00:00:00.000Z',
        'authToken': _secret,
      }),
    );
    final bloc = AuthPassCloudBloc(
      env: env,
      featureFlags: FeatureFlags(
        (b) => b
          ..authpassCloud = true
          ..authpassCloudUri = 'https://example.com',
      ),
    );
    addTearDown(bloc.dispose);
    await pumpEventQueue();

    expect(bloc.tokenStatus, TokenStatus.none);
    final logs = formattedLogs();
    expect(logs, contains('Stored token is malformed'));
    expect(logs, isNot(contains(_marker)));
  });
}
