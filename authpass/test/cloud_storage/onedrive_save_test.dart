import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_provider.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oauth2/oauth2.dart' as oauth2;

import '../util/memory_cloud_helper.dart';
import '../util/onedrive_util.dart';

void main() {
  late MemoryOneDrive oneDrive;
  late FileSourceCloudStorage source;

  setUp(() {
    oneDrive = MemoryOneDrive();
    final helper = MemoryCloudHelper()
      ..credentials = oauth2.Credentials(
        'synthetic',
        refreshToken: 'synthetic',
        tokenEndpoint: Uri.parse('https://login.example/token'),
        expiration: clock.now().add(const Duration(hours: 1)),
      ).toJson();
    source = FileSourceCloudStorage(
      provider: OneDriveProvider(env: OneDriveEnv(), helper: helper),
      fileInfo: const {'id': MemoryOneDrive.fileId, 'name': 'vault.kdbx'},
      uuid: 'file-uuid',
    );
  });

  Future<FileContent> load() => oneDrive.run(() => source.content().last);

  Future<FileContent> save(List<int> bytes, FileContent before) => oneDrive.run(
    () => source.contentWrite(
      Uint8List.fromList(bytes),
      metadata: before.metadata,
    ),
  );

  test('saves a vault several times', () async {
    final loaded = await load();

    final first = await save([4, 5], loaded);
    expect(oneDrive.bytes, [4, 5]);

    await save([6], first);
    expect(oneDrive.bytes, [6]);
  });

  test('nobody has to sign in to upload', () async {
    await save([4, 5], await load());

    final upload = oneDrive.requests.last;
    expect(upload.method, 'PUT');
    expect(upload.headers, isNot(contains('authorization')));
    expect(upload.headers, containsPair('content-range', 'bytes 0-1/2'));
  });

  test('uploads a large vault in parts', () async {
    const size = 50 * 1024 * 1024;
    final large = Uint8List(size + 3)..fillRange(size - 1, size + 3, 7);

    await save(large, await load());

    expect(oneDrive.bytes.length, large.length);
    expect(oneDrive.bytes.sublist(size - 2), [0, 7, 7, 7, 7]);
    expect(
      oneDrive.requests.where((request) => request.method == 'PUT'),
      hasLength(2),
    );
  });

  test('another name is not a change of the vault', () async {
    final loaded = await load();
    oneDrive.rename();

    await save([4, 5], loaded);

    expect(oneDrive.bytes, [4, 5]);
  });

  test('saves again after OneDrive has touched the file', () async {
    oneDrive.touchesUploads = true;

    final first = await save([4, 5], await load());
    await save([6], first);

    expect(oneDrive.bytes, [6]);
  });

  test('never replaces a change from elsewhere', () async {
    final loaded = await load();
    oneDrive.changeElsewhere([9]);

    await expectLater(
      save([4, 5], loaded),
      throwsA(isA<StorageConflictException>()),
    );
    expect(oneDrive.bytes, [9]);

    await save([9, 4, 5], await load());
    expect(oneDrive.bytes, [9, 4, 5]);
  });

  test('notices a change before the second attempt', () async {
    final loaded = await load();
    oneDrive.rename();
    var attempts = 0;
    oneDrive.beforeAnswer = (request) {
      if (request.method == 'POST' && ++attempts == 2) {
        oneDrive.changeElsewhere([9]);
      }
    };

    await expectLater(
      save([4, 5], loaded),
      throwsA(isA<StorageConflictException>()),
    );
    expect(attempts, 2);
    expect(oneDrive.bytes, [9]);
    expect(
      oneDrive.requests.where((request) => request.method == 'PUT'),
      isEmpty,
    );
  });

  test('notices a change between asking and uploading', () async {
    final loaded = await load();
    oneDrive.rename();
    var hasChanged = false;
    oneDrive.beforeAnswer = (request) {
      if (request.method == 'PUT' && !hasChanged) {
        hasChanged = true;
        oneDrive.changeElsewhere([9]);
      }
    };

    await expectLater(
      save([4, 5], loaded),
      throwsA(isA<StorageConflictException>()),
    );
    expect(oneDrive.bytes, [9]);
  });

  test('notices a change while the vault is loading', () async {
    oneDrive.beforeAnswer = (request) {
      if (request.url.path.endsWith('/content')) {
        oneDrive.changeElsewhere([9]);
      }
    };
    final loaded = await load();
    oneDrive.beforeAnswer = null;
    expect(loaded.content, [9]);

    // It has the older version. So it asks once more instead of taking the
    // newer version for an older content.
    expect(
      source.versionOf(loaded),
      isNot(await oneDrive.run(source.loadVersion)),
    );
  });

  test('the version stays the same until the content changes', () async {
    final loaded = await load();
    oneDrive.rename();
    expect(
      await oneDrive.run(source.loadVersion),
      source.versionOf(loaded),
    );

    final saved = await save([4, 5], loaded);
    expect(await oneDrive.run(source.loadVersion), source.versionOf(saved));
  });
}
