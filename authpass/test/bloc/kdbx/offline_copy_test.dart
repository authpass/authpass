import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../../util/offline_storage_util.dart';

void main() {
  late OfflineHarness harness;

  setUp(() async => harness = await OfflineHarness.create());

  void edit() => harness.entry().setString(
    KdbxKeyCommon.USER_NAME,
    PlainValue('changed'),
  );

  test('a vault opened with a connection is no copy', () async {
    await harness.open();
    expect(harness.bloc.offlineCopies.value, isEmpty);
  });

  test('without a connection, the copy opens and has a date', () async {
    final before = DateTime.now().subtract(const Duration(seconds: 2));
    harness.storage.offline = true;
    await harness.open();
    expect(harness.entry().label, 'Entry Vault');
    final MapEntry(key: source, value: (:savedAt, :hasFailed)) =
        harness.bloc.offlineCopies.value.entries.single;
    expect(source, harness.sources.single);
    expect(hasFailed, isFalse);
    expect(savedAt!.isAfter(before), isTrue);
    expect(savedAt.isAfter(DateTime.now()), isFalse);
  });

  test('loads the current version later, and keeps changes', () async {
    harness.storage.offline = true;
    await harness.open();
    edit();
    await harness.addElsewhere('Elsewhere');

    expect(
      await harness.bloc.loadOfflineCopies(),
      OfflineLoadResult.offline,
    );
    expect(harness.bloc.offlineCopies.value, hasLength(1));

    harness.storage.offline = false;
    expect(await harness.bloc.loadOfflineCopies(), OfflineLoadResult.done);
    expect(harness.bloc.offlineCopies.value, isEmpty);
    expect(titlesOf(harness.file()), ['Elsewhere', 'Entry Vault']);
    expect(
      harness.entry().getString(KdbxKeyCommon.USER_NAME)!.getText(),
      'changed',
    );
    expect(harness.file().hasChangesToSave, isTrue);
    expect(harness.storage.saved, isEmpty);
  });

  test('a vault nobody changed has nothing to save after that', () async {
    harness.storage.offline = true;
    await harness.open();
    await harness.addElsewhere('Elsewhere');
    harness.storage.offline = false;
    expect(await harness.bloc.loadOfflineCopies(), OfflineLoadResult.done);
    expect(titlesOf(harness.file()), ['Elsewhere', 'Entry Vault']);
    expect(harness.file().isDirty, isFalse);
    expect(harness.file().hasChangesToSave, isFalse);
    expect(harness.bloc.offlineCopies.value, isEmpty);

    // And it can be changed and saved as usual.
    edit();
    await harness.bloc.saveFile(harness.file());
    expect(titlesOf(await harness.readStored()), ['Elsewhere', 'Entry Vault']);
  });

  test('nor if the stored file is still the same', () async {
    harness.storage.offline = true;
    await harness.open();
    harness.storage.offline = false;
    expect(await harness.bloc.loadOfflineCopies(), OfflineLoadResult.done);
    expect(harness.file().hasChangesToSave, isFalse);
    expect(harness.bloc.offlineCopies.value, isEmpty);
  });

  test('saving keeps the changes, and works after the connection '
      'is back', () async {
    harness.storage.offline = true;
    await harness.open();
    edit();
    await harness.addElsewhere('Elsewhere');
    await expectLater(
      harness.bloc.saveFile(harness.file()),
      throwsA(isA<StorageUnreachableException>()),
    );
    expect(harness.file().hasChangesToSave, isTrue);
    expect(harness.bloc.offlineCopies.value, hasLength(1));

    harness.storage.offline = false;
    await harness.bloc.saveFile(harness.file());
    expect(harness.file().hasChangesToSave, isFalse);
    expect(harness.bloc.offlineCopies.value, isEmpty);
    final stored = await harness.readStored();
    expect(titlesOf(stored), ['Elsewhere', 'Entry Vault']);
    expect(
      stored.body.rootGroup.entries
          .singleWhere((entry) => entry.label == 'Entry Vault')
          .getString(KdbxKeyCommon.USER_NAME)!
          .getText(),
      'changed',
    );
  });

  test('does not load while somebody edits an entry', () async {
    harness.storage.offline = true;
    await harness.open();
    await harness.addElsewhere('Elsewhere');
    harness.storage.offline = false;
    final release = harness.bloc.holdBackgroundRefresh(harness.file());
    expect(
      await harness.bloc.loadOfflineCopies(),
      OfflineLoadResult.editing,
    );
    expect(titlesOf(harness.file()), ['Entry Vault']);
    expect(harness.bloc.offlineCopies.value, hasLength(1));
    release();
    await harness.bloc.loadOfflineCopies();
    expect(titlesOf(harness.file()), ['Elsewhere', 'Entry Vault']);
    expect(harness.bloc.offlineCopies.value, isEmpty);
  });

  test('locking and closing forget the copies', () async {
    harness.storage.offline = true;
    await harness.open();
    await harness.bloc.closeAllFiles(clearQuickUnlock: false);
    expect(harness.bloc.offlineCopies.value, isEmpty);
    await harness.open();
    expect(harness.bloc.offlineCopies.value, hasLength(1));
    await harness.bloc.close(harness.file());
    expect(harness.bloc.offlineCopies.value, isEmpty);
  });

  test('another error is still an error', () async {
    harness.storage.refusal = LoadFileException('synthetic');
    await expectLater(harness.open(), throwsA(isA<LoadFileException>()));
    expect(harness.bloc.offlineCopies.value, isEmpty);
  });

  test('and also when loading again, but not again and again', () async {
    harness.storage.offline = true;
    await harness.open();
    harness.storage
      ..offline = false
      ..refusal = LoadFileException('synthetic');
    final fails = throwsA(isA<LoadFileException>());
    await expectLater(harness.bloc.loadOfflineCopies(), fails);
    await harness.bloc.loadOfflineCopies();
    // Whoever asks gets an answer.
    await expectLater(harness.bloc.loadOfflineCopies(asked: true), fails);
    // It is still the old copy.
    expect(harness.bloc.offlineCopies.value.values.single.hasFailed, isTrue);

    harness.storage.refusal = null;
    await harness.bloc.loadOfflineCopies();
    expect(harness.bloc.offlineCopies.value, isEmpty);
  });

  test('saving to another place makes it the current version', () async {
    harness.storage.offline = true;
    await harness.open();
    harness.storage.offline = false;
    await harness.bloc.saveAs(
      harness.bloc.fileForFileSource(harness.sources.single)!,
      harness.storage.source('Other'),
    );
    expect(harness.storage.saved, ['Other']);
    expect(harness.bloc.offlineCopies.value, isEmpty);
  });

  test('a new vault in the storage tells the same', () async {
    harness.storage.offline = true;
    await expectLater(
      harness.bloc.createFile(
        password: 'synthetic',
        databaseName: 'New',
        target: CloudStorageSaveTarget(provider: harness.storage),
      ),
      throwsA(isA<StorageUnreachableException>()),
    );
  });

  test('without a copy there is nothing to open', () async {
    final storage = OfflineStorage()..offline = true;
    final source = storage.source('Vault');
    expect(await source.copySavedAt(), isNull);
    await expectLater(
      source.content().drain<void>(),
      throwsA(isA<StorageUnreachableException>()),
    );
  });
}
