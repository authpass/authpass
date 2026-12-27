import 'dart:typed_data';

import 'package:argon2_ffi/argon2_ffi.dart';
import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/bloc/kdbx_argon2_ffi.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';

/// The real one, except for the next [failures] after the next [successes].
class _Argon2 extends FlutterArgon2 {
  int successes = 0;
  int failures = 0;

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async {
    if (successes > 0) {
      successes--;
    } else if (failures > 0) {
      failures--;
      throw const NotEnoughMemoryException();
    }
    return await super.argon2Async(args);
  }
}

/// Has a copy which would be offered if the stored file was damaged.
class _SourceWithCopy extends UpgradeFileSource {
  _SourceWithCopy(super.stored);

  @override
  Future<RecoveryCopy?> findRecoveryCopy(Uint8List stored) async =>
      RecoveryCopy(stored, previous: stored, savedAt: DateTime(2026, 12, 27));
}

void main() {
  const always = 100;
  late Uint8List vault;
  late _Argon2 argon2;

  Matcher throwsNotEnoughMemory() => throwsA(isA<NotEnoughMemoryException>());

  setUpAll(() async {
    vault = (await convertToKdbx4(
      KdbxFormat(FlutterArgon2()),
      await createKdbx3Fixture(),
      kdbx3FixtureCredentials(),
    )).bytes;
  });

  setUp(() => argon2 = _Argon2());

  Future<UpgradeHarness> open() async {
    final harness = await UpgradeHarness.open(
      vault,
      format: KdbxFormat(argon2),
    );
    addTearDown(harness.bloc.dispose);
    return harness;
  }

  void edit(UpgradeHarness harness) => harness.entry().setString(
    KdbxKeyCommon.TITLE,
    PlainValue('Changed'),
  );

  Future<Iterable<String?>> storedTitles(UpgradeHarness harness) async =>
      (await harness.readStored()).body.rootGroup.getAllEntries().map(
        (entry) => entry.label,
      );

  test('a save writes nothing, and works later', () async {
    final harness = await open();
    edit(harness);
    argon2.failures = always;
    await expectLater(
      harness.bloc.saveFile(harness.file),
      throwsNotEnoughMemory(),
    );
    expect(harness.source.written, isEmpty);
    expect(harness.file.hasChangesToSave, isTrue);

    argon2.failures = 0;
    await harness.bloc.saveFile(harness.file);
    expect(await storedTitles(harness), contains('Changed'));
  });

  test('a new protection is taken back', () async {
    final harness = await open();
    final before = VaultProtection.of(harness.file);
    argon2.failures = always;
    await expectLater(
      harness.bloc.saveFile(
        harness.file,
        updateProtection: VaultProtection.standard,
      ),
      throwsNotEnoughMemory(),
    );
    expect(harness.source.written, isEmpty);
    expect(VaultProtection.of(harness.file), before);

    argon2.failures = 0;
    edit(harness);
    await harness.bloc.saveFile(harness.file);
    expect(VaultProtection.of(await harness.readStored()), before);
  });

  test('a new master password is taken back', () async {
    final harness = await open();
    final before = harness.file.credentials;
    argon2.failures = always;
    await expectLater(
      harness.bloc.saveFile(
        harness.file,
        updateCredentials: Credentials(ProtectedValue.fromString('new')),
      ),
      throwsNotEnoughMemory(),
    );
    expect(harness.source.written, isEmpty);
    expect(harness.file.credentials, same(before));

    argon2.failures = 0;
    edit(harness);
    await harness.bloc.saveFile(harness.file);
    // Only opens with the password from before.
    expect(await storedTitles(harness), contains('Changed'));
  });

  test('a save does not blame a change elsewhere', () async {
    final harness = await open();
    final elsewhere = await KdbxFormat(FlutterArgon2()).read(
      vault,
      kdbx3FixtureCredentials(),
    );
    // Another entry than the one which is changed here.
    elsewhere.body.rootGroup
        .getAllEntries()
        .singleWhere((entry) => entry.label == 'Other')
        .setString(KdbxKeyCommon.URL, PlainValue('elsewhere'));
    harness.source.changeElsewhere(await elsewhere.save());
    edit(harness);
    // Enough to find out that the vault was changed, but not to read the new
    // version.
    argon2
      ..successes = 1
      ..failures = always;
    await expectLater(
      harness.bloc.saveFile(harness.file),
      throwsNotEnoughMemory(),
    );
    expect(harness.source.written, isEmpty);
    expect(harness.file.hasChangesToSave, isTrue);

    argon2.failures = 0;
    await harness.bloc.saveFile(harness.file);
    expect(await storedTitles(harness), contains('Changed'));
    expect(
      (await harness.readStored()).body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
      ),
      contains('elsewhere'),
    );
  });

  test('unlocking neither blames the password nor offers an old '
      'copy', () async {
    final source = _SourceWithCopy(vault);
    final harness = await UpgradeHarness.create(
      source,
      format: KdbxFormat(argon2),
    );
    addTearDown(harness.bloc.dispose);
    // There can be enough memory again a moment later.
    argon2.failures = 1;
    await expectLater(
      harness.bloc.openFile(source, kdbx3FixtureCredentials()).last,
      throwsNotEnoughMemory(),
    );
    expect(harness.bloc.openedFiles.values, isEmpty);

    await harness.bloc.openFile(source, kdbx3FixtureCredentials()).last;
    expect(harness.entry(), isNotNull);
  });
}
