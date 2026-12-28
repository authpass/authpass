import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// Only the fixture needs settings which AuthPass does not offer.
// ignore: implementation_imports
import 'package:kdbx/src/internal/consts.dart' show Cipher;
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_header.dart'
    show Compression, HeaderField, HeaderFields;
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;

import 'util/kdbx3_fixture.dart';
import 'util/kdbx4_upgrade_util.dart';

/// Tells when a file was decrypted.
class _WatchedFormat extends KdbxFormat {
  void Function()? onRead;

  @override
  Future<KdbxFile> read(Uint8List input, Credentials credentials) async {
    final file = await super.read(input, credentials);
    onRead?.call();
    return file;
  }
}

/// This device has the KDBX 3 file open, and another one upgraded it.
void main() {
  late Uint8List original;
  late Uint8List upgraded;

  setUpAll(() async {
    original = await createKdbx3Fixture();
    final converted = await convertToKdbx4(
      KdbxFormat(),
      original,
      kdbx3FixtureCredentials(),
    );
    final other = await KdbxFormat().read(
      converted.bytes,
      kdbx3FixtureCredentials(),
    );
    // Another program can use other settings than AuthPass.
    final kdf = other.header.readKdfParameters;
    KdfField.iterations.write(kdf, 3);
    KdfField.memory.write(kdf, 512 * 1024);
    other.header
      ..writeKdfParameters(kdf)
      ..cipher = Cipher.chaCha20
      ..fields[HeaderFields.CompressionFlags] = HeaderField(
        HeaderFields.CompressionFlags,
        Uint8List(4),
      );
    other.body.rootGroup
        .getAllEntries()
        .singleWhere((entry) => entry.label == 'Other')
        .setString(KdbxKeyCommon.URL, PlainValue('elsewhere'));
    upgraded = await other.save();
    other.dispose();
  });

  var edits = 0;

  /// Each edit is a second later than the one before. A merge cannot tell
  /// which of two edits in the same second is the newer one.
  void edit(UpgradeHarness harness, String url) {
    final entry = harness.entry()
      ..setString(KdbxKeyCommon.URL, PlainValue(url));
    entry.times.lastModificationTime.set(
      DateTime.now().toUtc().add(Duration(seconds: ++edits)),
    );
  }

  /// Storage has KDBX 4 with [urls], and the settings of the other device.
  Future<void> expectStored(UpgradeHarness harness, Set<String> urls) async {
    final stored = await harness.readStored();
    expect(stored.header.version, KdbxVersion.V4);
    final kdf = stored.header.readKdfParameters;
    expect(KdfField.iterations.read(kdf), 3);
    expect(KdfField.memory.read(kdf), 512 * 1024);
    expect(stored.header.cipher, Cipher.chaCha20);
    expect(stored.header.compression, Compression.none);
    expect(stored.body.meta.headerHash.get(), isNull);
    final entries = stored.body.rootGroup.getAllEntries();
    expect(entries, hasLength(2));
    expect(
      entries.map((entry) => entry.getString(KdbxKeyCommon.URL)?.getText()),
      urls,
    );
    // Attachments move from the settings to the header.
    expect(
      entries
          .singleWhere((entry) => entry.label == 'Login')
          .binaryEntries
          .map((binary) => String.fromCharCodes(binary.value.value)),
      ['file a', 'file b'],
    );
  }

  /// The websites in [file], including those in the history.
  Iterable<String?> urlsOf(KdbxFile file) => file.body.rootGroup
      .getAllEntries()
      .expand((entry) => [entry, ...entry.history])
      .map((entry) => entry.getString(KdbxKeyCommon.URL)?.getText());

  /// The open database is KDBX 4 as well and nothing is left to save.
  void expectSaved(UpgradeHarness harness, {KdbxVersion? version}) {
    expect(harness.file.header.version, version ?? KdbxVersion.V4);
    expect(harness.file.isDirty, isFalse);
    expect(harness.opened.kdbxFileContent.content, harness.source.stored);
  }

  test('an edit is added to the upgraded file', () async {
    final harness = await UpgradeHarness.open(original);
    final file = harness.file;
    final credentials = file.credentials;
    harness.source.changeElsewhere(upgraded);

    edit(harness, 'here');
    await harness.bloc.saveFile(file);

    await expectStored(harness, {'here', 'elsewhere'});
    expectSaved(harness);
    expect(harness.file, same(file));
    // Quick unlock keeps these.
    expect(file.credentials, same(credentials));
    // AutoFill has no copy of a KDBX 3 file, and now gets one it can open.
    expect(
      harness.mirror.opened.single.body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
      ),
      {'here', 'elsewhere'},
    );
  });

  test('further saves stay on KDBX 4', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.changeElsewhere(upgraded);
    for (final url in ['first', 'second', 'third']) {
      edit(harness, url);
      await harness.bloc.saveFile(harness.file);
      await expectStored(harness, {url, 'elsewhere'});
      expectSaved(harness);
    }
    expect(harness.source.written, hasLength(3));
    expect(harness.mirror.opened, hasLength(3));
  });

  for (final conflict in [true, false]) {
    test('stays usable if the merged file cannot be written '
        '(another conflict: $conflict)', () async {
      final harness = await UpgradeHarness.open(original);
      var attempts = 0;
      harness.source
        ..changeElsewhere(upgraded)
        ..conflictOnWrite = conflict
        // The first write is refused before this. Only the merged file gets
        // here.
        ..duringWrite = () {
          attempts++;
          throw StateError('offline');
        };
      edit(harness, 'here');
      await expectLater(
        harness.bloc.saveFile(harness.file),
        conflict ? throwsA(isA<StorageConflictException>()) : throwsStateError,
      );
      expect(attempts, conflict ? 0 : 1);
      expect(harness.source.written, isEmpty);
      expect(harness.source.stored, upgraded);
      expect(harness.file.isDirty, isTrue);
      // The open database already has both edits.
      expect(urlsOf(harness.file), containsAll(['here', 'elsewhere']));
      // AutoFill must not get a file which is not stored.
      expect(harness.opened.kdbxFileContent.content, original);
      expect(harness.mirror.opened, isEmpty);

      edit(harness, 'later');
      harness.source
        ..conflictOnWrite = false
        ..duringWrite = null;
      await harness.bloc.saveFile(harness.file);
      await expectStored(harness, {'later', 'elsewhere'});
      expectSaved(harness);
      expect(harness.mirror.opened, hasLength(1));
    });
  }

  test('stays usable if the response of the merged file is lost', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source
      ..changeElsewhere(upgraded)
      ..loseResponse = true;
    edit(harness, 'here');
    await expectLater(harness.bloc.saveFile(harness.file), throwsStateError);
    expect(harness.file.isDirty, isTrue);
    await expectStored(harness, {'here', 'elsewhere'});

    harness.source.loseResponse = false;
    edit(harness, 'later');
    await harness.bloc.saveFile(harness.file);
    await expectStored(harness, {'later', 'elsewhere'});
    expectSaved(harness);
  });

  test('a password change is saved as KDBX 4', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.changeElsewhere(upgraded);
    final changed = Credentials(ProtectedValue.fromString('changed'));
    await harness.bloc.saveFile(harness.file, updateCredentials: changed);
    expectSaved(harness);
    final stored = await KdbxFormat().read(harness.source.stored, changed);
    expect(stored.header.version, KdbxVersion.V4);
    expect(KdfField.iterations.read(stored.header.readKdfParameters), 3);
    expect(urlsOf(stored), contains('elsewhere'));
  });

  for (final knowsRevisions in [true, false]) {
    test('an upgrade whose response was lost stays '
        '(revisions: $knowsRevisions)', () async {
      final harness = await UpgradeHarness.create(
        UpgradeFileSource(original)..knowsRevisions = knowsRevisions,
      );
      await harness.bloc
          .openFile(harness.source, kdbx3FixtureCredentials())
          .last;
      final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
      harness.source.loseResponse = true;
      await expectLater(
        harness.bloc.upgradeToKdbx4(plan),
        throwsA(isA<Kdbx4UpgradeException>()),
      );
      harness.source.loseResponse = false;
      expect((await harness.readStored()).header.version, KdbxVersion.V4);

      edit(harness, 'here');
      await harness.bloc.saveFile(harness.file);
      final stored = await harness.readStored();
      expect(stored.header.version, KdbxVersion.V4);
      expect(
        stored.body.rootGroup.getAllEntries().map(
          (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
        ),
        contains('here'),
      );
      expectSaved(harness);
    });
  }

  test('a save which waited for an upgrade with a lost response', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.knowsRevisions = false;
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    late final Future<void> save;
    harness.source
      ..loseResponse = true
      ..duringWrite = () {
        harness.source.duringWrite = null;
        edit(harness, 'here');
        save = harness.bloc.saveFile(harness.file);
      };
    await expectLater(
      harness.bloc.upgradeToKdbx4(plan),
      throwsA(isA<Kdbx4UpgradeException>()),
    );
    harness.source.loseResponse = false;
    await save;
    final stored = await harness.readStored();
    expect(stored.header.version, KdbxVersion.V4);
    expect(urlsOf(stored), contains('here'));
    expect(harness.source.written, hasLength(2));
    expectSaved(harness);
  });

  test('an upgrade refused because the file changed elsewhere', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.knowsRevisions = false;
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    harness.source.changeElsewhere(upgraded);
    await expectLater(
      harness.bloc.upgradeToKdbx4(plan),
      throwsA(isA<Kdbx4UpgradeException>()),
    );
    edit(harness, 'here');
    await harness.bloc.saveFile(harness.file);
    await expectStored(harness, {'here', 'elsewhere'});
    expectSaved(harness);
  });

  test('an edit while the file is downloaded for the upgrade', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source
      ..knowsRevisions = false
      ..changeElsewhere(upgraded)
      ..loadGate = Completer<void>();
    final prepared = expectLater(
      harness.bloc.prepareKdbx4Upgrade(harness.file),
      throwsA(isA<Kdbx4UpgradeException>()),
    );
    edit(harness, 'here');
    harness.source.loadGate!.complete();
    await prepared;
    await harness.bloc.saveFile(harness.file);
    await expectStored(harness, {'here', 'elsewhere'});
    expectSaved(harness);
  });

  test('a background refresh with an unsaved edit', () async {
    final harness = await UpgradeHarness.create(
      UpgradeFileSource(upgraded, cached: original)
        ..loadGate = Completer<void>(),
    );
    final open = StreamIterator(
      harness.bloc.openFile(harness.source, kdbx3FixtureCredentials()),
    );
    expect(await open.moveNext(), isTrue);
    expect(harness.file.header.version, lessThan(KdbxVersion.V4));
    edit(harness, 'here');
    harness.source.loadGate!.complete();
    expect(await open.moveNext(), isTrue);
    expect(await open.moveNext(), isFalse);
    expect(harness.file.isDirty, isTrue);
    expect(harness.source.written, isEmpty);

    // The new revision is known, so this does not notice a conflict.
    await harness.bloc.saveFile(harness.file);
    await expectStored(harness, {'here', 'elsewhere'});
    expectSaved(harness);
    expect(harness.mirror.opened, hasLength(1));
  });

  test('a reload with an unsaved edit', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.changeElsewhere(upgraded);
    edit(harness, 'here');
    expect(
      await harness.bloc.reload(harness.opened).last,
      ReloadStatus.merged,
    );
    await harness.bloc.saveFile(harness.file);
    await expectStored(harness, {'here', 'elsewhere'});
    expectSaved(harness);
  });

  test('a reload without edits gives AutoFill a copy', () async {
    final harness = await UpgradeHarness.open(original);
    final file = harness.file;
    final entry = harness.entry();
    harness.source.changeElsewhere(upgraded);
    expect(
      await harness.bloc.reload(harness.opened).last,
      ReloadStatus.merged,
    );
    expect(harness.source.written, isEmpty);
    expectSaved(harness);
    expect(urlsOf(harness.mirror.opened.single), contains('elsewhere'));
    // The same objects stay open, for the screens which show them.
    expect(harness.file, same(file));
    expect(harness.entry(), same(entry));

    edit(harness, 'here');
    await harness.bloc.saveFile(file);
    await expectStored(harness, {'here', 'elsewhere'});
    expectSaved(harness);
  });

  for (final read in [1, 2]) {
    test('an edit while a reload decrypts the file (read $read)', () async {
      final format = _WatchedFormat();
      final harness = await UpgradeHarness.open(original, format: format);
      harness.source.changeElsewhere(upgraded);
      var reads = 0;
      format.onRead = () {
        if (++reads == read) {
          edit(harness, 'here');
        }
      };
      expect(
        await harness.bloc.reload(harness.opened).last,
        ReloadStatus.merged,
      );
      format.onRead = null;
      expect(reads, greaterThanOrEqualTo(read));
      expect(harness.file.isDirty, isTrue);
      expect(harness.mirror.opened, isEmpty);
      await harness.bloc.saveFile(harness.file);
      await expectStored(harness, {'here', 'elsewhere'});
      expectSaved(harness);
    });
  }

  /// Changes [bytes] without the app.
  Future<Uint8List> changed(
    Uint8List bytes,
    void Function(KdbxFile file) change,
  ) async {
    final file = await KdbxFormat().read(bytes, kdbx3FixtureCredentials());
    change(file);
    final ret = await file.save();
    file.dispose();
    return ret;
  }

  KdbxEntry other(KdbxFile file) => file.body.rootGroup
      .getAllEntries()
      .singleWhere((entry) => entry.label == 'Other');

  /// The other device upgraded an old copy, which does not have these.
  final onlyHere = <String, void Function(KdbxFile file)>{
    'entry': (file) {
      final root = file.body.rootGroup;
      root.addEntry(
        KdbxEntry.create(file, root)
          ..setString(KdbxKeyCommon.URL, PlainValue('only here')),
      );
    },
    'edit': (file) => file.body.rootGroup
        .getAllEntries()
        .singleWhere((entry) => entry.label == 'Login')
        .setString(KdbxKeyCommon.URL, PlainValue('only here')),
    'move': (file) {
      final entry = other(file);
      file.move(entry, file.body.rootGroup.groups.first);
      entry.times.locationChanged.set(DateTime.utc(2030));
    },
    'setting': (file) {
      file.body.meta.databaseName.set('Only here');
      file.body.meta.databaseNameChanged.set(DateTime.utc(2030));
    },
    'custom data': (file) => file.body.meta.customData['only'] = 'here',
    'icon': (file) => file.body.meta.addCustomIcon(
      KdbxCustomIcon(uuid: KdbxUuid.random(), data: Uint8List(4)),
    ),
  };
  for (final MapEntry(key: name, value: change) in onlyHere.entries) {
    test('a reload keeps what only the open file has ($name)', () async {
      final harness = await UpgradeHarness.open(
        await changed(original, change),
      );
      final iconsBefore = harness.file.body.meta.customIcons.length;
      final converted = await convertToKdbx4(
        KdbxFormat(),
        original,
        kdbx3FixtureCredentials(),
      );
      harness.source.changeElsewhere(
        await changed(
          converted.bytes,
          // So that only the change here is left to save.
          (file) => file.body.meta.settingsChanged.set(
            harness.file.body.meta.settingsChanged.get(),
          ),
        ),
      );
      expect(
        await harness.bloc.reload(harness.opened).last,
        ReloadStatus.merged,
      );
      // So that it is not lost when the database is closed.
      expect(harness.file.isDirty, isTrue);
      await harness.bloc.saveFile(harness.file);
      final stored = await harness.readStored();
      // The date of the custom data needs KDBX 4.1.
      final version = name == 'custom data' ? KdbxVersion.V4_1 : KdbxVersion.V4;
      expect(stored.header.version, version);
      switch (name) {
        case 'move':
          expect(other(stored).parent!.name.get(), 'Group');
        case 'setting':
          expect(stored.body.meta.databaseName.get(), 'Only here');
        case 'custom data':
          expect(stored.body.meta.customData['only'], 'here');
        case 'icon':
          expect(stored.body.meta.customIcons, hasLength(iconsBefore));
        default:
          expect(urlsOf(stored), contains('only here'));
      }
      expectSaved(harness, version: version);
      expect(harness.mirror.opened, hasLength(1));
    });
  }

  test('a reload follows an edit here and a deletion elsewhere', () async {
    // Both were stored before the other device upgraded the file.
    final harness = await UpgradeHarness.open(original);
    edit(harness, 'here');
    await harness.bloc.saveFile(harness.file);
    final converted = await convertToKdbx4(
      KdbxFormat(),
      harness.source.stored,
      kdbx3FixtureCredentials(),
    );
    harness.source.changeElsewhere(
      await changed(converted.bytes, (file) {
        final entry = other(file);
        file.deletePermanently(entry);
        file.body.deletedObjects
            .singleWhere((record) => record.uuid == entry.uuid)
            .deletionTime
            .set(DateTime.utc(2030));
      }),
    );
    await harness.bloc.reload(harness.opened).last;
    expect(urlsOf(harness.file), contains('here'));
    expect(harness.file.body.rootGroup.getAllEntries(), hasLength(1));
    expectSaved(harness);
    expect(harness.mirror.opened, hasLength(1));
  });

  test('a login which could not be added does not block an upgrade', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.failWrite = true;
    expect(
      await harness.bloc.addSavedEntry(
        harness.file,
        (entry) => entry.setString(KdbxKeyCommon.TITLE, PlainValue('New')),
      ),
      isFalse,
    );
    harness.source.failWrite = false;
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    await harness.bloc.upgradeToKdbx4(plan);
    expect((await harness.readStored()).header.version, KdbxVersion.V4);
    expectSaved(harness);
  });

  test('a reload takes over a setting without a date', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.changeElsewhere(
      await changed(
        upgraded,
        (file) => file.body.meta.historyMaxItems.set(3),
      ),
    );
    await harness.bloc.reload(harness.opened).last;
    expect(harness.file.body.meta.historyMaxItems.get(), 3);
    expectSaved(harness);
    expect(harness.mirror.opened, hasLength(1));
  });

  for (final unsaved in [true, false]) {
    test('a reload also renames the recent file '
        '(unsaved edit: $unsaved)', () async {
      final harness = await UpgradeHarness.open(original);
      final appData = harness.bloc.appDataBloc as FakeAppDataBloc;
      await appData.update(
        (b, _) => b.previousFiles.add(harness.opened.openedFile),
      );
      if (unsaved) {
        edit(harness, 'here');
      }
      harness.source.changeElsewhere(
        await changed(upgraded, (file) {
          file.body.meta.databaseName.set('Renamed');
          file.body.meta.databaseNameChanged.set(DateTime.utc(2030));
        }),
      );
      await harness.bloc.reload(harness.opened).last;
      expect(harness.file.isDirty, unsaved);
      expect(harness.opened.openedFile.name, 'Renamed');
      expect(appData.appData.previousFiles.single.name, 'Renamed');
    });
  }

  test('a reload never overwrites another database', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.knowsRevisions = false;
    final another = await convertToKdbx4(
      KdbxFormat(),
      await createKdbx3Fixture(),
      kdbx3FixtureCredentials(),
    );
    harness.source.changeElsewhere(another.bytes);
    await expectLater(
      harness.bloc.reload(harness.opened).last,
      throwsA(anything),
    );
    edit(harness, 'here');
    await expectLater(
      harness.bloc.saveFile(harness.file),
      throwsA(anything),
    );
    expect(harness.source.written, isEmpty);
    expect(harness.source.stored, another.bytes);
  });

  test('a reload during an upgrade with a lost response', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.knowsRevisions = false;
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    final gate = harness.source.loadGate = Completer<void>();
    // Downloads the old file, but only gets it after the upgrade.
    final reload = harness.bloc.reload(harness.opened).last;
    await pumpEventQueue();
    harness.source
      ..loadGate = null
      ..loseResponse = true;
    await expectLater(
      harness.bloc.upgradeToKdbx4(plan),
      throwsA(isA<Kdbx4UpgradeException>()),
    );
    harness.source.loseResponse = false;
    gate.complete();
    expect(await reload, ReloadStatus.didNotChange);

    edit(harness, 'here');
    await harness.bloc.saveFile(harness.file);
    final stored = await harness.readStored();
    expect(stored.header.version, KdbxVersion.V4);
    expect(urlsOf(stored), contains('here'));
    expectSaved(harness);
  });

  for (final here in [true, false]) {
    test('a repair of duplicate entries (here: $here)', () async {
      Future<Uint8List> withDuplicate(Uint8List bytes) async {
        final file = await KdbxFormat().read(bytes, kdbx3FixtureCredentials());
        final root = file.body.rootGroup;
        final duplicate = KdbxEntry.create(file, root)
          ..setString(KdbxKeyCommon.TITLE, PlainValue('Other'));
        root.addEntry(duplicate);
        duplicate.forceSetUuid(
          root.entries.firstWhere((entry) => entry.label == 'Other').uuid,
        );
        return file.save();
      }

      final harness = await UpgradeHarness.create(
        UpgradeFileSource(
          here ? upgraded : await withDuplicate(upgraded),
          cached: here ? await withDuplicate(original) : original,
        )..loadGate = Completer<void>(),
      );
      final open = StreamIterator(
        harness.bloc.openFile(harness.source, kdbx3FixtureCredentials()),
      );
      expect(await open.moveNext(), isTrue);
      edit(harness, 'here');
      harness.source.loadGate!.complete();
      expect(await open.moveNext(), isFalse);

      expect(
        await harness.bloc.repairDuplicateUuidEntries(harness.file),
        hasLength(1),
      );
      final stored = await harness.readStored();
      expect(stored.header.version, KdbxVersion.V4);
      expect(KdfField.iterations.read(stored.header.readKdfParameters), 3);
      expect(stored.duplicateUuidsOnOpen, isEmpty);
      // The newer copy of the duplicate can move the other to its history.
      expect(urlsOf(stored), containsAll(['here', 'elsewhere']));
      expectSaved(harness);
    });
  }

  test('a KDBX 3 file elsewhere does not upgrade this one', () async {
    final harness = await UpgradeHarness.open(original);
    final other = await KdbxFormat().read(original, kdbx3FixtureCredentials());
    harness.source.changeElsewhere(await other.save());
    edit(harness, 'here');
    await harness.bloc.saveFile(harness.file);
    final stored = await harness.readStored();
    expect(stored.header.version, lessThan(KdbxVersion.V4));
  });
}
