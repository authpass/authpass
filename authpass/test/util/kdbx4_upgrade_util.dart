import 'dart:async';
import 'dart:ui' show Color;

import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:autofill_shared/autofill_manifest.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:simple_json_persistence/simple_json_persistence.dart';

import 'kdbx3_fixture.dart';
import 'test_util.dart';

/// A storage which knows revisions, like most cloud storages.
class UpgradeFileSource extends FileSource {
  UpgradeFileSource(
    this.stored, {
    Uint8List? cached,
    super.uuid = 'upgrade-source',
  }) : super(
         databaseName: 'Synthetic',
         initialCachedContent: cached == null
             ? null
             : FileContent(
                 cached,
                 <String, dynamic>{'revision': 0},
                 FileContentSource.cache,
               ),
       );

  Uint8List stored;
  int revision = 1;
  bool offline = false;
  bool failWrite = false;

  /// Like a vault in AuthPass Cloud after signing out.
  bool signedOut = false;
  bool readOnly = false;
  bool conflictOnWrite = false;

  /// Storage has the file, but reports an error.
  bool loseResponse = false;

  /// False for a storage which overwrites whatever is there.
  bool knowsRevisions = true;

  /// Compares the stored file before it is written, like a local file.
  bool comparesContent = false;

  /// Holds back a download until it completes.
  Completer<void>? loadGate;
  final written = <Uint8List>[];

  /// Called right before storage looks at the revision.
  Future<void> Function()? beforeWrite;

  /// Called while the file is written, before storage acknowledges it.
  FutureOr<void> Function()? duringWrite;

  void changeElsewhere(Uint8List bytes) {
    stored = bytes;
    revision++;
  }

  Map<String, dynamic>? get _metadata =>
      knowsRevisions ? <String, dynamic>{'revision': revision} : null;

  @override
  Stream<FileContent> load() async* {
    if (signedOut) {
      throw CloudSignInRequiredException();
    }
    if (offline) {
      throw StateError('offline');
    }
    // A slow response still has what was stored when it was requested.
    final content = FileContent(stored, _metadata);
    await loadGate?.future;
    yield content;
  }

  @override
  Future<Map<String, dynamic>?> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    if (signedOut) {
      throw CloudSignInRequiredException();
    }
    if (failWrite) {
      throw StateError('offline');
    }
    await beforeWrite?.call();
    if (conflictOnWrite ||
        knowsRevisions && previousMetadata?['revision'] != revision) {
      throw StorageConflictException('synthetic');
    }
    await duringWrite?.call();
    written.add(bytes);
    changeElsewhere(bytes);
    if (loseResponse) {
      throw StateError('connection lost');
    }
    return _metadata;
  }

  @override
  Future<bool> wasReplaced(FileContent accepted) async =>
      comparesContent && !ByteUtils.eq(stored, accepted.content);

  @override
  bool get supportsWrite => !readOnly;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.webDav;

  @override
  String get displayNameFromPath => 'vault';

  @override
  String get displayPath => '/synthetic/vault.kdbx';

  @override
  FileSource copyWithDatabaseName(String databaseName) => this;
}

class _FakeStore extends Fake
    implements SimpleJsonPersistenceWithDefault<AppData> {
  _FakeStore(this._bloc);

  final FakeAppDataBloc _bloc;

  @override
  Stream<AppData> get onValueChangedAndLoad => Stream.value(_bloc.appData);
}

class FakeAppDataBloc extends Fake implements AppDataBloc {
  /// Tells the app about changes, if it was pumped with `liveAppData`.
  final changes = ValueNotifier(AppData());

  AppData get appData => changes.value;
  set appData(AppData value) => changes.value = value;

  @override
  late final SimpleJsonPersistenceWithDefault<AppData> store = _FakeStore(this);

  @override
  Future<AppData> load() async => appData;

  @override
  Future<T> update<T>(
    T Function(AppDataBuilder builder, AppData data) updater,
  ) async {
    late T ret;
    appData = appData.rebuild((b) => ret = updater(b, appData));
    return ret;
  }

