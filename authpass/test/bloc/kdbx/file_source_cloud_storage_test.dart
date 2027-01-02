import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';

class _Provider extends Fake implements CloudStorageProvider {
  _Provider(this.pathUtil);

  @override
  Object? get signInMarker => null;

  @override
  final PathUtil pathUtil;

  @override
  String get id => 'test';

  @override
  String displayPath(Map<String, String?> fileInfo) => 'vault.kdbx';

  @override
  String displayNameFromPath(Map<String, String?> fileInfo) => 'vault';

  FileContent? origin;
  String nextRevision = 'initial';
  final saveRevisions = <Map<String, dynamic>?>[];

  @override
  Future<FileContent> loadFile(Map<String, String?> fileInfo) async =>
      origin ?? (throw LoadFileException('offline'));

  @override
  Future<Map<String, dynamic>> saveFile(
    Map<String, String?> fileInfo,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    saveRevisions.add(previousMetadata);
    return {'revision': nextRevision};
  }

  int forgotten = 0;

  @override
  Future<void> forgetFile(Map<String, String?> fileInfo) async => forgotten++;
}

class _CachePaths extends Fake implements PathUtil {
  _CachePaths(this.directory, this.old);

  final Directory directory;

  /// Where older versions had the cache.
  final Directory old;

  @override
  Future<Directory> getPersistentDirectory({
    required String subNamespace,
  }) async => directory;

  @override
  Future<Directory> getTemporaryDirectory({String? subNamespace}) async => old;
}

typedef _Rename = Future<File> Function(File file, String path);

class _CacheDirectory extends Fake implements Directory {
  _CacheDirectory(this.directory, this.publish);

  final Directory directory;
  final _Rename publish;

  @override
  File childFile(String basename) =>
      _CacheFile(directory.childFile(basename), publish);

  @override
  Future<Directory> createTemp([String? prefix]) async =>
      _CacheDirectory(await directory.createTemp(prefix), publish);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      directory.delete(recursive: recursive);
}

class _CacheFile extends Fake implements File {
  _CacheFile(this.file, this.publish);

  final File file;
  final _Rename publish;

  @override
  String get path => file.path;

  @override
  bool existsSync() => file.existsSync();

  @override
  Future<Uint8List> readAsBytes() => file.readAsBytes();

  @override
  Future<String> readAsString({Encoding encoding = utf8}) =>
      file.readAsString(encoding: encoding);

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      file.open(mode: mode);

  @override
  Future<File> rename(String newPath) => publish(file, newPath);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      file.delete(recursive: recursive);
}

