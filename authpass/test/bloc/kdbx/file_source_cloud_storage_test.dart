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
  final PathUtil pathUtil;

  @override
  String get id => 'test';

  @override
  String displayPath(Map<String, String?> fileInfo) => 'vault.kdbx';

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
}

class _CachePaths extends Fake implements PathUtil {
  _CachePaths(this.directory);

  final Directory directory;

  @override
  Future<Directory> getTemporaryDirectory({String? subNamespace}) async =>
      directory;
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
}

void main() {
  late Directory directory;
  late _Provider provider;
  late _Rename publish;

  FileSourceCloudStorage source() => FileSourceCloudStorage(
    uuid: 'local-test',
    provider: provider,
    fileInfo: const {'id': 'remote-test'},
  );

  void expectSnapshot(FileContent content, int byte, String revision) {
    expect(content.source, FileContentSource.cache);
    expect(content.content, [byte]);
    expect(content.metadata, {'revision': revision});
  }

  setUp(() async {
    directory = await MemoryFileSystem.test().currentDirectory.createTemp();
    publish = (file, path) => file.rename(path);
    provider = _Provider(
      _CachePaths(
        _CacheDirectory(directory, (file, path) => publish(file, path)),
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

  test(
    'opens the legacy vault offline but never uploads using its revision',
    () async {
      await directory.childFile('local-test.kdbx').writeAsBytes([1]);
      await directory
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
