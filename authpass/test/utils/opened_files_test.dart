import 'dart:convert';
import 'dart:io' as io;

import 'package:authpass/utils/opened_files.dart';
import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('safeFileName', () {
    for (final (name, expected) in [
      ('invoice 2026.pdf', 'invoice 2026.pdf'),
      ('Übersicht.pdf', 'Übersicht.pdf'),
      ('.env', '.env'),
      ('../../outside/planted.txt', 'planted.txt'),
      (r'..\..\outside\planted.txt', 'planted.txt'),
      (r'../..\outside/..\planted.txt', 'planted.txt'),
      ('/etc/passwd', 'passwd'),
      (r'C:\Windows\system.ini', 'system.ini'),
      ('C:planted.txt', 'C_planted.txt'),
      ('notes.txt:hidden', 'notes.txt_hidden'),
      ('a\nb\u0000.txt', 'a_b_.txt'),
      ('invoice\u202Efdp.exe', 'invoicefdp.exe'),
      ('', 'attachment'),
      ('..', 'attachment'),
      ('../..', 'attachment'),
      ('. .', 'attachment'),
      ('notes.txt. .', 'notes.txt'),
      ('CON', '_CON'),
      ('nul.txt', '_nul.txt'),
      ('Aux .tar.gz', '_Aux .tar.gz'),
      ('COM1', '_COM1'),
      ('lpt².txt', '_lpt².txt'),
      ('con. ', '_con'),
      ('folder/prn.pdf', '_prn.pdf'),
      ('console.log', 'console.log'),
      ('com10.txt', 'com10.txt'),
      ('contract.con', 'contract.con'),
    ]) {
      test(json.encode(name), () => expect(safeFileName(name), expected));
    }

    for (final (description, name, expected) in [
      ('a long name', '${'a' * 300}.pdf', '${'a' * 96}.pdf'),
      ('100 characters', '${'a' * 96}.pdf', '${'a' * 96}.pdf'),
      ('no extension', 'a' * 300, 'a' * 100),
      ('a long extension', 'a.${'b' * 300}', 'a.${'b' * 98}'),
      // Three bytes each.
      ('Japanese', '${'あ' * 100}.pdf', '${'あ' * 78}.pdf'),
      // Two halves each in Dart, which have to stay together.
      ('emoji', 'a${'🔑' * 100}.pdf', 'a${'🔑' * 47}.pdf'),
      ('a hidden extension', 'a.pdf${' ' * 300}.exe', 'a.pdf.exe'),
      ('spaces at the start', '${' ' * 300}a', 'attachment'),
    ]) {
      test('shortens $description', () => expect(safeFileName(name), expected));
    }

    for (final name in ['/', r'\', r'C:\', '//', 'folder/', r'folder\']) {
      test('${json.encode(name)} stays in its folder', () {
        final safe = safeFileName(name);
        expect(safe, isNotEmpty);
        expect(safe, isNot(matches(r'[/\\:]')));
      });
    }
  });

  final content = utf8.encode('synthetic content');

  group('on a disk', () {
    late Directory root;
    late OpenedFiles files;

    setUp(() async {
      root = await const LocalFileSystem().systemTempDirectory.createTemp(
        'opened_files_test',
      );
      addTearDown(() => root.delete(recursive: true));
      files = OpenedFiles(directory: () async => root.childDirectory('opened'));
    });

    test('never writes outside of its folder', () async {
      final outside = await root.childDirectory('outside').create();
      final file = await files.write(
        content,
        dirPrefix: 'open',
        fileName: '../../outside/planted.txt',
      );
      expect(outside.listSync(), isEmpty);
      expect(file.basename, 'planted.txt');
      expect(file.parent.parent.path, root.childDirectory('opened').path);
      expect(await file.readAsBytes(), content);
    });

    test('takes a name which is too long for the disk', () async {
      for (final name in ['${'a' * 300}.pdf', '${'🔑' * 300}.pdf']) {
        final file = await files.write(
          content,
          dirPrefix: 'open',
          fileName: name,
        );
        expect(file.basename, endsWith('.pdf'));
        expect(await file.readAsBytes(), content);
      }
    });

    test('keeps two files with the same name apart', () async {
      final [a, b] = [
        for (var i = 0; i < 2; i++) ...[
          await files.write(content, dirPrefix: 'open', fileName: 'a.txt'),
        ],
      ];
      expect(a.path, isNot(b.path));
      expect(a.existsSync() && b.existsSync(), isTrue);
    });

    test(
      'no other user can read them',
      () async {
        final file = await files.write(
          content,
          dirPrefix: 'open',
          fileName: 'a.txt',
        );
        expect(file.parent.statSync().mode & 0x3f, 0);
      },
      skip: io.Platform.isWindows,
    );

    test('deletes a link, but not what it leads to', () async {
      final outside = await root.childDirectory('outside').create();
      final kept = await outside.childFile('kept.txt').writeAsString('kept');
      final opened = await root.childDirectory('opened').create();
      final link = await opened.childLink('link').create(outside.path);
      await withClock(
        Clock.fixed(DateTime.now().add(const Duration(days: 1))),
        files.deleteOld,
      );
      expect(link.existsSync(), isFalse);
      expect(kept.existsSync(), isTrue);
    }, skip: io.Platform.isWindows);
  });

  group('deletes files', () {
    late FileSystem disk;

    OpenedFiles create({Directory? alsoClean}) => OpenedFiles(
      directory: () async => disk.directory('/cache/opened'),
      alsoClean: () async => alsoClean,
    );

    /// The files get the real time, which is when [body] starts.
    void run(void Function(FakeAsync async) body) => fakeAsync((async) {
      disk = MemoryFileSystem();
      disk.directory('/cache').createSync();
      body(async);
    });

    File write(FakeAsync async, OpenedFiles files, String name) {
      late File file;
      files
          .write(content, dirPrefix: 'open', fileName: name)
          .then((value) => file = value);
      async.flushMicrotasks();
      return file;
    }

    test('after an hour', () {
      run((async) {
        final file = write(async, create(), 'a.txt');
        async.elapse(const Duration(minutes: 59));
        expect(file.existsSync(), isTrue);
        async.elapse(const Duration(minutes: 2));
        expect(file.existsSync(), isFalse);
        expect(file.parent.existsSync(), isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('on time, even if others are opened later', () {
      run((async) {
        final files = create();
        final first = write(async, files, 'a.txt');
        async.elapse(const Duration(minutes: 40));
        write(async, files, 'b.txt');
        async.elapse(const Duration(minutes: 21));
        expect(first.existsSync(), isFalse);
      });
    });

    test('only an hour after they were last edited', () {
      run((async) {
        final file = write(async, create(), 'a.txt');
        final folderChanged = file.parent.statSync().modified;
        async.elapse(const Duration(minutes: 50));
        // Like a program which saves into the same file.
        file.setLastModifiedSync(clock.now());
        expect(file.parent.statSync().modified, folderChanged);
        async.elapse(const Duration(minutes: 58));
        expect(file.existsSync(), isTrue);
        async.elapse(const Duration(minutes: 3));
        expect(file.existsSync(), isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('of an earlier start, and leaves new ones for later', () {
      run((async) {
        final old = disk.file('/cache/opened/open1/old.txt')
          ..createSync(recursive: true);
        async.elapse(const Duration(minutes: 30));
        create().deleteOld();
        async.flushMicrotasks();
        expect(old.existsSync(), isTrue);
        async.elapse(const Duration(minutes: 31));
        expect(old.existsSync(), isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('on time, even if AuthPass is used again before that', () {
      run((async) {
        final files = create();
        final file = write(async, files, 'a.txt');
        for (var i = 0; i < 3; i++) {
          async.elapse(const Duration(minutes: 19));
          files.deleteOld();
          async.flushMicrotasks();
          expect(file.existsSync(), isTrue);
          expect(async.pendingTimers, hasLength(1));
        }
        async.elapse(const Duration(minutes: 4));
        expect(file.existsSync(), isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('in the other folder too', () {
      run((async) {
        final other = disk.directory('/cache/share_plus')..createSync();
        final shared = other.childFile('shared.txt')..writeAsStringSync('a');
        async.elapse(const Duration(hours: 2));
        create(alsoClean: other).deleteOld();
        async.flushMicrotasks();
        expect(shared.existsSync(), isFalse);
        expect(other.existsSync(), isTrue);
      });
    });

    test('and does nothing if there never were any', () {
      run((async) {
        create(alsoClean: disk.directory('/cache/none')).deleteOld();
        async.flushMicrotasks();
        expect(async.pendingTimers, isEmpty);
        expect(disk.directory('/cache/opened').existsSync(), isFalse);
      });
    });
  });
}
