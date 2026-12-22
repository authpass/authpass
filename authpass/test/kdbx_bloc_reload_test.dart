import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/recovery_store.dart';
import 'package:authpass/bloc/kdbx/recovery_store_native.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/ui/entry_field_draft.dart';
import 'package:file/memory.dart';
import 'package:flutter/material.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'util/test_util.dart';

class _BrokenStore implements RecoveryStore {
  @override
  Future<void> put(String id, Uint8List bytes) async {}
  @override
  Future<Uint8List?> read(String id) async => null;
  @override
  Future<void> remove(String id) async {}
}

/// A file source whose origin holds [remote].
class _OriginFileSource extends FileSource {
  _OriginFileSource(this.remote, String uuid)
    : super(databaseName: 'test', uuid: uuid);

  Uint8List remote;
  Future<void> Function()? beforeWrite;

  @override
  Stream<FileContent> load() async* {
    yield FileContent(
      remote,
      const <String, dynamic>{},
      FileContentSource.origin,
    );
  }

  @override
  Future<Map<String, dynamic>?> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    await beforeWrite?.call();
    remote = bytes;
    return <String, dynamic>{};
  }

  @override
  bool get supportsWrite => true;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.webDav;

  @override
  String get displayNameFromPath => 'origin';

  @override
  String get displayPath => 'origin://test.kdbx';

  @override
  FileSource copyWithDatabaseName(String databaseName) => this;
}

class _FakeAppDataBloc extends Fake implements AppDataBloc {
  AppData data = AppData();

  @override
  Future<T> update<T>(T Function(AppDataBuilder, AppData) updater) async {
    final builder = data.toBuilder();
    final result = updater(builder, data);
    data = builder.build();
    return result;
  }

  @override
  Future<OpenedFile> openedFile(
    FileSource file, {
    required String? name,
    OpenedFile? oldFile,
    Color? defaultColor,
  }) async => OpenedFile(
    (b) => b
      ..uuid = file.uuid
      ..sourceType = OpenedFilesSourceType.Url
      ..sourcePath = file.displayPath
      ..name = name
      ..autofillEnabled = false,
  );
}

class _FakeCloudStorageBloc extends Fake implements CloudStorageBloc {}

class _FakeAnalyticsEvents extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeAnalytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _FakeAnalyticsEvents();

  @override
  void trackTiming(
    String variableName,
    int timeMs, {
    String? category,
    String? label,
  }) {}
}

const _title = KdbxKeyCommon.TITLE;

final _format = KdbxFormat();
final _credentials = Credentials(ProtectedValue.fromString('asdf'));

