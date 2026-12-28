import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'util/kdbx3_fixture.dart';
import 'util/kdbx4_upgrade_util.dart';

void main() {
  // Weak ones, because the tests use Argon2 written in Dart.
  const before = VaultProtection(
    memory: VaultProtection.mebibyte,
    rounds: 2,
  );
  const stronger = VaultProtection(memory: 64 * 1024, rounds: 3);
  const other = VaultProtection(memory: 32 * 1024, rounds: 4, threads: 2);
  late Uint8List vault;

  setUpAll(() async {
    vault = (await convertToKdbx4(
      KdbxFormat(),
      await createKdbx3Fixture(),
      kdbx3FixtureCredentials(),
    )).bytes;
  });

  /// The same vault, with [change] made by another device.
  Future<Uint8List> elsewhere(
    Uint8List bytes,
    void Function(KdbxFile file) change,
  ) async {
    final file = await KdbxFormat().read(bytes, kdbx3FixtureCredentials());
    change(file);
    final changed = await file.save();
    file.dispose();
    return changed;
  }

  void editTitle(KdbxFile file, String title, {String of = 'Login'}) => file
      .body
      .rootGroup
      .getAllEntries()
      .singleWhere((entry) => entry.label == of)
      .setString(KdbxKeyCommon.TITLE, PlainValue(title));

  Future<VaultProtection?> stored(UpgradeHarness harness) async =>
      VaultProtection.of(await harness.readStored());

  test('is saved, and stays with the next save', () async {
    final harness = await UpgradeHarness.open(vault);
    expect(VaultProtection.of(harness.file), before);
    await harness.bloc.saveFile(harness.file, updateProtection: stronger);
    expect(VaultProtection.of(harness.file), stronger);
    expect(await stored(harness), stronger);

    editTitle(harness.file, 'Changed');
    await harness.bloc.saveFile(harness.file);
    expect(await stored(harness), stronger);
    // AutoFill could open each of them, and the one from before.
    expect(harness.mirror.opened, hasLength(3));
  });

  test('of another device is not undone by an edit here', () async {
    final harness = await UpgradeHarness.open(vault);
    harness.source.changeElsewhere(await elsewhere(vault, stronger.applyTo));
    editTitle(harness.file, 'Changed');
    await harness.bloc.saveFile(harness.file);
    expect(await stored(harness), stronger);
    expect(VaultProtection.of(harness.file), stronger);
    final entries = (await harness.readStored()).body.rootGroup.getAllEntries();
    expect(entries.map((entry) => entry.label), contains('Changed'));
  });

  test('of another device is loaded in the background', () async {
    final harness = await UpgradeHarness.open(vault);
    harness.source.changeElsewhere(await elsewhere(vault, stronger.applyTo));
    await harness.bloc.reload(harness.opened).drain<void>();
    expect(VaultProtection.of(harness.file), stronger);
  });

  test('is saved although the vault changed elsewhere', () async {
    final harness = await UpgradeHarness.open(vault);
    harness.source.changeElsewhere(
      await elsewhere(vault, (file) {
        other.applyTo(file);
        editTitle(file, 'Elsewhere');
      }),
    );
    await harness.bloc.saveFile(harness.file, updateProtection: stronger);
    expect(await stored(harness), stronger);
    expect(VaultProtection.of(harness.file), stronger);
    final entries = (await harness.readStored()).body.rootGroup.getAllEntries();
    expect(entries.map((entry) => entry.label), contains('Elsewhere'));
  });

  for (final conflict in [true, false]) {
    test('is as before if it was not saved (conflict: $conflict)', () async {
      final harness = await UpgradeHarness.open(vault);
      harness.source
        ..failWrite = !conflict
        ..conflictOnWrite = conflict;
      await expectLater(
        harness.bloc.saveFile(harness.file, updateProtection: stronger),
        conflict ? throwsA(isA<StorageConflictException>()) : throwsStateError,
      );
      expect(VaultProtection.of(harness.file), before);
      expect(harness.file.hasChangesToSave, isFalse);
      // The derived key is that of the failed save. It must not claim to fit
      // what is stored, because the AutoFill extension would believe it.
      expect(
        harness.file.transformedKeyCredentials?.kdfFingerprint,
        isNot((await harness.readStored()).kdfFingerprint),
      );

      harness.source
        ..failWrite = false
        ..conflictOnWrite = false;
      editTitle(harness.file, 'Changed');
      await harness.bloc.saveFile(harness.file);
      expect(await stored(harness), before);
    });
  }

  for (final knowsRevisions in [true, false]) {
    test('stays if only the response was lost '
        '(revisions: $knowsRevisions)', () async {
      final harness = await UpgradeHarness.open(vault);
      harness.source
        ..knowsRevisions = knowsRevisions
        ..loseResponse = true;
      await expectLater(
        harness.bloc.saveFile(harness.file, updateProtection: stronger),
        throwsStateError,
      );
      expect(await stored(harness), stronger);

      harness.source.loseResponse = false;
      editTitle(harness.file, 'Changed');
      await harness.bloc.saveFile(harness.file);
      expect(await stored(harness), stronger);
      // The page shows what the open file has.
      expect(VaultProtection.of(harness.file), stronger);
    });
  }

  test('waits for a save which is going on', () async {
    final harness = await UpgradeHarness.open(vault);
    final saved = <VaultProtection?>[];
    harness.source.duringWrite = () async {
      saved.add(VaultProtection.of(harness.file));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    };
    editTitle(harness.file, 'Changed');
    await Future.wait([
      harness.bloc.saveFile(harness.file),
      harness.bloc.saveFile(harness.file, updateProtection: stronger),
    ]);
    expect(saved, [before, stronger]);
    expect(await stored(harness), stronger);
  });

  test('of a copy which was never saved is not used', () async {
    final file = await KdbxFormat().read(
      await elsewhere(vault, stronger.applyTo),
      kdbx3FixtureCredentials(),
    );
    final copy = await KdbxFormat().read(vault, kdbx3FixtureCredentials());
    mergeStoredFile(file, copy, isCurrent: false);
    expect(VaultProtection.of(file), stronger);
    mergeStoredFile(file, copy);
    expect(VaultProtection.of(file), before);
  });

  test('replaces the method from before Argon2', () async {
    // KeePass offers it for KDBX 4, too.
    final bytes = await elsewhere(vault, (file) {
      final parameters = file.header.readKdfParameters;
      KdfField.uuid.write(
        parameters,
        KeyEncrypterKdf.kdfUuidForType(KdfType.Aes).toBytes(),
      );
      KdfField.rounds.write(parameters, 10);
      file.header.writeKdfParameters(parameters);
    });
    final harness = await UpgradeHarness.open(bytes);
    expect(VaultProtection.of(harness.file), isNull);
    await harness.bloc.saveFile(harness.file, updateProtection: stronger);
    expect(await stored(harness), stronger);
  });

  test('is enough from the minimum of OWASP on', () {
    for (final (mebibytes, rounds, isEnough) in [
      (1, 2, false),
      (1, 1000, false),
      (6, 100, false),
      (7, 5, true),
      (19, 1, false),
      (19, 2, true),
      (35, 1, false),
      (46, 1, true),
    ]) {
      expect(
        VaultProtection(
          memory: mebibytes * VaultProtection.mebibyte,
          rounds: rounds,
        ).isEnough,
        isEnough,
        reason: '$mebibytes MiB, $rounds rounds',
      );
    }
    expect(VaultProtection.light.isEnough, isTrue);
    expect(VaultProtection.standard.isEnough, isTrue);
  });
}
