import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:authpass/utils/platform.dart';
import 'package:autofill_shared/autofill_manifest.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// Only the fixture needs to bypass the duplicate check in addEntry.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;

import 'util/test_util.dart';

/// What a write that reached the origin and then lost its response throws.
class _WriteFailedAfterOrigin implements Exception {
  @override
  String toString() => 'the bytes are at the origin; the response is not';
}

/// A cloud-ish file source: [content] hands out the cached bytes at once and
/// only then starts a "remote" fetch, exactly as [FileSource.content] does for
/// a real provider.
///
/// [load] snapshots [remote] when it *starts*, not when it completes, because
/// that is what an HTTP GET does — a response that arrives after a later PUT
/// still carries the content the file had when the request went out. The whole
/// hazard under test lives in that gap, so the fake has to reproduce it.
class _GatedFileSource extends FileSource {
  _GatedFileSource({
    required Uint8List cached,
    required this.remote,
    Map<String, dynamic>? cachedMetadata = const <String, dynamic>{},
  }) : super(
         databaseName: 'test',
         uuid: 'gated-file-source',
         initialCachedContent: FileContent(
           cached,
           cachedMetadata,
           FileContentSource.cache,
         ),
       );

  /// What the file holds at the origin. Writes land here; [load] reads it.
  Uint8List remote;
  Map<String, dynamic> remoteMetadata = const <String, dynamic>{};
  Map<String, dynamic> savedMetadata = const <String, dynamic>{};

  /// Completes once [load] has snapshotted [remote] — i.e. the GET is in
  /// flight.
  final loadStarted = Completer<void>();

  /// The test opens this to let the in-flight GET return.
  final gate = Completer<void>();

  /// Completes once [write] has been entered — the PUT is in flight.
  final writeStarted = Completer<void>();

  /// When set, [write] waits on it, so a test can hold a save open.
  Completer<void>? writeGate;

  /// When true, [write] puts the bytes at the origin and *then* throws, the
  /// way a dropped response or a timeout after the PUT does: the origin has
  /// the new content, the caller is told the save failed.
  bool throwAfterWrite = false;

  final writtenBytes = <Uint8List>[];
  final writtenMetadata = <Map<String, dynamic>?>[];

  @override
  Stream<FileContent> load() async* {
    final snapshot = remote;
    final metadata = remoteMetadata;
    if (!loadStarted.isCompleted) {
      loadStarted.complete();
    }
    await gate.future;
    yield FileContent(
      snapshot,
      metadata,
      FileContentSource.origin,
    );
  }

  @override
  Future<Map<String, dynamic>?> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    if (!writeStarted.isCompleted) {
      writeStarted.complete();
    }
    await writeGate?.future;
    writtenBytes.add(bytes);
    writtenMetadata.add(previousMetadata);
    remote = bytes;
    if (throwAfterWrite) {
      throw _WriteFailedAfterOrigin();
    }
    return savedMetadata;
  }

  @override
  bool get supportsWrite => true;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.webDav;

  @override
  String get displayNameFromPath => 'gated';

  @override
  String get displayPath => 'gated://test.kdbx';

  /// A rename goes through `saveAs(file, copyWithDatabaseName(name))`, so the
  /// write lands on a *different instance* that is `==` to this one. The copy
  /// shares [remote] and [writtenBytes], being the same file at the origin.
  @override
  FileSource copyWithDatabaseName(String databaseName) =>
      _RenamedFileSource(this);
}

class _RenamedFileSource extends FileSource {
  _RenamedFileSource(this.original)
    : super(
        databaseName: 'renamed',
        uuid: original.uuid,
        initialCachedContent: original.lastContent,
      );

  final _GatedFileSource original;

  @override
  Stream<FileContent> load() => original.load();

  @override
  Future<Map<String, dynamic>?> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) => original.write(bytes, previousMetadata);

  @override
  bool get supportsWrite => true;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.webDav;

  @override
  String get displayNameFromPath => 'renamed';

  @override
  String get displayPath => 'gated://renamed.kdbx';

  @override
  FileSource copyWithDatabaseName(String databaseName) => this;
}

class _MemoryBiometrics extends Fake implements BiometricStorage {
  String? saved;
  int reads = 0;
  final changes = <String>[];
  bool cancelWrite = false;

  @override
  Future<String?> read(String name, PromptInfo promptInfo) async {
    reads++;
    return saved;
  }

  @override
  Future<void> write(String name, String content, PromptInfo promptInfo) async {
    if (cancelWrite) {
      throw AuthException(AuthExceptionCode.userCanceled, 'cancel');
    }
    changes.add('write');
    saved = content;
  }

  @override
  Future<bool> delete(String name, PromptInfo promptInfo) async {
    changes.add('delete');
    saved = null;
    return true;
  }
}

/// Records what the bloc hands the quick unlock store, so a test can assert
/// on what the user actually feels - the credentials that are there on the
/// next start - rather than on in-memory set membership.
class _RecordingQuickUnlockStorage extends Fake implements QuickUnlockStorage {
  /// Null until the bloc writes for the first time, so "never touched" and
  /// "written as empty" stay distinguishable.
  Map<FileSource, Credentials>? lastWritten;
  AuthExceptionCode? writeFailure;
  Exception? writeError;
  Exception? removeError;
  Exception? readError;
  bool cancelRead = false;

  @override
  Future<Map<FileSource, Credentials>> loadQuickUnlockFile(
    AppDataBloc appDataBloc,
  ) async {
    if (cancelRead) {
      throw AuthException(AuthExceptionCode.userCanceled, 'cancel');
    }
    if (readError case final error?) {
      throw error;
    }
    return lastWritten ?? {};
  }

  @override
  Future<bool> supportsBiometricKeyStore() async => true;

  @override
  Future<void> updateQuickUnlockFile(
    Map<FileSource, Credentials> fileCredentials,
  ) async {
    // An empty record is deleted, which needs neither a prompt nor the key.
    if (fileCredentials.isEmpty) {
      if (removeError case final error?) {
        throw error;
      }
    } else {
      if (writeFailure case final code?) {
        throw AuthException(code, 'write');
      }
      if (writeError case final error?) {
        throw error;
      }
    }
    lastWritten = Map.of(fileCredentials);
  }
}

/// A second place to save to, with a uuid of its own so it is a genuinely
/// different [FileSource].
class _PlainFileSource extends FileSource {
  _PlainFileSource({super.uuid = 'other-source'})
    : super(databaseName: 'other');

  Uint8List? written;
  bool rejectWrite = false;
  bool readOnly = false;

  @override
  Stream<FileContent> load() async* {
    yield FileContent(written!, const <String, dynamic>{});
  }

  @override
  Future<Map<String, dynamic>?> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    if (rejectWrite) {
      throw StateError('Destination write failed');
    }
    written = bytes;
    return <String, dynamic>{};
  }

  @override
  bool get supportsWrite => !readOnly;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.hdd;

  @override
  String get displayNameFromPath => 'other';

  @override
  String get displayPath => 'other://other.kdbx';

  @override
  FileSource copyWithDatabaseName(String databaseName) => this;
}

/// Pauses the background read while the cached vault is already interactive.
class _GatedKdbxFormat extends KdbxFormat {
  var reads = 0;
  final secondReadStarted = Completer<void>();
  final gate = Completer<void>();

  @override
  Future<KdbxFile> read(Uint8List input, Credentials credentials) async {
    reads++;
    if (reads == 2) {
      secondReadStarted.complete();
      await gate.future;
    }
    return super.read(input, credentials);
  }
}

class _SaveGatedKdbxFormat extends KdbxFormat {
  final serialized = Completer<void>();
  final resumeSave = Completer<void>();
  final reloadReading = Completer<void>();
  final resumeReload = Completer<void>();
  final reloadRead = Completer<void>();
  bool trackReload = false;

  @override
  Future<KdbxFile> read(Uint8List input, Credentials credentials) async {
    if (trackReload) {
      reloadReading.complete();
      await resumeReload.future;
    }
    final file = await super.read(input, credentials);
    if (trackReload) {
      reloadRead.complete();
    }
    return file;
  }

  @override
  Future<T> save<T>(KdbxFile file, FileSaveCallback<T> saveBytes) =>
      super.save(file, (bytes) async {
        serialized.complete();
        await resumeSave.future;
        return saveBytes(bytes);
      });
}

class _FakeAppDataBloc extends Fake implements AppDataBloc {
  _FakeAppDataBloc({this.autofillEnabled = false});

  final bool autofillEnabled;
  var updates = 0;

  /// Instead of the usual record of an opened vault.
  OpenedFile Function(String uuid)? record;

  /// Enough of it for [KdbxBloc.updateOpenedFile]: it rebuilds the stored
  /// [AppData] and hands the caller back whatever the updater returned.
  var appData = AppData();

  Set<String> get copiesToRemove => {...?appData.autofillCopiesToRemove};

  @override
  Future<AppData> load() async => appData;

  @override
  Future<T> update<T>(
    T Function(AppDataBuilder builder, AppData data) updater,
  ) async {
    updates++;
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
  }) async =>
      record?.call(file.uuid) ??
      OpenedFile(
        (b) => b
          ..uuid = file.uuid
          ..sourceType = OpenedFilesSourceType.Url
          ..sourcePath = file.displayPath
          ..name = name
          ..autofillEnabled = autofillEnabled,
      );
}

/// The disk is full, which is also why the mirror cannot be removed.
class _ReadOnlyAppDataBloc extends _FakeAppDataBloc {
  _ReadOnlyAppDataBloc() : super(autofillEnabled: true);

  @override
  Future<T> update<T>(
    T Function(AppDataBuilder builder, AppData data) updater,
  ) async => throw const FileSystemException('Disk full');
}

/// Holds `update()` open, which is where `updateOpenedFile` sits while it
/// writes the app data — after it has looked the open file up and before it
/// republishes it.
class _GatedUpdateAppDataBloc extends _FakeAppDataBloc {
  final updateStarted = Completer<void>();
  final gate = Completer<void>();

  @override
  Future<T> update<T>(
    T Function(AppDataBuilder builder, AppData data) updater,
  ) async {
    if (!updateStarted.isCompleted) {
      updateStarted.complete();
      await gate.future;
    }
    return super.update(updater);
  }
}

/// Holds the second openedFile() call while Save As records its destination.
class _GatedAppDataBloc extends _FakeAppDataBloc {
  var calls = 0;
  final reopenStarted = Completer<void>();
  final gate = Completer<void>();

  @override
  Future<OpenedFile> openedFile(
    FileSource file, {
    required String? name,
    OpenedFile? oldFile,
    Color? defaultColor,
  }) async {
    calls++;
    if (calls == 2) {
      reopenStarted.complete();
      await gate.future;
    }
    return super.openedFile(
      file,
      name: name,
      oldFile: oldFile,
      defaultColor: defaultColor,
    );
  }
}

class _SaveCompletionGatedFormat extends KdbxFormat {
  final written = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<T> save<T>(KdbxFile file, FileSaveCallback<T> write) async {
    final saved = await super.save(file, write);
    written.complete();
    await resume.future;
    return saved;
  }
}

class _CountingDelegate extends Fake implements KdbxBlocDelegate {
  var copiesNotRemoved = 0;
  var canceledSetups = 0;

  @override
  void quickUnlockSetupCanceled() {
    canceledSetups++;
  }

  var failedSetups = 0;

  @override
  void quickUnlockSetupFailed() {
    failedSetups++;
  }

  @override
  void autofillCopyNotRemoved() {
    copiesNotRemoved++;
  }
}

class _RecordingAutofillMirror extends Fake implements AutofillMirror {
  /// Runs while the suggestions are put together.
  Future<void> Function()? onWaitingPasskeys;

  @override
  Future<List<WaitingPasskeyFile>> waitingPasskeys(String fileUuid) async {
    await onWaitingPasskeys?.call();
    return const [];
  }

  final moved = <(String, String)>[];

  @override
  Future<void> moveWaitingPasskeys(
    String fromUuid,
    String toUuid, {
    KdbxFile? onlyFor,
  }) async {
    moved.add((fromUuid, toUuid));
  }

  final synced = <String>[];
  final mirroredUuids = <String>{};
  final takePasskeys = <String>{};

  /// The vaults AutoFill can still open. A copy without its key is not one.
  final uuidsWithKey = <String>{};
  final removed = <String>[];
  bool canRemove = true;
  bool canClear = true;
  Completer<void>? removalStarted;
  Completer<void>? resumeRemoval;
  final clearStarted = Completer<void>();
  final resumeClear = Completer<void>();
  int locks = 0;
  int clears = 0;
  bool? switchedOn;

  @override
  MacAutofill? macAutofill;

  @override
  Future<void> noteSwitchedOn(bool isOn) async {
    switchedOn = isOn;
  }

  @override
  Future<void> markLocked() async {
    locks++;
  }

  @override
  Future<bool> syncFile({
    required String fileUuid,
    required String name,
    required TransformedKeyCredentials? credentials,
    required Uint8List bytes,
    bool canTakePasskeys = false,
  }) async {
    final vault = await KdbxFormat().read(bytes, credentials!);
    synced.add(_titleOf(vault)!);
    mirroredUuids.add(fileUuid);
    canTakePasskeys
        ? takePasskeys.add(fileUuid)
        : takePasskeys.remove(fileUuid);
    uuidsWithKey.add(fileUuid);
    return true;
  }

  @override
  Future<AutofillManifest> readManifest() async => AutofillManifest(
    entries: [
      for (final uuid in left) ...[
        AutofillManifestEntry(
          fileUuid: uuid,
          name: '',
          fileName: '',
          updatedAt: DateTime.utc(2025),
          kdfFingerprint: '',
        ),
      ],
    ],
  );

  /// Copies from earlier.
  final left = <String>[];

  @override
  Future<bool> removeFile(
    String fileUuid, {
    bool removeKeyOnFailure = false,
  }) async {
    removed.add(fileUuid);
    removalStarted?.complete();
    await resumeRemoval?.future;
    if (canRemove) {
      mirroredUuids.remove(fileUuid);
    }
    if (canRemove || removeKeyOnFailure) {
      uuidsWithKey.remove(fileUuid);
    }
    return canRemove;
  }

  @override
  Future<bool> clear() async {
    clears++;
    if (!clearStarted.isCompleted) {
      clearStarted.complete();
    }
    await resumeClear.future;
    return canClear;
  }
}

class _FakeCloudStorageBloc extends Fake implements CloudStorageBloc {}

class _CachePaths extends Fake implements PathUtil {
  _CachePaths(this.directory);

  final Directory directory;

  @override
  Future<Directory> getTemporaryDirectory({String? subNamespace}) async =>
      directory;

  @override
  Future<Directory> getPersistentDirectory({
    required String subNamespace,
  }) => directory
      .childDirectory('persistent')
      .childDirectory(subNamespace)
      .create(recursive: true);

  @override
  Future<Directory> getCacheDirectory({String? subNamespace}) async {
    if (subNamespace == null) {
      return directory;
    }
    return directory.childDirectory(subNamespace).create(recursive: true);
  }
}

/// A provider that refuses a save made against anything but its current
/// revision, which is the check every real one makes in its own way.
class _RevisionCheckingProvider extends Fake implements CloudStorageProvider {
  _RevisionCheckingProvider(this.pathUtil, this.bytes);

  @override
  final PathUtil pathUtil;

  Uint8List bytes;
  var revision = 1;
  var offline = false;
  var signedOut = false;

  @override
  bool get isAuthenticated => !signedOut;

  @override
  Object? get signInMarker => signedOut ? null : this;

  @override
  bool isSupported() => true;

  @override
  String get displayName => 'Test Drive';

  /// Delays downloads started while it is set.
  Completer<void>? hold;
  final savedAgainst = <Map<String, dynamic>?>[];

  Map<String, dynamic> get _metadata => {'revision': revision};

  @override
  bool refusesOutdatedWrite(Map<String, dynamic>? previousMetadata) => true;

  @override
  String get id => 'revision-checking';

  @override
  String get type => id;

  @override
  String displayPath(Map<String, String?> fileInfo) => 'vault.kdbx';

  @override
  String displayNameFromPath(Map<String, String?> fileInfo) => 'vault';

  @override
  Future<FileContent> loadFile(Map<String, String?> fileInfo) async {
    final content = FileContent(bytes, _metadata);
    if (offline) {
      throw StateError('offline');
    }
    if (signedOut) {
      throw StorageSignInRequiredException('test');
    }
    await hold?.future;
    return content;
  }

  @override
  Future<Map<String, dynamic>> saveFile(
    Map<String, String?> fileInfo,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    savedAgainst.add(previousMetadata);
    if (offline) {
      throw StateError('offline');
    }
    if (previousMetadata?['revision'] != revision) {
      throw StorageException.conflict('revision $revision');
    }
    this.bytes = bytes;
    revision++;
    return _metadata;
  }
}

