import 'dart:async';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:file/local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../../util/kdbx4_upgrade_util.dart';
import '../../util/offline_storage_util.dart';

/// Like a file which was chosen on a phone.
class _ReadingSource extends UpgradeFileSource {
  _ReadingSource(super.stored);

  int loads = 0;

  @override
  ChangeCheck get changeCheck => ChangeCheck.reading;

  @override
  Stream<FileContent> load() {
    loads++;
    return super.load();
  }
}

/// Counts how often the file itself is read.
class _CountingLocalSource extends FileSourceLocal {
  _CountingLocalSource(super.file, {required super.uuid});

  int loads = 0;

  @override
  Stream<FileContent> load() {
    loads++;
    return super.load();
  }
}

void main() {
  late OfflineHarness harness;

  setUp(() async {
    harness = await OfflineHarness.create();
    await harness.open();
    harness.storage
      ..loads = 0
      ..versionChecks = 0;
  });

  Future<LoadedChange> check() =>
      harness.bloc.loadChange(harness.sources.single);

  void edit() => harness.entry().setString(
    KdbxKeyCommon.USER_NAME,
    PlainValue('changed'),
  );

  String? editedIn(KdbxFile file) => file.body.rootGroup.entries
      .singleWhere((entry) => entry.label == 'Entry Vault')
      .getString(KdbxKeyCommon.USER_NAME)
      ?.getText();

  test('an unchanged vault is not downloaded', () async {
    final dirty = <Object>[];
    final subscription = harness.file().dirtyObjectsChanged.listen(dirty.add);
    addTearDown(subscription.cancel);
    final before = harness.bloc.openedFiles;

    expect(await check(), LoadedChange.none);
    expect(await check(), LoadedChange.none);
    await pumpEventQueue();
    expect(harness.storage.versionChecks, 2);
    expect(harness.storage.loads, 0);
    // So Chrome doesn't need a new approval.
    expect(harness.bloc.openedFiles, same(before));
    expect(dirty, isEmpty);
  });

  test('a storage without versions is not downloaded either', () async {
    harness.storage.knowsVersions = false;
    await harness.addElsewhere('Elsewhere');
    expect(await check(), LoadedChange.none);
    expect(harness.storage.loads, 0);
  });

  test('a changed vault replaces the open one', () async {
    final file = harness.file();
    final entry = harness.entry();
    await harness.addElsewhere('Elsewhere');

    expect(await check(), LoadedChange.replaced);
    expect(harness.storage.loads, 1);
    // Whatever shows them goes on.
    expect(harness.file(), same(file));
    expect(file.body.rootGroup.entries, contains(same(entry)));
    expect(titlesOf(file), ['Elsewhere', 'Entry Vault']);
    expect(file.hasChangesToSave, isFalse);
    expect(file.isDirty, isFalse);
    expect(harness.storage.saved, isEmpty);

    expect(await check(), LoadedChange.none);
    expect(harness.storage.loads, 1);
  });

  test('also after it was saved here, and can be saved again', () async {
    edit();
    await harness.bloc.saveFile(harness.file());
    harness.storage.loads = 0;
    expect(await check(), LoadedChange.none);
    expect(harness.storage.loads, 0);

    await harness.addElsewhere('Elsewhere');
    expect(await check(), LoadedChange.replaced);
    expect(harness.file().hasChangesToSave, isFalse);

    harness.entry().setString(KdbxKeyCommon.URL, PlainValue('example.com'));
    await harness.bloc.saveFile(harness.file());
    final stored = await harness.readStored();
    expect(titlesOf(stored), ['Elsewhere', 'Entry Vault']);
    expect(editedIn(stored), 'changed');
  });

  test('unsaved changes are merged and stay unsaved', () async {
    edit();
    await harness.addElsewhere('Elsewhere');

    expect(await check(), LoadedChange.merged);
    expect(harness.storage.loads, 1);
    expect(titlesOf(harness.file()), ['Elsewhere', 'Entry Vault']);
    expect(editedIn(harness.file()), 'changed');
    expect(harness.file().hasChangesToSave, isTrue);
    expect(harness.storage.saved, isEmpty);
    expect(await check(), LoadedChange.none);
    expect(harness.storage.loads, 1);

    await harness.bloc.saveFile(harness.file());
    final stored = await harness.readStored();
    expect(titlesOf(stored), ['Elsewhere', 'Entry Vault']);
    expect(editedIn(stored), 'changed');
  });

  test('waits for an open form without asking the storage', () async {
    await harness.addElsewhere('Elsewhere');
    final release = harness.bloc.holdBackgroundRefresh(harness.file());
    expect(await check(), LoadedChange.waiting);
    expect(harness.storage.versionChecks, 0);
    expect(titlesOf(harness.file()), ['Entry Vault']);

    release();
    expect(await check(), LoadedChange.replaced);
    expect(titlesOf(harness.file()), ['Elsewhere', 'Entry Vault']);
  });

  test('a form which opens during the download stays as it is', () async {
    await harness.addElsewhere('Elsewhere');
    final gate = harness.storage.loadGate = Completer<void>();
    final checking = check();
    await pumpEventQueue();
    expect(harness.storage.loads, 1);
    final release = harness.bloc.holdBackgroundRefresh(harness.file());
    gate.complete();
    expect(await checking, LoadedChange.waiting);
    expect(titlesOf(harness.file()), ['Entry Vault']);

    release();
    expect(await check(), LoadedChange.replaced);
  });

  test('an edit during the download is kept', () async {
    await harness.addElsewhere('Elsewhere');
    final gate = harness.storage.loadGate = Completer<void>();
    final checking = check();
    await pumpEventQueue();
    edit();
    gate.complete();
    expect(await checking, LoadedChange.merged);
    expect(editedIn(harness.file()), 'changed');
    expect(harness.file().hasChangesToSave, isTrue);
  });

  test('a save which is running comes first', () async {
    edit();
    final gate = harness.storage.saveGate = Completer<void>();
    final saving = harness.bloc.saveFile(harness.file());
    await pumpEventQueue();
    expect(await check(), LoadedChange.waiting);
    expect(harness.storage.versionChecks, 0);
    gate.complete();
    await saving;
    expect(await check(), LoadedChange.none);
  });

  test('a vault which was closed meanwhile stays closed', () async {
    await harness.addElsewhere('Elsewhere');
    final gate = harness.storage.loadGate = Completer<void>();
    final checking = check();
    await pumpEventQueue();
    await harness.bloc.close(harness.file());
    gate.complete();
    expect(await checking, LoadedChange.none);
    expect(harness.bloc.openedFiles.length, 0);
    expect(await check(), LoadedChange.none);
  });

  test('waits as long as somebody holds changes', () async {
    var busy = true;
    final release = harness.bloc.holdChangesWhile(() => busy);
    await harness.addElsewhere('Elsewhere');
    expect(await check(), LoadedChange.waiting);
    expect(harness.storage.versionChecks, 0);
    busy = false;
    expect(await check(), LoadedChange.replaced);
    busy = true;
    release();
    expect(await check(), LoadedChange.none);
  });

  test('without a connection, nothing happens', () async {
    edit();
    await harness.addElsewhere('Elsewhere');
    harness.storage.offline = true;
    expect(await check(), LoadedChange.unavailable);
    expect(harness.storage.loads, 0);
    expect(harness.bloc.offlineCopies.value, isEmpty);
    expect(titlesOf(harness.file()), ['Entry Vault']);
    expect(editedIn(harness.file()), 'changed');

    harness.storage.offline = false;
    expect(await check(), LoadedChange.merged);
  });

  test('an offline copy is left to whoever loads these', () async {
    await harness.bloc.addOfflineCopy(
      harness.sources.single,
      OfflineReason.noConnection,
    );
    expect(await check(), LoadedChange.none);
    expect(harness.storage.versionChecks, 0);
  });

  test('asks again only after signing in again', () async {
    await harness.addElsewhere('Elsewhere');
    harness.storage.refusal = StorageSignInRequiredException('synthetic');
    expect(await check(), LoadedChange.unavailable);
    expect(await check(), LoadedChange.unavailable);
    expect(harness.storage.versionChecks, 1);
    expect(harness.storage.signIns, 0);

    harness.storage
      ..refusal = null
      ..isAuthenticated = true;
    expect(await check(), LoadedChange.replaced);
  });

  test('another master password is only tried once', () async {
    final file = await harness.readStored();
    file.credentials = Credentials(ProtectedValue.fromString('other'));
    harness.storage.changeElsewhere('Vault', await file.save());

    expect(await check(), LoadedChange.none);
    expect(await check(), LoadedChange.none);
    expect(harness.storage.loads, 1);
    expect(titlesOf(harness.file()), ['Entry Vault']);
    expect(harness.file().hasChangesToSave, isFalse);

    // Until there is another version.
    harness.storage.changeElsewhere('Vault', Uint8List.fromList([1, 2, 3]));
    expect(await check(), LoadedChange.none);
    expect(harness.storage.loads, 2);
  });

  test('a version nobody can open does not replace the copy', () async {
    final readable = harness.storage.files['Vault']!;
    Future<Uint8List> copy() async {
      harness.storage.offline = true;
      final content = await harness.storage.source('Vault').content().first;
      harness.storage.offline = false;
      return content.content;
    }

    harness.storage.changeElsewhere('Vault', Uint8List(300));
    expect(await check(), LoadedChange.none);
    await pumpEventQueue();
    expect(harness.storage.loads, 1);
    expect(await copy(), readable);

    // Any other one does.
    harness.storage.changeElsewhere('Vault', readable);
    await harness.addElsewhere('Replaced');
    expect(await check(), LoadedChange.replaced);
    await pumpEventQueue();
    expect(await copy(), harness.storage.files['Vault']);
    edit();
    await harness.addElsewhere('Merged');
    expect(await check(), LoadedChange.merged);
    await pumpEventQueue();
    expect(await copy(), harness.storage.files['Vault']);
  });

  test('a save which starts during the merge succeeds', () async {
    for (var steps = 0; steps < 30; steps++) {
      final harness = await OfflineHarness.create();
      await harness.open();
      harness.entry().setString(
        KdbxKeyCommon.USER_NAME,
        PlainValue('changed'),
      );
      await harness.addElsewhere('Elsewhere');
      final gate = harness.storage.loadGate = Completer<void>();
      final checking = harness.bloc.loadChange(harness.sources.single);
      await pumpEventQueue();
      gate.complete();
      for (var i = 0; i < steps; i++) {
        await Future<void>.microtask(() {});
      }
      await harness.bloc.saveFile(harness.file());
      await checking;
      expect(harness.file().hasChangesToSave, isFalse, reason: '$steps');
      final stored = await harness.readStored();
      expect(titlesOf(stored), ['Elsewhere', 'Entry Vault']);
      expect(editedIn(stored), 'changed');
    }
  });

  test('the same content with a new version ends nothing', () async {
    final dirty = <Object>[];
    final subscription = harness.file().dirtyObjectsChanged.listen(dirty.add);
    addTearDown(subscription.cancel);
    harness.storage.changeElsewhere('Vault', harness.storage.files['Vault']!);

    expect(await check(), LoadedChange.none);
    expect(await check(), LoadedChange.none);
    expect(harness.storage.loads, 1);
    await pumpEventQueue();
    expect(dirty, isEmpty);

    // The next save knows the new revision.
    edit();
    await harness.bloc.saveFile(harness.file());
    expect(editedIn(await harness.readStored()), 'changed');
  });

  test('a file without a version is read, and loaded if it differs', () async {
    final stored = harness.storage.files['Vault']!;
    final source = _ReadingSource(stored);
    final bloc = (await UpgradeHarness.create(source)).bloc;
    addTearDown(bloc.dispose);
    await bloc.openFile(source, offlineCredentials()).last;
    source.loads = 0;
    expect(await bloc.loadChange(source), LoadedChange.none);
    expect(source.loads, 1);

    await harness.addElsewhere('Elsewhere');
    source.changeElsewhere(harness.storage.files['Vault']!);
    expect(await bloc.loadChange(source), LoadedChange.replaced);
    expect(titlesOf(bloc.fileForFileSource(source)!.kdbxFile), [
      'Elsewhere',
      'Entry Vault',
    ]);
    expect(await bloc.loadChange(source), LoadedChange.none);
  });

  test('a local file is only read if its date or size changed', () async {
    final dir = io.Directory.systemTemp.createTempSync('load_change');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/vault.kdbx';
    io.File(path).writeAsBytesSync(harness.storage.files['Vault']!);
    final source = _CountingLocalSource(
      const LocalFileSystem().file(path),
      uuid: 'local',
    );
    expect(source.changeCheck, ChangeCheck.version);
    final bloc = (await UpgradeHarness.create(
      UpgradeFileSource(Uint8List(0)),
    )).bloc;
    addTearDown(bloc.dispose);
    await bloc.openFile(source, offlineCredentials()).last;
    KdbxFile file() => bloc.fileForFileSource(source)!.kdbxFile;

    // Reads it once to know the date of what is open.
    source.loads = 0;
    expect(await bloc.loadChange(source), LoadedChange.none);
    expect(source.loads, 1);
    expect(await bloc.loadChange(source), LoadedChange.none);
    expect(source.loads, 1);

    await harness.addElsewhere('Elsewhere');
    io.File(path)
      ..writeAsBytesSync(harness.storage.files['Vault']!)
      ..setLastModifiedSync(DateTime(2030));
    expect(await bloc.loadChange(source), LoadedChange.replaced);
    expect(titlesOf(file()), ['Elsewhere', 'Entry Vault']);
    expect(source.loads, 2);
    expect(await bloc.loadChange(source), LoadedChange.none);
    expect(source.loads, 2);

    // For example a stick which was removed.
    io.File(path).deleteSync();
    expect(await bloc.loadChange(source), LoadedChange.none);
    expect(titlesOf(file()), ['Elsewhere', 'Entry Vault']);
  });
}
