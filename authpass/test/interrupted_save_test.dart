import 'dart:io' as io;

import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx/unfinished_save.dart';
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
    addTearDown(() => FileSourceLocal.recoveryCopies = RecoveryCopies());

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

  /// The names of the stored copies.
  List<String> kept() {
    final directory = io.Directory('${tempDir.path}/copies');
    return [
      if (directory.existsSync()) ...[
        for (final file in directory.listSync()) ...[
          file.uri.pathSegments.last,
        ],
      ],
    ];
  }

  /// What another app stores with the same password.
  Future<Uint8List> savedElsewhere() async {
    final other = await KdbxFormat().read(kdbx4, kdbx3FixtureCredentials());
    edit(other, 'newer');
    return other.save();
  }

  Matcher throwsButOffersNothing() =>
      throwsA(isNot(isA<InterruptedSaveException>()));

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
    duringWrite = () async => copy = await copies.find(_uri, Uint8List(0));

    await bloc.saveFile(file);

    expect(copy!.bytes, document.readAsBytesSync());
    expect(copy!.previous, kdbx4);
    expect(kept(), isEmpty);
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
          expect(kept(), isEmpty);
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
          (_, bytes) => Uint8List(bytes.length),
        ]) {
          document.writeAsBytesSync(version == 3 ? kdbx3 : kdbx4);
          await interruptSave(damaged);
          await expectLater(
            open(await start(), picked(), credentials: _otherCredentials()),
            throwsA(isA<KdbxInvalidKeyException>()),
          );
          expect(kept(), hasLength(1));
          io.Directory('${tempDir.path}/copies').deleteSync(recursive: true);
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

    test('is opened as usual, and the copy survives a save', () async {
      await interruptSave((before, _) => before);
      final bloc = await start();
      final file = await open(bloc, picked());
      expect(urlIn(file), isNot('edited'));
      expect(kept(), hasLength(1));

      // Creating a passkey for the browser saves without asking anything.
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      await bloc.saveFile(file);
      expect(kept(), hasLength(1));

      final next = await start();
      final source = picked();
      final reopened = await open(next, source);
      final (_, copy) = next.takeUnfinishedSave()!;
      await next.restoreUnfinishedSave(source, copy);
      expect(urlIn(reopened), 'edited');
      expect(
        reopened.body.rootGroup.getAllEntries().map((e) => e.uuid),
        contains(entry.uuid),
      );
      expect(kept(), isEmpty);
    });

    test('from the cache does not remove the copy of a damaged one', () async {
      await interruptSave((_, bytes) => bytes);
      final source = picked();
      await source.contentPreCache();
      final bytes = document.readAsBytesSync();
      // Another save of the same changes, which was interrupted.
      final same = await KdbxFormat().read(bytes, kdbx3FixtureCredentials());
      await copies.keep(_uri, await same.save(), previous: bytes);
      document.writeAsBytesSync(bytes.sublist(0, 200));
      // Only until it is open. Then it is loaded again, which fails.
      await (await start()).openFile(source, kdbx3FixtureCredentials()).first;
      expect(kept(), hasLength(1));
    });

    test('which has everything needs no copy any more', () async {
      await interruptSave((_, bytes) => bytes);
      expect(kept(), hasLength(1));
      expect(urlIn(await open(await start(), picked())), 'edited');
      expect(kept(), isEmpty);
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

  group('an old copy of a save which stored nothing', () {
    setUp(() async {
      document.writeAsBytesSync(kdbx4);
      await interruptSave((before, _) => before);
    });

    for (final (name, damaged) in <(String, Uint8List Function(Uint8List))>[
      ('partly synced', (newer) => newer.sublist(0, newer.length - 100)),
      ('synced over the old file', (n) => _join(n, kdbx4, n.length ~/ 2)),
      (
        'changed somewhere',
        (newer) => Uint8List.fromList(newer)..[newer.length ~/ 2] ^= 0xff,
      ),
    ]) {
      test('is not offered for a newer file, $name', () async {
        final stored = damaged(await savedElsewhere());
        document.writeAsBytesSync(stored);
        await expectLater(
          open(await start(), picked()),
          throwsButOffersNothing(),
        );
        expect(document.readAsBytesSync(), stored);
      });
    }

    test('is not offered for a file emptied after it was opened', () async {
      await open(await start(), picked());
      document.writeAsBytesSync([]);
      await expectLater(
        open(await start(), picked()),
        throwsButOffersNothing(),
      );
      expect(kept(), hasLength(1));
    });

    test('is still there if the next save fails as well', () async {
      final bloc = await start();
      final file = await open(bloc, picked());
      edit(file, 'again');
      damage = (_, bytes) => bytes.sublist(0, 200);
      await expectLater(
        bloc.saveFile(file),
        throwsA(isA<PlatformException>()),
      );
      damage = null;
      expect(kept(), hasLength(2));

      final next = await start();
      await next.restoreInterruptedSave(await offered(next, picked()));
      // Nobody was asked about the first one yet.
      expect(kept(), hasLength(1));
      final last = await start();
      final source = picked();
      expect(urlIn(await open(last, source)), 'again');
      final (_, copy) = last.takeUnfinishedSave()!;
      await last.restoreUnfinishedSave(source, copy);
      expect(kept(), isEmpty);
    });
  });

  for (final (version, before) in [(3, () => kdbx3), (4, () => kdbx4)]) {
    group('KDBX $version, a save which changed nothing', () {
      setUp(() async {
        document.writeAsBytesSync(before());
        await interruptSave((old, _) => old);
      });

      test('is offered once the old file is open, and restored', () async {
        final bloc = await start();
        final source = picked();
        final file = await open(bloc, source);
        expect(urlIn(file), isNot('edited'));

        final (offeredFor, copy) = bloc.takeUnfinishedSave()!;
        expect(offeredFor, source);
        expect(bloc.takeUnfinishedSave(), isNull);
        expect(copy.lastChangeInFile, lastChangeIn(file));
        // The file picker does not tell.
        expect(copy.fileSavedAt, isNull);
        final old = await KdbxFormat().read(
          before(),
          kdbx3FixtureCredentials(),
        );
        addTearDown(old.dispose);
        await bloc.restoreUnfinishedSave(source, copy);

        // What it said is what it did.
        for (final changes in [
          copy.changes!,
          KdbxComparison.of(old, file),
        ]) {
          expect(changes.length, 1);
          final change = changes.objects.single;
          expect(change.kind, DifferenceKind.changed);
          expect(change.label, 'Login');
          expect(change.values.single.name, 'URL');
          expect(change.values.single.before, isNull);
          expect(change.values.single.after?.getText(), 'edited');
        }

        expect(urlIn(file), 'edited');
        expect(file.isDirty, isFalse);
        expect(kept(), isEmpty);
        final next = await start();
        expect(urlIn(await open(next, picked())), 'edited');
        expect(next.takeUnfinishedSave(), isNull);
      });

      test('keeps what was edited and saved before the answer', () async {
        final bloc = await start();
        final source = picked();
        final file = await open(bloc, source);
        final (_, copy) = bloc.takeUnfinishedSave()!;
        KdbxEntry added(KdbxFile file) => file.body.rootGroup
            .getAllEntries()
            .singleWhere((entry) => entry.label == 'Added');
        final entry = KdbxEntry.create(file, file.body.rootGroup);
        file.body.rootGroup.addEntry(entry);
        entry.setString(KdbxKeyCommon.TITLE, PlainValue('Added'));
        await bloc.saveFile(file);

        await bloc.restoreUnfinishedSave(source, copy);

        final stored = await open(await start(), picked());
        expect(urlIn(stored), 'edited');
        expect(added(stored), isNotNull);
      });

      test('is offered again if restoring it fails', () async {
        final bloc = await start();
        final source = picked();
        final file = await open(bloc, source);
        final (_, copy) = bloc.takeUnfinishedSave()!;
        damage = (old, _) => old;
        await expectLater(
          bloc.restoreUnfinishedSave(source, copy),
          throwsA(isA<PlatformException>()),
        );
        damage = null;
        // The open file has the changes, so there is nothing to decline any
        // more. It can be saved again right away, or after a restart.
        expect(bloc.takeUnfinishedSave(), isNull);
        expect(urlIn(file), 'edited');
        expect(file.isDirty, isTrue);

        final next = await start();
        await open(next, picked());
        final (again, last) = next.takeUnfinishedSave()!;
        await next.restoreUnfinishedSave(again, last);
        expect(urlIn(await open(await start(), picked())), 'edited');
      });

      test('is removed once its changes are saved later', () async {
        final bloc = await start();
        final source = picked();
        final file = await open(bloc, source);
        final (_, save) = bloc.takeUnfinishedSave()!;
        damage = (old, _) => old;
        await expectLater(
          bloc.restoreUnfinishedSave(source, save),
          throwsA(isA<PlatformException>()),
        );
        damage = null;
        expect(kept(), isNotEmpty);

        // Afterwards, nothing could read the copy any more.
        final changed = Credentials(ProtectedValue.fromString('changed'));
        await bloc.saveFile(file, updateCredentials: changed);
        expect(kept(), isEmpty);
        final next = await start();
        final stored = await open(next, picked(), credentials: changed);
        expect(urlIn(stored), 'edited');
        expect(next.takeUnfinishedSave(), isNull);
      });

      test('stays if its changes were merged, but never saved', () async {
        final bloc = await start();
        final source = picked();
        final file = await open(bloc, source);
        final (_, save) = bloc.takeUnfinishedSave()!;
        damage = (old, _) => old;
        await expectLater(
          bloc.restoreUnfinishedSave(source, save),
          throwsA(isA<PlatformException>()),
        );
        damage = null;
        await bloc.close(file);

        // The same app opens the file again, and saves it.
        final again = await open(bloc, source);
        expect(urlIn(again), isNot('edited'));
        await bloc.saveFile(again);
        expect(kept(), isNotEmpty);
        expect(bloc.takeUnfinishedSave(), isNotNull);
      });

      test('is asked about again if its changes cannot be added', () async {
        final bloc = await start();
        final source = picked();
        final file = await open(bloc, source);
        final (_, save) = bloc.takeUnfinishedSave()!;
        final broken = UnfinishedSave(
          RecoveryCopy(
            Uint8List(10),
            previous: save.copy.previous,
            savedAt: save.copy.savedAt,
          ),
        );
        await expectLater(
          bloc.restoreUnfinishedSave(source, broken),
          throwsA(anything),
        );
        expect(file.isDirty, isFalse);
        expect(bloc.takeUnfinishedSave(), (source, broken));
      });

      test('is offered until the file is saved without it', () async {
        final source = picked();
        for (var i = 0; i < 2; i++) {
          final bloc = await start();
          await open(bloc, source);
          final (_, copy) = bloc.takeUnfinishedSave()!;
          bloc.declineUnfinishedSave(source, copy);
          expect(kept(), hasLength(1));
        }
        final bloc = await start();
        final file = await open(bloc, source);
        final (_, copy) = bloc.takeUnfinishedSave()!;
        bloc.declineUnfinishedSave(source, copy);
        edit(file, 'again');
        damage = (old, _) => old;
        await expectLater(
          bloc.saveFile(file),
          throwsA(isA<PlatformException>()),
        );
        damage = null;
        expect(kept(), hasLength(2));
        await bloc.saveFile(file);
        expect(kept(), isEmpty);
        final next = await start();
        await open(next, picked());
        expect(next.takeUnfinishedSave(), isNull);
      });
    });
  }

  group('an unfinished save', () {
    setUp(() => document.writeAsBytesSync(kdbx4));

    test('is offered if only the space for it was reserved', () async {
      await interruptSave((old, bytes) {
        // The old version in the history makes it longer.
        expect(bytes.length, greaterThan(old.length));
        return Uint8List(bytes.length)..setAll(0, old);
      });
      final bloc = await start();
      await open(bloc, picked());
      final (source, copy) = bloc.takeUnfinishedSave()!;
      await bloc.restoreUnfinishedSave(source, copy);
      expect(urlIn(await open(await start(), picked())), 'edited');
    });

    test('is not offered if the file has all of it', () async {
      final longer = await KdbxFormat().read(kdbx4, kdbx3FixtureCredentials());
      edit(longer, 'x' * 5000);
      document.writeAsBytesSync(await longer.save());
      // Only the rest of the old file was not cut off.
      await interruptSave((old, bytes) => _join(bytes, old, bytes.length));
      final bloc = await start();
      expect(urlIn(await open(bloc, picked())), 'edited');
      expect(bloc.takeUnfinishedSave(), isNull);
    });

    test('does not replace what was changed elsewhere since then', () async {
      await interruptSave((old, _) => old);
      final other = await KdbxFormat().read(kdbx4, kdbx3FixtureCredentials());
      edit(other, 'newer');
      other.body.rootGroup
          .getAllEntries()
          .singleWhere((entry) => entry.label == 'Login')
          .times
          .lastModificationTime
          .set(DateTime.now().toUtc().add(const Duration(minutes: 1)));
      document.writeAsBytesSync(await other.save());

      final bloc = await start();
      final source = picked();
      expect(urlIn(await open(bloc, source)), 'newer');
      if (bloc.takeUnfinishedSave() case (_, final copy)?) {
        await bloc.restoreUnfinishedSave(source, copy);
      }
      expect(urlIn(await open(await start(), picked())), 'newer');
      expect(kept(), isEmpty);
    });

    test('is offered if another app saved the file since then', () async {
      await interruptSave((old, _) => old);
      final other = await KdbxFormat().read(kdbx4, kdbx3FixtureCredentials());
      final entry = KdbxEntry.create(other, other.body.rootGroup);
      other.body.rootGroup.addEntry(entry);
      document.writeAsBytesSync(await other.save());

      final bloc = await start();
      final source = picked();
      final file = await open(bloc, source);
      final (_, copy) = bloc.takeUnfinishedSave()!;
      await bloc.restoreUnfinishedSave(source, copy);
      expect(urlIn(file), 'edited');
      expect(
        file.body.rootGroup.getAllEntries().map((e) => e.uuid),
        contains(entry.uuid),
      );
    });

    test('is forgotten when the file is closed', () async {
      await interruptSave((old, _) => old);
      final bloc = await start();
      final source = picked();
      await open(bloc, source);
      final (_, copy) = bloc.takeUnfinishedSave()!;
      bloc.returnUnfinishedSave(source, copy);
      await bloc.closeAllFiles(clearQuickUnlock: false);
      expect(bloc.takeUnfinishedSave(), isNull);
      bloc.returnUnfinishedSave(source, copy);
      expect(bloc.takeUnfinishedSave(), isNull);
      await open(bloc, source);
      expect(bloc.takeUnfinishedSave(), isNotNull);
    });

    test('of a new password is offered to who enters that one', () async {
      final bloc = await start();
      final file = await open(bloc, picked());
      damage = (old, _) => old;
      await expectLater(
        bloc.saveFile(file, updateCredentials: _otherCredentials()),
        throwsA(isA<PlatformException>()),
      );
      damage = null;

      final old = await start();
      await open(old, picked());
      expect(old.takeUnfinishedSave(), isNull);
      await expectLater(
        open(
          await start(),
          picked(),
          credentials: Credentials(ProtectedValue.fromString('wrong')),
        ),
        throwsA(isA<KdbxInvalidKeyException>()),
      );

      final next = await start();
      final interrupted = await next
          .openFile(picked(), _otherCredentials())
          .drain<void>()
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(
        interrupted,
        isA<InterruptedSaveException>().having(
          (e) => e.storedNothing,
          'storedNothing',
          isTrue,
        ),
      );
      await next.restoreInterruptedSave(
        interrupted! as InterruptedSaveException,
      );
      await open(await start(), picked(), credentials: _otherCredentials());
    });
  });

  test('a file which was repaired after it was cached is opened', () async {
    document.writeAsBytesSync(kdbx4);
    await interruptSave((_, bytes) => bytes.sublist(0, bytes.length ~/ 2));
    final source = picked();
    await source.contentPreCache();
    document.writeAsBytesSync(await savedElsewhere());
    expect(urlIn(await open(await start(), source)), 'newer');
  });

  test('a changed password is needed to restore', () async {
    document.writeAsBytesSync(kdbx4);
    final bloc = await start();
    final file = await open(bloc, picked());
    damage = (old, bytes) => _join(old, bytes, bytes.length ~/ 2);
    await expectLater(
      bloc.saveFile(file, updateCredentials: _otherCredentials()),
      throwsA(isA<PlatformException>()),
    );
    damage = null;

    await expectLater(
      open(await start(), picked()),
      throwsA(isA<KdbxInvalidKeyException>()),
    );
    await expectLater(
      open(await start(), picked(), credentials: _otherCredentials()),
      throwsA(isA<InterruptedSaveException>()),
    );
  });

  test('a copy with an empty password and a key file is offered', () async {
    final keyFile = Uint8List.fromList([1, 2, 3]);
    final file = await KdbxFormat().read(kdbx4, kdbx3FixtureCredentials());
    file.credentials = Credentials.composite(
      ProtectedValue.fromString(''),
      keyFile,
    );
    final bytes = await file.save();
    await copies.keep(_uri, bytes, previous: kdbx4);
    document.writeAsBytesSync(bytes.sublist(0, 20));
    await expectLater(
      (await start())
          .openFileWithPassword(picked(), password: '', keyFile: keyFile)
          .drain<void>(),
      throwsA(isA<InterruptedSaveException>()),
    );
  });

  test('a damaged file is recognized under another uri', () async {
    document.writeAsBytesSync(kdbx4);
    await interruptSave((old, bytes) => _join(bytes, old, old.length ~/ 2));
    final other = FileSourceLocal(
      const LocalFileSystem().file(document.path),
      uuid: 'other',
      filePickerIdentifier: '$_uri/other',
    );
    final bloc = await start();
    await bloc.restoreInterruptedSave(await offered(bloc, other));
    expect(urlIn(await open(bloc, other)), 'edited');
    expect(kept(), isEmpty);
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
    expect(kept(), isEmpty);

    // As if the app was killed after the file was emptied.
    await copies.keep(document.absolute.path, saved, previous: kdbx4);
    document.writeAsBytesSync([]);
    final next = await start();
    await next.restoreInterruptedSave(await offered(next, bookmarked()));
    expect(document.readAsBytesSync(), saved);
    expect(kept(), isEmpty);
  }, skip: !io.Platform.isMacOS);

  test('macOS bookmark: the copy belongs to the resolved file', () async {
    final moved = io.File('${tempDir.path}/moved.kdbx')
      ..writeAsBytesSync(kdbx4);
    messenger.setMockMethodCallHandler(
      _bookmarkChannel,
      (call) async =>
          call.method == 'URLByResolvingBookmarkData' ? moved.path : true,
    );
    final source = FileSourceLocal(
      const LocalFileSystem().file(document.path),
      uuid: 'bookmarked',
      macOsSecureBookmark: 'synthetic',
    );
    await copies.keep(moved.absolute.path, kdbx4, previous: kdbx4);
    expect(await source.findRecoveryCopy(Uint8List(0)), isNotNull);
    final savedAt = DateTime(2020, 1, 2, 3, 4, 5);
    moved.setLastModifiedSync(savedAt);
    expect(await source.lastSavedAt(), savedAt);
    moved.deleteSync();
    expect(await source.lastSavedAt(), isNull);
  }, skip: !io.Platform.isMacOS);
}
