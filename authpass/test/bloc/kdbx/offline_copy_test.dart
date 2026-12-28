import 'dart:async';

import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// Only this bypasses the duplicate check in addEntry.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;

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
    final MapEntry(key: source, value: copy) =
        harness.bloc.offlineCopies.value.entries.single;
    expect(source, harness.sources.single);
    expect(copy.reason, OfflineReason.noConnection);
    final savedAt = copy.savedAt!;
    expect(savedAt.isAfter(before), isTrue);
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

  test('nor after somebody tried to reload it', () async {
    await harness.open();
    await harness.addElsewhere('Elsewhere');
    harness.storage.offline = true;
    final opened = harness.bloc.fileForFileSource(harness.sources.single)!;
    await expectLater(
      harness.bloc.reload(opened).drain<void>(),
      throwsA(isA<StorageUnreachableException>()),
    );
    await harness.bloc.addOfflineCopy(
      opened.fileSource,
      OfflineReason.noConnection,
    );
    harness.storage.offline = false;
    expect(await harness.bloc.loadOfflineCopies(), OfflineLoadResult.done);
    expect(titlesOf(harness.file()), ['Elsewhere', 'Entry Vault']);
    expect(harness.file().hasChangesToSave, isFalse);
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

  test('stays a copy until duplicate entries are repaired', () async {
    harness.storage.offline = true;
    await harness.open();
    final elsewhere = await harness.readStored();
    final root = elsewhere.body.rootGroup;
    final duplicate = KdbxEntry.create(elsewhere, root)
      ..setString(KdbxKeyCommon.TITLE, PlainValue('Duplicate'));
    root.addEntry(duplicate);
    duplicate.forceSetUuid(root.entries.first.uuid);
    harness.storage
      ..changeElsewhere('Vault', await elsewhere.save())
      ..offline = false;
    for (var i = 0; i < 2; i++) {
      expect(
        await harness.bloc.loadOfflineCopies(),
        OfflineLoadResult.needsRepair,
      );
      expect(harness.bloc.offlineCopies.value, hasLength(1));
    }
    expect(harness.bloc.takePendingDuplicateUuidReport(), isNotNull);

    await harness.bloc.repairDuplicateUuidEntries(harness.file());
    expect(harness.bloc.offlineCopies.value, isEmpty);
    expect((await harness.readStored()).duplicateUuidsOnOpen, isEmpty);
  });

  test('locking while it loads ends that', () async {
    harness.storage.offline = true;
    await harness.open();
    await harness.addElsewhere('Elsewhere');
    final gate = harness.storage.loadGate = Completer<void>();
    harness.storage
      ..offline = false
      ..loads = 0;
    final loading = harness.bloc.loadOfflineCopies();
    await pumpEventQueue();
    await harness.bloc.closeAllFiles(clearQuickUnlock: false);
    gate.complete();
    await loading;
    expect(harness.storage.loads, 1);
  });

  test('a result which comes after locking is not for the vault which is '
      'open by then', () async {
    harness.storage.offline = true;
    await harness.open();
    final gate = harness.storage.loadGate = Completer<void>();
    harness.storage.offline = false;
    final loading = harness.bloc.loadOfflineCopies();
    await pumpEventQueue();
    await harness.bloc.closeAllFiles(clearQuickUnlock: false);
    harness.storage
      ..loadGate = null
      ..offline = true;
    await harness.open();
    harness.storage.offline = false;
    gate.complete();
    await loading;
    expect(harness.bloc.offlineCopies.value, hasLength(1));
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

  group('without access', () {
    OfflineReason reason([int index = 0]) =>
        harness.bloc.offlineCopies.value[harness.sources[index]]!.reason;

    test('the copy opens, and nobody has to answer a question', () async {
      harness.storage.isAuthenticated = false;
      await harness.open();
      expect(harness.entry().label, 'Entry Vault');
      expect(reason(), OfflineReason.noAccess);
      expect(harness.bloc.takeAccessRequired(), isNull);
    });

    test('trying again leaves the storage alone', () async {
      harness.storage.isAuthenticated = false;
      await harness.open();
      final loads = harness.storage.loads;
      expect(await harness.bloc.loadOfflineCopies(), OfflineLoadResult.done);
      expect(harness.storage.loads, loads);
      expect(reason(), OfflineReason.noAccess);
    });

    test('signing in loads the current version, also after a sign-in '
        'elsewhere', () async {
      for (final regained in [harness.storage, null]) {
        harness.storage.isAuthenticated = false;
        await harness.open();
        edit();
        await harness.addElsewhere('Elsewhere $regained');
        harness.storage.isAuthenticated = true;
        await harness.bloc.loadOfflineCopies(regained: regained);
        expect(harness.bloc.offlineCopies.value, isEmpty);
        expect(titlesOf(harness.file()), contains('Elsewhere $regained'));
        await harness.bloc.closeAllFiles(clearQuickUnlock: false);
      }
    });

    test('a sign-in the storage refuses keeps the copy', () async {
      harness.storage.refusal = StorageSignInRequiredException('synthetic');
      await harness.open();
      await harness.bloc.loadOfflineCopies(regained: harness.storage);
      expect(reason(), OfflineReason.noAccess);
    });

    test('AuthPass leaves a sign-in alone which was refused', () async {
      harness.storage.refusal = StorageSignInRequiredException('synthetic');
      await harness.open();
      expect(harness.storage.isAuthenticated, isTrue);
      final loads = harness.storage.loads;
      for (var i = 0; i < 2; i++) {
        expect(await harness.bloc.loadOfflineCopies(), OfflineLoadResult.done);
      }
      expect(harness.storage.loads, loads);

      // Signing out and in again is a new sign-in.
      harness.storage
        ..refusal = null
        ..isAuthenticated = false;
      await harness.bloc.addOfflineCopy(
        harness.sources.single,
        OfflineReason.noAccess,
      );
      harness.storage.isAuthenticated = true;
      await harness.bloc.loadOfflineCopies();
      expect(harness.bloc.offlineCopies.value, isEmpty);
    });

    test(
      'after signing in, another master password is another problem',
      () async {
        harness.storage.isAuthenticated = false;
        await harness.open();
        final stored = await harness.readStored();
        stored.credentials = Credentials(ProtectedValue.fromString('new'));
        harness.storage
          ..changeElsewhere('Vault', await stored.save())
          ..isAuthenticated = true;
        await expectLater(
          harness.bloc.loadOfflineCopies(regained: harness.storage),
          throwsA(isA<KdbxInvalidKeyException>()),
        );
        expect(reason(), OfflineReason.notLoaded);
      },
    );

    test('signing in waits for an attempt which has just started', () async {
      harness = await OfflineHarness.create(['Home', 'Work']);
      harness.storage.offline = true;
      await harness.open();
      harness.storage
        ..offline = false
        ..isAuthenticated = false;
      await harness.bloc.loadOfflineCopies();
      expect([reason(0), reason(1)], everyElement(OfflineReason.noAccess));

      harness.storage.isAuthenticated = true;
      final gate = harness.storage.loadGate = Completer<void>();
      final running = harness.bloc.loadOfflineCopies();
      final regained = harness.bloc.loadOfflineCopies(
        regained: harness.storage,
      );
      gate.complete();
      await Future.wait([running, regained]);
      expect(harness.bloc.offlineCopies.value, isEmpty);
    });

    test('a vault which has to be chosen asks for that', () async {
      final storage = ChoosingStorage();
      harness = await OfflineHarness.create(['Vault'], storage);
      storage.missing.add('Vault');
      await harness.open();
      expect(reason(), OfflineReason.noAccess);
      expect(harness.bloc.takeAccessRequired(), harness.sources.single);

      // Being signed in is not enough, and once is enough to ask.
      final loads = storage.loads;
      await harness.bloc.loadOfflineCopies();
      expect(storage.loads, loads);
      await harness.bloc.loadOfflineCopies(regained: storage);
      expect(storage.loads, loads + 1);
      expect(harness.bloc.takeAccessRequired(), isNull);

      storage.missing.clear();
      await harness.bloc.loadOfflineCopies(regained: storage);
      expect(harness.bloc.offlineCopies.value, isEmpty);
    });
  });

  test('a storage with a problem is no error', () async {
    harness.storage.refusal = StorageServerException(503);
    await harness.open();
    expect(harness.entry().label, 'Entry Vault');
    OfflineReason reason() =>
        harness.bloc.offlineCopies.value.values.single.reason;
    expect(reason(), OfflineReason.serverTrouble);
    expect(
      await harness.bloc.loadOfflineCopies(),
      OfflineLoadResult.serverTrouble,
    );

    // The reason can change.
    harness.storage.offline = true;
    expect(
      await harness.bloc.loadOfflineCopies(),
      OfflineLoadResult.offline,
    );
    expect(reason(), OfflineReason.noConnection);

    harness.storage
      ..offline = false
      ..refusal = null;
    expect(await harness.bloc.loadOfflineCopies(), OfflineLoadResult.done);
    expect(harness.bloc.offlineCopies.value, isEmpty);
  });

  test('another error is still an error', () async {
    harness.storage.refusal = LoadFileException('synthetic');
    await expectLater(harness.open(), throwsA(isA<LoadFileException>()));
    expect(harness.bloc.offlineCopies.value, isEmpty);
  });

  test('and also when loading again, for everybody who waits', () async {
    harness.storage.offline = true;
    await harness.open();
    harness.storage
      ..offline = false
      ..refusal = LoadFileException('synthetic');
    final fails = throwsA(isA<LoadFileException>());
    for (var i = 0; i < 2; i++) {
      await Future.wait([
        expectLater(harness.bloc.loadOfflineCopies(), fails),
        expectLater(harness.bloc.loadOfflineCopies(), fails),
      ]);
      // It is still the old copy.
      expect(harness.bloc.offlineCopies.value, hasLength(1));
    }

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
