import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'util/kdbx3_fixture.dart';
import 'util/kdbx4_upgrade_util.dart';

class _RecordingQuickUnlock extends Fake implements QuickUnlockStorage {
  Map<FileSource, Credentials>? stored;

  @override
  Future<bool> supportsBiometricKeyStore() async => true;

  @override
  Future<void> updateQuickUnlockFile(
    Map<FileSource, Credentials> fileCredentials,
  ) async => stored = fileCredentials;
}

class _RecordingDelegate extends Fake implements KdbxBlocDelegate {
  final confirmed = <FileSource>[];

  @override
  void conflictMerged(
    FileSource fileSource,
    KdbxFile file,
    MergeContext merge,
  ) {}

  @override
  void passwordChangeConfirmed(FileSource fileSource) =>
      confirmed.add(fileSource);
}

/// The master password is changed, but the save fails.
void main() {
  late Uint8List original;
  late Uint8List changedElsewhere;

  Credentials withPassword(String password) =>
      Credentials(ProtectedValue.fromString(password));
  final oldCredentials = kdbx3FixtureCredentials();
  final newCredentials = withPassword('new password');

  setUpAll(() async {
    original = await createKdbx3Fixture();
    final other = await KdbxFormat().read(original, kdbx3FixtureCredentials());
    other.body.rootGroup
        .getAllEntries()
        .singleWhere((entry) => entry.label == 'Other')
        .setString(KdbxKeyCommon.URL, PlainValue('elsewhere'));
    changedElsewhere = await other.save();
    other.dispose();
  });

  late UpgradeHarness harness;
  late _RecordingQuickUnlock quickUnlock;
  late _RecordingDelegate delegate;

  Future<void> open({bool knowsRevisions = true}) async {
    quickUnlock = _RecordingQuickUnlock();
    harness = await UpgradeHarness.create(
      UpgradeFileSource(original)..knowsRevisions = knowsRevisions,
      quickUnlock: quickUnlock,
    );
    harness.bloc.delegate = delegate = _RecordingDelegate();
    await harness.bloc
        .openFile(
          harness.source,
          kdbx3FixtureCredentials(),
          addToQuickUnlock: true,
        )
        .last;
  }

  Future<void> changePassword(Credentials credentials) => harness.bloc.saveFile(
    harness.file,
    updateCredentials: credentials,
  );

  void edit(String url) =>
      harness.entry().setString(KdbxKeyCommon.URL, PlainValue(url));

  void expectOpenWith(Credentials credentials) =>
      expect(harness.file.credentials.getHash(), credentials.getHash());

  /// Storage and the open database have [credentials], and nothing is unsaved.
  Future<void> expectSaved(Credentials credentials, Set<String> urls) async {
    final stored = await KdbxFormat().read(
      harness.source.stored,
      credentials,
    );
    expect(
      stored.body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
      ),
      containsAll(urls),
    );
    expect(harness.file.isDirty, isFalse);
    expectOpenWith(credentials);
    expect(
      quickUnlock.stored!.values.single.getHash(),
      credentials.getHash(),
    );
  }

  test('without a connection keeps the old password', () async {
    await open();
    harness.source.failWrite = true;
    await expectLater(changePassword(newCredentials), throwsStateError);
    expectOpenWith(oldCredentials);
    expect(
      harness.bloc.verifyForResume(harness.file, 'new password', null),
      isFalse,
    );

    harness.source.failWrite = false;
    edit('here');
    await harness.bloc.saveFile(harness.file);
    await expectSaved(oldCredentials, {'here'});
    expect(delegate.confirmed, isEmpty);
  });

  for (final (name, fail, recover)
      in <(String, void Function(), void Function())>[
        (
          'the merged file cannot be written',
          () => harness.source.duringWrite = () => throw StateError('offline'),
          () => harness.source.duringWrite = null,
        ),
        (
          'the changed file cannot be downloaded',
          () => harness.source.offline = true,
          () => harness.source.offline = false,
        ),
      ]) {
    for (final retry in [true, false]) {
      test('$name (retry: $retry)', () async {
        await open();
        harness.source.changeElsewhere(changedElsewhere);
        fail();
        edit('here');
        await expectLater(changePassword(newCredentials), throwsStateError);
        expect(harness.source.stored, changedElsewhere);

        // It fails again and is still usable.
        await expectLater(
          harness.bloc.saveFile(harness.file),
          throwsStateError,
        );
        recover();
        if (retry) {
          await changePassword(newCredentials);
        } else {
          await harness.bloc.saveFile(harness.file);
        }
        await expectSaved(
          retry ? newCredentials : oldCredentials,
          {'here', 'elsewhere'},
        );
        expect(delegate.confirmed, isEmpty);
      });
    }
  }

  for (final knowsRevisions in [true, false]) {
    group('a lost response (revisions: $knowsRevisions)', () {
      setUp(() async {
        await open(knowsRevisions: knowsRevisions);
        harness.source.loseResponse = true;
        await expectLater(changePassword(newCredentials), throwsStateError);
        harness.source.loseResponse = false;
        // The premise.
        await KdbxFormat().read(
          harness.source.stored,
          newCredentials,
        );
      });

      test('does not take back the password on the next save', () async {
        edit('here');
        await harness.bloc.saveFile(harness.file);
        await expectSaved(newCredentials, {'here'});
        expect(delegate.confirmed, [harness.source]);
        edit('later');
        await harness.bloc.saveFile(harness.file);
        await expectSaved(newCredentials, {'later'});
        expect(delegate.confirmed, hasLength(1));
      });

      test('can be followed by another change', () async {
        edit('here');
        final third = withPassword('third password');
        await changePassword(third);
        await expectSaved(third, {'here'});
        expect(delegate.confirmed, isEmpty);
      });

      test('is noticed even if the next save fails as well', () async {
        edit('here');
        harness.source.failWrite = true;
        await expectLater(
          harness.bloc.saveFile(harness.file),
          throwsStateError,
        );
        harness.source.failWrite = false;
        await harness.bloc.saveFile(harness.file);
        await expectSaved(newCredentials, {'here'});
      });

      test('is noticed by a reload', () async {
        edit('here');
        expect(
          await harness.bloc.reload(harness.opened).last,
          ReloadStatus.merged,
        );
        expect(delegate.confirmed, [harness.source]);
        await harness.bloc.saveFile(harness.file);
        await expectSaved(newCredentials, {'here'});
      });
    });
  }

  test('a password which is not known here is not overwritten', () async {
    await open();
    harness.source.failWrite = true;
    await expectLater(changePassword(newCredentials), throwsStateError);
    harness.source.failWrite = false;
    final other = await KdbxFormat().read(original, kdbx3FixtureCredentials());
    other.credentials = withPassword('unknown');
    final stored = await other.save();
    harness.source.changeElsewhere(stored);
    edit('here');
    await expectLater(
      harness.bloc.saveFile(harness.file),
      throwsA(isA<KdbxInvalidKeyException>()),
    );
    expect(harness.source.stored, stored);
    expect(harness.file.isDirty, isTrue);
  });
}
