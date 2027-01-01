import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_models.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';
import 'package:oauth2/oauth2.dart' as oauth2;

import '../util/memory_cloud_helper.dart';
import '../util/test_util.dart';

String _oauthCredentials(DateTime expiration) => oauth2.Credentials(
  'synthetic',
  refreshToken: 'synthetic',
  tokenEndpoint: Uri.parse('https://login.example/token'),
  expiration: expiration,
).toJson();

final _dropboxFile = {
  '.tag': 'file',
  'name': 'vault.kdbx',
  'id': 'file',
  'client_modified': '2026-01-01T00:00:00Z',
  'server_modified': '2026-01-01T00:00:00Z',
  'rev': 'r1',
  'size': 3,
  'path_lower': '/vault.kdbx',
  'path_display': '/vault.kdbx',
  'is_downloadable': true,
};

http.Response _answer(int status) => http.Response(
  '<html>',
  status,
  headers: {'www-authenticate': 'Basic realm="synthetic"'},
);

/// What happens if a storage no longer accepts a sign-in, or has a problem.
/// See `onedrive_errors_test.dart` for OneDrive.
void main() {
  late MemoryCloudHelper helper;
  late http.Response Function(http.Request request) answer;

  setUp(() => helper = MemoryCloudHelper());

  Future<Object> errorOf(Future<Object?> Function() body) async {
    try {
      await http.runWithClient(
        body,
        () => MockClient((request) async => answer(request)),
      );
    } catch (e) {
      return e;
    }
    fail('Nothing was thrown.');
  }

  FileSourceCloudStorage sourceOf(CloudStorageProvider provider) =>
      FileSourceCloudStorage(
        provider: provider,
        fileInfo: const {'id': 'file', 'name': 'vault.kdbx'},
        uuid: 'file-uuid',
      );

  final storages = <String, CloudStorageProvider Function()>{
    'Dropbox': () {
      helper.credentials = _oauthCredentials(
        clock.now().add(const Duration(hours: 1)),
      );
      return DropboxProvider(
        env: TestEnv(EnvSecrets.nullSecrets.copyWith(dropboxKey: 'synthetic')),
        helper: helper,
      );
    },
    'WebDAV': () {
      helper.credentials = json.encode(
        UserNamePasswordCredentials(
          baseUrl: 'https://webdav.example/dav/',
          username: 'alex',
          password: 'synthetic',
        ).toJson(),
      );
      return WebDavProvider(helper: helper);
    },
  };
  for (final MapEntry(key: name, value: create) in storages.entries) {
    group(name, () {
      late CloudStorageProvider provider;

      setUp(() => provider = create());

      test('a refused sign-in asks for a new one', () async {
        answer = (_) => _answer(401);
        expect(
          await errorOf(() => sourceOf(provider).content().last),
          isA<StorageAccessRequiredException>(),
        );
        expect(
          await errorOf(() => sourceOf(provider).write(Uint8List(3), const {})),
          isA<StorageAccessRequiredException>(),
        );
        expect(
          await errorOf(provider.list),
          isA<StorageSignInRequiredException>(),
        );
      });

      test('cancelling keeps the sign-in, but is no new one', () async {
        await provider.loadSavedAuth();
        final before = provider.signInMarker;
        expect(before, isNotNull);
        final signedIn = await provider.startAuth((prompt) async {
          // Each storage has its own type of result.
          // ignore: avoid_dynamic_calls
          (prompt as dynamic).result(null);
        });
        expect(signedIn, isFalse);
        expect(provider.isAuthenticated, isTrue);
        expect(provider.signInMarker, same(before));
      });

      test('a problem of the server is told apart', () async {
        answer = (_) => http.Response('<html>', 503);
        final error = await errorOf(() => sourceOf(provider).content().last);
        expect(isServerTrouble(error), isTrue, reason: '$error');
      });

      test('an error leaves the copy alone', () async {
        answer = (_) => http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {'dropbox-api-result': json.encode(_dropboxFile)},
        );
        await http.runWithClient(
          () => sourceOf(provider).content().last,
          () => MockClient((request) async => answer(request)),
        );
        await pumpEventQueue();
        for (final status in [401, 503]) {
          answer = (_) => _answer(status);
          await errorOf(() => sourceOf(provider).content().last);
          await pumpEventQueue();
        }
        final copy = await http.runWithClient(
          () => sourceOf(provider).content().first,
          () => MockClient((request) async => answer(request)),
        );
        expect(copy.content, [1, 2, 3]);
      });
    });
  }

  test('errors of WebDAV can be posted in the forum', () async {
    final provider = storages['WebDAV']!();
    final log = <String>[];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    final subscription = Logger.root.onRecord.listen(
      (record) => log.add('${record.message} ${record.error}'),
    );
    addTearDown(() {
      Logger.root.level = level;
      return subscription.cancel();
    });
    final file = CloudStorageEntity.fromSimpleFileInfo(const {
      'id': '/dav/family.kdbx',
      'name': 'family.kdbx',
    });
    for (final status in [404, 409]) {
      answer = (_) => http.Response(
        'https://webdav.example/dav/family.kdbx failed',
        status,
        reasonPhrase: 'synthetic reason',
        headers: {
          'location': 'https://webdav.example/login',
          'set-cookie': 'session=synthetic',
        },
      );
      final errors = [
        await errorOf(() => provider.loadEntity(file)),
        await errorOf(
          () => provider.saveEntity(file, Uint8List(3), {'etag': 'one'}),
        ),
        await errorOf(
          () => provider.createEntity(
            CloudStorageSelectorSaveResult(null, 'family.kdbx'),
            Uint8List(3),
          ),
        ),
        await errorOf(provider.list),
      ];
      for (final text in [...errors.map((error) => '$error'), ...log]) {
        expect(text, isNot(contains('webdav.example')));
        expect(text, isNot(contains('family')));
        expect(text, isNot(contains('synthetic')));
      }
      // The status is what helps to find the problem.
      expect('${errors[1]}', contains('$status'));
    }
    expect(log, isNotEmpty);
  });

  test('errors of Dropbox only have its codes', () async {
    final provider = storages['Dropbox']!();
    final file = CloudStorageEntity.fromSimpleFileInfo(const {
      'id': 'id:1',
      'name': 'family.kdbx',
    });
    for (final (summary, expected) in [
      ('path/conflict/file/..', 'path/conflict/file/..'),
      ('No space for family.kdbx', 'Error during request.'),
      (null, 'Error during request.'),
    ]) {
      for (final status in [400, 409]) {
        answer = (_) => http.Response(
          json.encode({'error_summary': ?summary, 'user': 'family'}),
          status,
          headers: {'content-type': 'application/json'},
        );
        final errors = [
          await errorOf(
            () => provider.saveEntity(file, Uint8List(3), {'rev': '1'}),
          ),
          if (summary != null) ...[
            await errorOf(() => provider.loadEntity(file)),
          ],
        ];
        for (final error in errors) {
          expect('$error', contains(expected));
          expect('$error', isNot(contains('family')));
        }
      }
    }
  });

  group('if the token of Dropbox has to be renewed', () {
    late CloudStorageProvider provider;

    setUp(() {
      provider = storages['Dropbox']!();
      helper.credentials = _oauthCredentials(DateTime.utc(2020));
    });

    test('and that is refused, only a new sign-in helps', () async {
      answer = (_) => http.Response(
        '{"error": "invalid_grant"}',
        400,
        headers: {'content-type': 'application/json'},
      );
      expect(
        await errorOf(() => sourceOf(provider).content().last),
        isA<StorageAccessRequiredException>(),
      );
    });

    test('and the login server has a problem, it can work later', () async {
      answer = (_) => http.Response('<html>', 503);
      final error = await errorOf(() => sourceOf(provider).content().last);
      expect(isServerTrouble(error), isTrue, reason: '$error');
    });
  });
}
