import 'dart:collection';
import 'dart:convert';
import 'dart:io' as io;

import 'package:authpass/utils/safe_file_write.dart';
import 'package:clock/clock.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:flutter_test/flutter_test.dart';

const _fs = LocalFileSystem();

/// Fails as soon as its contents are read, i.e. after the file being written
/// has been opened.
class _ThrowingBytes extends ListBase<int> {
  @override
  int get length => 4;

  @override
  set length(int newLength) => throw UnsupportedError('fixed length');

  @override
  int operator [](int index) => throw StateError('disk full');

  @override
  void operator []=(int index, int value) =>
      throw UnsupportedError('read only');
}

const _diskFull = io.OSError('No space left on device', 28);

/// The local file system, except that no new file fits on it: creating one
/// and copying one fail the way a full disk makes them fail.
class _FullDiskFileSystem extends ForwardingFileSystem {
  _FullDiskFileSystem() : super(_fs);

  @override
  File file(dynamic path) => _FullDiskFile(this, io.File(path as String));

  @override
  Directory directory(dynamic path) =>
      _FullDiskDirectory(this, io.Directory(path as String));
}

abstract class _FullDiskEntity<
  T extends FileSystemEntity,
  D extends io.FileSystemEntity
>
    extends ForwardingFileSystemEntity<T, D> {
  _FullDiskEntity(this.fileSystem, this.delegate);

  @override
  final FileSystem fileSystem;

  @override
  final D delegate;

  @override
  Directory wrapDirectory(io.Directory delegate) =>
      fileSystem.directory(delegate.path);

  @override
  File wrapFile(io.File delegate) => fileSystem.file(delegate.path);

  @override
  Link wrapLink(io.Link delegate) => fileSystem.link(delegate.path);
}

class _FullDiskFile extends _FullDiskEntity<File, io.File> with ForwardingFile {
  _FullDiskFile(super.fileSystem, super.delegate);

  @override
  Future<File> create({
    bool recursive = false,
    bool exclusive = false,
  }) async => throw FileSystemException('Cannot create file', path, _diskFull);

  @override
  Future<File> copy(String newPath) async =>
      throw FileSystemException('Cannot copy file', path, _diskFull);
}

/// The local file system, except that no file can be renamed. By default it
/// fails the way a file that is mounted on its own, or held open on Windows,
/// makes the rename over it fail; [error] picks another reason.
class _NoRenameFileSystem extends _FullDiskFileSystem {
  _NoRenameFileSystem([
    this.error = const io.OSError('Device or resource busy', 16),
  ]);

  final io.OSError error;

  @override
  File file(dynamic path) => _NoRenameFile(this, io.File(path as String));
}

class _NoRenameFile extends _FullDiskEntity<File, io.File> with ForwardingFile {
  _NoRenameFile(super.fileSystem, super.delegate);

  @override
  Future<File> rename(String newPath) async => throw FileSystemException(
    'Cannot rename file',
    path,
    (fileSystem as _NoRenameFileSystem).error,
  );
}

