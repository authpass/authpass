import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:xml/xml.dart';

import 'util/kdbx3_fixture.dart';
import 'util/kdbx4_upgrade_util.dart';

/// Loses an entry while upgrading.
class _LossyFormat extends KdbxFormat {
  @override
  Future<T> save<T>(KdbxFile file, FileSaveCallback<T> saveBytes) {
    if (file.header.version >= KdbxVersion.V4) {
      file.deletePermanently(file.body.rootGroup.getAllEntries().first);
    }
    return super.save(file, saveBytes);
  }
}

void main() {
  late Uint8List original;

  setUpAll(() async {
    original = await createKdbx3Fixture();
  });

  Matcher failsWith(Kdbx4UpgradeFailure failure) => throwsA(
    isA<Kdbx4UpgradeException>().having((e) => e.failure, 'failure', failure),
  );

  /// The dates of [file] which are written as text, like in KDBX 3.
  Iterable<String> textDates(KdbxFile file) => file.body.node.descendants
      .whereType<XmlElement>()
      .where((element) => element.childElements.isEmpty)
      .map((element) => element.innerText)
      .where(RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d').hasMatch);

  /// The open database is still the old one, and can be saved as such.
  Future<void> expectNotUpgraded(UpgradeHarness harness) async {
    expect(harness.file.header.version, lessThan(KdbxVersion.V4));
    expect(
      harness.file.header.fields.keys.map((field) => field.name),
      isNot(contains('KdfParameters')),
    );
    expect(harness.file.body.meta.headerHash.get(), isNotNull);
    expect(harness.file.isDirty, isFalse);
    harness.source
      ..offline = false
      ..failWrite = false;
    harness.entry().setString(KdbxKeyCommon.URL, PlainValue('later'));
    await harness.bloc.saveFile(harness.file);
    final stored = await harness.readStored();
    expect(stored.header.version, lessThan(KdbxVersion.V4));
    expect(stored.body.rootGroup.getAllEntries(), hasLength(2));
  }

  test('upgrades, checks and saves', () async {
    final harness = await UpgradeHarness.open(original);
    final file = harness.file;
    final entry = harness.entry();
    final credentials = file.credentials;

    expect(textDates(await harness.readStored()), isNotEmpty);

    final plan = await harness.bloc.prepareKdbx4Upgrade(file);
    expect(plan.originalBytes, original);
    expect(await harness.bloc.upgradeToKdbx4(plan), 2);

    final stored = await harness.readStored();
    expect(stored.header.version, KdbxVersion.V4);
    expect(harness.source.written, hasLength(1));
    // KeePass does not open a KDBX 4 file with dates as text.
    expect(textDates(stored), isEmpty);
    // The same objects stay open, for the screens which show them.
    expect(harness.file, same(file));
    expect(harness.entry(), same(entry));
    expect(file.header.version, KdbxVersion.V4);
    expect(file.isDirty, isFalse);
    // Quick unlock keeps these.
    expect(file.credentials, same(credentials));
    expect(harness.opened.kdbxFileContent.content, harness.source.stored);
  });

  test('gives AutoFill a copy it can open', () async {
    final harness = await UpgradeHarness.open(original);
    expect(harness.mirror.opened, isEmpty);
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    await harness.bloc.upgradeToKdbx4(plan);
    expect(
      harness.mirror.opened.single.body.rootGroup.getAllEntries(),
      hasLength(2),
    );
  });

  test('can edit and save afterwards', () async {
    final harness = await UpgradeHarness.open(original);
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    await harness.bloc.upgradeToKdbx4(plan);
    harness.entry().setString(KdbxKeyCommon.URL, PlainValue('later'));
    await harness.bloc.saveFile(harness.file);
    final stored = await harness.readStored();
    expect(stored.header.version, KdbxVersion.V4);
    expect(
      stored.body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
      ),
      contains('later'),
    );
  });

  test('writes nothing if the check fails', () async {
    final harness = await UpgradeHarness.open(original, format: _LossyFormat());
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    await expectLater(
      harness.bloc.upgradeToKdbx4(plan),
      failsWith(Kdbx4UpgradeFailure.checkFailed),
    );
    expect(harness.source.written, isEmpty);
    await expectNotUpgraded(harness);
  });

  test('stays on the old version if saving fails', () async {
    final harness = await UpgradeHarness.open(original);
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    harness.source.failWrite = true;
    await expectLater(
      harness.bloc.upgradeToKdbx4(plan),
      failsWith(Kdbx4UpgradeFailure.notSaved),
    );
    expect(harness.source.stored, original);
    await expectNotUpgraded(harness);
  });

  test('stays on the old version without a connection', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.offline = true;
    await expectLater(
      harness.bloc.prepareKdbx4Upgrade(harness.file),
      failsWith(Kdbx4UpgradeFailure.unavailable),
    );
    await expectNotUpgraded(harness);
  });

  test('refuses unsaved changes', () async {
    final harness = await UpgradeHarness.open(original);
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    harness.entry().setString(KdbxKeyCommon.URL, PlainValue('unsaved'));
    final refused = failsWith(Kdbx4UpgradeFailure.unsavedChanges);
    expect(() => harness.bloc.checkKdbx4Upgrade(harness.file), refused);
    await expectLater(harness.bloc.prepareKdbx4Upgrade(harness.file), refused);
    await expectLater(harness.bloc.upgradeToKdbx4(plan), refused);
    expect(harness.source.written, isEmpty);
    expect(harness.file.header.version, lessThan(KdbxVersion.V4));
    expect(harness.file.isDirty, isTrue);
  });

  test('refuses an open form', () async {
    final harness = await UpgradeHarness.open(original);
    final release = harness.bloc.holdBackgroundRefresh(harness.file);
    expect(
      () => harness.bloc.checkKdbx4Upgrade(harness.file),
      failsWith(Kdbx4UpgradeFailure.unsavedChanges),
    );
    release();
    harness.bloc.checkKdbx4Upgrade(harness.file);
  });

  test('refuses a source which cannot be written', () async {
    final harness = await UpgradeHarness.open(original);
    harness.source.readOnly = true;
    expect(
      () => harness.bloc.checkKdbx4Upgrade(harness.file),
      failsWith(Kdbx4UpgradeFailure.readOnly),
    );
  });

  test('copies and upgrades a newer version from storage', () async {
    final harness = await UpgradeHarness.open(original);
    final newer = await KdbxFormat().read(original, kdbx3FixtureCredentials());
    newer.body.rootGroup.getAllEntries().first.setString(
      KdbxKeyCommon.URL,
      PlainValue('elsewhere'),
    );
    final bytes = await newer.save();
    harness.source.changeElsewhere(bytes);

    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    expect(plan.originalBytes, bytes);
    await harness.bloc.upgradeToKdbx4(plan);
    final stored = await harness.readStored();
    expect(stored.header.version, KdbxVersion.V4);
    expect(
      stored.body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
      ),
      contains('elsewhere'),
    );
  });

  test('refuses a version which changed after the copy', () async {
    final harness = await UpgradeHarness.open(original);
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    final newer = await KdbxFormat().read(original, kdbx3FixtureCredentials());
    harness.source.changeElsewhere(await newer.save());
    await expectLater(
      harness.bloc.upgradeToKdbx4(plan),
      failsWith(Kdbx4UpgradeFailure.changed),
    );
    expect(harness.source.written, isEmpty);
    await expectNotUpgraded(harness);
  });

  test('refuses a conflict which only the storage notices', () async {
    final harness = await UpgradeHarness.open(original, format: KdbxFormat());
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    // Changes between the last download and the write.
    harness.source.conflictOnWrite = true;
    await expectLater(
      harness.bloc.upgradeToKdbx4(plan),
      failsWith(Kdbx4UpgradeFailure.changed),
    );
    expect(harness.source.written, isEmpty);
    harness.source.conflictOnWrite = false;
    await expectNotUpgraded(harness);
  });

  test('opens a file which another device upgraded', () async {
    final harness = await UpgradeHarness.open(original);
    final other = await convertToKdbx4(
      KdbxFormat(),
      original,
      kdbx3FixtureCredentials(),
    );
    harness.source.changeElsewhere(other.bytes);
    await expectLater(
      harness.bloc.prepareKdbx4Upgrade(harness.file),
      failsWith(Kdbx4UpgradeFailure.alreadyUpgraded),
    );
    expect(harness.file.header.version, KdbxVersion.V4);
    expect(harness.source.written, isEmpty);
  });

  test('keeps an edit made while the file is written', () async {
    final harness = await UpgradeHarness.open(original);
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    late final Future<void> save;
    harness.source.duringWrite = () {
      harness.source.duringWrite = null;
      harness.entry().setString(KdbxKeyCommon.URL, PlainValue('during'));
      save = harness.bloc.saveFile(harness.file);
    };
    await harness.bloc.upgradeToKdbx4(plan);
    await save;
    expect(harness.source.written, hasLength(2));
    expect(harness.file.isDirty, isFalse);
    final stored = await harness.readStored();
    expect(stored.header.version, KdbxVersion.V4);
    // This save wrote the old objects, which still had their dates as text.
    expect(textDates(stored), isEmpty);
    expect(
      stored.body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
      ),
      contains('during'),
    );
  });

  test('keeps an edit which is saved later', () async {
    final harness = await UpgradeHarness.open(original);
    final plan = await harness.bloc.prepareKdbx4Upgrade(harness.file);
    harness.source.duringWrite = () {
      harness.source.duringWrite = null;
      harness.entry().setString(KdbxKeyCommon.URL, PlainValue('during'));
    };
    await harness.bloc.upgradeToKdbx4(plan);
    expect(harness.file.isDirty, isTrue);
    expect(harness.source.written, hasLength(1));

    await harness.bloc.saveFile(harness.file);
    expect(harness.file.isDirty, isFalse);
    final stored = await harness.readStored();
    expect(stored.header.version, KdbxVersion.V4);
    expect(stored.body.meta.headerHash.get(), isNull);
    expect(textDates(stored), isEmpty);
    expect(
      stored.body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
      ),
      contains('during'),
    );
  });

  test('does not open a database again which was closed', () async {
    final harness = await UpgradeHarness.open(original);
    final file = harness.file;
    final plan = await harness.bloc.prepareKdbx4Upgrade(file);
    harness.source.duringWrite = () =>
        harness.bloc.closeAllFiles(clearQuickUnlock: false);
    await harness.bloc.upgradeToKdbx4(plan);
    expect(harness.bloc.openedFilesKdbx, isEmpty);
    expect((await harness.readStored()).header.version, KdbxVersion.V4);
    expect(harness.mirror.opened, isEmpty);
  });
}
