import 'dart:io' as io;

import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:file/local.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'util/kdbx3_fixture.dart';
import 'util/kdbx4_upgrade_util.dart';

const _pickerChannel = MethodChannel('design.codeux.file_picker_writable');
const _pathChannel = MethodChannel('plugins.flutter.io/path_provider');
const _bookmarkChannel = MethodChannel('codeux.design/macos_secure_bookmarks');
const _uri = 'content://com.android.externalstorage.documents/synthetic';

Credentials _otherCredentials() =>
    Credentials(ProtectedValue.fromString('changed elsewhere'));

/// What is in the file after a write over [before] was interrupted.
typedef _Damage = Uint8List Function(Uint8List before, Uint8List bytes);

Uint8List _join(Uint8List first, Uint8List second, int at) =>
    Uint8List.fromList([...first.take(at), ...second.skip(at)]);

/// A file is only ever opened the way the app does it after a restart, with a
/// new bloc and a new file source.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Uint8List kdbx3;
  late Uint8List kdbx4;
  late io.Directory tempDir;
  late io.File document;
  late RecoveryCopies copies;
  _Damage? damage;
  Future<void> Function()? duringWrite;

  setUpAll(() async {
    kdbx3 = await createKdbx3Fixture();
    kdbx4 = (await convertToKdbx4(
      KdbxFormat(),
      kdbx3,
      kdbx3FixtureCredentials(),
    )).bytes;
  });

  setUp(() {
    damage = null;
    duringWrite = null;
    tempDir = io.Directory.systemTemp.createTempSync('interrupted_save');
    document = io.File('${tempDir.path}/vault.kdbx');
    copies = RecoveryCopies(
      directory: const LocalFileSystem().directory('${tempDir.path}/copies'),
    );
    FileSourceLocal.recoveryCopies = copies;
    addTearDown(() => FileSourceLocal.recoveryCopies = const RecoveryCopies());

    messenger.setMockMethodCallHandler(_pathChannel, (_) async => tempDir.path);
    messenger.setMockMethodCallHandler(_pickerChannel, (call) async {
      expect(call.method, 'writeFileWithIdentifier');
      final path = (call.arguments as Map)['path'] as String;
      final bytes = io.File(path).readAsBytesSync();
      await duringWrite?.call();
      final interrupted = damage;
      if (interrupted != null) {
        document.writeAsBytesSync(
          interrupted(document.readAsBytesSync(), bytes),
        );
        throw PlatformException(code: 'FatalError');
      }
      document.writeAsBytesSync(bytes);
      return {
        'path': path,
        'identifier': _uri,
        'persistable': 'true',
        'uri': _uri,
        'fileName': 'vault.kdbx',
      };
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(_pickerChannel, null);
    messenger.setMockMethodCallHandler(_pathChannel, null);
    messenger.setMockMethodCallHandler(_bookmarkChannel, null);
    // Temporary files are deleted without waiting for it.
    await pumpEventQueue();
    tempDir.deleteSync(recursive: true);
  });

  FileSourceLocal picked() => FileSourceLocal(
    const LocalFileSystem().file(document.path),
    uuid: 'picked',
    filePickerIdentifier: _uri,
  );

  Future<KdbxBloc> start() async {
    final bloc = (await UpgradeHarness.create(UpgradeFileSource(kdbx3))).bloc;
    addTearDown(bloc.dispose);
    return bloc;
  }

  Future<KdbxFile> open(
    KdbxBloc bloc,
    FileSourceLocal source, {
    Credentials? credentials,
  }) async {
    await bloc
        .openFile(source, credentials ?? kdbx3FixtureCredentials())
        .drain<void>();
    return bloc.fileForFileSource(source)!.kdbxFile;
  }

  void edit(KdbxFile file, String url) => file.body.rootGroup
      .getAllEntries()
      .singleWhere((entry) => entry.label == 'Login')
      .setString(KdbxKeyCommon.URL, PlainValue(url));

  String? urlIn(KdbxFile file) => file.body.rootGroup
      .getAllEntries()
      .singleWhere((entry) => entry.label == 'Login')
      .getString(KdbxKeyCommon.URL)
      ?.getText();

  /// Saves an edit, and leaves the file as [interrupted] makes it.
  Future<void> interruptSave(_Damage interrupted) async {
    final bloc = await start();
    final file = await open(bloc, picked());
    edit(file, 'edited');
    damage = interrupted;
    await expectLater(
      bloc.saveFile(file),
      throwsA(isA<PlatformException>()),
    );
    expect(file.isDirty, isTrue);
    damage = null;
  }

  Future<InterruptedSaveException> offered(
    KdbxBloc bloc,
    FileSourceLocal source,
  ) async {
    try {
      await open(bloc, source);
    } on InterruptedSaveException catch (e) {
      return e;
    }
    fail('The copy was not offered.');
  }

  test('the copy only exists while the file is written', () async {
    document.writeAsBytesSync(kdbx4);
    final bloc = await start();
    final file = await open(bloc, picked());
    edit(file, 'edited');
    RecoveryCopy? copy;
    duringWrite = () async => copy = await copies.find(_uri);

    await bloc.saveFile(file);

    expect(copy!.bytes, document.readAsBytesSync());
    expect(await copies.find(_uri), isNull);
    expect(io.Directory('${tempDir.path}/copies').listSync(), isEmpty);
  });

  for (final version in [3, 4]) {
    group('KDBX $version, interrupted', () {
      setUp(() => document.writeAsBytesSync(version == 3 ? kdbx3 : kdbx4));

      for (final (name, damaged) in <(String, _Damage)>[
        ('before the first byte of an emptied file', (_, _) => Uint8List(0)),
        ('in the header', (_, bytes) => bytes.sublist(0, 20)),
        ('with a part of the new file', (_, b) => b.sublist(0, b.length ~/ 2)),
        ('over the old file', (old, b) => _join(b, old, old.length ~/ 2)),
        // After a power failure, blocks can be missing in any order.
        ('with only the end stored', (old, b) => _join(old, b, b.length ~/ 2)),
        ('with zeros in it', (_, bytes) => Uint8List(bytes.length)),
      ]) {
        test('$name, is restored', () async {
          await interruptSave(damaged);

          final bloc = await start();
          final source = picked();
          final interrupted = await offered(bloc, source);
          await bloc.restoreInterruptedSave(interrupted);

          expect(urlIn(await open(bloc, source)), 'edited');
          expect(
            urlIn(
              await KdbxFormat().read(
                document.readAsBytesSync(),
                kdbx3FixtureCredentials(),
              ),
            ),
            'edited',
          );
          expect(await copies.find(_uri), isNull);
        });
      }

      test('is offered again if it was not restored', () async {
        await interruptSave((_, _) => Uint8List(0));
        await offered(await start(), picked());
        await offered(await start(), picked());
        expect(document.lengthSync(), 0);
      });

      test('needs the right password', () async {
        for (final damaged in <_Damage>[
          (_, _) => Uint8List(0),
          (_, bytes) => bytes.sublist(0, bytes.length ~/ 2),
        ]) {
          document.writeAsBytesSync(version == 3 ? kdbx3 : kdbx4);
          await interruptSave(damaged);
          await expectLater(
            open(await start(), picked(), credentials: _otherCredentials()),
            throwsA(isA<KdbxInvalidKeyException>()),
          );
          expect(await copies.find(_uri), isNotNull);
        }
      });

      test('keeps the copy if restoring is interrupted as well', () async {
        await interruptSave((_, _) => Uint8List(0));
        final bloc = await start();
        final interrupted = await offered(bloc, picked());
        damage = (_, bytes) => bytes.sublist(0, 200);
        await expectLater(
          bloc.restoreInterruptedSave(interrupted),
          throwsA(isA<PlatformException>()),
        );
        damage = null;

        final next = await start();
        await next.restoreInterruptedSave(await offered(next, picked()));
        expect(urlIn(await open(await start(), picked())), 'edited');
      });
    });
  }

  group('an intact file', () {
    setUp(() => document.writeAsBytesSync(kdbx4));

    test('with another password is never replaced', () async {
      await interruptSave((_, bytes) => bytes.sublist(0, 200));
      final other = await KdbxFormat().read(kdbx4, kdbx3FixtureCredentials());
      other.credentials = _otherCredentials();
      final newer = await other.save();
      document.writeAsBytesSync(newer);

      // The copy has this password, but the file is newer.
      await expectLater(
        open(await start(), picked()),
        throwsA(isA<KdbxInvalidKeyException>()),
      );
      expect(document.readAsBytesSync(), newer);
      await open(await start(), picked(), credentials: _otherCredentials());
    });

    test('is opened as usual, and the copy is kept until a save', () async {
      await interruptSave((before, _) => before);
      final bloc = await start();
      final file = await open(bloc, picked());
      expect(urlIn(file), isNot('edited'));
      expect(await copies.find(_uri), isNotNull);

      edit(file, 'again');
      await bloc.saveFile(file);
      expect(await copies.find(_uri), isNull);
    });

    test('which has everything needs no copy any more', () async {
      await interruptSave((_, bytes) => bytes);
      expect(await copies.find(_uri), isNotNull);
      expect(urlIn(await open(await start(), picked())), 'edited');
      expect(await copies.find(_uri), isNull);
    });

    test('is not replaced if it was damaged when it was opened', () async {
      await interruptSave((_, _) => Uint8List(0));
      final bloc = await start();
      final interrupted = await offered(bloc, picked());
      document.writeAsBytesSync(kdbx4);
      await expectLater(
        bloc.restoreInterruptedSave(interrupted),
        throwsA(isA<StorageConflictException>()),
      );
      expect(document.readAsBytesSync(), kdbx4);
    });

    test('is saved even if no copy can be kept', () async {
      io.File('${tempDir.path}/copies').writeAsStringSync('not a directory');
      final bloc = await start();
      final file = await open(bloc, picked());
      edit(file, 'edited');
      await bloc.saveFile(file);
      expect(file.isDirty, isFalse);
      expect(urlIn(await open(await start(), picked())), 'edited');
    });
  });

  test('a damaged file without a copy is reported as before', () async {
    document.writeAsBytesSync(kdbx4.sublist(0, kdbx4.length ~/ 2));
    await expectLater(
      open(await start(), picked()),
      throwsA(isNot(isA<InterruptedSaveException>())),
    );
  });

  test('a file AuthPass can replace as a whole has no copy', () async {
    document.writeAsBytesSync(kdbx4);
    final source = FileSourceLocal(
      const LocalFileSystem().file(document.path),
      uuid: 'internal',
    );
    final bloc = await start();
    final file = await open(bloc, source);
    edit(file, 'edited');
    await bloc.saveFile(file);
    expect(io.Directory('${tempDir.path}/copies').existsSync(), isFalse);
  });

  test('macOS bookmark: an emptied file is restored', () async {
    document.writeAsBytesSync(kdbx4);
    messenger.setMockMethodCallHandler(
      _bookmarkChannel,
      (call) async =>
          call.method == 'URLByResolvingBookmarkData' ? document.path : true,
    );
    FileSourceLocal bookmarked() => FileSourceLocal(
      const LocalFileSystem().file(document.path),
      uuid: 'bookmarked',
      macOsSecureBookmark: 'synthetic',
    );
    final bloc = await start();
    final source = bookmarked();
    final file = await open(bloc, source);
    edit(file, 'edited');
    await bloc.saveFile(file);
    final saved = document.readAsBytesSync();
    expect(await copies.find(document.absolute.path), isNull);

    // As if the app was killed after the file was emptied.
    await copies.keep(document.absolute.path, saved);
    document.writeAsBytesSync([]);
    final next = await start();
    await next.restoreInterruptedSave(await offered(next, bookmarked()));
    expect(document.readAsBytesSync(), saved);
    expect(await copies.find(document.absolute.path), isNull);
  }, skip: !io.Platform.isMacOS);
}