class _FullDiskDirectory extends _FullDiskEntity<Directory, io.Directory>
    with ForwardingDirectory<Directory> {
  _FullDiskDirectory(super.fileSystem, super.delegate);

  @override
  File childFile(String basename) =>
      fileSystem.file(fileSystem.path.join(path, basename));

  @override
  Directory childDirectory(String basename) =>
      fileSystem.directory(fileSystem.path.join(path, basename));

  @override
  Link childLink(String basename) =>
      fileSystem.link(fileSystem.path.join(path, basename));
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = _fs.directory(
      (await io.Directory.systemTemp.createTemp('safe_file_write')).path,
    );
  });

  tearDown(() async {
    if (!io.Platform.isWindows) {
      await io.Process.run('chmod', ['-R', 'u+w', dir.path]);
    }
    await dir.delete(recursive: true);
  });

  List<String> entryNames() =>
      dir.listSync().map((e) => e.basename).toList()..sort();

  test('replaces the contents and leaves no temporary file', () async {
    final file = dir.childFile('db.kdbx');
    await file.writeAsString('old contents');

    await writeFileSafely(file, utf8.encode('new'));

    expect(await file.readAsString(), 'new');
    expect(entryNames(), ['db.kdbx']);
  });

  test('creates a file that does not exist yet', () async {
    final file = dir.childFile('new.kdbx');

    await writeFileSafely(file, utf8.encode('fresh'));

    expect(await file.readAsString(), 'fresh');
    expect(entryNames(), ['new.kdbx']);
  });

  test('leaves the target untouched when writing the bytes fails', () async {
    final file = dir.childFile('db.kdbx');
    await file.writeAsString('precious');

    await expectLater(
      writeFileSafely(file, _ThrowingBytes()),
      throwsA(isA<StateError>()),
    );

    expect(await file.readAsString(), 'precious');
    expect(entryNames(), ['db.kdbx']);
  });

  test('removes stale temporary files of the same target only', () async {
    final file = dir.childFile('db.kdbx');
    await file.writeAsString('old');
    const stale = '.db.kdbx.0b9e2f4c-1d6a-4c1e-9a53-3f1b8c2d7e10.tmp';
    const fresh = '.db.kdbx.5d0c6a7e-8f21-4b3a-b6d4-9e2a1c0f7b35.tmp';
    // As long as the target's own name, so that only the name tells them apart.
    const otherTarget = '.xy.kdbx.7a1e3c5b-2d4f-4e6a-8b0c-1f3e5a7c9d2b.tmp';
    const notOurs = '.db.kdbx.backup.tmp';
    for (final name in [stale, fresh, otherTarget, notOurs]) {
      await dir.childFile(name).writeAsString('leftover');
    }
    // Nothing can backdate when a file was created, so the save runs later
    // instead, and the fresh one was written to just before it.
    final later = DateTime.now().add(staleTempAge * 2);
    await dir.childFile(fresh).setLastModified(later);

    await withClock(
      Clock.fixed(later),
      () => writeFileSafely(file, utf8.encode('new')),
    );

    expect(await file.readAsString(), 'new');
    expect(entryNames(), [fresh, notOurs, otherTarget, 'db.kdbx']..sort());
  });

  test('keeps a temporary file that was only just created', () async {
    // What a save on macOS has right after copying the old database: a
    // temporary file that carries the old modification time.
    final file = dir.childFile('db.kdbx');
    await file.writeAsString('old');
    const copied = '.db.kdbx.0b9e2f4c-1d6a-4c1e-9a53-3f1b8c2d7e10.tmp';
    await dir.childFile(copied).writeAsString('old');
    await dir
        .childFile(copied)
        .setLastModified(DateTime.now().subtract(staleTempAge * 2));

    await writeFileSafely(file, utf8.encode('new'));

    expect(entryNames(), [copied, 'db.kdbx']);
  });

  test('leaves the target untouched when the disk has no room for the '
      'temporary file', () async {
    await dir.childFile('db.kdbx').writeAsString('precious');
    final file = _FullDiskFileSystem().file(dir.childFile('db.kdbx').path);

    await expectLater(
      writeFileSafely(file, utf8.encode('new')),
      throwsA(
        isA<FileSystemException>().having(
          (e) => e.osError?.errorCode,
          'errno',
          _diskFull.errorCode,
        ),
      ),
    );

    expect(await file.readAsString(), 'precious');
    expect(entryNames(), ['db.kdbx']);
  });

  test('writes in place and removes the temporary file when it cannot be '
      'renamed over the target', () async {
    await dir.childFile('db.kdbx').writeAsString('old');
    final file = _NoRenameFileSystem().file(dir.childFile('db.kdbx').path);

    await writeFileSafely(file, utf8.encode('new'));

    expect(await file.readAsString(), 'new');
    expect(entryNames(), ['db.kdbx']);
  });

  test('leaves the target untouched when the rename fails for lack of '
      'space', () async {
    await dir.childFile('db.kdbx').writeAsString('precious');
    final file = _NoRenameFileSystem(
      _diskFull,
    ).file(dir.childFile('db.kdbx').path);

    await expectLater(
      writeFileSafely(file, utf8.encode('new')),
      throwsA(
        isA<FileSystemException>().having(
          (e) => e.osError?.errorCode,
          'errno',
          _diskFull.errorCode,
        ),
      ),
    );

    expect(await file.readAsString(), 'precious');
    expect(entryNames(), ['db.kdbx']);
  });

  test('rethrows a failed rename only for space and device errors', () {
    FileSystemException failure(int code) =>
        FileSystemException('failed', 'x', io.OSError('', code));
    final darwin = io.Platform.isMacOS || io.Platform.isIOS;
    final rethrown = io.Platform.isWindows
        ? [39, 112, 1295]
        : [28, 5, if (darwin) 69 else 122];
    final fallsBack = io.Platform.isWindows ? [5, 32] : [16, 13, 18];

    for (final code in rethrown) {
      expect(isOutOfSpaceOrIoError(failure(code)), isTrue, reason: '$code');
    }
    for (final code in fallsBack) {
      expect(isOutOfSpaceOrIoError(failure(code)), isFalse, reason: '$code');
    }
    expect(
      isOutOfSpaceOrIoError(const FileSystemException('no os error')),
      isFalse,
    );
  });

  test('falls back in place only when the directory refuses a file', () {
    FileSystemException failure(int code) =>
        FileSystemException('failed', 'x', io.OSError('', code));
    final refused = io.Platform.isWindows ? [5, 19, 206] : [1, 13, 30];
    final diskFull = io.Platform.isWindows ? 112 : 28;

    for (final code in refused) {
      expect(isTempFileRefused(failure(code)), isTrue, reason: '$code');
    }
    expect(isTempFileRefused(failure(diskFull)), isFalse);
    expect(
      isTempFileRefused(const FileSystemException('no os error')),
      isFalse,
    );
  });

  group('posix', () {
    test('writes through a symbolic link and keeps the link', () async {
      final real = dir.childFile('real.kdbx');
      await real.writeAsString('old');
      final link = dir.childLink('link.kdbx');
      await link.create(real.path);

      await writeFileSafely(dir.childFile('link.kdbx'), utf8.encode('new'));

      expect(await _fs.isLink(link.path), isTrue);
      expect(await real.readAsString(), 'new');
      expect(entryNames(), ['link.kdbx', 'real.kdbx']);
    });

    test('creates the file a dangling link points at', () async {
      final real = dir.childFile('real.kdbx');
      final link = dir.childLink('link.kdbx');
      await link.create(real.path);

      await writeFileSafely(dir.childFile('link.kdbx'), utf8.encode('new'));

      expect(await _fs.isLink(link.path), isTrue);
      expect(await real.readAsString(), 'new');
      expect(entryNames(), ['link.kdbx', 'real.kdbx']);
    });

    test('keeps the permission bits of the file it replaces', () async {
      final file = dir.childFile('db.kdbx');
      await file.writeAsString('old');
      await io.Process.run('chmod', ['600', file.path]);
      expect(file.statSync().modeString(), 'rw-------');

      await writeFileSafely(file, utf8.encode('new'));

      expect(await file.readAsString(), 'new');
      expect(file.statSync().modeString(), 'rw-------');
    });

    test(
      'writes in place when the name leaves no room for a temporary one',
      () async {
        // 255 bytes is the limit on every file system the tests run on.
        final file = dir.childFile('${'n' * 230}.kdbx');
        await file.writeAsString('old');

        await writeFileSafely(file, utf8.encode('new'));

        expect(await file.readAsString(), 'new');
        expect(entryNames(), [file.basename]);
      },
    );

    test(
      'writes in place when the directory does not allow a temporary file',
      () async {
        final file = dir.childFile('db.kdbx');
        await file.writeAsString('old');
        await io.Process.run('chmod', ['555', dir.path]);

        await writeFileSafely(file, utf8.encode('new'));

        expect(await file.readAsString(), 'new');
        expect(entryNames(), ['db.kdbx']);
      },
    );
  }, skip: io.Platform.isWindows ? 'needs posix links and modes' : false);
}