void main() {
  late Directory directory;
  late Directory old;
  late _Provider provider;
  late _Rename publish;

  FileSourceCloudStorage source() => FileSourceCloudStorage(
    uuid: 'local-test',
    provider: provider,
    fileInfo: const {'id': 'remote-test'},
  );

  /// Offline, with nothing usable cached: nothing is handed out before the
  /// load fails. The failure alone proves nothing, as it follows a cache hit
  /// too.
  Future<void> expectOfflineMiss() async {
    final yielded = <FileContent>[];
    await expectLater(
      source().content().forEach(yielded.add),
      throwsA(isA<LoadFileException>()),
    );
    expect(yielded, isEmpty);
  }

  void expectSnapshot(FileContent content, int byte, String revision) {
    expect(content.source, FileContentSource.cache);
    expect(content.content, [byte]);
    expect(content.metadata, {'revision': revision});
  }

  setUp(() async {
    final files = MemoryFileSystem.test();
    directory = await files.currentDirectory.createTemp();
    old = await files.currentDirectory.createTemp();
    publish = (file, path) => file.rename(path);
    provider = _Provider(
      _CachePaths(
        _CacheDirectory(directory, (file, path) => publish(file, path)),
        old,
      ),
    );
  });

  test(
    'reads and saves matching generations while cache writes overlap',
    () async {
      await source().contentWrite(Uint8List.fromList([1]), metadata: null);
      final oldGeneration = source();
      expectSnapshot(await oldGeneration.content().first, 1, 'initial');

      // Leave the refresh paused after the complete file was staged, and let
      // another source for the same vault save the same number of bytes.
      final staged = Completer<void>();
      final resume = Completer<void>();
      final published = Completer<void>();
      publish = (file, path) async {
        if (!staged.isCompleted) {
          staged.complete();
          await resume.future;
          final result = await file.rename(path);
          published.complete();
          return result;
        }
        return file.rename(path);
      };
      addTearDown(() {
        if (!resume.isCompleted) {
          resume.complete();
        }
      });
      provider.origin = FileContent(Uint8List.fromList([2]), {
        'revision': 'refresh',
      });
      await source().content().last;
      await staged.future;

      expectSnapshot(await source().content().first, 1, 'initial');
      provider.nextRevision = 'save';
      await oldGeneration.contentWrite(Uint8List.fromList([3]), metadata: null);
      expect(provider.saveRevisions.last, {'revision': 'initial'});
      expectSnapshot(await source().content().first, 3, 'save');

      resume.complete();
      await published.future;
      expectSnapshot(await source().content().first, 2, 'refresh');
    },
  );

  test('a failed publication leaves the committed cache readable', () async {
    await source().contentWrite(Uint8List.fromList([1]), metadata: null);
    publish = (_, path) async =>
        throw FileSystemException('Rename failed', path);
    provider.nextRevision = 'new';

    await source().contentWrite(Uint8List.fromList([2]), metadata: null);

    expectSnapshot(await source().content().first, 1, 'initial');
    expect(directory.listSync(), hasLength(1));

    publish = (file, path) => file.rename(path);
    await source().contentWrite(Uint8List.fromList([2]), metadata: null);
    expectSnapshot(await source().content().first, 2, 'new');
  });

  test('a cache write removes what a killed one left behind', () async {
    Future<Directory> leftover(String name) async {
      final staging = await directory.childDirectory(name).create();
      await staging.childFile('record').writeAsBytes([1]);
      return staging;
    }

    final abandoned = await leftover('.cloud-cache-old');
    // Every write advances the clock of the test file system by a minute.
    final other = directory.childFile('other');
    for (var minute = 0; minute < 15; minute++) {
      await other.writeAsBytes([minute]);
    }
    final recent = await leftover('.cloud-cache-new');

    await source().contentWrite(Uint8List.fromList([1]), metadata: null);

    expect(abandoned.existsSync(), isFalse);
    expect(recent.existsSync(), isTrue);
    expectSnapshot(await source().content().first, 1, 'initial');
  });

  group('a damaged record is a cache miss', () {
    Future<Uint8List> committedRecord() async {
      await source().contentWrite(
        Uint8List.fromList([1, 2, 3]),
        metadata: null,
      );
      return directory.childFile('local-test.cache-v2').readAsBytes();
    }

    Future<void> expectMissThenRecovery(List<int> record) async {
      await directory.childFile('local-test.cache-v2').writeAsBytes(record);
      await expectOfflineMiss();

      final published = Completer<void>();
      publish = (file, path) async {
        final result = await file.rename(path);
        published.complete();
        return result;
      };
      provider.origin = FileContent(Uint8List.fromList([9]), {
        'revision': 'origin',
      });
      final online = await source().content().toList();
      expect(online.single.source, FileContentSource.origin);
      await published.future;
      provider.origin = null;
      expectSnapshot(await source().content().first, 9, 'origin');
    }

    test('when the vault bytes are cut short', () async {
      final record = await committedRecord();
      await expectMissThenRecovery(record.sublist(0, record.length - 1));
    });

    test('when bytes follow the declared content', () async {
      await expectMissThenRecovery([...await committedRecord(), 0]);
    });

    test('when the header is cut short', () async {
      await expectMissThenRecovery((await committedRecord()).sublist(0, 7));
    });

    test('when it is empty', () async {
      await committedRecord();
      await expectMissThenRecovery([]);
    });

    test('when a length field points past the end', () async {
      final record = await committedRecord();
      ByteData.sublistView(record).setUint32(0, 0xffffffff);
      await expectMissThenRecovery(record);
    });

    test('when the metadata is not a JSON object', () async {
      final record = await committedRecord();
      // Same length as the committed metadata, so only the decoding fails.
      final metadataLength = ByteData.sublistView(record).getUint32(0);
      record.fillRange(8, 8 + metadataLength, 0x20);
      record.setRange(8, 10, utf8.encode('[]'));
      await expectMissThenRecovery(record);
    });

    test('and is not replaced by the legacy files beside it', () async {
      final record = await committedRecord();
      await directory.childFile('local-test.kdbx').writeAsBytes([1]);
      await directory
          .childFile('local-test.kdbx.json')
          .writeAsString(json.encode({'cacheSize': 1}));
      await expectMissThenRecovery(record.sublist(0, record.length - 1));
    });
  });

  test('moves the copy of an older version with the next write', () async {
    await source().contentWrite(Uint8List.fromList([1]), metadata: null);
    final current = directory.childFile('local-test.cache-v2');
    final record = await current.readAsBytes();
    await current.delete();
    final before = old.childFile('local-test.cache-v2');
    await before.writeAsBytes(record);

    expectSnapshot(await source().content().first, 1, 'initial');

    provider.nextRevision = 'new';
    await source().contentWrite(Uint8List.fromList([2]), metadata: null);

    expectSnapshot(await source().content().first, 2, 'new');
    expect(before.existsSync(), isFalse);
  });

  test('leaves nothing when nobody wants the vault here any more', () async {
    await source().contentWrite(Uint8List.fromList([1]), metadata: null);
    await old.childFile('local-test.kdbx').writeAsBytes([1]);

    await source().deleteCache();

    expect(directory.listSync(), isEmpty);
    expect(old.listSync(), isEmpty);
    expect(provider.forgotten, 1);
    await expectOfflineMiss();
  });

  test('a legacy cache with the wrong size is a cache miss', () async {
    await old.childFile('local-test.kdbx').writeAsBytes([1, 2]);
    await old
        .childFile('local-test.kdbx.json')
        .writeAsString(json.encode({'cacheSize': 1}));
    await expectOfflineMiss();
  });

  test(
    'opens the legacy vault offline but never uploads using its revision',
    () async {
      await old.childFile('local-test.kdbx').writeAsBytes([1]);
      await old
          .childFile('local-test.kdbx.json')
          .writeAsString(
            json.encode({
              'cacheSize': 1,
              'metadata': {'revision': 'not-paired-with-vault'},
            }),
          );
      final legacy = source();

      final offline = await legacy.content().first;
      expect(offline.source, FileContentSource.cache);
      expect(offline.content, [1]);
      await expectLater(
        legacy.contentWrite(Uint8List.fromList([2]), metadata: null),
        throwsA(isA<StorageConflictException>()),
      );
      expect(provider.saveRevisions, isEmpty);

      provider.origin = FileContent(Uint8List.fromList([1]), {
        'revision': 'verified',
      });
      final origin = await legacy.content(updateCache: false).last;
      await legacy.contentWrite(
        Uint8List.fromList([2]),
        metadata: origin.metadata,
      );
      expect(provider.saveRevisions.single, {'revision': 'verified'});
    },
  );
}