class _CreatingCloudStorageProvider extends Fake
    implements CloudStorageProvider {
  @override
  Object? get signInMarker => null;

  final output = _PlainFileSource(uuid: 'cloud-destination');
  final createStarted = Completer<void>();
  Completer<void>? createGate;

  @override
  Future<FileSource> createEntity(
    CloudStorageSelectorSaveResult saveAs,
    Uint8List bytes,
  ) async {
    await output.contentWrite(bytes, metadata: const <String, dynamic>{});
    createStarted.complete();
    await createGate?.future;
    return output;
  }
}

class _FakeAnalyticsEvents extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeAnalytics extends Fake implements Analytics {
  _FakeAnalytics({this.throwFromTrackTiming = false});

  /// Stands in for anything that can fail between the write and the end of
  /// the save — in the app, a quick unlock store that cannot re-authenticate
  /// after the master password changed.
  final bool throwFromTrackTiming;

  @override
  void trackStorage(StorageOperation operation, StorageBackend backend) {}

  @override
  void trackAutofillState(bool? state) {}

  @override
  final AnalyticsEvents events = _FakeAnalyticsEvents();

  @override
  void trackTiming(
    String variableName,
    int timeMs, {
    String? category,
    String? label,
  }) {
    if (throwFromTrackTiming) {
      throw StateError('analytics is down');
    }
  }
}

const _title = KdbxKeyCommon.TITLE;

/// Pure-dart argon2; the default kdf parameters (1 MiB, 2 iterations) are
/// cheap enough for a unit test. Only the vault which the bloc creates itself
/// gets 64 MiB, which takes about a second here.
final _format = KdbxFormat();
final _credentials = Credentials(ProtectedValue.fromString('asdf'));

String? _titleOf(KdbxFile file) =>
    file.body.rootGroup.getAllEntries().single.getString(_title)?.getText();