  @override
  Future<OpenedFile> openedFile(
    FileSource file, {
    required String? name,
    OpenedFile? oldFile,
    Color? defaultColor,
  }) async {
    final opened = OpenedFile(
      (b) => b
        ..lastOpenedAt = DateTime.utc(2026)
        ..uuid = file.uuid
        ..sourceType = OpenedFilesSourceType.Url
        ..sourcePath = file.displayPath
        ..name = name
        ..autofillEnabled = true,
    );
    final old = oldFile == null || oldFile.uuid == file.uuid
        ? null
        : appData.recentFileByUuid(oldFile.uuid);
    if (old?.setup case final setup?) {
      // It moves with the vault, like with the real one.
      await update((b, data) {
        b.previousFiles
          ..[data.previousFiles.indexOf(old!)] = old.rebuild(
            (b) => b.setup = null,
          )
          ..add(opened.rebuild((b) => b.setup.replace(setup)));
      });
    }
    return opened;
  }
}

class _FakeEvents extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeAnalytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _FakeEvents();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeCloudStorageBloc extends Fake implements CloudStorageBloc {}

/// Remembers the vaults AutoFill can open with the key it was given.
class RecordingMirror extends Fake implements AutofillMirror {
  @override
  Future<List<WaitingPasskeyFile>> waitingPasskeys(String fileUuid) async =>
      const [];

  @override
  Future<void> moveWaitingPasskeys(
    String fromUuid,
    String toUuid, {
    KdbxFile? onlyFor,
  }) async {}

  final opened = <KdbxFile>[];

  @override
  MacAutofill? macAutofill;

  @override
  Future<bool> syncFile({
    required String fileUuid,
    required String name,
    required TransformedKeyCredentials? credentials,
    required Uint8List bytes,
    bool canTakePasskeys = false,
  }) async {
    if (credentials == null) {
      return false;
    }
    opened.add(await KdbxFormat().read(bytes, credentials));
    return true;
  }

  @override
  Future<bool> removeFile(
    String fileUuid, {
    bool removeKeyOnFailure = false,
  }) async => true;

  @override
  Future<void> markLocked() async {}

  @override
  Future<bool> clear() async => true;

  @override
  Future<AutofillManifest> readManifest() async =>
      AutofillManifest(entries: []);
}

/// Quick unlock is not used here, but must not be touched either. The settings
/// ask whether there is any.
class UntouchedQuickUnlock extends Fake implements QuickUnlockStorage {
  @override
  bool get supportsBiometricKeystoreAlready => false;

  @override
  Future<bool> supportsBiometricKeyStore() async => false;
}

class UpgradeHarness {
  UpgradeHarness._(this.source, this.bloc, this.mirror);

  static Future<UpgradeHarness> open(
    Uint8List bytes, {
    KdbxFormat? format,
  }) async {
    final harness = await create(UpgradeFileSource(bytes), format: format);
    await harness.bloc.openFile(harness.source, kdbx3FixtureCredentials()).last;
    return harness;
  }

  /// Does not open the file yet.
  static Future<UpgradeHarness> create(
    UpgradeFileSource source, {
    KdbxFormat? format,
    QuickUnlockStorage? quickUnlock,
  }) async {
    final mirror = RecordingMirror();
    final bloc = KdbxBloc(
      env: await TestUtil.createEnv(),
      appDataBloc: FakeAppDataBloc(),
      analytics: _FakeAnalytics(),
      cloudStorageBloc: _FakeCloudStorageBloc(),
      kdbxFormat: format ?? KdbxFormat(),
      quickUnlockStorage: quickUnlock ?? UntouchedQuickUnlock(),
      autofillMirror: mirror,
    );
    return UpgradeHarness._(source, bloc, mirror);
  }

  final UpgradeFileSource source;
  final KdbxBloc bloc;
  final RecordingMirror mirror;

  KdbxOpenedFile get opened => bloc.fileForFileSource(source)!;
  KdbxFile get file => opened.kdbxFile;

  KdbxEntry entry([String title = 'Login']) =>
      file.body.rootGroup.getAllEntries().singleWhere(
        (entry) => entry.getString(KdbxKeyCommon.TITLE)?.getText() == title,
      );

  Future<KdbxFile> readStored() =>
      KdbxFormat().read(source.stored, kdbx3FixtureCredentials());
}