void main() {
  late KdbxBloc bloc;

  setUp(() async {
    bloc = KdbxBloc(
      env: await TestUtil.createEnv(),
      appDataBloc: _FakeAppDataBloc(),
      analytics: _FakeAnalytics(),
      cloudStorageBloc: _FakeCloudStorageBloc(),
      kdbxFormat: _format,
    );
  });

  tearDown(() {
    bloc.dispose();
  });

  /// Opens a database holding one entry titled `original`.
  Future<(_OriginFileSource, KdbxOpenedFile, Uint8List)> open({
    String uuid = 'reload-file-source',
  }) async {
    final file = _format.create(_credentials, 'test');
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    file.body.rootGroup.addEntry(entry);
    entry.setString(_title, PlainValue('original'));
    final bytes = await file.save();
    final source = _OriginFileSource(bytes, uuid);
    final opened =
        (await bloc.openFile(source, _credentials).last).kdbxOpenedFile!;
    return (source, opened, bytes);
  }

  group('encrypted lock recovery', () {
    late RecoveryStore store;
    late VaultRecovery recovery;
    setUp(() {
      store = PlatformRecoveryStore(
        directory: MemoryFileSystem().directory('/app'),
      );
      recovery = VaultRecovery(bloc, store);
    });

    test(
      'releases the vault, requires credentials, preserves dirty state and clears on save',
      () async {
        final (source, original, bytes) = await open();
        final old = original.kdbxFile;
        old.body.meta.customData['existing'] = 'kept';
        old.body.rootGroup.getAllEntries().single.setString(
          _title,
          PlainValue('unfinished title'),
        );
        final copies = await recovery.seal();
        expect(bloc.openedFilesKdbx, isEmpty);
        expect(source.remote, bytes);
        final encrypted = (await store.read(source.uuid))!;
        expect(latin1.decode(encrypted), isNot(contains('unfinished title')));
        final attempt = RecoveryAttempt(recovery, copies);
        expect(await attempt.unlock('wrong', null), isFalse);
        expect(bloc.openedFilesKdbx, isEmpty);
        expect(await attempt.unlock('asdf', null), isTrue);
        expect(attempt.install(), isEmpty);
        final file = bloc.openedFilesKdbx.single;
        expect(file, isNot(same(old)));
        expect(file.isDirty, isTrue);
        expect(file.body.meta.customData['existing'], 'kept');
        expect(file.body.meta.customData['app.authpass.lock.v1'], isNull);
        expect(
          file.body.rootGroup
              .getAllEntries()
              .single
              .getString(_title)
              ?.getText(),
          'unfinished title',
        );
        await bloc.saveFile(file);
        expect(file.isDirty, isFalse);
        expect(await store.read(source.uuid), isNull);
        final saved = await _format.read(source.remote, _credentials);
        expect(saved.body.meta.customData['app.authpass.lock.v1'], isNull);
        expect(
          saved.body.rootGroup
              .getAllEntries()
              .single
              .getString(_title)
              ?.getText(),
          'unfinished title',
        );
        saved.dispose();
      },
    );

    test(
      'restart recovers a protected draft without committing a form',
      () async {
        final (source, original, bytes) = await open();
        final file = original.kdbxFile;
        final entry = file.body.rootGroup.getAllEntries().single;
        final release = bloc.holdBackgroundRefresh(file);
        final draft = EntryFieldDraft(entry);
        final renamed = KdbxKey('Renamed');
        draft.renameKey(_title, renamed);
        draft.setString(KdbxKeyCommon.USER_NAME, PlainValue('unsaved user'));
        recovery.register(
          () => (
            object: entry,
            fields: [
              draft.snapshot({
                KdbxKeyCommon.PASSWORD: ProtectedValue.fromString(
                  'synthetic hidden password',
                ),
                renamed: PlainValue('pending text'),
              }),
              null,
            ],
          ),
        );
        await recovery.seal();
        release();
        expect(source.remote, bytes);
        final recorded = (bloc.appDataBloc as _FakeAppDataBloc).data;
        expect(recorded.recoveryFiles.single.uuid, source.uuid);
        final changed = recorded.rebuild((b) {
          b.recoveryFiles[0] = original.openedFile.rebuild(
            (b) => b.autofillEnabled = true,
          );
          b.previousFiles.add(
            original.openedFile.rebuild((b) => b.uuid = 'new-id'),
          );
        });
        final data = serializers.deserializeWith(
          AppData.serializer,
          changed.toJson(),
        )!;
        final restarted = VaultRecovery(bloc, store);
        final copies = await restarted.pending(data);
        expect(copies.single.record.uuid, source.uuid);
        expect(copies.single.record.autofillEnabledOrDefault, isFalse);
        expect(
          latin1.decode(copies.single.bytes),
          isNot(contains('synthetic hidden password')),
        );
        final attempt = RecoveryAttempt(restarted, copies);
        expect(await attempt.unlock('asdf', null), isTrue);
        final recovered = attempt.install().single;
        final restored = recovered.object as KdbxEntry;
        expect(restored.getString(_title)?.getText(), 'original');
        final editor = EntryFieldDraft(restored)
          ..restore(recovered.fields.first as List<dynamic>);
        expect(editor.getString(_title), isNull);
        expect(editor.getString(renamed)?.getText(), 'pending text');
        expect(editor.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
        expect(
          editor.getString(KdbxKeyCommon.PASSWORD)?.getText(),
          'synthetic hidden password',
        );
        expect(editor.commit(), isTrue);
        expect(
          restored.getString(KdbxKeyCommon.USER_NAME)?.getText(),
          'unsaved user',
        );
      },
    );

    test('only discarding the last form retires a form-only copy', () async {
      final (source, original, bytes) = await open();
      final file = original.kdbxFile;
      final entry = file.body.rootGroup.getAllEntries().single;
      final release = bloc.holdBackgroundRefresh(file);
      recovery.register(
        () => (
          object: entry,
          fields: [
            EntryFieldDraft(entry).snapshot({_title: PlainValue('temporary')}),
            null,
          ],
        ),
      );
      final attempt = RecoveryAttempt(recovery, await recovery.seal());
      release();
      expect(await attempt.unlock('asdf', null), isTrue);
      final restored = attempt.install().single.object.file;
      expect(restored.isDirty, isFalse);
      final other = bloc.holdBackgroundRefresh(restored);
      await recovery.discardForm(restored);
      expect(await store.read(source.uuid), isNotNull);
      other();
      await recovery.discardForm(restored);
      expect(await store.read(source.uuid), isNull);
      expect(
        (bloc.appDataBloc as _FakeAppDataBloc).data.recoveryFiles,
        isEmpty,
      );
      expect(source.remote, bytes);
    });

    test('waits for a successful save without leaving a stale copy', () async {
      final (source, original, _) = await open();
      final file = original.kdbxFile;
      file.body.rootGroup.name.set('saved before lock');
      final started = Completer<void>();
      final finish = Completer<void>();
      source.beforeWrite = () {
        started.complete();
        return finish.future;
      };
      final save = bloc.saveFile(file);
      await started.future;
      final sealing = recovery.seal();
      expect(bloc.openedFilesKdbx.single, same(file));
      finish.complete();
      await save;
      expect(await sealing, isEmpty);
      expect(bloc.openedFilesKdbx, isEmpty);
      expect(await store.read(source.uuid), isNull);
      final saved = await _format.read(source.remote, _credentials);
      expect(saved.body.rootGroup.name.get(), 'saved before lock');
      saved.dispose();
    });

    test('failed saves remain recoverable until a retry succeeds', () async {
      final (source, original, bytes) = await open();
      final file = original.kdbxFile;
      file.body.rootGroup.name.set('retry me');
      source.beforeWrite = () async => throw StateError('offline');
      final save = expectLater(bloc.saveFile(file), throwsA(isA<StateError>()));
      final sealing = recovery.seal();
      await save;
      final attempt = RecoveryAttempt(recovery, await sealing);
      expect(await attempt.unlock('asdf', null), isTrue);
      attempt.install();
      final restored = bloc.openedFilesKdbx.single;
      expect(restored.body.rootGroup.name.get(), 'retry me');
      await expectLater(bloc.saveFile(restored), throwsA(isA<StateError>()));
      expect(await store.read(source.uuid), isNotNull);
      expect(source.remote, bytes);
      source.beforeWrite = null;
      await bloc.saveFile(restored);
      expect(await store.read(source.uuid), isNull);
    });

    test(
      'a second lock resets all verification, clean peers stay off disk',
      () async {
        final (first, original, _) = await open();
        final (second, _, _) = await open(uuid: 'second');
        original.kdbxFile.body.rootGroup.name.set('unsaved');
        final attempt = RecoveryAttempt(recovery, await recovery.seal());
        expect(await store.read(first.uuid), isNotNull);
        expect(await store.read(second.uuid), isNull);
        expect(await attempt.unlock('asdf', null), isTrue);
        expect(attempt.install, throwsFormatException);
        expect(bloc.openedFilesKdbx, isEmpty);
        attempt.reset();
        expect(await attempt.unlock('asdf', null), isTrue);
        expect(attempt.complete, isFalse);
        expect(await attempt.unlock('asdf', null), isTrue);
        attempt.install();
        expect(bloc.openedFilesKdbx, hasLength(2));
      },
    );

    test(
      'only startup allows deferring one unavailable recovery copy',
      () async {
        final (first, original, _) = await open();
        final (second, other, _) = await open(uuid: 'other');
        original.kdbxFile.body.rootGroup.name.set('first draft');
        other.kdbxFile.body.rootGroup.name.set('second draft');
        final copies = await recovery.seal();
        expect(RecoveryAttempt(recovery, copies).deferCurrent(), isFalse);
        final attempt = RecoveryAttempt(recovery, copies, startup: true);
        expect(attempt.next.source, first);
        expect(await attempt.unlock('asdf', null), isTrue);
        expect(attempt.next.source, second);
        expect(attempt.deferCurrent(), isTrue);
        expect(attempt.complete, isTrue);
        attempt.install();
        expect(
          bloc.openedFilesKdbx.single.body.rootGroup.name.get(),
          'first draft',
        );
        expect(await store.read(second.uuid), isNotNull);
      },
    );

    test('a second lock keeps key-file protection and newer edits', () async {
      final key = Uint8List.fromList(List.generate(32, (i) => i));
      final credentials = Credentials.composite(null, key);
      final file = _format.create(credentials, 'key-file test');
      final source = _OriginFileSource(await file.save(), 'key-file');
      final result = await bloc.openFile(source, credentials).last;
      result.kdbxOpenedFile!.kdbxFile.body.rootGroup.name.set('first');
      final first = RecoveryAttempt(recovery, await recovery.seal());
      expect(await first.unlock('', Uint8List(32)), isFalse);
      expect(await first.unlock('', key), isTrue);
      first.install();
      bloc.openedFilesKdbx.single.body.rootGroup.name.set('second');
      final second = RecoveryAttempt(recovery, await recovery.seal());
      await first.copies.single.remove();
      expect(await store.read(source.uuid), second.copies.single.bytes);
      expect(await second.unlock('', key), isTrue);
      second.install();
      expect(bloc.openedFilesKdbx.single.body.rootGroup.name.get(), 'second');
    });

    test(
      'unregistered forms and lost writes never release live changes',
      () async {
        final (source, original, bytes) = await open();
        final file = original.kdbxFile;
        final release = bloc.holdBackgroundRefresh(file);
        await expectLater(recovery.seal(), throwsFormatException);
        release();
        file.body.rootGroup.name.set('must survive');
        await expectLater(
          VaultRecovery(bloc, _BrokenStore()).seal(),
          throwsFormatException,
        );
        expect(source.remote, bytes);
        expect(bloc.openedFilesKdbx.single, same(file));
        expect(file.isDirty, isTrue);
        expect(file.body.rootGroup.name.get(), 'must survive');
      },
    );
  });

  test('auto-lock preserves editors, saves and unsaved changes', () async {
    final (_, opened, _) = await open();
    final file = opened.kdbxFile;
    expect(bloc.preserveOnLock, isFalse);
    final release = bloc.holdBackgroundRefresh(file);
    expect(bloc.preserveOnLock, isTrue);
    release();
    expect(bloc.preserveOnLock, isFalse);
    await file.saveLock.synchronized(() async {
      expect(bloc.preserveOnLock, isTrue);
    });
    final entry = file.body.rootGroup.getAllEntries().single;
    entry.setString(_title, PlainValue('unfinished'));
    expect(bloc.preserveOnLock, isTrue);
    expect(bloc.verifyForResume(file, 'wrong', null), isFalse);
    expect(bloc.verifyForResume(file, 'asdf', null), isTrue);
    expect(file.isDirty, isTrue);
    expect(entry.getString(_title)?.getText(), 'unfinished');
    await bloc.closeAllFiles(clearQuickUnlock: false);
    expect(bloc.verifyForResume(file, 'asdf', null), isFalse);
  });

  group('reload', () {
    test('keeps unsaved edits dirty when the origin did not change', () async {
      final (_, opened, _) = await open();
      opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('edited, not yet saved'),
      );
      expect(opened.kdbxFile.isDirty, isTrue);

      final statuses = await bloc.reload(opened).toList();

      expect(statuses, contains(ReloadStatus.didNotChange));
      expect(opened.kdbxFile.isDirty, isTrue);
    });

    test('keeps unsaved edits dirty when it merges new content', () async {
      final (source, opened, _) = await open();
      // Another device adds an entry and saves it to the origin.
      final other = await _format.read(source.remote, _credentials);
      final added = KdbxEntry.create(other, other.body.rootGroup);
      other.body.rootGroup.addEntry(added);
      added.setString(_title, PlainValue('from elsewhere'));
      source.remote = await other.save();

      opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('edited, not yet saved'),
      );
      expect(opened.kdbxFile.isDirty, isTrue);

      final statuses = await bloc.reload(opened).toList();

      expect(statuses, contains(ReloadStatus.merged));
      expect(opened.kdbxFile.body.rootGroup.getAllEntries(), hasLength(2));
      expect(opened.kdbxFile.isDirty, isTrue);
    });

    test('keeps an unsaved edit of an entry the origin changed', () async {
      final (source, opened, _) = await open();
      // Modification times have a resolution of one second.
      await Future<void>.delayed(const Duration(seconds: 2));
      final entry = opened.kdbxFile.body.rootGroup.getAllEntries().single;
      entry.setString(_title, PlainValue('local unsaved'));
      // Another device edits the same entry later and saves it to the origin.
      await Future<void>.delayed(const Duration(seconds: 2));
      final other = await _format.read(source.remote, _credentials);
      other.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('remote'),
      );
      source.remote = await other.save();

      await bloc.reload(opened).toList();

      final merged = opened.kdbxFile.body.rootGroup.getAllEntries().single;
      final titles = [
        merged,
        ...merged.history,
      ].map((e) => e.getString(_title)?.getText()).toList();
      expect(titles.first, 'remote');
      expect(titles, contains('local unsaved'));
      expect(opened.kdbxFile.isDirty, isTrue);
    });

    test(
      'does not duplicate a revision for an entry that was only moved',
      () async {
        final (source, opened, _) = await open();
        final file = opened.kdbxFile;
        file.body.meta.historyMaxItems.set(2);
        final entry = file.body.rootGroup.getAllEntries().single;
        final sub = file.createGroup(parent: file.body.rootGroup, name: 'sub');
        // Modification times have a resolution of one second.
        await Future<void>.delayed(const Duration(seconds: 2));
        entry.setString(_title, PlainValue('e1'));
        await file.save();
        await Future<void>.delayed(const Duration(seconds: 2));
        entry.setString(_title, PlainValue('e2'));
        source.remote = await file.save();
        // History is now [original, e1]. Move the entry, without saving.
        file.move(entry, sub);
        expect(file.isDirty, isTrue);
        // Another device edits the title and saves it to the origin.
        await Future<void>.delayed(const Duration(seconds: 2));
        final other = await _format.read(source.remote, _credentials);
        other.body.rootGroup.getAllEntries().single.setString(
          _title,
          PlainValue('remote'),
        );
        source.remote = await other.save();

        await bloc.reload(opened).toList();

        final merged = file.body.rootGroup.getAllEntries().single;
        expect(merged.getString(_title)?.getText(), 'remote');
        expect(merged.history.map((e) => e.getString(_title)?.getText()), [
          'e1',
          'e2',
        ]);
      },
    );

    test('leaves a clean file clean', () async {
      final (_, opened, _) = await open();
      expect(opened.kdbxFile.isDirty, isFalse);

      await bloc.reload(opened).toList();

      expect(opened.kdbxFile.isDirty, isFalse);
    });

    test('a save after the reload still makes the file clean', () async {
      final (_, opened, _) = await open();
      opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('edited, not yet saved'),
      );
      await bloc.reload(opened).toList();

      await opened.kdbxFile.save();

      expect(opened.kdbxFile.isDirty, isFalse);
    });
  });
}
