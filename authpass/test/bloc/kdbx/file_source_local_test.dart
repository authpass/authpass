import 'dart:io' as io;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

void main() {
  test('keeps a readable vault after a failed write and retries', () async {
    final diskFull = FileSystemException(
      'Cannot write staged vault',
      null,
      io.OSError('Disk full', io.Platform.isWindows ? 112 : 28),
    );
    var failWrite = false;
    final fs = MemoryFileSystem.test(
      opHandle: (_, operation) {
        if (failWrite && operation == FileSystemOp.write) {
          throw diskFull;
        }
      },
    );
    final vault = fs.currentDirectory.childFile('vault.kdbx');
    final source = FileSourceLocal(vault, uuid: 'local');
    final format = KdbxFormat();
    final credentials = Credentials(ProtectedValue.fromString('test-only'));
    final opened = format.create(credentials, 'Before');
    Future<void> save() => opened.saveTo(
      (bytes) => source.contentWrite(bytes, metadata: null),
    );

    await save();
    final original = await vault.readAsBytes();
    opened.body.meta.databaseName.set('After');

    failWrite = true;
    await expectLater(save(), throwsA(same(diskFull)));
    expect(await vault.readAsBytes(), orderedEquals(original));
    expect(source.lastContent?.content, orderedEquals(original));
    expect(fs.currentDirectory.listSync().map((entry) => entry.basename), [
      vault.basename,
    ]);

    failWrite = false;
    await save();
    final reopened = await format.read(await vault.readAsBytes(), credentials);
    expect(reopened.body.meta.databaseName.get(), 'After');
  });

  test('keeps the previous contents if the staging file is lost', () async {
    var removeStagedFile = false;
    late final MemoryFileSystem fs;
    fs = MemoryFileSystem.test(
      opHandle: (path, operation) {
        if (removeStagedFile && operation == FileSystemOp.write) {
          removeStagedFile = false;
          fs.file(path).deleteSync();
        }
      },
    );
    final vault = fs.currentDirectory.childFile('vault.kdbx');
    final source = FileSourceLocal(vault, uuid: 'local');
    final original = Uint8List.fromList([1, 2, 3]);
    final replacement = Uint8List.fromList([4, 5]);
    await source.contentWrite(original, metadata: null);

    removeStagedFile = true;
    await expectLater(
      source.contentWrite(replacement, metadata: null),
      throwsA(isA<FileSystemException>()),
    );
    expect(await vault.readAsBytes(), orderedEquals(original));
    expect(fs.currentDirectory.listSync().map((entry) => entry.basename), [
      vault.basename,
    ]);

    await source.contentWrite(replacement, metadata: null);
    expect(await vault.readAsBytes(), orderedEquals(replacement));
  });

  for (final step in [FileSystemOp.create, FileSystemOp.copy]) {
    test('never writes in place when the disk is full at $step', () async {
      final diskFull = FileSystemException(
        'Cannot stage vault',
        null,
        io.OSError('Disk full', io.Platform.isWindows ? 112 : 28),
      );
      var armed = false;
      final vaultWrites = <FileSystemOp>[];
      late final File vault;
      final fs = MemoryFileSystem.test(
        opHandle: (path, operation) {
          if (!armed) {
            return;
          }
          if (operation == step) {
            throw diskFull;
          }
          if (path == vault.path && operation == FileSystemOp.write) {
            vaultWrites.add(operation);
          }
        },
      );
      vault = fs.currentDirectory.childFile('vault.kdbx');
      final source = FileSourceLocal(vault, uuid: 'local');
      final original = Uint8List.fromList([1, 2, 3]);
      await source.contentWrite(original, metadata: null);

      armed = true;
      await expectLater(
        source.contentWrite(Uint8List.fromList([4, 5]), metadata: null),
        throwsA(same(diskFull)),
      );
      armed = false;
      expect(vaultWrites, isEmpty);
      expect(await vault.readAsBytes(), orderedEquals(original));
      // MemoryFileSystem adds the temporary directory before it reports the
      // create, so only the later step can show that staging was removed.
      if (step == FileSystemOp.copy) {
        expect(fs.currentDirectory.listSync().map((entry) => entry.basename), [
          vault.basename,
        ]);
      }
    });
  }

  group('local filesystem', () {
    const fs = LocalFileSystem();
    final oldBytes = Uint8List.fromList([1, 2, 3]);
    final newBytes = Uint8List.fromList([4, 5]);
    late Directory directory;

    setUp(() async {
      final scratch = fs.currentDirectory.childDirectory('.dart_tool');
      directory = await scratch.createTemp('vault-save-test-');
      addTearDown(() => directory.delete(recursive: true));
    });

    Future<void> chmod(String mode, FileSystemEntity entity) async {
      final result = await io.Process.run('chmod', [mode, entity.path]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }

    test(
      'replaces a long-named vault and preserves its private mode',
      () async {
        final vault = directory.childFile('${'a' * 240}.kdbx');
        await vault.writeAsBytes(oldBytes);
        await chmod('600', vault);
        final reader = await vault.open();
        addTearDown(reader.close);

        final source = FileSourceLocal(vault, uuid: 'local');
        await source.contentWrite(newBytes, metadata: null);

        expect(await reader.read(oldBytes.length), orderedEquals(oldBytes));
        expect(await vault.readAsBytes(), orderedEquals(newBytes));
        expect(vault.statSync().modeString(), 'rw-------');
        expect(directory.listSync().map((entry) => entry.basename), [
          vault.basename,
        ]);
      },
    );

    test('replaces a vault whose mode the umask does not allow', () async {
      // Only Linux applies the umask to a copied file, so only there did the
      // staged copy lose the write permissions and force a write in place.
      final vault = directory.childFile('vault.kdbx');
      await vault.writeAsBytes(oldBytes);
      await chmod('666', vault);
      final reader = await vault.open();
      addTearDown(reader.close);

      final source = FileSourceLocal(vault, uuid: 'local');
      await source.contentWrite(newBytes, metadata: null);

      expect(await reader.read(oldBytes.length), orderedEquals(oldBytes));
      expect(await vault.readAsBytes(), orderedEquals(newBytes));
      expect(vault.statSync().modeString(), 'rw-rw-rw-');
    });

    group('leftovers of a killed save', () {
      late File vault;

      setUp(() {
        vault = directory.childFile('vault.kdbx');
      });

      Future<void> age(FileSystemEntity entity) async {
        final result = await io.Process.run('touch', [
          '-t',
          '202001010000',
          entity.path,
        ]);
        expect(result.exitCode, 0, reason: result.stderr.toString());
      }

      Future<Directory> leftover({
        String name = '.authpass-save-abc123',
        String stagedName = 'vault.tmp',
        bool oldFile = true,
        bool oldDirectory = true,
      }) async {
        final result = await directory.childDirectory(name).create();
        final staged = result.childFile(stagedName);
        await staged.writeAsBytes(oldBytes);
        if (oldFile) {
          await age(staged);
        }
        if (oldDirectory) {
          await age(result);
        }
        return result;
      }

      Future<void> save() => FileSourceLocal(
        vault,
        uuid: 'local',
      ).contentWrite(newBytes, metadata: null);

      test('are removed by the next save', () async {
        await leftover();
        final empty = await directory
            .childDirectory('.authpass-save-empty1')
            .create();
        await age(empty);
        await save();
        expect(directory.listSync().map((entry) => entry.basename), [
          vault.basename,
        ]);
      });

      test('are removed after a save in place as well', () async {
        await vault.writeAsBytes(oldBytes);
        final linked = await io.Process.run('ln', [
          vault.path,
          directory.childFile('alias.kdbx').path,
        ]);
        expect(linked.exitCode, 0, reason: linked.stderr.toString());
        final abandoned = await leftover();
        await save();
        expect(abandoned.existsSync(), isFalse);
      });

      test('are kept while another process may be saving', () async {
        // The copy carries the timestamp of the vault it was made from.
        final copying = await leftover(oldDirectory: false);
        final writing = await leftover(
          name: '.authpass-save-def456',
          oldFile: false,
        );
        await save();
        expect(copying.childFile('vault.tmp').existsSync(), isTrue);
        expect(writing.childFile('vault.tmp').existsSync(), isTrue);
      });

      test('are kept when the save fails', () async {
        final abandoned = await leftover();
        await vault.writeAsBytes(oldBytes);
        await chmod('400', vault);
        await expectLater(save(), throwsA(isA<FileSystemException>()));
        expect(abandoned.childFile('vault.tmp').existsSync(), isTrue);
      });

      test('are told apart from everything else in the directory', () async {
        final others = [
          await leftover(name: '.authpass-save'),
          await leftover(name: 'authpass-save-abc123'),
          await leftover(stagedName: 'holiday.jpg'),
        ];
        // Even a directory of ours is kept whole once it holds other files.
        final mixed = await leftover(name: '.authpass-save-mixed1');
        await mixed.childFile('notes.txt').writeAsString('mine');
        await age(mixed.childFile('notes.txt'));
        await age(mixed);
        final file = directory.childFile('.authpass-save-file12');
        await file.writeAsBytes(oldBytes);
        await age(file);
        final elsewhere = await directory.childDirectory('elsewhere').create();
        await elsewhere.childFile('vault.tmp').writeAsBytes(oldBytes);
        final link = directory.childLink('.authpass-save-link12');
        await link.create(elsewhere.path);

        await save();

        for (final other in others) {
          expect(other.listSync(), hasLength(1), reason: other.basename);
        }
        expect(mixed.listSync(), hasLength(2));
        expect(file.existsSync(), isTrue);
        expect(link.existsSync(), isTrue);
        expect(elsewhere.childFile('vault.tmp').existsSync(), isTrue);
      });
    });

    for (final dangling in [false, true]) {
      test('keeps a ${dangling ? 'dangling' : 'live'} symbolic link', () async {
        final vault = directory.childFile('target.kdbx');
        if (!dangling) {
          await vault.writeAsBytes(oldBytes);
        }
        final link = directory.childLink('link.kdbx');
        await link.create(vault.basename);

        final source = FileSourceLocal(fs.file(link.path), uuid: 'local');
        await source.contentWrite(newBytes, metadata: null);

        expect(await link.target(), vault.basename);
        expect(await vault.readAsBytes(), orderedEquals(newBytes));
      });
    }

    test('updates every name of a hard-linked vault', () async {
      final vault = directory.childFile('vault.kdbx');
      final alias = directory.childFile('alias.kdbx');
      await vault.writeAsBytes(oldBytes);
      final linked = await io.Process.run('ln', [vault.path, alias.path]);
      expect(linked.exitCode, 0, reason: linked.stderr.toString());

      final source = FileSourceLocal(vault, uuid: 'local');
      await source.contentWrite(newBytes, metadata: null);

      expect(await fs.identical(vault.path, alias.path), isTrue);
      expect(await alias.readAsBytes(), orderedEquals(newBytes));
    });

    test('rejects a named pipe without opening or replacing it', () async {
      final pipe = directory.childFile('pipe.kdbx');
      final fixture = await io.Process.run('mkfifo', [pipe.path]);
      expect(fixture.exitCode, 0, reason: fixture.stderr.toString());

      final source = FileSourceLocal(pipe, uuid: 'local');
      await expectLater(
        source.contentWrite(newBytes, metadata: null),
        throwsA(
          isA<FileSystemException>().having(
            (error) => error.message,
            'message',
            'Vault destination must be a regular file',
          ),
        ),
      );

      final result = await io.Process.run('ls', ['-ld', pipe.path]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(result.stdout, startsWith('p'));
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('preserves a macOS access control entry', () async {
      final vault = directory.childFile('vault.kdbx');
      await vault.writeAsBytes(oldBytes);
      final acl = await io.Process.run('chmod', [
        '+a',
        'everyone allow read',
        vault.path,
      ]);
      expect(acl.exitCode, 0, reason: acl.stderr.toString());

      final source = FileSourceLocal(vault, uuid: 'local');
      await source.contentWrite(newBytes, metadata: null);

      final after = await io.Process.run('ls', ['-le', vault.path]);
      expect(after.exitCode, 0, reason: after.stderr.toString());
      expect(after.stdout, contains('everyone allow read'));
      expect(await vault.readAsBytes(), orderedEquals(newBytes));
    }, skip: io.Platform.isMacOS ? false : 'requires the macOS ACL tools');

    test('replaces a quarantined vault and keeps it quarantined', () async {
      // The macOS sandbox quarantines every file the app creates, and a copy
      // gets a new stamp. That alone must not force a write in place.
      final vault = directory.childFile('vault.kdbx');
      await vault.writeAsBytes(oldBytes);
      final marked = await io.Process.run('xattr', [
        '-w',
        'com.apple.quarantine',
        '0082;65f0a1b2;AuthPass;',
        vault.path,
      ]);
      expect(marked.exitCode, 0, reason: marked.stderr.toString());
      final reader = await vault.open();
      addTearDown(reader.close);

      final source = FileSourceLocal(vault, uuid: 'local');
      await source.contentWrite(newBytes, metadata: null);

      expect(await reader.read(oldBytes.length), orderedEquals(oldBytes));
      expect(await vault.readAsBytes(), orderedEquals(newBytes));
      final after = await io.Process.run('xattr', [
        '-p',
        'com.apple.quarantine',
        vault.path,
      ]);
      expect(after.exitCode, 0, reason: after.stderr.toString());
      expect(after.stdout.toString(), startsWith('0082;'));
    }, skip: io.Platform.isMacOS ? false : 'requires macOS quarantine');

    test('writes in place when the metadata does not compare equal', () async {
      // An attribute above the size the comparison reads counts as different.
      final vault = directory.childFile('vault.kdbx');
      await vault.writeAsBytes(oldBytes);
      final marked = await io.Process.run('xattr', [
        '-w',
        'user.authpass.test',
        'x' * 70000,
        vault.path,
      ]);
      expect(marked.exitCode, 0, reason: marked.stderr.toString());
      final reader = await vault.open();
      addTearDown(reader.close);

      final source = FileSourceLocal(vault, uuid: 'local');
      await source.contentWrite(newBytes, metadata: null);

      // The handle opened before the save still names the vault.
      expect(await reader.read(oldBytes.length), orderedEquals(newBytes));
      expect(await vault.readAsBytes(), orderedEquals(newBytes));
      expect(directory.listSync().map((entry) => entry.basename), [
        vault.basename,
      ]);
    }, skip: io.Platform.isMacOS ? false : 'requires the macOS xattr tool');

    test('still saves a writable vault in an unwritable directory', () async {
      final vault = directory.childFile('vault.kdbx');
      await vault.writeAsBytes(oldBytes);
      await chmod('500', directory);
      addTearDown(() => chmod('700', directory));

      final source = FileSourceLocal(vault, uuid: 'local');
      await source.contentWrite(newBytes, metadata: null);

      expect(await vault.readAsBytes(), orderedEquals(newBytes));
    });

    test('respects denied write access even in a writable directory', () async {
      final vault = directory.childFile('vault.kdbx');
      await vault.writeAsBytes(oldBytes);
      await chmod('400', vault);

      final source = FileSourceLocal(vault, uuid: 'local');
      await expectLater(
        source.contentWrite(newBytes, metadata: null),
        throwsA(isA<FileSystemException>()),
      );
      expect(await vault.readAsBytes(), orderedEquals(oldBytes));
    });
  }, skip: io.Platform.isWindows ? 'requires POSIX modes and symlinks' : false);
}