void main() {
  late KdbxBloc bloc;

  Future<void> newBloc({
    AppDataBloc? appDataBloc,
    KdbxFormat? kdbxFormat,
    Analytics? analytics,
    QuickUnlockStorage? quickUnlockStorage,
    AutofillMirror? autofillMirror,
  }) async {
    bloc = KdbxBloc(
      env: await TestUtil.createEnv(),
      appDataBloc: appDataBloc ?? _FakeAppDataBloc(),
      analytics: analytics ?? _FakeAnalytics(),
      cloudStorageBloc: _FakeCloudStorageBloc(),
      kdbxFormat: kdbxFormat ?? _format,
      quickUnlockStorage: quickUnlockStorage,
      autofillMirror: autofillMirror,
    );
  }

  setUp(() async {
    await newBloc();
  });

  tearDown(() {
    bloc.dispose();
  });

  /// Builds the two byte versions the hazard needs: what the local cache holds
  /// (`cached`) and what the origin holds at the moment the file is opened
  /// (`remote`), differing in the single entry's title.
  Future<({Uint8List cached, Uint8List remote})> twoVersions() async {
    final file = _format.create(_credentials, 'test');
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    file.body.rootGroup.addEntry(entry);
    entry.setString(_title, PlainValue('cached'));
    final cached = await file.save();
    entry.setString(_title, PlainValue('remote'));
    final remote = await file.save();
    return (cached: cached, remote: remote);
  }

  test('a cloud create finishing after lock still needs an unlock', () async {
    final provider = _CreatingCloudStorageProvider()
      ..createGate = Completer<void>();
    final creating = bloc.createFile(
      password: 'asdf',
      databaseName: 'new',
      openAfterCreate: true,
      target: CloudStorageSaveTarget(provider: provider),
    );
    await provider.createStarted.future;
    await bloc.closeAllFiles(clearQuickUnlock: false);
    provider.createGate!.complete();
    final created = await creating;
    expect(bloc.openedFilesKdbx, isEmpty);
    await bloc.openFile(created, _credentials).last;
    expect(
      VaultProtection.of(bloc.openedFilesKdbx.single),
      VaultProtection.standard,
    );
  });

  for (final retain in [false, true]) {
    test('lock cancels a late second vault (retain: $retain)', () async {
      final appData = _GatedAppDataBloc();
      bloc.dispose();
      await newBloc(appDataBloc: appData);
      final first = _PlainFileSource()
        ..written = await _format.create(_credentials, 'first').save();
      final second = _PlainFileSource(uuid: 'second')
        ..written = await _format.create(_credentials, 'second').save();
      await bloc.openFile(first, _credentials).last;
      final loading = bloc.openFile(second, _credentials).toList();
      await appData.reopenStarted.future;
      if (retain) {
        bloc.cancelPendingUnlocks();
      } else {
        await bloc.closeAllFiles(clearQuickUnlock: false);
      }
      appData.gate.complete();
      expect(await loading, isEmpty);
      expect(bloc.openedFilesKdbx, hasLength(retain ? 1 : 0));
      await bloc.openFile(second, _credentials).last;
      expect(bloc.openedFilesKdbx, hasLength(retain ? 2 : 1));
    });
  }

  group('autofill app links', () {
    const link = 'androidapp://app.fixture.login';
    final alias = KdbxKey('KP2A_URL_2');
    late _PlainFileSource source;
    late KdbxEntry entry;

    setUp(() async {
      bloc.dispose();
      await newBloc(appDataBloc: _FakeAppDataBloc(autofillEnabled: true));
      final file = _format.create(_credentials, 'test');
      final root = file.body.rootGroup;
      root.addEntry(
        KdbxEntry.create(file, root)
          ..setString(KdbxKeyCommon.URL, PlainValue('https://example.org'))
          ..setString(KdbxKey('kp2a_url'), PlainValue('https://other.example'))
          ..setString(KdbxKey('KP2A_URL_1'), ProtectedValue.fromString('keep')),
      );
      source = _PlainFileSource()..written = await file.save();
      final opened =
          (await bloc.openFile(source, _credentials).last).kdbxOpenedFile!;
      entry = opened.kdbxFile.body.rootGroup.getAllEntries().single;
    });

    test('reopening keeps the website and existing aliases', () async {
      expect(await bloc.addAutofillLink(entry, 'https://new.example'), isFalse);
      expect(await bloc.addAutofillLink(entry, link), isTrue);
      expect(await bloc.addAutofillLink(entry, link), isFalse);
      final saved = await _format.read(source.written!, _credentials);
      final result = saved.body.rootGroup.getAllEntries().single;
      expect(
        result.getString(KdbxKeyCommon.URL)?.getText(),
        'https://example.org',
      );
      expect(
        result.getString(KdbxKey('kp2a_url'))?.getText(),
        'https://other.example',
      );
      expect(result.getString(KdbxKey('KP2A_URL_1'))?.getText(), 'keep');
      expect(result.getString(alias)?.getText(), link);
    });

    test('cannot submit another edit or write a read-only vault', () async {
      final original = source.written;
      source.readOnly = true;
      expect(await bloc.addAutofillLink(entry, link), isFalse);
      source.readOnly = false;
      final release = bloc.holdBackgroundRefresh(entry.file);
      expect(await bloc.addAutofillLink(entry, link), isFalse);
      release();
      entry.setString(_title, PlainValue('User edit'));
      expect(await bloc.addAutofillLink(entry, link), isFalse);
      expect(entry.getString(alias), isNull);
      expect(source.written, same(original));
    });

    test('an analytics error cannot roll back a confirmed link', () async {
      bloc.dispose();
      await newBloc(
        appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
        analytics: _FakeAnalytics(throwFromTrackTiming: true),
      );
      final opened =
          (await bloc.openFile(source, _credentials).last).kdbxOpenedFile!;
      final current = opened.kdbxFile.body.rootGroup.getAllEntries().single;

      final remembered = await bloc.addAutofillLink(current, link);
      final saved = await _format.read(source.written!, _credentials);
      final persisted = saved.body.rootGroup.getAllEntries().single;
      expect(persisted.getString(alias)?.getText(), link);
      expect(current.getString(alias)?.getText(), link);
      expect(current.file.isDirty, isFalse);
      expect(remembered, isTrue);
    });

    test('a rejected write leaves no active link', () async {
      final original = source.written;
      source.rejectWrite = true;
      expect(await bloc.addAutofillLink(entry, link), isFalse);
      expect(entry.getString(alias), isNull);
      expect(source.written, same(original));
      expect(entry.file.isDirty, isFalse);
      source.rejectWrite = false;
      expect(await bloc.addAutofillLink(entry, link), isTrue);
    });

    const site = 'https://shop.example.org';
    test('a login of another website is left alone', () async {
      final original = source.written;
      final urls = entry.autofillUrls.toList();
      expect(
        await bloc.addAutofillWebsite(entry, 'https://example.org.fake.net'),
        isFalse,
      );
      expect(entry.autofillUrls, urls);
      expect(source.written, same(original));
      expect(entry.file.isDirty, isFalse);
    });

    const unrelated = 'https://login.example.net:8443';
    test('review adds a normal extra URL and undo only removes it', () async {
      final link = WebsiteLink.review(entry, unrelated)!;
      expect(link.saved, 'https://example.org');
      final undo = await link.save(bloc);
      expect(undo, isNotNull);
      final saved = await _format.read(source.written!, _credentials);
      final result = saved.body.rootGroup.getAllEntries().single;
      expect(result.getString(KdbxKeyCommon.URL)?.getText(), link.saved);
      expect(
        result.getString(KdbxKey('kp2a_url'))?.getText(),
        'https://other.example',
      );
      expect(result.getString(KdbxKey('KP2A_URL_1')), isA<ProtectedValue>());
      expect(result.getString(alias)?.getText(), unrelated);
      expect(result.autofillUrls, contains(unrelated));
      expect(WebsiteLink.review(entry, unrelated), isNull);
      expect(await link.save(bloc), isNull);
      expect(await undo!(), isTrue);
      expect(await undo(), isFalse);
      final reopened = await _format.read(source.written!, _credentials);
      final after = reopened.body.rootGroup.getAllEntries().single;
      expect(after.getString(alias), isNull);
      expect(after.getString(KdbxKeyCommon.URL)?.getText(), link.saved);
      expect(after.getString(KdbxKey('KP2A_URL_1'))?.getText(), 'keep');
    });

    test('a rejected link or undo leaves the saved version active', () async {
      final link = WebsiteLink.review(entry, unrelated)!;
      source.readOnly = true;
      expect(await link.save(bloc), isNull);
      source.readOnly = false;
      source.rejectWrite = true;
      expect(await link.save(bloc), isNull);
      expect(entry.getString(alias), isNull);
      expect(entry.file.isDirty, isFalse);
      source.rejectWrite = false;
      final undo = await link.save(bloc);
      source.rejectWrite = true;
      expect(await undo!(), isFalse);
      expect(entry.getString(alias)?.getText(), unrelated);
      expect(entry.file.isDirty, isFalse);
    });

    test('neither link nor undo can overwrite another edit', () async {
      final old = WebsiteLink.review(entry, unrelated)!;
      entry.setString(KdbxKeyCommon.URL, PlainValue('https://new.example.org'));
      await bloc.saveFile(entry.file);
      expect(await old.save(bloc), isNull);
      final undo = await WebsiteLink.review(entry, unrelated)!.save(bloc);
      entry.setString(alias, PlainValue('https://keep.example.org'));
      await bloc.saveFile(entry.file);
      expect(await undo!(), isFalse);
      expect(entry.getString(alias)?.getText(), 'https://keep.example.org');
    });

    test('a website never replaces the saved one', () async {
      expect(await bloc.addAutofillWebsite(entry, link), isFalse);
      expect(await bloc.addAutofillWebsite(entry, site), isTrue);
      expect(await bloc.addAutofillWebsite(entry, site), isFalse);
      expect(entry.getString(alias)?.getText(), site);
      expect(
        entry.getString(KdbxKeyCommon.URL)?.getText(),
        'https://example.org',
      );
      expect(entry.file.isDirty, isFalse);
    });

    Future<void> removeWebsites() async {
      entry
        ..setString(KdbxKeyCommon.URL, PlainValue(''))
        ..setString(KdbxKey('kp2a_url'), PlainValue(''))
        ..setString(KdbxKey('KP2A_URL_1'), PlainValue(''));
      await bloc.saveFile(entry.file);
    }

    test('a website fills an empty main address', () async {
      await removeWebsites();
      expect(await bloc.addAutofillWebsite(entry, site), isTrue);
      expect(entry.getString(KdbxKeyCommon.URL)?.getText(), site);
      expect(entry.getString(alias), isNull);
    });

    test('a rejected website leaves the login as it was', () async {
      final past = DateTime.utc(2020);
      await removeWebsites();
      entry.times.lastModificationTime.set(past);
      final revisions = entry.history.length;
      source.rejectWrite = true;
      expect(await bloc.addAutofillWebsite(entry, site), isFalse);
      expect(entry.getString(KdbxKeyCommon.URL)?.getText(), '');
      expect(entry.file.isDirty, isFalse);
      // Neither may win a merge against an edit from another device.
      expect(entry.times.lastModificationTime.get(), past);
      expect(entry.history, hasLength(revisions));
      // Only the failed write stood in the way.
      source.rejectWrite = false;
      expect(await bloc.addAutofillWebsite(entry, site), isTrue);
    });

    test('a rejected website keeps an edit made meanwhile', () async {
      source.rejectWrite = true;
      final adding = bloc.addAutofillWebsite(entry, site);
      entry.setString(_title, PlainValue('User edit'));
      expect(await adding, isFalse);
      expect(entry.getString(alias), isNull);
      expect(entry.getString(_title)?.getText(), 'User edit');
      expect(entry.file.dirtyObjects, contains(entry));
    });

    Future<KdbxEntry?> create() => bloc.createAutofillLogin(
      entry.file,
      origin: site,
      username: 'new@example.net',
      password: 'secret',
    );

    test('a new login is saved before it is returned', () async {
      final created = await create();
      expect(created, isNotNull);
      expect(entry.file.isDirty, isFalse);
      final saved = await _format.read(source.written!, _credentials);
      final result = saved.body.rootGroup.getAllEntries().singleWhere(
        (e) => e.uuid == created!.uuid,
      );
      String? text(KdbxKey key) => result.getString(key)?.getText();
      expect(text(KdbxKeyCommon.TITLE), 'shop.example.org');
      expect(text(KdbxKeyCommon.URL), site);
      expect(text(KdbxKeyCommon.USER_NAME), 'new@example.net');
      expect(text(KdbxKeyCommon.PASSWORD), 'secret');
      expect(
        result.getString(KdbxKeyCommon.PASSWORD),
        isA<ProtectedValue>(),
      );
    });

    test('a rejected new login leaves nothing behind', () async {
      final original = source.written;
      source.rejectWrite = true;
      expect(await create(), isNull);
      expect(entry.file.body.rootGroup.getAllEntries(), [entry]);
      // Includes the settings, which no save button would offer to save.
      expect(entry.file.isDirty, isFalse);
      expect(source.written, same(original));
      source.rejectWrite = false;
      expect(await create(), isNotNull);
      final saved = await _format.read(source.written!, _credentials);
      expect(saved.body.rootGroup.getAllEntries(), hasLength(2));
    });

    test('a new login never submits another edit', () async {
      final original = source.written;
      entry.setString(_title, PlainValue('User edit'));
      expect(await create(), isNull);
      expect(source.written, same(original));
    });

    test('an analytics error cannot roll back a new login', () async {
      bloc.dispose();
      await newBloc(
        appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
        analytics: _FakeAnalytics(throwFromTrackTiming: true),
      );
      final opened =
          (await bloc.openFile(source, _credentials).last).kdbxOpenedFile!;
      final created = await bloc.createAutofillLogin(
        opened.kdbxFile,
        origin: site,
        username: 'new@example.net',
        password: 'secret',
      );
      expect(created, isNotNull);
      expect(opened.kdbxFile.isDirty, isFalse);
      final saved = await _format.read(source.written!, _credentials);
      expect(
        saved.body.rootGroup.getAllEntries().map((e) => e.uuid),
        contains(created!.uuid),
      );
    });
  });

  group('entries saved for another app', () {
    void fill(KdbxEntry entry) => entry.setString(_title, PlainValue('new'));

    Iterable<String?> titles(KdbxFile file) => file.body.rootGroup
        .getAllEntries()
        .map((entry) => entry.getString(_title)?.getText());

    setUp(() async {
      bloc.dispose();
      await newBloc(appDataBloc: _FakeAppDataBloc(autofillEnabled: true));
    });

    Future<(KdbxFile, _PlainFileSource)> openPlain() async {
      final source = _PlainFileSource()..written = (await twoVersions()).cached;
      final opened =
          (await bloc.openFile(source, _credentials).last).kdbxOpenedFile!;
      return (opened.kdbxFile, source);
    }

    Future<(KdbxFile, _RevisionCheckingProvider)> openCloud() async {
      final directory = await MemoryFileSystem.test().currentDirectory
          .createTemp();
      final provider = _RevisionCheckingProvider(
        _CachePaths(directory),
        (await twoVersions()).cached,
      );
      final source = FileSourceCloudStorage(
        uuid: 'cloud',
        provider: provider,
        fileInfo: const {'id': 'remote'},
      );
      final opened =
          (await bloc.openFile(source, _credentials).last).kdbxOpenedFile!;
      return (opened.kdbxFile, provider);
    }

    Future<void> saveElsewhere(_RevisionCheckingProvider provider) async {
      final other = await _format.read(provider.bytes, _credentials);
      final group = other.body.rootGroup;
      group.addEntry(
        KdbxEntry.create(other, group)
          ..setString(_title, PlainValue('other device')),
      );
      provider
        ..bytes = await other.save()
        ..revision += 1;
    }

    test('wait for access to the storage', () async {
      final (file, provider) = await openCloud();
      final source =
          bloc.fileForKdbxFile(file).fileSource as FileSourceCloudStorage;
      await bloc.close(file);
      provider.signedOut = true;
      await saveElsewhere(provider);

      /// Like quick unlock: the first result is the copy for reading offline.
      Future<KdbxFile> openOffline() async {
        final open = StreamIterator(bloc.openFile(source, _credentials));
        expect(await open.moveNext(), isTrue);
        final opened = open.current.kdbxOpenedFile!.kdbxFile;
        await bloc.continueLoadInBackground(
          open,
          debugName: 'test',
          fileSource: source,
        );
        expect(bloc.offlineCopies.value.keys, [source]);
        return opened;
      }

      final opened = await openOffline();
      expect(titles(opened), ['cached']);

      // What happens once the user signed in.
      provider.signedOut = false;
      await bloc.reload(bloc.fileForFileSource(source)!).drain<void>();
      expect(titles(opened), unorderedEquals(['cached', 'other device']));
      expect(bloc.offlineCopies.value, isEmpty);

      // Nobody wants to know about a closed vault.
      await bloc.close(opened);
      for (final close in [
        bloc.close,
        (KdbxFile _) => bloc.closeAllFiles(clearQuickUnlock: false),
      ]) {
        provider.signedOut = true;
        final copy = await openOffline();
        bloc.requireAccess(source);
        await close(copy);
        // Opened again after access came back in another way.
        provider.signedOut = false;
        final again = await bloc.openFile(source, _credentials).last;
        expect(bloc.offlineCopies.value, isEmpty);
        expect(bloc.takeAccessRequired(), isNull);
        await bloc.close(again.kdbxOpenedFile!.kdbxFile);
      }
    });

    test('are in the stored file', () async {
      final (file, source) = await openPlain();
      expect(await bloc.addSavedEntry(file, fill), isTrue);
      expect(file.isDirty, isFalse);
      final saved = await _format.read(source.written!, _credentials);
      expect(titles(saved), unorderedEquals(['cached', 'new']));
    });

    test('survive a change made on another device', () async {
      final (file, provider) = await openCloud();
      await saveElsewhere(provider);
      expect(await bloc.addSavedEntry(file, fill), isTrue);
      expect(provider.savedAgainst, hasLength(2));
      final saved = await _format.read(provider.bytes, _credentials);
      final expected = unorderedEquals(['cached', 'other device', 'new']);
      expect(titles(saved), expected);
      expect(titles(file), expected);
    });

    test('see a change made on another device first', () async {
      final (file, provider) = await openCloud();
      await saveElsewhere(provider);
      expect(await bloc.refreshForSavedEntry(file), isTrue);
      expect(titles(file), unorderedEquals(['cached', 'other device']));
      expect(file.isDirty, isFalse);
      // A failed upload does not get in the way of the next try.
      provider.offline = true;
      expect(await bloc.addSavedEntry(file, fill), isFalse);
      expect(titles(file), unorderedEquals(['cached', 'other device']));
      expect(await bloc.refreshForSavedEntry(file), isFalse);
      provider.offline = false;
      expect(await bloc.refreshForSavedEntry(file), isTrue);
      expect(await bloc.addSavedEntry(file, fill), isTrue);
      expect(file.isDirty, isFalse);
      final saved = await _format.read(provider.bytes, _credentials);
      expect(titles(saved), unorderedEquals(['cached', 'other device', 'new']));
    });

    test('do not fail if the vault is refreshed at the same time', () async {
      for (final changed in [false, true]) {
        final (first, provider) = await openCloud();
        final source = bloc.fileForKdbxFile(first).fileSource;
        await bloc.closeAllFiles(clearQuickUnlock: false);
        if (changed) {
          await saveElsewhere(provider);
        }
        final loads = StreamIterator(bloc.openFile(source, _credentials));
        expect(await loads.moveNext(), isTrue);
        final file = loads.current.kdbxOpenedFile!.kdbxFile;
        final hold = provider.hold = Completer<void>();
        final refresh = bloc.refreshForSavedEntry(file);
        await pumpEventQueue();
        provider.hold = null;
        while (await loads.moveNext()) {}
        hold.complete();
        expect(await refresh, isTrue);
        expect(
          titles(file),
          unorderedEquals(['cached', if (changed) 'other device']),
        );
        expect(await bloc.addSavedEntry(file, fill), isTrue);
        await bloc.closeAllFiles(clearQuickUnlock: false);
      }
    });

    test('wait for edits made before, during and after the refresh', () async {
      final (file, provider) = await openCloud();
      await saveElsewhere(provider);
      final refresh = bloc.refreshForSavedEntry(file);
      final group = file.body.rootGroup;
      group.addEntry(
        KdbxEntry.create(file, group)..setString(_title, PlainValue('typed')),
      );
      expect(await refresh, isFalse);
      expect(titles(file), unorderedEquals(['cached', 'typed']));
      expect(await bloc.refreshForSavedEntry(file), isFalse);
      expect(provider.savedAgainst, isEmpty);
    });

    test('do not save a deletion, move or setting of the user', () async {
      for (final edit in <void Function(KdbxFile file)>[
        (file) => file.deletePermanently(
          file.body.rootGroup.getAllEntries().firstWhere(
            (entry) => entry.getString(_title)?.getText() == 'other device',
          ),
        ),
        (file) => file.deleteEntry(file.body.rootGroup.getAllEntries().first),
        (file) => file.body.meta.databaseName.set('renamed'),
      ]) {
        final (file, provider) = await openCloud();
        await saveElsewhere(provider);
        expect(await bloc.refreshForSavedEntry(file), isTrue);
        edit(file);
        expect(await bloc.refreshForSavedEntry(file), isFalse);
        expect(await bloc.addSavedEntry(file, fill), isFalse);
        expect(provider.savedAgainst, isEmpty);
        await bloc.closeAllFiles(clearQuickUnlock: false);
      }
    });

    test('do not finish a failed change of the password', () async {
      final (file, provider) = await openCloud();
      provider.offline = true;
      await expectLater(
        bloc.saveFile(
          file,
          updateCredentials: Credentials(ProtectedValue.fromString('next')),
        ),
        throwsStateError,
      );
      provider.offline = false;
      expect(await bloc.addSavedEntry(file, fill), isFalse);
      await _format.read(provider.bytes, _credentials);
      expect(provider.revision, 1);
    });

    test('are gone again if they were not uploaded', () async {
      final (file, provider) = await openCloud();
      provider.offline = true;
      expect(await bloc.addSavedEntry(file, fill), isFalse);
      expect(titles(file), ['cached']);
      expect(file.isDirty, isFalse);
      expect(file.body.deletedObjects, isEmpty);
      // Nothing is left over that could block the next attempt.
      provider.offline = false;
      expect(bloc.canAddAutofillLink(file), isTrue);
      expect(await bloc.addSavedEntry(file, fill), isTrue);
      final saved = await _format.read(provider.bytes, _credentials);
      expect(titles(saved), unorderedEquals(['cached', 'new']));
    });

    test('never submit another edit or write a read-only file', () async {
      final (file, source) = await openPlain();
      final original = source.written;
      source.readOnly = true;
      expect(await bloc.addSavedEntry(file, fill), isFalse);
      source.readOnly = false;
      final release = bloc.holdBackgroundRefresh(file);
      expect(await bloc.addSavedEntry(file, fill), isFalse);
      release();
      file.body.rootGroup.entries.single.setString(_title, PlainValue('typed'));
      expect(await bloc.addSavedEntry(file, fill), isFalse);
      expect(titles(file), ['typed']);
      expect(source.written, same(original));
    });

    test('are written one at a time', () async {
      final (file, _) = await openPlain();
      final first = bloc.addSavedEntry(file, fill);
      expect(bloc.canAddSavedEntry(file), isFalse);
      expect(await bloc.addSavedEntry(file, fill), isFalse);
      expect(await first, isTrue);
      expect(bloc.canAddSavedEntry(file), isTrue);
    });

    test('count as saved if only the statistics fail', () async {
      bloc.dispose();
      await newBloc(
        appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
        analytics: _FakeAnalytics(throwFromTrackTiming: true),
      );
      final (file, _) = await openPlain();
      expect(await bloc.addSavedEntry(file, fill), isTrue);
      expect(titles(file), unorderedEquals(['cached', 'new']));
    });
  });

  group('accepted save metadata', () {
    test(
      'a late precache does not authorize edits to the older vault',
      () async {
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.remote,
          cachedMetadata: {'revision': 'opened'},
        )..remoteMetadata = {'revision': 'speculative'};
        final precache = source.contentPreCache();
        await source.loadStarted.future;

        final opened =
            (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
        expect(_titleOf(opened.kdbxFile), 'cached');
        source.gate.complete();
        await precache;
        expect(source.lastContent!.metadata, {'revision': 'speculative'});

        opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
          _title,
          PlainValue('edit on the cached version'),
        );
        source.savedMetadata = {'revision': 'saved'};
        await bloc.saveFile(opened.kdbxFile);
        await bloc.saveFile(opened.kdbxFile);
        expect(source.writtenMetadata, [
          {'revision': 'opened'},
          {'revision': 'saved'},
        ]);
      },
    );

    test(
      'failed reload does not let a save replace the unreadable file',
      () async {
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: Uint8List.fromList([0]),
          cachedMetadata: null,
        )..remoteMetadata = {'revision': 'unreadable'};
        final opened =
            (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
        source.gate.complete();

        await expectLater(
          bloc.reload(opened).drain<void>(),
          throwsA(isA<Error>()),
        );
        expect(source.lastContent!.metadata, {'revision': 'unreadable'});
        // A save must not replace what could not be read.
        await expectLater(
          bloc.saveFile(opened.kdbxFile),
          throwsA(isA<StoredFileUnreadableException>()),
        );
        expect(source.writtenBytes, isEmpty);
        source
          ..remote = versions.remote
          ..remoteMetadata = {'revision': 'readable'};
        await bloc.saveFile(opened.kdbxFile);
        expect(source.writtenMetadata.single, {'revision': 'readable'});
      },
    );

    test('a successful reload accepts the merged origin revision', () async {
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
        cachedMetadata: {'revision': 'opened'},
      )..remoteMetadata = {'revision': 'merged'};
      final opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
      source.gate.complete();

      expect(await bloc.reload(opened).last, ReloadStatus.merged);
      expect(_titleOf(opened.kdbxFile), 'remote');
      expect(
        bloc.openedFiles[source]!.kdbxFileContent.content,
        versions.cached,
      );
      // What was merged is the base now, not the bytes the vault was opened
      // from, so an origin that has not moved is not merged a second time.
      expect(await bloc.reload(opened).last, ReloadStatus.didNotChange);
      await bloc.saveFile(opened.kdbxFile);
      expect(source.writtenMetadata.single, {'revision': 'merged'});
    });

    test(
      'opening identical origin bytes accepts the refreshed revision',
      () async {
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.cached,
          cachedMetadata: {'revision': 'opened'},
        )..remoteMetadata = {'revision': 'refreshed'};
        source.gate.complete();

        final opened =
            (await bloc.openFile(source, _credentials).last).kdbxOpenedFile!;
        await bloc.saveFile(opened.kdbxFile);
        expect(source.writtenMetadata.single, {'revision': 'refreshed'});
      },
    );

    test(
      'identical origin bytes keep the vault mirrorable for AutoFill',
      () async {
        bloc.dispose();
        final mirror = _RecordingAutofillMirror();
        await newBloc(autofillMirror: mirror);
        final versions = await twoVersions();
        // A provider hands back its own buffer, never the cached one.
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: Uint8List.fromList(versions.cached),
          cachedMetadata: {'revision': 'opened'},
        )..remoteMetadata = {'revision': 'refreshed'};
        source.gate.complete();

        final opened =
            (await bloc.openFile(source, _credentials).last).kdbxOpenedFile!;
        expect(mirror.mirroredUuids, isEmpty);
        await bloc.updateOpenedFile(opened, (b) => b.autofillEnabled = true);
        expect(mirror.mirroredUuids, {source.uuid});
        expect(mirror.takePasskeys, {source.uuid});
        expect(mirror.synced, ['cached']);

        await bloc.saveFile(opened.kdbxFile);
        expect(source.writtenMetadata.single, {'revision': 'refreshed'});
      },
    );

    test(
      'an edit on a legacy cache is merged with the origin, not saved over it',
      () async {
        final versions = await twoVersions();
        final directory = await MemoryFileSystem.test().currentDirectory
            .createTemp();
        final provider = _RevisionCheckingProvider(
          _CachePaths(directory),
          versions.remote,
        );
        // What an interrupted two-file write left behind: the revision of
        // the newer origin beside the older bytes.
        await directory.childFile('legacy.kdbx').writeAsBytes(versions.cached);
        await directory
            .childFile('legacy.kdbx.json')
            .writeAsString(
              json.encode({
                'cacheSize': versions.cached.length,
                'metadata': {'revision': provider.revision},
              }),
            );
        final source = FileSourceCloudStorage(
          uuid: 'legacy',
          provider: provider,
          fileInfo: const {'id': 'remote'},
        );

        final opened =
            (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
        expect(_titleOf(opened.kdbxFile), 'cached');
        final group = opened.kdbxFile.body.rootGroup;
        final added = KdbxEntry.create(opened.kdbxFile, group);
        group.addEntry(added);
        added.setString(_title, PlainValue('edit on the legacy cache'));
        await bloc.saveFile(opened.kdbxFile);

        // The legacy marker itself never reaches the provider.
        expect(provider.savedAgainst, [
          {'revision': 1},
        ]);
        final saved = await _format.read(provider.bytes, _credentials);
        expect(
          saved.body.rootGroup.getAllEntries().map(
            (e) => e.getString(_title)?.getText(),
          ),
          unorderedEquals(['remote', 'edit on the legacy cache']),
        );

        // And the next save goes straight through on the revision it got.
        added.setString(_title, PlainValue('second edit'));
        await bloc.saveFile(opened.kdbxFile);
        expect(provider.savedAgainst.last, {'revision': 2});
        expect(provider.revision, 3);
      },
    );

    test('a reload cannot advance the revision of serialized bytes', () async {
      bloc.dispose();
      final format = _SaveGatedKdbxFormat();
      await newBloc(kdbxFormat: format);
      final versions = await twoVersions();
      final source =
          _GatedFileSource(
              cached: versions.cached,
              remote: versions.remote,
              cachedMetadata: {'revision': 'opened'},
            )
            ..remoteMetadata = {'revision': 'remote'}
            ..savedMetadata = {'revision': 'saved'};
      final opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
      source.gate.complete();

      // A reload waits for a save, but one can start while it is decrypting.
      format.trackReload = true;
      final reload = bloc.reload(opened).last;
      await format.reloadReading.future;
      final save = bloc.saveFile(opened.kdbxFile);
      await format.serialized.future;
      format.resumeReload.complete();
      await format.reloadRead.future;
      await Future<void>.delayed(Duration.zero);
      format.resumeSave.complete();
      await save;

      expect(source.writtenMetadata.single, {'revision': 'opened'});
      expect(await reload, ReloadStatus.didNotChange);
      expect(_titleOf(opened.kdbxFile), 'cached');
    });

    test('closing during serialization keeps the accepted revision', () async {
      bloc.dispose();
      final format = _SaveGatedKdbxFormat();
      await newBloc(kdbxFormat: format);
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
        cachedMetadata: {'revision': 'opened'},
      )..remoteMetadata = {'revision': 'speculative'};
      final opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
      source.gate.complete();
      await source.contentPreCache();

      final save = bloc.saveFile(opened.kdbxFile);
      await format.serialized.future;
      await bloc.close(opened.kdbxFile);
      // KDBX skips notifications on the closed stream and completes the write.
      format.resumeSave.complete();
      await save;
      expect(bloc.openedFiles[source], isNull);

      expect(source.writtenMetadata.single, {'revision': 'opened'});
    });
  });

  group('duplicate entries during background refresh', () {
    late _GatedFileSource source;
    late KdbxUuid id;

    setUp(() async {
      final file = _format.create(_credentials, 'test');
      final root = file.body.rootGroup;
      final original = KdbxEntry.create(file, root)..label = 'original';
      root.addEntry(original);
      id = original.uuid;
      final cached = await file.save();
      final duplicate = KdbxEntry.create(file, root)..label = 'duplicate';
      root.addEntry(duplicate);
      duplicate.forceSetUuid(id);
      source = _GatedFileSource(cached: cached, remote: await file.save())
        ..remoteMetadata = {'revision': 1};
      file.dispose();
    });

    Future<KdbxFile> refresh({bool edit = false}) async {
      final open = StreamIterator(bloc.openFile(source, _credentials));
      expect(await open.moveNext(), isTrue);
      final file = open.current.kdbxOpenedFile!.kdbxFile;
      if (edit) {
        bloc.createEntry(file: file).label = 'mine';
      }
      source.gate.complete();
      expect(await open.moveNext(), isFalse);
      expect(bloc.takePendingDuplicateUuidReport(), same(source));
      expect(bloc.takePendingDuplicateUuidReport(), isNull);
      expect(bloc.duplicateUuidsForRepair(file), {id});
      expect(source.writtenBytes, isEmpty);
      return file;
    }

    for (final edit in [false, true]) {
      test(
        'repairs incoming entries and keeps history (edit: $edit)',
        () async {
          final file = await refresh(edit: edit);
          expect(file.findDuplicateUuidObjects(), isEmpty);
          final held = file.body.rootGroup.entries.first;
          source.remoteMetadata = {'revision': 2};
          expect(await bloc.repairDuplicateUuidEntries(file), [id]);
          expect(source.writtenMetadata.single, {'revision': 2});
          expect(bloc.duplicateUuidsForRepair(file), isEmpty);
          expect(file.body.rootGroup.entries, contains(same(held)));
          final saved = await _format.read(source.remote, _credentials);
          expect(saved.duplicateUuidsOnOpen, isEmpty);
          final entries = saved.body.rootGroup.entries;
          final entry = entries.singleWhere((entry) => entry.uuid == id);
          expect(
            [entry, ...entry.history].map((e) => e.label),
            containsAll(['original', 'duplicate']),
          );
          if (edit) {
            expect(entries.map((e) => e.label), contains('mine'));
          }
        },
      );
    }

    test('a clean duplicate cache cannot resurrect removed entries', () async {
      final cloud = await _format.read(source.remote, _credentials);
      cloud.mergeDuplicateUuidEntries();
      cloud.deletePermanently(cloud.body.rootGroup.entries.single);
      cloud.body.deletedObjects.clear();
      source = _GatedFileSource(
        cached: source.remote,
        remote: await cloud.save(),
      );
      final file = await refresh();
      expect(await bloc.repairDuplicateUuidEntries(file), isEmpty);
      expect(file.body.rootGroup.entries, isEmpty);
      expect(file.isDirty, isFalse);
      expect(bloc.duplicateUuidsForRepair(file), isEmpty);
      expect(source.writtenBytes, isEmpty);
    });

    test('a merge keeps rescued copies through the first save', () async {
      final file = await refresh(edit: true);
      // Ordinary incoming revisions are pruned on merge. A rescued copy
      // must survive the repair even in a vault that disables history.
      file.body.meta.historyMaxItems.set(0);
      file.body.meta.historyMaxSize.set(1);
      expect(await bloc.repairDuplicateUuidEntries(file), [id]);
      final saved = await _format.read(source.remote, _credentials);
      expect(saved.body.meta.historyMaxItems.get(), 0);
      expect(saved.body.meta.historyMaxSize.get(), 1);
      final entry = saved.body.rootGroup.entries.singleWhere(
        (e) => e.uuid == id,
      );
      expect(
        [entry, ...entry.history].map((e) => e.label),
        containsAll(['original', 'duplicate']),
      );
    });

    test(
      'a failed upload leaves the repaired history ready to retry',
      () async {
        final file = await refresh();
        source.throwAfterWrite = true;
        await expectLater(
          bloc.repairDuplicateUuidEntries(file),
          throwsA(isA<DuplicateUuidRepairNotSavedException>()),
        );
        expect(file.isDirty, isTrue);
        expect(bloc.duplicateUuidsForRepair(file), isEmpty);
        source.throwAfterWrite = false;
        await bloc.saveFile(file);
        final saved = await _format.read(source.remote, _credentials);
        expect(saved.duplicateUuidsOnOpen, isEmpty);
        expect(saved.body.rootGroup.entries.single.history, isNotEmpty);
      },
    );

    test('an editor opened during repair blocks the write', () async {
      final file = await refresh();
      final repair = bloc.repairDuplicateUuidEntries(file);
      final release = bloc.holdBackgroundRefresh(file);
      await expectLater(repair, throwsA(isA<StorageConflictException>()));
      release();
      expect(source.writtenBytes, isEmpty);
      expect(bloc.duplicateUuidsForRepair(file), {id});
      expect(_titleOf(file), 'original');
    });

    test('a declined repair cannot discard the extra copy on save', () async {
      final file = await refresh();
      bloc.createEntry(file: file).label = 'edit';
      await expectLater(
        bloc.saveFile(file),
        throwsA(isA<StorageConflictException>()),
      );
      expect(source.writtenBytes, isEmpty);
      expect(bloc.takePendingDuplicateUuidReport(), isNull);
      expect(file.isDirty, isTrue);
    });

    test(
      'another device repaired the file while the dialog was open',
      () async {
        final file = await refresh();
        final remote = await _format.read(source.remote, _credentials);
        remote.mergeDuplicateUuidEntries();
        remote.body.rootGroup.entries.single.label = 'fixed elsewhere';
        source.remote = await remote.save();
        expect(await bloc.repairDuplicateUuidEntries(file), isEmpty);
        expect(_titleOf(file), 'fixed elsewhere');
        expect(bloc.duplicateUuidsForRepair(file), isEmpty);
        expect(source.writtenBytes, isEmpty);
      },
    );

    test(
      'the same duplicate on both sides is reported and repaired once',
      () async {
        final remote = await _format.read(source.remote, _credentials);
        source = _GatedFileSource(
          cached: source.remote,
          remote: await remote.save(),
        );
        final file = await refresh();
        expect(await bloc.repairDuplicateUuidEntries(file), [id]);
        expect(source.writtenBytes, hasLength(1));
        final saved = await _format.read(source.remote, _credentials);
        expect(saved.duplicateUuidsOnOpen, isEmpty);
        expect(saved.body.rootGroup.entries.single.history, isNotEmpty);
      },
    );
  });

  group('background reconciliation', () {
    test(
      'a cloud save before the first download checks the origin before writing',
      () async {
        final versions = await twoVersions();
        final provider = _RevisionCheckingProvider(
          _CachePaths(
            await MemoryFileSystem.test().currentDirectory.createTemp(),
          ),
          versions.remote,
        );
        final source = FileSourceCloudStorage(
          provider: provider,
          uuid: 'cached-cloud',
          fileInfo: const {'id': 'remote'},
          initialCachedContent: FileContent(
            versions.cached,
            null,
            FileContentSource.cache,
          ),
        );
        final opened =
            (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
        final file = opened.kdbxFile;
        final root = file.body.rootGroup;
        final added = KdbxEntry.create(file, root);
        root.addEntry(added);
        added.label = 'mine';
        await bloc.saveFile(file);
        expect(provider.savedAgainst.single, {'revision': 1});
        final saved = await _format.read(provider.bytes, _credentials);
        expect(
          saved.body.rootGroup.entries.map((e) => e.label),
          unorderedEquals(['mine', 'remote']),
        );
      },
    );

    test(
      'a clean refresh removes missing entries and keeps live handles',
      () async {
        bloc.dispose();
        final appData = _FakeAppDataBloc();
        await newBloc(appDataBloc: appData);
        final file = _format.create(_credentials, 'original');
        final folder = file.createGroup(
          parent: file.body.rootGroup,
          name: 'folder',
        );
        final keep = KdbxEntry.create(file, folder);
        final gone = KdbxEntry.create(file, folder);
        folder
          ..addEntry(keep)
          ..addEntry(gone);
        final cached = await file.save();
        file.deletePermanently(gone);
        file.body.deletedObjects.clear();
        file.body.meta.databaseName.set('updated');
        file.move(keep, file.body.rootGroup);
        keep.label = 'remote';
        final added = KdbxEntry.create(file, folder);
        folder.addEntry(added);
        final remote = await file.save();
        final source = _GatedFileSource(cached: cached, remote: remote)
          ..remoteMetadata = {'revision': 'fresh'};
        final open = StreamIterator(bloc.openFile(source, _credentials));
        expect(await open.moveNext(), isTrue);
        final vault = open.current.kdbxOpenedFile!.kdbxFile;
        appData.appData = appData.appData.rebuild(
          (b) => b.previousFiles.add(open.current.kdbxOpenedFile!.openedFile),
        );
        final root = vault.body.rootGroup;
        final group = root.groups.single;
        final held = group.entries.first;
        final removed = bloc.findEntryByUuid(gone.uuid.uuid)!;
        source.gate.complete();
        expect(await open.moveNext(), isTrue);
        expect(await open.moveNext(), isFalse);

        final updated = bloc.fileForKdbxFile(vault);
        expect(updated.kdbxFileContent.content, same(remote));
        expect(updated.openedFile.name, 'updated');
        expect(appData.appData.previousFiles.single.name, 'updated');
        expect(vault.body.rootGroup, same(root));
        expect(root.groups.single, same(group));
        expect(root.entries.single, same(held));
        expect(held.label, 'remote');
        expect(removed.isRemovedByMerge, isTrue);
        expect(bloc.findEntryByUuid(gone.uuid.uuid), isNull);
        expect(
          bloc.findEntryByUuid(added.uuid.uuid),
          same(group.entries.single),
        );
        expect(vault.isDirty, isFalse);
        expect(source.writtenBytes, isEmpty);
        held.label = 'edited';
        await bloc.saveFile(held.file);
        expect(source.writtenMetadata.single, {'revision': 'fresh'});
        final saved = await _format.read(source.remote, _credentials);
        expect(saved.body.rootGroup.entries.single.label, 'edited');
        expect(saved.body.rootGroup.getAllEntries(), hasLength(2));
      },
    );

    test(
      'an unrelated origin cannot replace the cache or be overwritten',
      () async {
        final versions = await twoVersions();
        final unrelated = await _format.create(_credentials, 'other').save();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: unrelated,
        );
        final open = StreamIterator(bloc.openFile(source, _credentials));
        expect(await open.moveNext(), isTrue);
        final cached = open.current.kdbxOpenedFile!;
        source.gate.complete();
        await expectLater(
          open.moveNext(),
          throwsA(isA<KdbxUnsupportedException>()),
        );
        expect(bloc.fileForKdbxFile(cached.kdbxFile), same(cached));
        expect(source.lastContent!.content, same(versions.cached));
        expect(_titleOf(cached.kdbxFile), 'cached');
        cached.kdbxFile.body.rootGroup.entries.single.label = 'mine';
        await expectLater(
          bloc.saveFile(cached.kdbxFile),
          throwsA(isA<KdbxUnsupportedException>()),
        );
        expect(source.writtenBytes, isEmpty);
        expect(_titleOf(cached.kdbxFile), 'mine');
        expect(cached.kdbxFile.isDirty, isTrue);
      },
    );

    test(
      'unsaved edits merge with a remote addition without writing',
      () async {
        final versions = await twoVersions();
        final origin = await _format.read(versions.cached, _credentials);
        final added = KdbxEntry.create(origin, origin.body.rootGroup);
        origin.body.rootGroup.addEntry(added);
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: await origin.save(),
        )..remoteMetadata = {'revision': 'merged'};
        final open = StreamIterator(bloc.openFile(source, _credentials));
        expect(await open.moveNext(), isTrue);
        final cached = open.current.kdbxOpenedFile!;
        final vault = cached.kdbxFile;
        final held = vault.body.rootGroup.entries.single;
        held.label = 'local';
        source.gate.complete();
        expect(await open.moveNext(), isTrue);
        expect(await open.moveNext(), isFalse);
        expect(bloc.findEntryByUuid(added.uuid.uuid), isNotNull);
        expect(held.label, 'local');
        expect(vault.isDirty, isTrue);
        expect(source.writtenBytes, isEmpty);
        expect(
          bloc.fileForKdbxFile(vault).kdbxFileContent,
          same(cached.kdbxFileContent),
        );
        await bloc.saveFile(vault);
        expect(source.writtenMetadata.single, {'revision': 'merged'});
        expect(
          (await _format.read(
            source.remote,
            _credentials,
          )).body.rootGroup.entries,
          hasLength(2),
        );
      },
    );
  });

  test('a blocked manual reload checks the origin again on save', () async {
    final versions = await twoVersions();
    final source = _GatedFileSource(
      cached: versions.cached,
      remote: versions.cached,
      cachedMetadata: null,
    )..gate.complete();
    final opened =
        (await bloc.openFile(source, _credentials).last).kdbxOpenedFile!;
    final file = opened.kdbxFile;
    final origin = await _format.read(versions.cached, _credentials);
    final root = origin.body.rootGroup;
    final added = KdbxEntry.create(origin, root);
    root.addEntry(added);
    added.label = 'remote';
    source.remote = await origin.save();
    final release = bloc.holdBackgroundRefresh(file);
    await expectLater(
      bloc.reload(opened).drain<void>(),
      throwsA(isA<StorageConflictException>()),
    );
    file.body.rootGroup.entries.single.label = 'typed';
    release();
    await bloc.saveFile(file);
    final saved = await _format.read(source.writtenBytes.single, _credentials);
    expect(
      saved.body.rootGroup.entries.map((e) => e.label),
      unorderedEquals(['typed', 'remote']),
    );
  });

  test('an interrupted preflight keeps the password needed to retry', () async {
    bloc.dispose();
    final format = _GatedKdbxFormat();
    await newBloc(kdbxFormat: format);
    final versions = await twoVersions();
    final source = _GatedFileSource(
      cached: versions.cached,
      remote: versions.remote,
    );
    final open = StreamIterator(bloc.openFile(source, _credentials));
    expect(await open.moveNext(), isTrue);
    final file = open.current.kdbxOpenedFile!.kdbxFile;
    final release = bloc.holdBackgroundRefresh(file);
    source.gate.complete();
    expect(await open.moveNext(), isFalse);
    release();

    final next = Credentials(ProtectedValue.fromString('new password'));
    final saving = bloc.saveFile(file, updateCredentials: next);
    await format.secondReadStarted.future;
    final otherEditor = bloc.holdBackgroundRefresh(file);
    format.gate.complete();
    await expectLater(saving, throwsA(isA<StorageConflictException>()));
    expect(source.writtenBytes, isEmpty);
    expect(file.credentials, same(_credentials));
    expect(file.isDirty, isFalse);

    otherEditor();
    await bloc.saveFile(file, updateCredentials: next);
    final saved = await _format.read(source.writtenBytes.single, next);
    expect(_titleOf(saved), 'remote');
  });

  test(
    'pending form text defers the origin until save even without an ETag',
    () async {
      final versions = await twoVersions();
      final origin = await _format.read(versions.cached, _credentials);
      final added = KdbxEntry.create(origin, origin.body.rootGroup);
      origin.body.rootGroup.addEntry(added);
      final source = _GatedFileSource(
        cached: versions.cached,
        cachedMetadata: null,
        remote: await origin.save(),
      );
      final open = StreamIterator(bloc.openFile(source, _credentials));
      expect(await open.moveNext(), isTrue);
      final cached = open.current.kdbxOpenedFile!;
      final file = cached.kdbxFile;
      final release = bloc.holdBackgroundRefresh(file);
      source.gate.complete();
      expect(await open.moveNext(), isFalse);
      expect(file.isDirty, isFalse);
      expect(source.lastContent!.content, same(versions.cached));
      expect(bloc.fileForKdbxFile(file), same(cached));
      final otherEditor = bloc.holdBackgroundRefresh(file);
      file.body.rootGroup.entries.single.label = 'typed';
      release();
      await expectLater(
        bloc.saveFile(file),
        throwsA(isA<StorageConflictException>()),
      );
      expect(source.writtenBytes, isEmpty);
      expect(file.isDirty, isTrue);
      otherEditor();
      await bloc.saveFile(file);
      final saved = await _format.read(
        source.writtenBytes.single,
        _credentials,
      );
      expect(
        saved.body.rootGroup.entries.map((e) => e.label),
        contains('typed'),
      );
      expect(
        saved.body.rootGroup.entries.map((e) => e.uuid),
        contains(added.uuid),
      );
      expect(file.isDirty, isFalse);
    },
  );

  // Simultaneous edits can tie to the second. The winner stays live and
  // the other version must be recoverable from the same entry's history.
  void expectBothEdits(KdbxFile file, String local) {
    final entry = file.body.rootGroup.entries.single;
    expect(
      [entry, ...entry.history].map((e) => e.label),
      containsAll([local, 'remote']),
    );
    expect(file.isDirty, isTrue);
  }

  group('a save racing the background remote load', () {
    test('survives the remote content that was already in flight', () async {
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );

      // Open the way select_file_screen does: take the first (cached) result
      // and leave the rest to the background.
      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);
      final opened = openIt.current.kdbxOpenedFile!;
      expect(_titleOf(opened.kdbxFile), 'cached');

      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );

      // The GET is out, carrying the pre-save content.
      await source.loadStarted.future;

      // This is the repair dialog: mutate and save, seconds after the open.
      opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('repaired'),
      );
      await bloc.saveFile(opened.kdbxFile);
      expect(opened.kdbxFile.isDirty, isFalse);
      expect(source.writtenBytes, hasLength(1));

      // Now the in-flight GET comes back with the content from before the
      // save.
      source.gate.complete();
      await background;

      expect(
        _titleOf(bloc.openedFiles[source]!.kdbxFile),
        'repaired',
        reason:
            'the background load replaced the saved file with the stale '
            'remote content it had fetched before the save',
      );
      expect(
        bloc.openedFiles[source]!.kdbxFile,
        same(opened.kdbxFile),
        reason:
            'the object the UI is holding was swapped out from under it for '
            'one built from older bytes',
      );
    });

    test('does not throw when the file still has unsaved changes', () async {
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );

      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);
      final opened = openIt.current.kdbxOpenedFile!;

      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );
      await source.loadStarted.future;

      opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('edited, not yet saved'),
      );
      expect(opened.kdbxFile.isDirty, isTrue);

      source.gate.complete();
      // Both call sites run this unawaited, so anything thrown here lands in
      // `PlatformDispatcher.instance.onError` and shows the user an
      // "Unexpected error" dialog for something they cannot act on.
      await expectLater(background, completes);

      expectBothEdits(opened.kdbxFile, 'edited, not yet saved');
      expect(bloc.openedFiles[source]!.kdbxFile, same(opened.kdbxFile));
    });

    test(
      'still picks up remote changes when nothing happened locally',
      () async {
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.remote,
        );

        final openIt = StreamIterator(bloc.openFile(source, _credentials));
        expect(await openIt.moveNext(), isTrue);
        expect(_titleOf(openIt.current.kdbxOpenedFile!.kdbxFile), 'cached');

        final background = bloc.continueLoadInBackground(
          openIt,
          debugName: 'test',
          fileSource: source,
        );
        await source.loadStarted.future;
        source.gate.complete();
        await background;

        expect(_titleOf(bloc.openedFiles[source]!.kdbxFile), 'remote');
      },
    );

    // The common case, and the one that has to be guarded before the
    // byte-equality shortcut rather than after it: the open file is kept
    // either way, but `content()` resuming past its yield would roll the
    // memory cache — and, for a cloud source, the cache on disk — back to the
    // bytes from the origin, which predate the save. The next save would then
    // send a stale revision and conflict with itself, and the next cold start
    // would open the content from before the save.
    test(
      'does not roll the cache back when the bytes happen to match',
      () async {
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.cached,
        );

        final openIt = StreamIterator(bloc.openFile(source, _credentials));
        expect(await openIt.moveNext(), isTrue);
        final opened = openIt.current.kdbxOpenedFile!;

        final background = bloc.continueLoadInBackground(
          openIt,
          debugName: 'test',
          fileSource: source,
        );
        await source.loadStarted.future;

        opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
          _title,
          PlainValue('repaired'),
        );
        final saved = await bloc.saveFile(opened.kdbxFile);

        source.gate.complete();
        await background;

        expect(_titleOf(bloc.openedFiles[source]!.kdbxFile), 'repaired');
        expect(
          source.lastContent!.content,
          same(saved.content),
          reason: 'the cache was rolled back to the content from the origin',
        );
      },
    );

    // On a phone Argon2 takes long enough for the user to save during
    // decryption. The old refresh must lose to that save.
    test('survives a save made while the remote copy is decrypting', () async {
      final format = _GatedKdbxFormat();
      await newBloc(kdbxFormat: format);
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );

      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);
      final opened = openIt.current.kdbxOpenedFile!;

      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );
      await source.loadStarted.future;
      source.gate.complete();
      await format.secondReadStarted.future;

      opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('repaired'),
      );
      await bloc.saveFile(opened.kdbxFile);

      final saved = await _format.read(
        source.writtenBytes.single,
        _credentials,
      );
      final entry = saved.body.rootGroup.entries.single;
      expect(
        [entry, ...entry.history].map((e) => e.label),
        containsAll(['repaired', 'remote']),
      );
      format.gate.complete();
      await background;

      expect(_titleOf(bloc.openedFiles[source]!.kdbxFile), entry.label);
      expect(opened.kdbxFile.isDirty, isFalse);
      expect(bloc.openedFiles[source]!.kdbxFile, same(opened.kdbxFile));
    });

    test(
      'keeps an unsaved edit made while the remote copy is decrypting',
      () async {
        final format = _GatedKdbxFormat();
        await newBloc(kdbxFormat: format);
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.remote,
        );

        final openIt = StreamIterator(bloc.openFile(source, _credentials));
        expect(await openIt.moveNext(), isTrue);
        final opened = openIt.current.kdbxOpenedFile!;

        final background = bloc.continueLoadInBackground(
          openIt,
          debugName: 'test',
          fileSource: source,
        );
        await source.loadStarted.future;
        source.gate.complete();
        await format.secondReadStarted.future;

        opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
          _title,
          PlainValue('edited, not yet saved'),
        );

        format.gate.complete();
        await expectLater(background, completes);

        // Not merely "the edit is still there": the file has to be the same
        // object, or `fileForKdbxFile` throws when the user saves it.
        expect(bloc.openedFiles[source]!.kdbxFile, same(opened.kdbxFile));
        expectBothEdits(opened.kdbxFile, 'edited, not yet saved');
      },
    );

    test('does not reopen a database that was locked meanwhile', () async {
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );

      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);

      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );
      await source.loadStarted.future;

      await bloc.closeAllFiles(clearQuickUnlock: false);
      expect(bloc.openedFiles.length, 0);

      source.gate.complete();
      await expectLater(background, completes);

      expect(
        bloc.openedFiles.length,
        0,
        reason: 'the background load put the locked database back',
      );
    });

    // A rename is `saveAs(file, fileSource.copyWithDatabaseName(name))`, so
    // the write lands on a different FileSource instance that is merely `==`
    // to this one. Anything keyed on the source instance is blind to it; what
    // catches it is the identity of the installed state, and a mark keyed by
    // the KdbxFile, which a rename does not replace.
    test('survives a rename made while the load was in flight', () async {
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );

      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);
      final opened = openIt.current.kdbxOpenedFile!;

      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );
      await source.loadStarted.future;

      opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('repaired'),
      );
      await bloc.saveAs(opened, source.copyWithDatabaseName('renamed'));

      source.gate.complete();
      await expectLater(background, completes);

      expect(_titleOf(bloc.openedFiles[source]!.kdbxFile), 'repaired');
      expect(bloc.openedFiles[source]!.kdbxFile, same(opened.kdbxFile));
    });

    // Credential changes dirty metadata even when the object set is empty.
    test(
      'survives a master password change that is still being written',
      () async {
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.remote,
        );

        final openIt = StreamIterator(bloc.openFile(source, _credentials));
        expect(await openIt.moveNext(), isTrue);
        final opened = openIt.current.kdbxOpenedFile!;

        final background = bloc.continueLoadInBackground(
          openIt,
          debugName: 'test',
          fileSource: source,
        );
        await source.loadStarted.future;

        source.writeGate = Completer<void>();
        final newCredentials = Credentials(
          ProtectedValue.fromString('hunter2'),
        );
        final saving = bloc.saveFile(
          opened.kdbxFile,
          updateCredentials: newCredentials,
        );
        await source.writeStarted.future;
        expect(
          opened.kdbxFile.isDirty,
          isTrue,
          reason: 'a password change is pending until the write succeeds',
        );

        // The GET from before the save comes back mid-write.
        source.gate.complete();
        await expectLater(background, completes);

        source.writeGate!.complete();
        await saving;

        expect(bloc.openedFiles[source]!.kdbxFile, same(opened.kdbxFile));
        expect(
          bloc.openedFiles[source]!.kdbxFile.credentials,
          same(newCredentials),
          reason:
              'the open file was reverted to one read with the old password',
        );
      },
    );

    // Save As keeps the same KdbxFile but changes the source during decryption.
    test(
      'drops a load after the database was saved to another source',
      () async {
        final format = _GatedKdbxFormat();
        await newBloc(kdbxFormat: format);
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.remote,
        );

        final openIt = StreamIterator(bloc.openFile(source, _credentials));
        expect(await openIt.moveNext(), isTrue);
        final opened = openIt.current.kdbxOpenedFile!;

        final background = bloc.continueLoadInBackground(
          openIt,
          debugName: 'test',
          fileSource: source,
        );
        await source.loadStarted.future;
        // Let the content from the origin arrive and start decrypting.
        source.gate.complete();
        await format.secondReadStarted.future;

        final other = _PlainFileSource();
        final movedTo = await bloc.saveAs(opened, other);

        format.gate.complete();
        await expectLater(background, completes);

        expect(bloc.openedFiles[source], isNull);
        expect(bloc.openedFiles[other]!.kdbxFile, same(movedTo.kdbxFile));
      },
    );

    // updateOpenedFile used to copy kdbxFile and kdbxFileContent out of the
    // argument it was given, and callers hold that across other operations:
    // ManageFile keeps its `_file` across its own rename and throws the saveAs
    // result away. Changing a colour afterwards reinstated the content the
    // file was read from, which made the rename's save invisible again.
    test('survives a colour change made from a stale opened file', () async {
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );

      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);
      final stale = openIt.current.kdbxOpenedFile!;

      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );
      await source.loadStarted.future;

      stale.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('repaired'),
      );
      await bloc.saveAs(stale, source.copyWithDatabaseName('renamed'));
      // `stale` is now the pre-rename object, which is what ManageFile holds.
      await bloc.updateOpenedFile(stale, (b) => b..colorCode = 0xff00ff00);

      source.gate.complete();
      await expectLater(background, completes);

      expect(_titleOf(bloc.openedFiles[source]!.kdbxFile), 'repaired');
      expect(bloc.openedFiles[source]!.openedFile.colorCode, 0xff00ff00);
      // The OpenedFile the colour lands on has to be the renamed one too, or
      // the colour change quietly writes the pre-rename record back.
      expect(
        bloc.openedFiles[source]!.openedFile.sourcePath,
        'gated://renamed.kdbx',
      );
    });

    // updateOpenedFile looks the open file up, then awaits the mirror and the
    // app data — file, keychain and app-data i/o — and only then republishes.
    // A save finishing inside that window installs the content it wrote, so
    // republishing what was looked up beforehand puts the pre-save content
    // object back and makes the save invisible all over again.
    test(
      'survives a save that finishes while a setting is being stored',
      () async {
        final appData = _GatedUpdateAppDataBloc();
        await newBloc(appDataBloc: appData);
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.remote,
        );

        final openIt = StreamIterator(bloc.openFile(source, _credentials));
        expect(await openIt.moveNext(), isTrue);
        final opened = openIt.current.kdbxOpenedFile!;

        final background = bloc.continueLoadInBackground(
          openIt,
          debugName: 'test',
          fileSource: source,
        );
        await source.loadStarted.future;

        // The user opens the database settings and picks a colour.
        final updating = bloc.updateOpenedFile(
          opened,
          (b) => b..colorCode = 0xff00ff00,
        );
        await appData.updateStarted.future;

        // Their earlier edit's save lands while that is still being stored.
        opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
          _title,
          PlainValue('repaired'),
        );
        await bloc.saveFile(opened.kdbxFile);

        appData.gate.complete();
        await updating;

        source.gate.complete();
        await expectLater(background, completes);

        expect(_titleOf(bloc.openedFiles[source]!.kdbxFile), 'repaired');
        expect(
          bloc.openedFiles[source]!.openedFile.colorCode,
          0xff00ff00,
          reason: 'the setting the user changed was dropped',
        );
      },
    );

    // Back when the mark was released as soon as the save returned, the
    // written content had to be installed before anything that could end the
    // save early. It used to be installed last of all, after the analytics
    // calls and after the quick unlock store. Changing the
    // master password on a database in quick unlock has to re-authenticate.
    // The mark is sticky now and covers this on its own, but the ordering is
    // still right and this pins it.
    test('survives a save that writes and then throws', () async {
      await newBloc(analytics: _FakeAnalytics(throwFromTrackTiming: true));
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );

      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);
      final opened = openIt.current.kdbxOpenedFile!;

      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );
      await source.loadStarted.future;

      final newCredentials = Credentials(ProtectedValue.fromString('hunter2'));
      await expectLater(
        bloc.saveFile(opened.kdbxFile, updateCredentials: newCredentials),
        throwsA(isStateError),
      );
      expect(
        source.writtenBytes,
        hasLength(1),
        reason: 'the premise: the bytes did reach the origin',
      );
      expect(opened.kdbxFile.isDirty, isFalse);

      source.gate.complete();
      await expectLater(background, completes);

      expect(bloc.openedFiles[source]!.kdbxFile, same(opened.kdbxFile));
      expect(
        source.lastContent!.content,
        same(source.writtenBytes.single),
        reason: 'the cache was rolled back over content already at the origin',
      );
    });

    // The gap a mark released at the end of the save cannot cover, and the
    // reason this one is sticky. When the write itself throws *after* the
    // bytes reached the origin — a dropped response, a timeout after the PUT
    // went through — `contentWrite` throws, so the written content is never
    // installed, and `KdbxFormat.save` never reaches `onSaved`. The old
    // download must not be merged using the changed credentials either.
    test('survives a write that reaches the origin and then throws', () async {
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      )..throwAfterWrite = true;

      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);
      final opened = openIt.current.kdbxOpenedFile!;

      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );
      await source.loadStarted.future;

      final newCredentials = Credentials(ProtectedValue.fromString('hunter2'));
      await expectLater(
        bloc.saveFile(opened.kdbxFile, updateCredentials: newCredentials),
        throwsA(isA<_WriteFailedAfterOrigin>()),
      );

      expect(
        source.writtenBytes,
        hasLength(1),
        reason: 'the bytes did reach the origin',
      );
      expect(
        opened.kdbxFile.isDirty,
        isTrue,
        reason: 'a failed write leaves changed credentials dirty',
      );
      expect(
        bloc.openedFiles[source]!.kdbxFileContent,
        same(opened.kdbxFileContent),
        reason: 'the written content was never installed',
      );

      source.gate.complete();
      await expectLater(background, completes);

      expect(bloc.openedFiles[source]!.kdbxFile, same(opened.kdbxFile));
      expect(
        _titleOf(bloc.openedFiles[source]!.kdbxFile),
        'cached',
        reason: 'the open database was replaced by pre-save origin content',
      );
    });
  });

  group('autofill revocation', () {
    /// A vault with one login which AutoFill can offer.
    Future<_PlainFileSource> websiteVault() async {
      final file = _format.create(_credentials, 'test');
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      entry
        ..setString(KdbxKeyCommon.URL, PlainValue('https://example.com'))
        ..setString(KdbxKeyCommon.PASSWORD, PlainValue('made up'));
      return _PlainFileSource()..written = await file.save();
    }

    /// What the system is told to offer, as on a Mac with the extension.
    ///
    /// [onCall] runs before the system answers.
    List<Map<Object?, Object?>> recordIdentityCalls({
      Future<void> Function(String method)? onCall,
    }) {
      const channel = MethodChannel(
        'design.codeux.authpass/autofill_identities',
      );
      final messenger =
          TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      final calls = <Map<Object?, Object?>>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'replaceIdentities') {
          calls.add(call.arguments as Map<Object?, Object?>);
        }
        await onCall?.call(call.method);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      bloc.autofillIdentities.macAutofill = const MacAutofill(
        appGroup: 'group.test',
        container: '',
      );
      return calls;
    }

    test('a failed opt-out leaves the setting enabled for retry', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror()..canRemove = false;
      final appData = _FakeAppDataBloc(autofillEnabled: true);
      await newBloc(appDataBloc: appData, autofillMirror: mirror);
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );
      final opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
      Future<KdbxOpenedFile> optOut() =>
          bloc.updateOpenedFile(opened, (b) => b.autofillEnabled = false);

      await expectLater(optOut(), throwsA(isA<AutofillRevocationException>()));
      expect(appData.updates, 0);
      expect(
        bloc.openedFiles[source]!.openedFile.autofillEnabledOrDefault,
        isTrue,
      );
      expect(mirror.synced, ['cached']);
      // Still on, so AutoFill has to go on working.
      expect(mirror.uuidsWithKey, {source.uuid});

      mirror.canRemove = true;
      final removalStarted = mirror.removalStarted = Completer<void>();
      final resumeRemoval = mirror.resumeRemoval = Completer<void>();
      final retry = optOut();
      await removalStarted.future;
      try {
        expect(appData.updates, 0);
        await bloc.saveFile(opened.kdbxFile);
        expect(mirror.synced, ['cached']);
      } finally {
        resumeRemoval.complete();
      }
      expect((await retry).openedFile.autofillEnabledOrDefault, isFalse);
      expect(appData.updates, 1);
    });

    // The background load swaps in a new [KdbxFile] for the same source. An
    // opt-out which was looking at the old one used to store the setting,
    // revoke the mirror and then find nothing to publish to, so the open file
    // went on saying "enabled" and its next save mirrored the vault again.
    test('an opt-out overtaken by the background load still holds', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror();
      final appData = _FakeAppDataBloc(autofillEnabled: true);
      await newBloc(appDataBloc: appData, autofillMirror: mirror);
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );
      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);
      final opened = openIt.current.kdbxOpenedFile!;
      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );
      await source.loadStarted.future;

      final removalStarted = mirror.removalStarted = Completer<void>();
      final resumeRemoval = mirror.resumeRemoval = Completer<void>();
      final optOut = bloc.updateOpenedFile(
        opened,
        (b) => b.autofillEnabled = false,
      );
      await removalStarted.future;
      mirror.removalStarted = null;
      mirror.resumeRemoval = null;
      source.gate.complete();
      await background;
      resumeRemoval.complete();
      await optOut;

      expect(appData.updates, 1);
      final current = bloc.openedFiles[source]!;
      expect(_titleOf(current.kdbxFile), 'remote');
      expect(current.openedFile.autofillEnabledOrDefault, isFalse);
      await bloc.saveFile(current.kdbxFile);
      expect(mirror.synced, ['cached']);
    });

    // What `ManageFile` does when it was opened before the background load
    // finished: it still holds the [KdbxOpenedFile] that load replaced.
    test('an opt-out through a replaced file reaches the open one', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror();
      final appData = _FakeAppDataBloc(autofillEnabled: true);
      await newBloc(appDataBloc: appData, autofillMirror: mirror);
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );
      final openIt = StreamIterator(bloc.openFile(source, _credentials));
      expect(await openIt.moveNext(), isTrue);
      final stale = openIt.current.kdbxOpenedFile!;
      final background = bloc.continueLoadInBackground(
        openIt,
        debugName: 'test',
        fileSource: source,
      );
      await source.loadStarted.future;
      source.gate.complete();
      await background;
      expect(mirror.synced, ['cached', 'remote']);
      expect(bloc.holdsAutofillKeyFor(versions.cached), isFalse);
      expect(bloc.holdsAutofillKeyFor(versions.remote), isTrue);

      await bloc.updateOpenedFile(stale, (b) => b.autofillEnabled = false);
      expect(appData.updates, 1);
      expect(mirror.removed, [source.uuid]);
      final current = bloc.openedFiles[source]!;
      expect(_titleOf(current.kdbxFile), 'remote');
      expect(current.openedFile.autofillEnabledOrDefault, isFalse);
      await bloc.saveFile(current.kdbxFile);
      expect(mirror.synced, ['cached', 'remote']);
    });

    // The derived key is kept against the bytes it opens, and the file source
    // goes on caching those bytes after the vault is gone - across a lock too,
    // because quick unlock holds on to the source.
    group('the key kept for the mirror', () {
      late _GatedFileSource source;
      late KdbxOpenedFile opened;

      setUp(() async {
        bloc.dispose();
        await newBloc(
          appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
          autofillMirror: _RecordingAutofillMirror()..resumeClear.complete(),
          quickUnlockStorage: _RecordingQuickUnlockStorage(),
        );
        final versions = await twoVersions();
        source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.remote,
        );
        opened =
            (await bloc
                    .openFile(source, _credentials, addToQuickUnlock: true)
                    .first)
                .kdbxOpenedFile!;
        await bloc.saveFile(opened.kdbxFile);
        expect(bloc.holdsAutofillKeyFor(source.cached!.content), isTrue);
      });

      test('does not outlive a lock', () async {
        await bloc.closeAllFiles(clearQuickUnlock: false);
        expect(bloc.hasQuickUnlockOpen(), isTrue);
        expect(bloc.holdsAutofillKeyFor(source.cached!.content), isFalse);
      });

      test('does not outlive a close', () async {
        await bloc.close(opened.kdbxFile);
        expect(bloc.holdsAutofillKeyFor(source.cached!.content), isFalse);
      });

      test('is dropped by a save which outlasts the lock', () async {
        source.writeGate = Completer<void>();
        final saving = bloc.saveFile(opened.kdbxFile);
        await pumpEventQueue();
        await bloc.closeAllFiles(clearQuickUnlock: false);
        source.writeGate!.complete();
        await saving;
        expect(bloc.openedFiles[source], isNull);
        expect(source.writtenBytes, hasLength(2));
        expect(bloc.holdsAutofillKeyFor(source.cached!.content), isFalse);
      });

      test('does not stay with the source a Save As left', () async {
        await bloc.saveAs(opened, _PlainFileSource());
        expect(bloc.holdsAutofillKeyFor(source.cached!.content), isFalse);
      });
    });

    test('locking tells the macOS extension and keeps its copies', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror();
      await newBloc(
        appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
        autofillMirror: mirror,
      );
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );
      await bloc.openFile(source, _credentials).first;
      expect(mirror.locks, 0);
      await bloc.closeAllFiles(clearQuickUnlock: false);
      expect(mirror.locks, 1);
      expect(mirror.uuidsWithKey, {source.uuid});
    });

    test('macOS turning AutoFill on copies what is open, off removes '
        'every copy', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror()
        ..macAutofill = const MacAutofill(appGroup: 'group.test', container: '')
        ..canClear = false
        ..resumeClear.complete();
      await newBloc(
        appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
        autofillMirror: mirror,
      );
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );
      await bloc.openFile(source, _credentials).first;
      expect(mirror.synced, ['cached']);

      await bloc.followMacAutofillSwitch(null);
      expect(mirror.synced, ['cached']);
      expect(mirror.switchedOn, isNull);
      await bloc.followMacAutofillSwitch(true);
      expect(mirror.switchedOn, isTrue);
      expect(mirror.synced, ['cached', 'cached']);
      await bloc.followMacAutofillSwitch(true);
      expect(mirror.synced, ['cached', 'cached']);

      expect(mirror.clears, 0);
      await bloc.followMacAutofillSwitch(false);
      expect(mirror.clears, 1);
      expect(mirror.switchedOn, isFalse);
      // The first attempt failed, so it has to be tried again. Then never.
      mirror.canClear = true;
      await bloc.followMacAutofillSwitch(false);
      await bloc.followMacAutofillSwitch(false);
      expect(mirror.clears, 2);
    });

    test('opening a disabled vault revokes a stale mirror', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror();
      await newBloc(autofillMirror: mirror);
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );
      await bloc.openFile(source, _credentials).first;
      expect(mirror.removed, [source.uuid]);
      expect(mirror.synced, isEmpty);
    });

    test('a close goes ahead when the mirror cannot be removed', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror()..canRemove = false;
      final unlock = _RecordingQuickUnlockStorage();
      final appData = _FakeAppDataBloc(autofillEnabled: true);
      await newBloc(
        appDataBloc: appData,
        autofillMirror: mirror,
        quickUnlockStorage: unlock,
      );
      final delegate = bloc.delegate = _CountingDelegate();
      final versions = await twoVersions();
      final source = _GatedFileSource(
        cached: versions.cached,
        remote: versions.remote,
      );
      final opened =
          (await bloc
                  .openFile(
                    source,
                    _credentials,
                    addToQuickUnlock: true,
                  )
                  .first)
              .kdbxOpenedFile!;

      await bloc.close(opened.kdbxFile);
      expect(bloc.openedFiles.values, isEmpty);
      expect(unlock.lastWritten, isEmpty);
      expect(bloc.holdsAutofillKeyFor(source.cached!.content), isFalse);
      expect(delegate.copiesNotRemoved, 1);
      expect(appData.copiesToRemove, {source.uuid});
      expect(mirror.mirroredUuids, {source.uuid});
      expect(mirror.uuidsWithKey, isEmpty);

      // Still failing: nothing new to tell, and nothing forgotten.
      await bloc.retryAutofillRemovals();
      expect(delegate.copiesNotRemoved, 1);
      expect(appData.copiesToRemove, {source.uuid});
      expect(mirror.mirroredUuids, {source.uuid});

      // The app was killed, and starts again.
      bloc.dispose();
      mirror.canRemove = true;
      await newBloc(appDataBloc: appData, autofillMirror: mirror);
      await bloc.retryAutofillRemovals();
      expect(mirror.mirroredUuids, isEmpty);
      expect(appData.copiesToRemove, isEmpty);

      mirror.removed.clear();
      await bloc.retryAutofillRemovals();
      expect(mirror.removed, isEmpty);
    });

    test('a hidden vault loses its copy later if it stays at first', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror();
      final appData = _FakeAppDataBloc(autofillEnabled: true);
      await newBloc(
        appDataBloc: appData,
        autofillMirror: mirror,
        quickUnlockStorage: _RecordingQuickUnlockStorage(),
      );
      final delegate = bloc.delegate = _CountingDelegate();
      final versions = await twoVersions();
      for (final uuid in ['hidden', 'other']) {
        final source = _PlainFileSource(uuid: uuid)..written = versions.cached;
        await bloc.openFile(source, _credentials, addToQuickUnlock: true).first;
        await bloc.closeAllFiles(clearQuickUnlock: false);
      }
      expect(mirror.mirroredUuids, {'hidden', 'other'});

      mirror.canRemove = false;
      await bloc.hideFromAutofill('hidden');
      expect(mirror.uuidsWithKey, {'other'});
      expect(appData.copiesToRemove, {'hidden'});
      expect(delegate.copiesNotRemoved, 1);

      mirror.canRemove = true;
      await bloc.retryAutofillRemovals();
      expect(mirror.mirroredUuids, {'other'});
      expect(appData.copiesToRemove, isEmpty);
    });

    test('a vault hidden while open gets a copy only once it is opened '
        'again', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror()..canRemove = false;
      final appData = _FakeAppDataBloc(autofillEnabled: true);
      await newBloc(appDataBloc: appData, autofillMirror: mirror);
      final versions = await twoVersions();
      final source = _PlainFileSource()..written = versions.cached;
      final opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
      expect(mirror.synced, hasLength(1));

      await bloc.hideFromAutofill(source.uuid);
      await bloc.saveFile(opened.kdbxFile);
      expect(mirror.synced, hasLength(1));
      // Being open is no reason to keep what is left of it.
      mirror.canRemove = true;
      await bloc.retryAutofillRemovals();
      expect(mirror.mirroredUuids, isEmpty);
      await bloc.closeAllFiles(clearQuickUnlock: false);
      expect(mirror.mirroredUuids, isEmpty);

      await bloc.openFile(source, _credentials).first;
      expect(mirror.mirroredUuids, {source.uuid});
    });

    test('hiding a vault wins over suggestions on their way', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror();
      await newBloc(
        appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
        autofillMirror: mirror,
      );
      final calls = recordIdentityCalls();
      final source = await websiteVault();
      mirror.left.add(source.uuid);
      final opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
      expect(calls.single['identities'], hasLength(1));

      late final Future<void> hiding;
      mirror.onWaitingPasskeys = () async {
        mirror.onWaitingPasskeys = null;
        hiding = bloc.hideFromAutofill(source.uuid);
        // Long enough to overtake the save, if nothing prevents that.
        await pumpEventQueue();
      };
      await bloc.saveFile(opened.kdbxFile);
      await hiding;
      expect(calls.last['identities'], isEmpty);
      expect(calls.last['keep'], isEmpty);
    });

    // The system reads what it has before it replaces that, and would bring back
    // what was removed in between.
    test('hiding a vault waits for suggestions on their way', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror();
      await newBloc(
        appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
        autofillMirror: mirror,
      );
      final events = <String>[];
      Future<void>? hiding;
      recordIdentityCalls(
        onCall: (method) async {
          events.add(method);
          if (method == 'replaceIdentities') {
            hiding ??= bloc.hideFromAutofill('locked');
            await pumpEventQueue();
            events.add('replaced');
          }
        },
      );
      final source = await websiteVault();
      mirror.left.add(source.uuid);
      await bloc.openFile(source, _credentials).first;
      await hiding;
      expect(events, ['replaceIdentities', 'replaced', 'removeVault']);
    });

    test(
      'Windows hears which vault was closed, and nothing of a lock',
      () async {
        bloc.dispose();
        await newBloc(
          appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
          quickUnlockStorage: _RecordingQuickUnlockStorage(),
          autofillMirror: _RecordingAutofillMirror()..resumeClear.complete(),
        );
        final changes = <({String? closed, String? hidden, bool everything})>[];
        bloc.onAutofillChanged =
            ({closed, hidden, everythingClosed = false}) async => changes.add((
              closed: closed,
              hidden: hidden,
              everything: everythingClosed,
            ));
        final source = await websiteVault();
        Future<KdbxFile> open() async =>
            (await bloc.openFile(source, _credentials).first)
                .kdbxOpenedFile!
                .kdbxFile;

        await bloc.saveFile(await open());
        await bloc.closeAllFiles(clearQuickUnlock: false);
        expect(changes, isNotEmpty);
        expect(changes.toSet(), {
          (closed: null, hidden: null, everything: false),
        });

        final file = await open();
        changes.clear();
        await bloc.close(file);
        expect(changes, [
          (closed: source.uuid, hidden: null, everything: false),
        ]);

        changes.clear();
        await bloc.hideFromAutofill('locked');
        expect(changes, [(closed: null, hidden: 'locked', everything: false)]);

        changes.clear();
        await bloc.closeAllFiles(clearQuickUnlock: true);
        expect(changes, [(closed: null, hidden: null, everything: true)]);
      },
    );

    test('Windows forgets the old uuid of a file chosen again', () async {
      bloc.dispose();
      OpenedFile record(String uuid) => OpenedFile.fromFileSource(
        FileSourceUrl(Uri.https('example.invalid', 'same'), uuid: uuid),
        'Vault',
      );
      final appData = _FakeAppDataBloc(autofillEnabled: true)
        ..record = record
        ..appData = AppData((b) => b.previousFiles.add(record('before')));
      // Without a mirror, as on Windows.
      await newBloc(appDataBloc: appData);
      final gone = <String?>[];
      bloc.onAutofillChanged =
          ({closed, hidden, everythingClosed = false}) async =>
              gone.add(closed);
      final written = (await websiteVault()).written;
      final again = _PlainFileSource(uuid: 'again')..written = written;
      await bloc.openFile(again, _credentials).last;
      expect(gone, ['before']);
    });

    test('a vault which moved does not count as locked', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror()..canRemove = false;
      final appData = _FakeAppDataBloc(autofillEnabled: true);
      await newBloc(appDataBloc: appData, autofillMirror: mirror);
      final calls = recordIdentityCalls();
      final source = await websiteVault();
      final output = _PlainFileSource(uuid: 'moved');
      mirror.left.addAll([source.uuid, output.uuid]);
      appData.appData = AppData(
        (b) => b.previousFiles.add(
          OpenedFile.fromFileSource(
            FileSourceUrl(
              Uri.https('example.invalid', 'before'),
              uuid: source.uuid,
            ),
            'Before',
          ),
        ),
      );
      final opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
      await bloc.saveAs(opened, output);
      expect(calls.last['identities'], hasLength(1));
      expect(calls.last['keep'], isEmpty);
    });

    test('opening a vault keeps the suggestions of locked ones', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror();
      final appData = _FakeAppDataBloc(autofillEnabled: true);
      await newBloc(
        appDataBloc: appData,
        autofillMirror: mirror,
        quickUnlockStorage: _RecordingQuickUnlockStorage(),
      );
      final calls = recordIdentityCalls();
      final source = await websiteVault();
      mirror.left.addAll([
        'locked',
        'switched-off',
        'not-listed',
        'left-over',
        source.uuid,
      ]);
      OpenedFile record(String uuid, {bool? autofill}) =>
          OpenedFile.fromFileSource(
            FileSourceUrl(Uri.https('example.invalid', uuid), uuid: uuid),
            'Vault',
            (b) => b.autofillEnabled = autofill,
          );
      appData.appData = AppData(
        (b) => b
          ..autofillCopiesToRemove.add('left-over')
          ..previousFiles.addAll([
            record('locked'),
            record('switched-off', autofill: false),
            record('left-over'),
            record(source.uuid),
          ]),
      );
      final opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
      expect(calls.last['identities'], hasLength(1));
      expect(calls.last['keep'], ['locked']);

      // Its copy is still in the manifest here, as if removing it had failed.
      await bloc.close(opened.kdbxFile);
      expect(calls.last['identities'], isEmpty);
      expect(calls.last['keep'], ['locked']);

      await bloc.hideFromAutofill('locked');
      await bloc.openFile(source, _credentials).first;
      expect(calls.last['keep'], isEmpty);

      mirror.resumeClear.complete();
      await bloc.closeAllFiles(clearQuickUnlock: true);
      expect(calls.last['identities'], isEmpty);
      expect(calls.last['keep'], isEmpty);
    });

    test('a removal is still retried when it could not be stored', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror()..canRemove = false;
      final appData = _ReadOnlyAppDataBloc();
      await newBloc(appDataBloc: appData, autofillMirror: mirror);
      final versions = await twoVersions();
      final source = _PlainFileSource()..written = versions.cached;
      final opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;

      await bloc.close(opened.kdbxFile);
      expect(appData.copiesToRemove, isEmpty);
      mirror.canRemove = true;
      await bloc.retryAutofillRemovals();
      expect(mirror.mirroredUuids, isEmpty);
    });

    group('a vault opened again after a failed removal', () {
      late _RecordingAutofillMirror mirror;
      late _FakeAppDataBloc appData;
      late _PlainFileSource source;

      setUp(() async {
        bloc.dispose();
        mirror = _RecordingAutofillMirror()..canRemove = false;
        appData = _FakeAppDataBloc(autofillEnabled: true);
        await newBloc(appDataBloc: appData, autofillMirror: mirror);
        final versions = await twoVersions();
        source = _PlainFileSource()..written = versions.cached;
        final opened =
            (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
        await bloc.close(opened.kdbxFile);
        expect(appData.copiesToRemove, {source.uuid});
        mirror.canRemove = true;
        mirror.removed.clear();
      });

      test('keeps its mirror', () async {
        await bloc.openFile(source, _credentials).first;
        expect(appData.copiesToRemove, isEmpty);
        await bloc.retryAutofillRemovals();
        expect(mirror.removed, isEmpty);
        expect(mirror.mirroredUuids, {source.uuid});
      });

      test('gets its mirror back from a retry it overtook', () async {
        final removalStarted = mirror.removalStarted = Completer<void>();
        final resumeRemoval = mirror.resumeRemoval = Completer<void>();
        final retry = bloc.retryAutofillRemovals();
        await removalStarted.future;
        mirror.removalStarted = null;
        await bloc.openFile(source, _credentials).first;
        resumeRemoval.complete();
        await retry;
        expect(mirror.removed, [source.uuid]);
        expect(mirror.mirroredUuids, {source.uuid});
      });
    });

    test('a vault switched on after a failed removal keeps its mirror when '
        'locked', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror()..canRemove = false;
      final appData = _FakeAppDataBloc();
      await newBloc(
        appDataBloc: appData,
        autofillMirror: mirror,
        quickUnlockStorage: _RecordingQuickUnlockStorage(),
      );
      final versions = await twoVersions();
      final source = _PlainFileSource()..written = versions.cached;
      final opened =
          (await bloc
                  .openFile(source, _credentials, addToQuickUnlock: true)
                  .first)
              .kdbxOpenedFile!;
      // Opened with AutoFill off, and a stale copy which would not go away.
      expect(appData.copiesToRemove, {source.uuid});

      await bloc.updateOpenedFile(opened, (b) => b.autofillEnabled = true);
      expect(mirror.mirroredUuids, {source.uuid});
      expect(appData.copiesToRemove, isEmpty);

      await bloc.closeAllFiles(clearQuickUnlock: false);
      mirror.canRemove = true;
      await bloc.retryAutofillRemovals();
      expect(mirror.mirroredUuids, {source.uuid});
    });

    test('a failed clear is retried for every vault it was for', () async {
      bloc.dispose();
      final mirror = _RecordingAutofillMirror()..canClear = false;
      mirror.resumeClear.complete();
      final unlock = _RecordingQuickUnlockStorage();
      final appData = _FakeAppDataBloc(autofillEnabled: true);
      await newBloc(
        appDataBloc: appData,
        autofillMirror: mirror,
        quickUnlockStorage: unlock,
      );
      final delegate = bloc.delegate = _CountingDelegate();
      final versions = await twoVersions();
      // One locked, which keeps its mirror, and one open.
      final locked = _PlainFileSource(uuid: 'locked')
        ..written = versions.cached;
      await bloc.openFile(locked, _credentials, addToQuickUnlock: true).first;
      await bloc.closeAllFiles(clearQuickUnlock: false);
      expect(appData.copiesToRemove, isEmpty);
      final open = _PlainFileSource(uuid: 'open')..written = versions.cached;
      await bloc.openFile(open, _credentials).first;
      expect(mirror.mirroredUuids, {'locked', 'open'});

      await bloc.closeAllFiles(clearQuickUnlock: true);
      expect(unlock.lastWritten, isEmpty);
      expect(bloc.openedFiles.values, isEmpty);
      expect(delegate.copiesNotRemoved, 1);
      expect(appData.copiesToRemove, {'locked', 'open'});

      await bloc.retryAutofillRemovals();
      expect(mirror.mirroredUuids, isEmpty);
      expect(appData.copiesToRemove, isEmpty);
    });

    test(
      'a completed save cannot republish while closing all vaults',
      () async {
        bloc.dispose();
        final mirror = _RecordingAutofillMirror();
        final format = _SaveCompletionGatedFormat();
        await newBloc(
          appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
          autofillMirror: mirror,
          kdbxFormat: format,
          quickUnlockStorage: _RecordingQuickUnlockStorage(),
        );
        final versions = await twoVersions();
        final source = _GatedFileSource(
          cached: versions.cached,
          remote: versions.remote,
        );
        final opened =
            (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
        final save = bloc.saveFile(opened.kdbxFile);
        await format.written.future;
        final close = bloc.closeAllFiles(clearQuickUnlock: true);
        await mirror.clearStarted.future;
        try {
          expect(bloc.openedFiles.values, isEmpty);
          format.resume.complete();
          await save;
          expect(mirror.synced, ['cached']);
        } finally {
          mirror.resumeClear.complete();
        }
        await close;
      },
    );
  });

  group('AutoFill follows Save As', () {
    late _RecordingAutofillMirror mirror;
    late KdbxOpenedFile opened;

    setUp(() async {
      bloc.dispose();
      mirror = _RecordingAutofillMirror();
      await newBloc(
        appDataBloc: _FakeAppDataBloc(autofillEnabled: true),
        autofillMirror: mirror,
      );
      final versions = await twoVersions();
      final source = _PlainFileSource(uuid: 'original')
        ..written = versions.cached;
      opened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;
      expect(mirror.mirroredUuids, {source.uuid});
    });

    test('only advertises the destination and closes it normally', () async {
      final output = _PlainFileSource();
      final oldUuid = opened.openedFile.uuid;
      opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('written to the destination'),
      );

      final moved = await bloc.saveAs(opened, output);
      expect(mirror.removed, [oldUuid]);
      expect(bloc.preserveOnLock, isFalse);
      expect(mirror.mirroredUuids, {output.uuid});
      expect(mirror.synced.last, 'written to the destination');

      await bloc.close(moved.kdbxFile);
      expect(mirror.removed, [oldUuid, output.uuid]);
      expect(mirror.mirroredUuids, isEmpty);
    });

    test(
      'publishes the new vault when a cloud provider allocates it',
      () async {
        final provider = _CreatingCloudStorageProvider();
        await bloc.saveAsNewFile(
          opened,
          CloudStorageSelectorSaveResult(null, 'test.kdbx'),
          provider,
        );
        expect(mirror.removed, [opened.openedFile.uuid]);
        expect(mirror.mirroredUuids, {provider.output.uuid});
      },
    );

    test('a rename keeps AutoFill under the same UUID', () async {
      final output = _PlainFileSource(uuid: opened.openedFile.uuid);
      await bloc.saveAs(opened, output);
      expect(mirror.removed, isEmpty);
      expect(mirror.mirroredUuids, {output.uuid});
      expect(mirror.synced, ['cached', 'cached']);
    });

    test(
      'goes ahead when the original mirror cannot be removed',
      () async {
        final delegate = bloc.delegate = _CountingDelegate();
        final oldUuid = opened.openedFile.uuid;
        mirror.canRemove = false;
        final output = _PlainFileSource();

        await bloc.saveAs(opened, output);
        expect(output.written, isNotNull);
        expect(bloc.fileSourceForKdbxFile(opened.kdbxFile), output);
        expect(mirror.mirroredUuids, {oldUuid, output.uuid});
        expect(mirror.uuidsWithKey, {output.uuid});
        expect(mirror.moved, [(oldUuid, output.uuid)]);
        expect(delegate.copiesNotRemoved, 1);

        mirror.canRemove = true;
        await bloc.retryAutofillRemovals();
        expect(mirror.mirroredUuids, {output.uuid});
      },
    );

    test('choosing the file again replaces its AutoFill copy', () async {
      final before = opened.openedFile.uuid;
      final bytes = opened.kdbxFileContent.content;
      await bloc.closeAllFiles(clearQuickUnlock: false);
      expect(mirror.mirroredUuids, {before});

      // iOS makes a new temporary copy each time the file is chosen.
      OpenedFile record(String uuid) => OpenedFile(
        (b) => b
          ..uuid = uuid
          ..sourceType = OpenedFilesSourceType.Local
          ..sourcePath = '/tmp/$uuid'
          ..filePickerIdentifier = json.encode({
            'identifier': 'Ym9va21hcms=',
            'uri': 'file:///private/var/vault.kdbx',
          })
          ..name = 'vault',
      );
      final data = bloc.appDataBloc as _FakeAppDataBloc
        ..record = record
        ..appData = AppData((b) => b.previousFiles.add(record(before)));
      // One was forgotten, the other one is only locked.
      mirror.mirroredUuids.addAll(['forgotten', 'locked']);
      mirror.left.addAll(['forgotten', 'locked', 'again']);
      data.appData = data.appData.rebuild(
        (b) => b.previousFiles.add(
          record('locked').rebuild((b) => b.filePickerIdentifier = null),
        ),
      );
      final again = _PlainFileSource(uuid: 'again')..written = bytes;
      await bloc.openFile(again, _credentials).last;
      expect(mirror.mirroredUuids, {'again', 'locked'});
      expect(mirror.moved, [(before, 'again')]);
      expect(data.copiesToRemove, isEmpty);
    });

    test('a vault moved back keeps its mirror when locked', () async {
      mirror.canRemove = false;
      final moved = await bloc.saveAs(opened, _PlainFileSource());
      await bloc.saveAs(moved, _PlainFileSource(uuid: 'original'));
      expect(mirror.mirroredUuids, {'original', 'other-source'});

      await bloc.closeAllFiles(clearQuickUnlock: false);
      mirror.canRemove = true;
      await bloc.retryAutofillRemovals();
      expect(mirror.mirroredUuids, {'original'});
    });

    test('a failed write after a failed removal leaves AutoFill on', () async {
      final delegate = bloc.delegate = _CountingDelegate();
      mirror.canRemove = false;
      final output = _PlainFileSource()..rejectWrite = true;

      await expectLater(bloc.saveAs(opened, output), throwsStateError);
      expect(bloc.fileSourceForKdbxFile(opened.kdbxFile), opened.fileSource);
      expect(delegate.copiesNotRemoved, 0);
      expect(mirror.uuidsWithKey, {opened.openedFile.uuid});

      mirror.canRemove = true;
      await bloc.retryAutofillRemovals();
      expect(mirror.mirroredUuids, {opened.openedFile.uuid});
    });

    test('destination write failure restores the original mirror', () async {
      final output = _PlainFileSource()..rejectWrite = true;
      opened.kdbxFile.body.rootGroup.getAllEntries().single.setString(
        _title,
        PlainValue('unsaved title'),
      );

      await expectLater(bloc.saveAs(opened, output), throwsStateError);
      expect(bloc.fileSourceForKdbxFile(opened.kdbxFile), opened.fileSource);
      expect(mirror.removed, [opened.openedFile.uuid]);
      expect(mirror.mirroredUuids, {opened.openedFile.uuid});
      expect(mirror.synced, ['cached', 'cached']);
    });

    test('close resolves the new UUID when it overlaps a Save As', () async {
      final output = _PlainFileSource();
      final removalStarted = mirror.removalStarted = Completer<void>();
      final resumeRemoval = mirror.resumeRemoval = Completer<void>();
      final moving = bloc.saveAs(opened, output);
      await removalStarted.future;

      mirror.removalStarted = null;
      mirror.resumeRemoval = null;
      final closing = bloc.close(opened.kdbxFile);
      resumeRemoval.complete();
      await moving;
      await closing;
      expect(mirror.removed, [opened.openedFile.uuid, output.uuid]);
      expect(mirror.mirroredUuids, isEmpty);
      expect(bloc.openedFiles.values, isEmpty);
    });

    test('Close All can detach a vault while its destination writes', () async {
      final output = _GatedFileSource(
        cached: opened.kdbxFileContent.content,
        remote: opened.kdbxFileContent.content,
      )..writeGate = Completer<void>();
      final moving = expectLater(bloc.saveAs(opened, output), throwsStateError);
      await output.writeStarted.future;
      try {
        await bloc.closeAllFiles(clearQuickUnlock: false);
      } finally {
        output.writeGate!.complete();
      }
      await moving;
      expect(bloc.openedFiles.values, isEmpty);
      expect(mirror.mirroredUuids, isEmpty);
    });

    // The same lock arriving one step later, when the destination is written
    // and only the app data is outstanding. Reopening here would put a locked
    // vault back among the open ones.
    test('Close All can detach a vault while its app data is stored', () async {
      bloc.dispose();
      final appData = _GatedAppDataBloc();
      await newBloc(appDataBloc: appData, autofillMirror: mirror);
      final versions = await twoVersions();
      final source = _PlainFileSource(uuid: 'original')
        ..written = versions.cached;
      final reopened =
          (await bloc.openFile(source, _credentials).first).kdbxOpenedFile!;

      final moving = expectLater(
        bloc.saveAs(reopened, _PlainFileSource()),
        throwsStateError,
      );
      await appData.reopenStarted.future;
      // Automatic lock must retain this clean vault until the destination
      // is installed. Explicit Close All can still detach it.
      expect(reopened.kdbxFile.saveLock.locked, isFalse);
      expect(reopened.kdbxFile.isDirty, isFalse);
      expect(bloc.preserveOnLock, isTrue);
      await bloc.closeAllFiles(clearQuickUnlock: false);
      appData.gate.complete();
      await moving;
      expect(bloc.openedFiles.values, isEmpty);
    });
  });

  group('quick unlock', () {
    late _RecordingQuickUnlockStorage store;

    setUp(() async {
      // A recording store rather than `debugForceNoBiometricSupport`, which
      // makes `updateQuickUnlockFile` log and return without writing - so the
      // symptom of #258, the store losing the database, would never be
      // exercised and only the in-memory set could be asserted.
      store = _RecordingQuickUnlockStorage();
      await newBloc(quickUnlockStorage: store);
    });

    Future<KdbxOpenedFile> openFirst(bool addToQuickUnlock) async {
      final source = _PlainFileSource(uuid: 'first-source');
      source.written = await _format.create(_credentials, 'test').save();
      final openIt = StreamIterator(
        bloc.openFile(
          source,
          _credentials,
          addToQuickUnlock: addToQuickUnlock,
        ),
      );
      expect(await openIt.moveNext(), isTrue);
      final opened = openIt.current.kdbxOpenedFile!;
      await openIt.cancel();
      return opened;
    }

    test(
      'the picker skips biometrics when only an excluded vault is enrolled',
      () async {
        final biometric = _MemoryBiometrics();
        final directory = MemoryFileSystem.test().currentDirectory;
        final storage = BiometricStorageFile(
          biometric,
          'fixture',
          PromptInfo.defaultValues,
        );
        final env = await TestUtil.createEnv();
        QuickUnlockStorage host({required bool picker}) => QuickUnlockStorage(
          autofillOnly: picker,
          androidCache: _CachePaths(directory),
          storageFile: storage,
          cloudStorageBloc: _FakeCloudStorageBloc(),
          env: env,
          analytics: _FakeAnalytics(),
        );
        final launcher = host(picker: false);
        final picker = host(picker: true);
        FileSource source(String id) =>
            FileSourceUrl(Uri.https('example.invalid', id), uuid: id);
        final excluded = source('first');
        final enabled = source('second');
        final records = _FakeAppDataBloc()
          ..appData = AppData(
            (b) => b.previousFiles.addAll([
              OpenedFile.fromFileSource(
                excluded,
                'First',
                (b) => b.autofillEnabled = false,
              ),
              OpenedFile.fromFileSource(enabled, 'Second'),
            ]),
          );
        await launcher.updateQuickUnlockFile({excluded: _credentials});
        expect(await picker.loadQuickUnlockFile(records), isEmpty);
        expect(biometric.reads, 0);
        await picker.updateQuickUnlockFile({enabled: _credentials});
        await picker.updateQuickUnlockFile({});
        await picker.deleteQuickUnlock();
        final restored = await launcher.loadQuickUnlockFile(records);
        expect(restored.keys.single.uuid, excluded.uuid);
        expect(biometric.reads, 1);

        biometric.cancelWrite = true;
        await expectLater(
          launcher.updateQuickUnlockFile({enabled: _credentials}),
          throwsA(isA<AuthException>()),
        );
        expect(await host(picker: true).loadQuickUnlockFile(records), isEmpty);
        expect(biometric.reads, 1);

        // Existing installs and evicted caches still get a real unlock.
        final hint = directory
            .childDirectory('quick-unlock')
            .childFile('ids-v1.json');
        expect(jsonDecode(await hint.readAsString()), [excluded.uuid]);
        await hint.delete();
        expect(await picker.loadQuickUnlockFile(records), isEmpty);
        expect(biometric.reads, 2);
        await launcher.loadQuickUnlockFile(records);
        expect(await picker.loadQuickUnlockFile(records), isEmpty);
        expect(biometric.reads, 3);

        // A bad hint must neither suppress the read nor bypass exclusions.
        await hint.writeAsString('not JSON');
        expect(await picker.loadQuickUnlockFile(records), isEmpty);
        expect(biometric.reads, 4);
        biometric.cancelWrite = false;
        await launcher.updateQuickUnlockFile({
          excluded: _credentials,
          enabled: _credentials,
        });
        final opened = await picker.loadQuickUnlockFile(records);
        expect(opened.keys.single.uuid, enabled.uuid);
        expect(biometric.reads, 5);
        await hint.writeAsString(jsonEncode(['retired-id']));
        final recovered = await picker.loadQuickUnlockFile(records);
        expect(recovered.keys.single.uuid, enabled.uuid);
        expect(biometric.reads, 6);
        await launcher.deleteQuickUnlock();
        expect(hint.existsSync(), isFalse);
      },
    );

    group('the record after hiding a vault', () {
      late _MemoryBiometrics biometric;
      late _FakeAppDataBloc records;
      late FileSource hidden;
      late FileSource listed;

      Future<QuickUnlockStorage> storage({required bool android}) async =>
          QuickUnlockStorage(
            androidCache: android
                ? _CachePaths(MemoryFileSystem.test().currentDirectory)
                : null,
            storageFile: BiometricStorageFile(
              biometric,
              'fixture',
              PromptInfo.defaultValues,
            ),
            cloudStorageBloc: _FakeCloudStorageBloc(),
            env: await TestUtil.createEnv(),
            analytics: _FakeAnalytics(),
          );

      Iterable<String> stored() =>
          (jsonDecode(biometric.saved!) as Map<String, dynamic>).keys;

      setUp(() {
        biometric = _MemoryBiometrics();
        FileSource source(String id) =>
            FileSourceUrl(Uri.https('example.invalid', id), uuid: id);
        hidden = source('hidden');
        listed = source('listed');
        records = _FakeAppDataBloc()
          ..appData = AppData(
            (b) => b.previousFiles.add(
              OpenedFile.fromFileSource(listed, 'Listed'),
            ),
          );
      });

      test('loses it with the next unlock', () async {
        final store = await storage(android: false);
        await store.updateQuickUnlockFile({
          hidden: _credentials,
          listed: _credentials,
        });
        biometric.changes.clear();
        final unlocked = await store.loadQuickUnlockFile(records);
        expect(unlocked.keys.single.uuid, 'listed');
        expect(stored(), ['listed']);
        // Changing the record of an iPhone or Mac would ask for a finger.
        expect(biometric.changes, [
          if (AuthPassPlatform.isMacOS) ...['delete'],
          'write',
        ]);
        biometric.changes.clear();
        await store.loadQuickUnlockFile(records);
        expect(stored(), ['listed']);
        expect(biometric.changes, isEmpty);
      });

      test('an unlock works also if it cannot be changed', () async {
        final store = await storage(android: false);
        await store.updateQuickUnlockFile({
          hidden: _credentials,
          listed: _credentials,
        });
        biometric.cancelWrite = true;
        final unlocked = await store.loadQuickUnlockFile(records);
        expect(unlocked.keys.single.uuid, 'listed');
      });

      test('Android is not asked to confirm a change', () async {
        final store = await storage(android: true);
        await store.updateQuickUnlockFile({
          hidden: _credentials,
          listed: _credentials,
        });
        biometric.changes.clear();
        final unlocked = await store.loadQuickUnlockFile(records);
        expect(unlocked.keys.single.uuid, 'listed');
        expect(biometric.changes, isEmpty);

        await store.updateQuickUnlockFile({hidden: _credentials});
        biometric.changes.clear();
        expect(await store.loadQuickUnlockFile(records), isEmpty);
        expect(biometric.saved, isNull);
        expect(biometric.changes, ['delete']);
      });
    });

    test('canceling setup keeps the vault open without enrolling it', () async {
      final delegate = bloc.delegate = _CountingDelegate();
      store.writeFailure = AuthExceptionCode.userCanceled;
      final opened = await openFirst(true);
      expect(bloc.openedFilesKdbx, [opened.kdbxFile]);
      expect(delegate.canceledSetups, 1);
      expect(bloc.hasQuickUnlockOpen(), isFalse);
      store.writeFailure = null;
      await bloc.saveFile(opened.kdbxFile);
      expect(store.lastWritten, isNull);
    });

    test('a canceled second enrollment stays out of later writes', () async {
      final first = await openFirst(true);
      final second = _PlainFileSource()
        ..written = await _format.create(_credentials, 'second').save();
      store.writeFailure = AuthExceptionCode.userCanceled;
      await bloc.openFile(second, _credentials, addToQuickUnlock: true).first;
      expect(bloc.openedFilesKdbx, hasLength(2));
      expect(store.lastWritten?.keys, [first.fileSource]);
      store.writeFailure = null;
      final moved = await bloc.saveAs(first, _PlainFileSource(uuid: 'moved'));
      expect(store.lastWritten?.keys, [moved.fileSource]);
    });

    test('canceling a stored unlock leaves the vault closed', () async {
      final delegate = bloc.delegate = _CountingDelegate();
      final opened = await openFirst(true);
      await bloc.closeAllFiles(clearQuickUnlock: false);
      store.cancelRead = true;
      expect(await bloc.reopenQuickUnlock(AppLocalizationsEn()), 0);
      expect(bloc.openedFilesKdbx, isEmpty);
      expect(store.lastWritten?.keys, [opened.fileSource]);
      expect(delegate.canceledSetups, 0);
    });

    test('canceling setup again leaves the prior enrollment intact', () async {
      final delegate = bloc.delegate = _CountingDelegate();
      final opened = await openFirst(true);
      final saved = store.lastWritten;
      await bloc.closeAllFiles(clearQuickUnlock: false);
      store.cancelRead = true;
      expect(await bloc.reopenQuickUnlock(AppLocalizationsEn()), 0);
      store.writeFailure = AuthExceptionCode.userCanceled;
      await bloc
          .openFile(
            opened.fileSource,
            _credentials,
            addToQuickUnlock: true,
          )
          .first;
      expect(bloc.openedFilesKdbx, hasLength(1));
      expect(delegate.canceledSetups, 1);
      expect(store.lastWritten, same(saved));
      expect(bloc.hasQuickUnlockOpen(), isTrue);
    });

    Future<void> enrollAnother() async {
      final second = _PlainFileSource()
        ..written = await _format.create(_credentials, 'second').save();
      await bloc.openFile(second, _credentials, addToQuickUnlock: true).first;
    }

    for (final cancelRead in [true, false]) {
      test('a previous UUID never enrolls a changed password on an '
          'unrelated write (cancel read: $cancelRead)', () async {
        final first = await openFirst(true);
        final replacement = Credentials(ProtectedValue.fromString('changed'));
        final source = _PlainFileSource(uuid: first.fileSource.uuid)
          ..written = await _format.create(replacement, 'changed').save();
        await bloc.closeAllFiles(clearQuickUnlock: false);
        store.lastWritten = {source: _credentials};
        store.cancelRead = cancelRead;
        expect(await bloc.reopenQuickUnlock(AppLocalizationsEn()), 0);
        store.writeFailure = AuthExceptionCode.userCanceled;
        await bloc.openFile(source, replacement, addToQuickUnlock: true).first;
        expect(store.lastWritten![source], same(_credentials));
        store.writeFailure = null;
        await enrollAnother();
        expect(bloc.openedFilesKdbx, hasLength(2));
        expect(store.lastWritten!.keys.single.uuid, 'other-source');
      });
    }

    test('a successful biometric reopen stays enrolled on rewrite', () async {
      await openFirst(true);
      await bloc.closeAllFiles(clearQuickUnlock: false);
      expect(await bloc.reopenQuickUnlock(AppLocalizationsEn()), 1);
      await enrollAnother();
      expect(store.lastWritten!.keys, hasLength(2));
    });

    test('a cancelled password change is not retried on enrollment', () async {
      final first = await openFirst(true);
      store.writeFailure = AuthExceptionCode.userCanceled;
      await bloc.saveFile(
        first.kdbxFile,
        updateCredentials: Credentials(ProtectedValue.fromString('changed')),
      );
      store.writeFailure = null;
      await enrollAnother();
      expect(store.lastWritten!.keys.single.uuid, 'other-source');
    });

    for (final failure in <Exception>[
      AuthException(AuthExceptionCode.lockout, 'lockout'),
      PlatformException(
        code: 'Unexpected Error',
        message: 'Keystore key generation failed',
      ),
    ]) {
      final type = failure.runtimeType;

      test('a failed setup keeps the vault open ($type)', () async {
        final delegate = bloc.delegate = _CountingDelegate();
        store.writeError = failure;
        final opened = await openFirst(true);
        expect(bloc.openedFilesKdbx, [opened.kdbxFile]);
        expect(delegate.failedSetups, 1);
        expect(delegate.canceledSetups, 0);
        expect(bloc.hasQuickUnlockOpen(), isFalse);
        store.writeError = null;
        await enrollAnother();
        expect(store.lastWritten!.keys.single.uuid, 'other-source');
      });

      test('a failed setup does not fail a password change ($type)', () async {
        final delegate = bloc.delegate = _CountingDelegate();
        final first = await openFirst(true);
        final changed = Credentials(ProtectedValue.fromString('changed'));
        store.writeError = failure;
        await bloc.saveFile(first.kdbxFile, updateCredentials: changed);
        final written = (first.fileSource as _PlainFileSource).written!;
        await _format.read(written, changed);
        expect(delegate.failedSetups, 1);
        store.writeError = null;
        await enrollAnother();
        expect(store.lastWritten!.keys.single.uuid, 'other-source');
      });

      test('a failed setup does not fail a save as ($type)', () async {
        final delegate = bloc.delegate = _CountingDelegate();
        final first = await openFirst(true);
        final target = _PlainFileSource();
        store.writeError = failure;
        final moved = await bloc.saveAs(first, target);
        expect(moved.fileSource, target);
        expect(delegate.failedSetups, 1);
        // The next start must not open the file the vault moved away from.
        expect(store.lastWritten, isEmpty);
        expect(bloc.hasQuickUnlockOpen(), isFalse);
        await bloc.closeAllFiles(clearQuickUnlock: false);
        expect(await bloc.reopenQuickUnlock(AppLocalizationsEn()), 0);
      });

      test('a failed stored unlock leaves the vault closed ($type)', () async {
        await openFirst(true);
        await bloc.closeAllFiles(clearQuickUnlock: false);
        store.readError = failure;
        expect(await bloc.reopenQuickUnlock(AppLocalizationsEn()), 0);
        expect(bloc.openedFilesKdbx, isEmpty);
      });
    }

    test('canceling quick unlock during a save as forgets the old file, and '
        'the next enrollment keeps the other vaults', () async {
      final delegate = bloc.delegate = _CountingDelegate();
      final first = await openFirst(true);
      await enrollAnother();
      expect(store.lastWritten, hasLength(2));
      store.writeFailure = AuthExceptionCode.userCanceled;
      await bloc.saveAs(first, _PlainFileSource(uuid: 'moved'));
      expect(delegate.failedSetups, 1);
      expect(delegate.canceledSetups, 0);
      expect(store.lastWritten, isEmpty);

      store.writeFailure = null;
      final third = _PlainFileSource(uuid: 'third-source')
        ..written = await _format.create(_credentials, 'third').save();
      await bloc.openFile(third, _credentials, addToQuickUnlock: true).first;
      expect(
        store.lastWritten!.keys.map((source) => source.uuid),
        unorderedEquals(['other-source', 'third-source']),
      );
    });

    test('a save as survives a store which cannot be cleared either', () async {
      final first = await openFirst(true);
      final target = _PlainFileSource();
      store.writeError = PlatformException(code: 'Unexpected Error');
      store.removeError = PlatformException(code: 'Unexpected Error');
      expect((await bloc.saveAs(first, target)).fileSource, target);
    });

    // A rename keeps the UUID, so the stored record still opens the right
    // file and the other vaults must not lose their enrollment over it.
    test(
      'a rename which cannot update quick unlock keeps the record',
      () async {
        final first = await openFirst(true);
        await enrollAnother();
        final saved = store.lastWritten;
        store.writeError = PlatformException(code: 'Unexpected Error');
        await bloc.saveAs(
          first,
          first.fileSource.copyWithDatabaseName('renamed'),
        );
        expect(store.lastWritten, same(saved));
        expect(bloc.hasQuickUnlockOpen(), isTrue);
      },
    );

    // The record is kept then, so the message which says that the password is
    // needed next time would be wrong.
    test(
      'canceling quick unlock during a rename only reports the cancel',
      () async {
        final delegate = bloc.delegate = _CountingDelegate();
        final first = await openFirst(true);
        final saved = store.lastWritten;
        store.writeFailure = AuthExceptionCode.userCanceled;
        await bloc.saveAs(
          first,
          first.fileSource.copyWithDatabaseName('renamed'),
        );
        expect(delegate.canceledSetups, 1);
        expect(delegate.failedSetups, 0);
        expect(store.lastWritten, same(saved));
      },
    );

    test('closing a vault after a forgotten record stores the rest', () async {
      final first = await openFirst(true);
      await enrollAnother();
      final third = _PlainFileSource(uuid: 'third-source')
        ..written = await _format.create(_credentials, 'third').save();
      await bloc.openFile(third, _credentials, addToQuickUnlock: true).first;
      store.writeFailure = AuthExceptionCode.userCanceled;
      final moved = await bloc.saveAs(first, _PlainFileSource(uuid: 'moved'));
      expect(store.lastWritten, isEmpty);
      store.writeFailure = null;

      // The moved vault is not enrolled any more, so closing it writes
      // nothing. Closing an enrolled one stores those which are left.
      await pumpEventQueue();
      await bloc.close(moved.kdbxFile);
      expect(store.lastWritten, isEmpty);
      await bloc.close(bloc.fileForFileSource(third)!.kdbxFile);
      expect(store.lastWritten!.keys.single.uuid, 'other-source');
      expect(bloc.hasQuickUnlockOpen(), isTrue);
    });

    test('failing to remove a stored password is still reported', () async {
      await openFirst(true);
      store.removeError = PlatformException(code: 'Unexpected Error');
      await expectLater(
        bloc.closeAllFiles(clearQuickUnlock: true),
        throwsA(isA<PlatformException>()),
      );
    });

    // Issue #258: the old source stayed in the quick unlock set, the new one
    // was never added, so `_updateQuickUnlockStore` could not resolve it and
    // dropped it - with one file open that emptied the store, and the next
    // start asked for the master password.
    test('the store ends up holding the new source', () async {
      final opened = await openFirst(true);
      expect(store.lastWritten?.keys, [opened.fileSource]);

      final newSource = _PlainFileSource();
      final moved = await bloc.saveAs(opened, newSource);

      // The assertion that discriminates: before the fix this came back
      // empty, because the entry was keyed by a source no longer open.
      expect(store.lastWritten?.keys, [newSource]);
      expect(store.lastWritten?.keys, isNot(contains(opened.fileSource)));
      expect(bloc.hasQuickUnlockOpen(), isTrue);

      // The by-kdbx-file index is a stream listener behind; in the app the
      // user closes long after.
      await pumpEventQueue();
      await bloc.close(moved.kdbxFile);
      expect(bloc.hasQuickUnlockOpen(), isFalse);
      expect(store.lastWritten, isEmpty);
    });

    test('does not add a file that was not in quick unlock', () async {
      final opened = await openFirst(false);
      expect(bloc.hasQuickUnlockOpen(), isFalse);
      // Nothing was ever written, so a save as must not start writing - that
      // would prompt for biometrics on a database the user never opted in.
      expect(store.lastWritten, isNull);

      await bloc.saveAs(opened, _PlainFileSource());
      expect(bloc.hasQuickUnlockOpen(), isFalse);
      expect(store.lastWritten, isNull);
    });
  });
}
