import 'dart:collection';
import 'dart:convert';
import 'dart:io' as io;

import 'package:authpass/utils/safe_file_write.dart';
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
    const otherTarget = '.other.kdbx.7a1e3c5b-2d4f-4e6a-8b0c-1f3e5a7c9d2b.tmp';
    const notOurs = '.db.kdbx.backup.tmp';
    for (final name in [stale, fresh, otherTarget, notOurs]) {
      await dir.childFile(name).writeAsString('leftover');
    }
    final old = DateTime.now().subtract(staleTempAge * 2);
    for (final name in [stale, otherTarget, notOurs]) {
      await dir.childFile(name).setLastModified(old);
    }

    await writeFileSafely(file, utf8.encode('new'));

    expect(await file.readAsString(), 'new');
    expect(entryNames(), [fresh, notOurs, otherTarget, 'db.kdbx']..sort());
  });

  test('falls back in place only when the directory refuses a file', () {
    FileSystemException failure(int code) =>
        FileSystemException('failed', 'x', io.OSError('', code));
    final denied = io.Platform.isWindows ? 5 : 13;
    final diskFull = io.Platform.isWindows ? 112 : 28;

    expect(isPermissionDenied(failure(denied)), isTrue);
    expect(isPermissionDenied(failure(diskFull)), isFalse);
    expect(
      isPermissionDenied(const FileSystemException('no os error')),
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
