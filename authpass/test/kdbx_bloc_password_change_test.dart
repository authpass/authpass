import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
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

class _GatedFormat extends KdbxFormat {
  var _holdNext = false;
  final _started = Completer<void>();
  final _gate = Completer<void>();
  final _finished = Completer<void>();

  /// Holds back the first file which is decrypted after [start].
  Future<void> hold(void Function() start) async {
    _holdNext = true;
    start();
    await _started.future;
  }

  /// Returns once that file was decrypted.
  Future<void> release() async {
    _gate.complete();
    await _finished.future;
    await pumpEventQueue();
  }

  @override
  Future<KdbxFile> read(Uint8List input, Credentials credentials) async {
    if (!_holdNext) {
      return super.read(input, credentials);
    }
    _holdNext = false;
    _started.complete();
    await _gate.future;
    try {
      return await super.read(input, credentials);
    } finally {
      _finished.complete();
    }
  }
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

  Future<void> open({bool knowsRevisions = true, KdbxFormat? format}) async {
    quickUnlock = _RecordingQuickUnlock();
    harness = await UpgradeHarness.create(
      UpgradeFileSource(original)..knowsRevisions = knowsRevisions,
      quickUnlock: quickUnlock,
      format: format,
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

  group('another save during the change', () {
    /// Runs [first] and holds back its write until [second] was started.
    Future<void> overlap(
      Future<void> Function() first,
      void Function() second,
      FutureOr<void> Function() finishWrite,
    ) async {
      harness.source.duringWrite = () async {
        harness.source.duringWrite = null;
        second();
        await pumpEventQueue();
        await finishWrite();
      };
      await first();
    }

    test('does not confirm a change which failed', () async {
      await open();
      late Future<void> save;
      await expectLater(
        overlap(
          () => changePassword(newCredentials),
          () => save = harness.bloc.saveFile(harness.file),
          () {
            harness.source.changeElsewhere(changedElsewhere);
            throw StateError('offline');
          },
        ),
        throwsStateError,
      );
      await save;
      await expectSaved(oldCredentials, {'elsewhere'});
      expect(delegate.confirmed, isEmpty);
    });

    test('does not take back a change whose response was lost', () async {
      await open();
      late Future<void> save;
      harness.source.loseResponse = true;
      await expectLater(
        overlap(
          () => changePassword(newCredentials),
          () => save = harness.bloc.saveFile(harness.file),
          () {},
        ),
        throwsStateError,
      );
      harness.source.loseResponse = false;
      await save;
      await expectSaved(newCredentials, {});
      expect(delegate.confirmed, [harness.source]);
    });

    test('or a reload does not confirm a change which failed', () async {
      await open();
      late Future<ReloadStatus> reload;
      await expectLater(
        overlap(
          () => changePassword(newCredentials),
          () {
            harness.source.changeElsewhere(changedElsewhere);
            harness.source.loadGate = Completer<void>();
            reload = harness.bloc.reload(harness.opened).last;
          },
          () => throw StateError('offline'),
        ),
        throwsStateError,
      );
      harness.source.loadGate!.complete();
      expect(await reload, ReloadStatus.merged);
      expectOpenWith(oldCredentials);
      expect(delegate.confirmed, isEmpty);
    });

    for (final fails in [false, true]) {
      group('which is still downloading (the change fails: $fails)', () {
        /// The download ends while the new password is being written.
        Future<void> changeDuringDownload() async {
          final change = overlap(
            () => changePassword(newCredentials),
            harness.source.loadGate!.complete,
            () {
              if (fails) {
                throw StateError('offline');
              }
            },
          );
          await (fails ? expectLater(change, throwsStateError) : change);
        }

        setUp(() async {
          await open(knowsRevisions: false);
          harness.source
            ..changeElsewhere(changedElsewhere)
            ..loadGate = Completer<void>();
        });

        /// The first write of [save] has a conflict, so it downloads the file.
        Future<T> startSave<T>(Future<T> Function() save) async {
          final conflict = Completer<void>();
          harness.source.duringWrite = () {
            conflict.complete();
            throw StorageConflictException('synthetic');
          };
          final result = save();
          await conflict.future;
          await pumpEventQueue();
          await changeDuringDownload();
          return result;
        }

        test('is saved', () async {
          edit('here');
          await startSave(() => harness.bloc.saveFile(harness.file));
          await expectSaved(
            fails ? oldCredentials : newCredentials,
            {
              'here',
              if (fails) ...{'elsewhere'},
            },
          );
          expect(delegate.confirmed, isEmpty);
        });

        test('keeps a new entry', () async {
          late KdbxEntry added;
          expect(
            await startSave(
              () => harness.bloc.addSavedEntry(harness.file, (entry) {
                added = entry
                  ..setString(KdbxKeyCommon.URL, PlainValue('added'));
              }),
            ),
            isTrue,
          );
          expect(
            harness.file.body.rootGroup.getAllEntries(),
            contains(same(added)),
          );
          await expectSaved(
            fails ? oldCredentials : newCredentials,
            {'added'},
          );
        });

        test('is reloaded or outdated', () async {
          final reload = expectLater(
            harness.bloc.reload(harness.opened).last,
            completion(
              fails ? ReloadStatus.merged : ReloadStatus.didNotChange,
            ),
          );
          await pumpEventQueue();
          await changeDuringDownload();
          await reload;
          expectOpenWith(fails ? oldCredentials : newCredentials);
          expect(delegate.confirmed, isEmpty);
        });
      });
    }

    group('which is still decrypting the changed file', () {
      late _GatedFormat format;

      setUp(() async {
        format = _GatedFormat();
        await open(knowsRevisions: false, format: format);
        harness.source
          ..comparesContent = true
          ..changeElsewhere(changedElsewhere);
      });

      Future<bool> addEntry() => harness.bloc.addSavedEntry(
        harness.file,
        (entry) => entry.setString(KdbxKeyCommon.URL, PlainValue('added')),
      );

      for (final fails in [false, true]) {
        for (final early in [false, true]) {
          test('is saved (the change fails: $fails, '
              'decrypted during it: $early)', () async {
            late Future<bool> added;
            await format.hold(() => added = addEntry());
            final change = overlap(
              () => changePassword(newCredentials),
              () {},
              () async {
                if (early) {
                  await format.release();
                }
                if (fails) {
                  throw StateError('offline');
                }
              },
            );
            await (fails ? expectLater(change, throwsStateError) : change);
            if (!early) {
              await format.release();
            }
            expect(await added, isTrue);
            expect(
              harness.file.body.rootGroup.getAllEntries().map(
                (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
              ),
              contains('added'),
            );
            await expectSaved(
              fails ? oldCredentials : newCredentials,
              {'added', 'elsewhere'},
            );
            expect(delegate.confirmed, isEmpty);
          });
        }
      }

      test('does not stand in for a password change', () async {
        edit('here');
        late Future<void> change;
        await format.hold(
          () => change = expectLater(
            changePassword(newCredentials),
            throwsA(isA<StorageConflictException>()),
          ),
        );
        await harness.bloc.saveFile(harness.file);
        await format.release();
        await change;
        await expectSaved(oldCredentials, {'here', 'elsewhere'});
        expect(delegate.confirmed, isEmpty);
      });
    });

    test('does not hide an edit which was not saved', () async {
      await open(knowsRevisions: false);
      harness.source
        ..changeElsewhere(changedElsewhere)
        ..loadGate = Completer<void>();
      final conflict = Completer<void>();
      harness.source.duringWrite = () {
        conflict.complete();
        throw StorageConflictException('synthetic');
      };
      edit('here');
      final save = expectLater(
        harness.bloc.saveFile(harness.file),
        throwsA(isA<StorageConflictException>()),
      );
      await conflict.future;
      await pumpEventQueue();
      await overlap(
        () => changePassword(newCredentials),
        harness.source.loadGate!.complete,
        // Too late for the change which is being written.
        () => harness
            .entry('Other')
            .setString(KdbxKeyCommon.URL, PlainValue('later')),
      );
      await save;
      expect(harness.file.isDirty, isTrue);
      await harness.bloc.saveFile(harness.file);
      await expectSaved(newCredentials, {'here', 'later'});
    });

    test('does not store the new password early', () async {
      await open();
      late Future<void> waiting;
      late Future<void> change;
      await overlap(
        () => harness.bloc.saveFile(harness.file),
        () {
          waiting = harness.bloc.saveFile(harness.file);
          change = expectLater(
            changePassword(newCredentials),
            throwsStateError,
          );
        },
        () =>
            harness.source.duringWrite = () =>
                harness.source.duringWrite = () => throw StateError('offline'),
      );
      await waiting;
      await change;
      expect(harness.source.written, hasLength(2));
      await KdbxFormat().read(harness.source.stored, oldCredentials);
      expectOpenWith(oldCredentials);
    });

    test('can be another change, and both fail', () async {
      await open();
      late Future<void> second;
      await expectLater(
        overlap(
          () => changePassword(newCredentials),
          () => second = expectLater(
            changePassword(withPassword('third password')),
            throwsStateError,
          ),
          () {
            harness.source.failWrite = true;
            throw StateError('offline');
          },
        ),
        throwsStateError,
      );
      await second;
      expectOpenWith(oldCredentials);
      harness.source.failWrite = false;
      edit('here');
      await harness.bloc.saveFile(harness.file);
      await expectSaved(oldCredentials, {'here'});
      expect(delegate.confirmed, isEmpty);
    });
  });

  group('the passwords of a failed change are not tried', () {
    setUp(() async {
      await open();
      harness.source.loseResponse = true;
      await expectLater(changePassword(newCredentials), throwsStateError);
      harness.source.loseResponse = false;
    });

    test('after it was confirmed', () async {
      await harness.bloc.reload(harness.opened).last;
      expect(delegate.confirmed, hasLength(1));
      // For example a backup which was restored.
      harness.source.changeElsewhere(changedElsewhere);
      edit('here');
      await expectLater(
        harness.bloc.saveFile(harness.file),
        throwsA(isA<StoredFileUnreadableException>()),
      );
      expect(delegate.confirmed, hasLength(1));
      expect(harness.source.stored, changedElsewhere);
    });

    test('for another file it was saved as', () async {
      final file = harness.file;
      final output = UpgradeFileSource(original, uuid: 'output');
      await harness.bloc.saveAs(harness.opened, output);
      expect(file.credentials.getHash(), oldCredentials.getHash());
      final other = await KdbxFormat().read(
        original,
        kdbx3FixtureCredentials(),
      );
      other.credentials = newCredentials;
      output.changeElsewhere(await other.save());
      await expectLater(
        harness.bloc.saveFile(file),
        throwsA(isA<StoredFileUnreadableException>()),
      );
      expect(delegate.confirmed, isEmpty);
    });
  });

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
      throwsA(isA<StoredFileUnreadableException>()),
    );
    expect(harness.source.stored, stored);
    expect(harness.file.isDirty, isTrue);
  });
}
