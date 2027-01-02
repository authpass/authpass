import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_provider.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_models.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oauth2/oauth2.dart' as oauth2;

import '../util/memory_cloud_helper.dart';
import '../util/test_util.dart';

Map<String, Object> _dropboxFile(String rev) => {
  '.tag': 'file',
  'name': 'vault.kdbx',
  'id': 'id:file',
  'rev': rev,
  'path_display': '/vault.kdbx',
};

typedef _Storage = ({
  CloudStorageProvider Function(MemoryCloudHelper helper) create,

  /// The answer while a vault is loading, and to the question for the version.
  http.Response Function(http.Request request, String version) file,
  http.Response Function(String version) version,

  /// The answer to a save.
  http.Response Function(http.Request request, String version) saved,
  void Function(http.Request request) checkRequest,
});

/// How each storage tells the version of a vault without a download. Google
/// Drive and AuthPass Cloud are in the tests of their own.
void main() {
  void signIn(MemoryCloudHelper helper) =>
      helper.credentials = oauth2.Credentials(
        'synthetic',
        refreshToken: 'synthetic',
        tokenEndpoint: Uri.parse('https://login.example/token'),
        expiration: clock.now().add(const Duration(hours: 1)),
      ).toJson();

  final storages = <String, _Storage>{
    'Dropbox': (
      create: (helper) {
        signIn(helper);
        return DropboxProvider(
          env: TestEnv(
            EnvSecrets.nullSecrets.copyWith(dropboxKey: 'synthetic'),
          ),
          helper: helper,
        );
      },
      file: (_, version) => http.Response.bytes(
        [1, 2, 3],
        200,
        headers: {'dropbox-api-result': json.encode(_dropboxFile(version))},
      ),
      version: (version) => http.Response(
        json.encode(_dropboxFile(version)),
        200,
      ),
      saved: (_, version) => http.Response(
        json.encode(_dropboxFile(version)),
        200,
      ),
      checkRequest: (request) {
        expect(request.url.path, '/2/files/get_metadata');
        expect(json.decode(request.body), {'path': 'id:file'});
      },
    ),
    'OneDrive': (
      create: (helper) {
        signIn(helper);
        return OneDriveProvider(
          env: TestEnv(
            EnvSecrets.nullSecrets.copyWith(microsoftClientId: 'synthetic'),
          ),
          helper: helper,
        );
      },
      file: (request, version) => request.url.path.endsWith('/content')
          ? http.Response.bytes([1, 2, 3], 200)
          : http.Response(
              json.encode({'id': 'id:file', 'eTag': 'e', 'cTag': version}),
              200,
            ),
      version: (version) => http.Response(
        json.encode({'id': 'id:file', 'eTag': 'other', 'cTag': version}),
        200,
      ),
      saved: (request, version) => http.Response(
        json.encode(
          request.method == 'POST'
              ? {'uploadUrl': 'https://upload.example/session'}
              : {
                  'id': 'id:file',
                  'name': 'vault.kdbx',
                  'eTag': 'other',
                  'cTag': version,
                  'parentReference': {'path': '/drive/root:'},
                },
        ),
        200,
      ),
      checkRequest: (request) {
        expect(request.method, 'GET');
        expect(request.url.pathSegments.last, 'id:file');
        expect(request.url.queryParameters, {r'$select': 'id,eTag,cTag'});
      },
    ),
    'WebDAV': (
      create: (helper) {
        helper.credentials = json.encode(
          UserNamePasswordCredentials(
            baseUrl: 'https://webdav.example/dav/',
            username: 'alex',
            password: 'synthetic',
          ).toJson(),
        );
        return WebDavProvider(helper: helper);
      },
      file: (_, version) => http.Response.bytes(
        [1, 2, 3],
        200,
        headers: {'etag': '"$version"'},
      ),
      // Like nginx with compression.
      version: (version) => http.Response(
        '',
        200,
        headers: {'etag': 'W/"$version"'},
      ),
      saved: (_, version) => http.Response(
        '',
        204,
        headers: {'etag': '"$version"'},
      ),
      checkRequest: (request) => expect(request.method, 'HEAD'),
    ),
  };

  for (final MapEntry(key: name, value: storage) in storages.entries) {
    group(name, () {
      late FileSourceCloudStorage source;
      late http.Response Function(http.Request request) answer;

      setUp(() {
        source = FileSourceCloudStorage(
          provider: storage.create(MemoryCloudHelper()),
          fileInfo: {
            'id': name == 'WebDAV' ? '/dav/vault.kdbx' : 'id:file',
            'name': 'vault.kdbx',
          },
          uuid: 'file-uuid',
        );
      });

      Future<T> withServer<T>(Future<T> Function() body) => http.runWithClient(
        body,
        () => MockClient((request) async => answer(request)),
      );

      test('tells whether the vault is still the same', () async {
        answer = (request) => storage.file(request, 'v1');
        final content = await withServer(
          () => source.content(updateCache: false).last,
        );
        answer = (request) {
          storage.checkRequest(request);
          return storage.version('v1');
        };
        final version = await withServer(source.loadVersion);
        expect(version, isNotNull);
        expect(source.versionOf(content), version);

        answer = (_) => storage.version('v2');
        expect(await withServer(source.loadVersion), isNot(version));
      });

      test('knows the version of what was just saved', () async {
        answer = (request) => storage.file(request, 'v1');
        final loaded = await withServer(
          () => source.content(updateCache: false).last,
        );
        answer = (request) => storage.saved(request, 'v2');
        final bytes = Uint8List(3);
        final saved = await withServer(
          () => source.contentWrite(bytes, metadata: loaded.metadata),
        );
        answer = (_) => storage.version('v2');
        expect(source.versionOf(saved), await withServer(source.loadVersion));
      });

      test('a refused sign-in and other problems are told apart', () async {
        answer = (_) => http.Response(
          '',
          401,
          headers: {'www-authenticate': 'Basic realm="synthetic"'},
        );
        await expectLater(
          withServer(source.loadVersion),
          throwsA(isA<StorageAccessRequiredException>()),
        );
        answer = (_) => http.Response('', 503);
        await expectLater(
          withServer(source.loadVersion),
          throwsA(predicate<Object>(isServerTrouble)),
        );
        answer = (_) => throw http.ClientException('synthetic');
        await expectLater(
          withServer(source.loadVersion),
          throwsA(isA<StorageUnreachableException>()),
        );
      });
    });
  }

  test('a WebDAV server can have no versions', () async {
    final source = FileSourceCloudStorage(
      provider: storages['WebDAV']!.create(MemoryCloudHelper()),
      fileInfo: const {'id': 'file', 'name': 'vault.kdbx'},
      uuid: 'file-uuid',
    );
    for (final status in [200, 405, 501]) {
      final version = await http.runWithClient(
        source.loadVersion,
        () => MockClient((_) async => http.Response('', status)),
      );
      expect(version, isNull, reason: '$status');
    }
  });
}
