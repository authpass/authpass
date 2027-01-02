import 'dart:async';
import 'dart:collection' show HashMap;
import 'dart:convert';
import 'dart:core';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart' show Argon2Arguments;
import 'package:authpass/autofill/autofill_identities.dart';
import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_web_none.dart'
    if (dart.library.js_interop) 'package:authpass/bloc/kdbx/file_source_web.dart';
import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:authpass/bloc/kdbx/practise.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx/second_place_save.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx/unfinished_save.dart';
import 'package:authpass/bloc/kdbx/vault_attachments.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/bloc/kdbx_argon2_ffi.dart'
    if (dart.library.js_interop) 'package:authpass/bloc/kdbx_argon2_web.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/main.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:built_collection/built_collection.dart' show SetBuilder;
import 'package:clock/clock.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:file/file.dart' show File;
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:pointycastle/digests/sha256.dart';
// Pointy Castle exposes the constant-time comparison in this utility library.
// ignore: implementation_imports
import 'package:pointycastle/src/utils.dart' show constantTimeAreEqual;
import 'package:rxdart/rxdart.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

final _logger = Logger('kdbx_bloc');

class FileExistsException extends KdbxException {
  FileExistsException({
    required this.path,
  });

  final String path;

  @NonNls
  @override
  String toString() {
    // The log must not name the file.
    return 'FileExistsException{}';
  }
}

class FileAlreadyOpenException extends KdbxException {
  FileAlreadyOpenException({
    required this.newFileSource,
    required this.newFile,
    required this.openFileSource,
    required this.openFile,
  }) : assert(newFile.body.rootGroup.uuid == openFile.body.rootGroup.uuid);

  FileSource newFileSource;
  KdbxFile newFile;
  FileSource openFileSource;
  KdbxFile openFile;

  @NonNls
  @override
  String toString() {
    final map = {
      'newFileSource': newFileSource.toString(),
      'openFileSource': openFileSource.toString(),
      'uuid': newFile.body.rootGroup.uuid,
    };
    return 'FileAlreadyOpenException{$map}';
  }
}

/// The entered credentials cannot open the stored file, but the version an
/// interrupted save was about to store. See [KdbxBloc.restoreInterruptedSave].
class InterruptedSaveException extends KdbxException {
  InterruptedSaveException({
    required this.fileSource,
    required this.stored,
    required this.copy,
  });

  final FileSource fileSource;

  /// What is stored right now, instead of the database.
  final Uint8List stored;
  final RecoveryCopy copy;

  /// Whether the save did not store anything. If only the credentials are
  /// wrong, it was about to change them.
  bool get storedNothing => ByteUtils.eq(copy.previous, stored);

  @NonNls
  @override
  String toString() => 'InterruptedSaveException{savedAt: ${copy.savedAt}}';
}

/// The entries sharing a uuid were folded together, but the file could not be
/// saved afterwards - see [KdbxBloc.repairDuplicateUuidEntries].
///
/// Not the same as a failed repair, and worth telling the user apart from one:
/// the repair did happen, the database in memory is the repaired one, and the
/// next save which does go through keeps it.
class DuplicateUuidRepairNotSavedException extends KdbxException {
  DuplicateUuidRepairNotSavedException(
    this.repaired,
    this.error,
    this.stackTrace,
  );

  /// The uuids which were repaired before saving failed.
  final List<KdbxUuid> repaired;

  /// Why saving failed.
  final Object error;
  final StackTrace stackTrace;

  @NonNls
  @override
  String toString() {
    return 'DuplicateUuidRepairNotSavedException{repaired: '
        '${repaired.length}, error: $error}';
  }
}

/// AutoFill could not be switched off for a vault, so it is still on.
class AutofillRevocationException implements Exception {
  const AutofillRevocationException();
}

class QuickUnlockStorage {
  QuickUnlockStorage({
    bool autofillOnly = false,
    @visibleForTesting PathUtil? androidCache,
    @visibleForTesting BiometricStorageFile? storageFile,
    required this.cloudStorageBloc,
    required this.env,
    required this.analytics,
  }) : _autofillOnly = autofillOnly,
       _androidCache =
           androidCache ?? (AuthPassPlatform.isAndroid ? PathUtils() : null) {
    if (storageFile != null) {
      _storageFileCached = Future.value(storageFile);
      _supported = true;
    }
  }

  final bool _autofillOnly;
  final PathUtil? _androidCache;
  final CloudStorageBloc cloudStorageBloc;
  final Env env;
  final Analytics analytics;
  bool? _supported;

  static var debugForceNoBiometricSupport = false;

  /// should only be used if used in non interactive callbacks.
  bool? get supportsBiometricKeystoreAlready => _supported;

  Future<bool> supportsBiometricKeyStore() async {
    if (debugForceNoBiometricSupport) {
      _logger.warning('debugForceNoBiometricSupport enabled.');
      return false;
    }
    if (_supported != null) {
      return _supported!;
    }
    final canAuthenticate = await BiometricStorage().canAuthenticate();
    _logger.finer('supportBiometricKeyStore: $canAuthenticate');
    return _supported = (canAuthenticate == CanAuthenticateResponse.success);
  }

  Future<BiometricStorageFile>? _storageFileCached;

  @NonNls
  Future<BiometricStorageFile> _storageFile() => _storageFileCached ??=
      BiometricStorage().getStorage('${env.storageNamespace ?? ''}QuickUnlock');

  // Reading the shared biometric record prompts before we know which vaults
  // it contains. Cache only local record IDs in Android's private cache.
  // This hint can skip a prompt, never authorize a vault or a fill.
  @NonNls
  Future<File> _hintFile() async {
    final directory = await _androidCache!.getCacheDirectory(
      subNamespace: 'quick-unlock',
    );
    return directory.childFile('ids-v1.json');
  }

  Future<Set<String>?> _enrolledIds() async {
    if (_androidCache == null) {
      return null;
    }
    try {
      final file = await _hintFile();
      if (file.existsSync()) {
        final ids = jsonDecode(await file.readAsString());
        if (ids is List<Object?> &&
            ids.isNotEmpty &&
            ids.every((id) => id is String && id.isNotEmpty)) {
          return ids.cast<String>().toSet();
        }
      }
    } on Exception {
      // Old installations, eviction and unreadable hints use normal unlock.
    }
    return null;
  }

  Future<void> _rememberIds(Iterable<String> ids) async {
    if (_androidCache == null || _autofillOnly) {
      return;
    }
    try {
      final file = await _hintFile();
      if (ids.isNotEmpty) {
        await file.writeAsString(jsonEncode(ids.toList()));
      } else if (file.existsSync()) {
        await file.delete();
      }
    } on Exception {
      // A cache failure must not change the result of a biometric operation.
    }
  }

  Future<void> deleteQuickUnlock() async {
    if (_autofillOnly) {
      return;
    }
    final storageFile = await _storageFile();
    await storageFile.delete();
    await _rememberIds(const []);
  }

  Future<void> updateQuickUnlockFile(
    Map<FileSource, Credentials> fileCredentials,
  ) async {
    // The picker sees only eligible vaults. Replacing the shared record
    // from that subset would silently unenroll the others.
    if (_autofillOnly) {
      return;
    }
    if (!(await supportsBiometricKeyStore())) {
      _logger.severe(
        'updateQuickUnlockFile must not be called when biometric store is not supported.',
      );
      return;
    }
    final quickUnlockCredentials = fileCredentials.map(
      (key, value) => MapEntry(key.uuid, base64.encode(value.getHash())),
    );
    _logger.fine('Getting storage file.');
    final storage = await _storageFile();
    _logger.fine(
      'got storage, writing credentials.'
      ' ${quickUnlockCredentials.length}',
    );
    // A process exit between writing the protected record and publishing
    // the hint must leave the picker willing to attempt authentication.
    final previous = await _enrolledIds();
    if (previous != null) {
      await _rememberIds(const []);
    }
    try {
      if (quickUnlockCredentials.isEmpty) {
        _logger.fine('Deleting quick unlock.');
        await storage.delete();
      } else {
        await storage.write(json.encode(quickUnlockCredentials));
      }
      await _rememberIds(quickUnlockCredentials.keys);
    } catch (e, stackTrace) {
      if (e is AuthException && e.code == AuthExceptionCode.userCanceled) {
        if (previous != null) {
          await _rememberIds(previous);
        }
        rethrow;
      }
      _logger.severe(
        'Error while writing quick unlock credentials.',
        e,
        stackTrace,
      );
      rethrow;
    } finally {
      _logger.finer('all done.');
    }
  }

  /// Removes the vaults from [record] and [storage] which are no longer in the
  /// list of vaults. Nobody can be asked while hiding one, because reading the
  /// record needs a fingerprint or face, so this is part of the next unlock.
  ///
  /// Android asks again for each write. There, one only goes alone if nothing
  /// else is left, and otherwise with the next change of the record.
  Future<void> _forgetHidden(
    BiometricStorageFile storage,
    Map<String, dynamic> record,
    AppData appData,
  ) async {
    if (_autofillOnly) {
      return;
    }
    final listed = {
      for (final entry in record.entries) ...{
        if (appData.recentFileByUuid(entry.key) != null) ...{
          entry.key: entry.value,
        },
      },
    };
    if (listed.length == record.length ||
        (listed.isNotEmpty && _androidCache != null)) {
      return;
    }
    try {
      // iOS and macOS ask before they change a record, but not for a new one.
      if (listed.isEmpty ||
          AuthPassPlatform.isIOS ||
          AuthPassPlatform.isMacOS) {
        await storage.delete();
      }
      if (listed.isNotEmpty) {
        await storage.write(json.encode(listed));
      }
      record.removeWhere((uuid, _) => !listed.containsKey(uuid));
    } on Exception catch (e, stackTrace) {
      // The vaults still open with what was read. If only the delete worked,
      // the record is gone until the next change of it.
      _logger.warning('Unable to forget a hidden vault.', e, stackTrace);
    }
  }

  Future<Map<FileSource, Credentials>> loadQuickUnlockFile(
    AppDataBloc appDataBloc,
  ) async {
    if (_autofillOnly) {
      final data = await appDataBloc.load();
      if (!data.previousFiles.any((file) => file.autofillEnabledOrDefault)) {
        return {};
      }
      final ids = await _enrolledIds();
      // Unknown IDs can indicate a stale hint. Only skip known exclusions.
      if (ids != null &&
          ids.every(
            (id) =>
                data.recentFileByUuid(id)?.autofillEnabledOrDefault == false,
          )) {
        return {};
      }
    }
    if (!(await supportsBiometricKeyStore())) {
      _logger.fine('Biometric store not supported. no quickunlock.');
      return {};
    }
    final storage = await _storageFile();
    final jsonContent = await storage.read();
    if (jsonContent == null) {
      await _rememberIds(const []);
      _logger.finer('No quick unlock available.');
      return {};
    }
    final map = json.decode(jsonContent) as Map<String, dynamic>;
    final appData = await appDataBloc.load();
    await _forgetHidden(storage, map, appData);
    await _rememberIds(map.keys);
    return Map.fromEntries(
      map.entries.map((entry) {
        final file = appData.recentFileByUuid(entry.key);
        if (file == null || (_autofillOnly && !file.autofillEnabledOrDefault)) {
          return null;
        }
        final source = file.toFileSource(cloudStorageBloc);
        if (source is FileSourceCloudStorage && source.isStorageUnknown) {
          return null;
        }
        return MapEntry(
          source,
          HashCredentials(base64.decode(entry.value as String)),
        );
      }).whereNotNull(),
    );
  }
}

/// response to [KdbxBloc.readKdbxFile] will either be an exception OR a file.
class ReadFileResponse {
  ReadFileResponse(this.file, this.exception, this.exceptionType);
  final KdbxFile? file;
  final Object? exception;
  final String? exceptionType;
}

class KdbxOpenedFile {
  KdbxOpenedFile({
    required this.fileSource,
    required this.openedFile,
    required this.kdbxFile,
    required this.kdbxFileContent,
    FileContent? acceptedOrigin,
  }) : _acceptedOrigin = acceptedOrigin ?? kdbxFileContent;

  final FileSource fileSource;
  final OpenedFile openedFile;
  final KdbxFile kdbxFile;

  /// The bytes that were opened or saved with [kdbxFile]'s current header.
  final FileContent kdbxFileContent;

  // A reload accepts origin changes into the open KDBX without replacing its
  // header. Keep the revision for subsequent saves separate from mirror bytes.
  final FileContent _acceptedOrigin;

  /// Whether AuthPass can save a new passkey here at all. Whether it can do so
  /// right now is up to [KdbxBloc.canAddSavedEntry].
  bool get canTakePasskeys =>
      fileSource.supportsWrite &&
      openedFile.autofillEnabledOrDefault &&
      kdbxFile.duplicateUuidsOnOpen.isEmpty;
}

/// What [KdbxBloc.createEntry] knows about an entry it created, to tell later
/// whether the entry was touched.
class _NewEntry {
  _NewEntry({
    required this.file,
    required this.parent,
    required this.lastModified,
    required this.parentData,
  });

  final KdbxFile file;
  final KdbxGroup parent;
  final DateTime? lastModified;

  /// The parent group's own data right after the entry was added, see
  /// [KdbxBloc._groupData]. Null if the group has changed since.
  final String? parentData;
}

/// An unrelated website shown alongside the saved one in the desktop chooser.
/// Only the separate review and a fresh device check may authorize this edit.
class WebsiteLink {
  WebsiteLink._(this.entry, this.saved, this.origin)
    : _modified = entry.times.lastModificationTime.get(),
      _body = entry.file.body;

  final KdbxEntry entry;
  final String saved;
  final String origin;
  final DateTime? _modified;
  final KdbxBody _body;

  static WebsiteLink? review(KdbxEntry entry, String origin) {
    final matcher = HumanAutofillMatcher(frameOrigin: origin);
    final saved = matcher.savedOriginForLink(entry, origin);
    return saved == null ? null : WebsiteLink._(entry, saved, origin);
  }

  bool get current =>
      identical(_body, entry.file.body) &&
      entry.times.lastModificationTime.get() == _modified &&
      review(entry, origin)?.saved == saved;

  /// Never retry on a newer vault. Undo must only remove the very field
  /// written here, never a link another device happened to add too.
  Future<UndoWebsiteLink?> save(KdbxBloc bloc) async {
    if (!current || !bloc._canLink(entry, origin)) {
      return null;
    }
    final key = KdbxBloc._extraUrlKey(entry);
    final value = PlainValue(origin);
    if (await bloc._saveAutofillField(entry, key, value) !=
        _AutofillSave.saved) {
      return null;
    }
    return () async {
      if (!identical(_body, entry.file.body) ||
          !bloc._canEditForAutofill(entry) ||
          !identical(entry.getString(key), value)) {
        return false;
      }
      return await bloc._saveAutofillField(entry, key, null) ==
          _AutofillSave.saved;
    };
  }
}

typedef UndoWebsiteLink = Future<bool> Function();

/// How a save for the browser extension or another app ended. After a
/// [conflict], storage has a version of the file which is not loaded yet.
enum _AutofillSave { saved, conflict, failed }

/// Why a vault can't take a login or passkey from another app right now.
enum SavedEntryProblem {
  /// AutoFill may not use this vault.
  excluded,
  readOnly,

  /// Saving would also store what the user is still editing.
  unsavedEdits,

  /// Without the current file, nobody knows what is in there already.
  unreachable,

  /// Another save is running.
  busy,

  /// The vault is not what it was, so the user or the caller has to decide again.
  changed,
  failed,
}

class OpenedKdbxFiles {
  OpenedKdbxFiles(Map<FileSource, KdbxOpenedFile> files)
    : _files = Map.unmodifiable(files);
  final Map<FileSource, KdbxOpenedFile> _files;

  int get length => _files.length;

  //  bool get isNotEmpty => _files.isNotEmpty;

  KdbxOpenedFile? operator [](FileSource? fileSource) => _files[fileSource!];
  Iterable<MapEntry<FileSource, KdbxOpenedFile>> get entries => _files.entries;
  Iterable<KdbxOpenedFile> get values => _files.values;

  bool containsKey(FileSource file) => _files.containsKey(file);

  bool isOpen(KdbxFile file) => values.any((it) => it.kdbxFile == file);

  //  Map<K2, V2> map<K2, V2>(
  //          MapEntry<K2, V2> Function(FileSource key, KdbxOpenedFile value) f) =>
  //      _files.map(f);
}

/// Result information for [KdbxBloc.openFile] method calls.
class OpenFileResult {
  OpenFileResult({
    this.kdbxOpenedFile,
    this.fileContent,
    this.unlockStopwatch,
    this.loadStopwatch,
  });
  final KdbxOpenedFile? kdbxOpenedFile;
  final FileContent? fileContent;
  final Stopwatch? unlockStopwatch;
  final Stopwatch? loadStopwatch;
}

/// The user closed the file picker without choosing a file.
class _SaveAsCanceled implements Exception {
  const _SaveAsCanceled();
}

/// Ends a save which was only started for the bytes.
class _OnlyCopied implements Exception {
  const _OnlyCopied();
}

abstract class KdbxBlocDelegate {
  void conflictMerged(FileSource fileSource, KdbxFile file, MergeContext merge);

  /// The vault opened, but the user declined to save its credentials.
  void quickUnlockSetupCanceled();

  /// The vault was opened, saved or moved, but the device could not store its
  /// credentials. Also after a canceled prompt during a Save As, which removes
  /// the stored record.
  void quickUnlockSetupFailed();

  /// A vault was closed or moved, but its AutoFill copy is still there. It is
  /// removed later, see [KdbxBloc.retryAutofillRemovals].
  void autofillCopyNotRemoved();

  /// Storage has the new master password of a change which was reported as
  /// failed. So this is the password to use from now on.
  void passwordChangeConfirmed(FileSource fileSource);
}

typedef OpenedFileUpdater = void Function(OpenedFileBuilder b);

class KdbxBloc {
  KdbxBloc({
    bool autofillOnly = false,
    required this.env,
    required this.appDataBloc,
    required this.analytics,
    required this.cloudStorageBloc,
    @visibleForTesting KdbxFormat? kdbxFormat,
    @visibleForTesting QuickUnlockStorage? quickUnlockStorage,
    @visibleForTesting AutofillMirror? autofillMirror,
  }) : _kdbxFormatOverride = kdbxFormat,
       _autofillMirrorOverride = autofillMirror,
       quickUnlockStorage =
           quickUnlockStorage ??
           QuickUnlockStorage(
             autofillOnly: autofillOnly,
             cloudStorageBloc: cloudStorageBloc,
             env: env,
             analytics: analytics,
           ) {
    if (AuthPassPlatform.isWeb) {
      KdbxFormat.dartWebWorkaround = true;
    }
  }

  final Env env;
  final AppDataBloc appDataBloc;
  final Analytics analytics;
  final CloudStorageBloc cloudStorageBloc;
  final QuickUnlockStorage quickUnlockStorage;

  /// Keeps the databases opted into autofill readable by the credential
  /// provider extension. Inert on platforms without an app group container.
  late final autofillMirror =
      _autofillMirrorOverride ??
      AutofillMirror(appGroup: autofillIdentities.appGroup);
  final AutofillMirror? _autofillMirrorOverride;
  late final autofillIdentities = AutofillIdentities();

  /// Set on Windows. Called when what AutoFill offers can have changed, but not
  /// when vaults were only locked, because those are still offered.
  ///
  /// `closed` is the uuid of a vault which was closed, and `hidden` of one which
  /// was removed from the list. With `everythingClosed`, nothing is offered any
  /// more, also of the vaults which were locked.
  Future<void> Function({
    String? closed,
    String? hidden,
    bool everythingClosed,
  })?
  onAutofillChanged;
  // Keep the derived key with the exact bytes it opens. The in-memory KDBX
  // header can already describe a later save when the app mirrors these bytes.
  final _autofillKeys = Expando<TransformedKeyCredentials>();

  /// Drops the derived key kept for [content], for a vault which is not open
  /// any more.
  ///
  /// The key lives exactly as long as the bytes it is attached to, and those
  /// outlive the open file: [FileSource] keeps the last content it read or
  /// wrote, and quick unlock keeps the [FileSource] across a lock. Left alone,
  /// a locked app would go on holding the encrypted vault together with the
  /// key that opens it.
  void _forgetAutofillKey(FileContent content) =>
      _autofillKeys[content.content] = null;

  @visibleForTesting
  bool holdsAutofillKeyFor(Uint8List bytes) => _autofillKeys[bytes] != null;

  final _autofillRevocations = <String, int>{};

  /// UUIDs of the vaults which were removed from the list and not opened since.
  /// One which is still open must not get a copy again, because that would stay
  /// after a lock.
  final _hiddenVaults = <String>{};

  /// What is published depends on what the system has, so a slower call must not
  /// bring back what a later one removed.
  final _identities = Lock();

  // Close and settings changes must resolve the vault's UUID on the same
  // side of a Save As as the mirror they revoke.
  final _autofillTransitions = Expando<Lock>();
  bool get _hasAutofillMirror =>
      AuthPassPlatform.isIOS ||
      macAutofill != null ||
      _autofillMirrorOverride != null;

  /// Set by [refreshAutofill] on a Mac which can use the AutoFill extension.
  MacAutofill? get macAutofill => autofillMirror.macAutofill;

  /// Whether AuthPass was turned on in System Settings, when last looked at.
  bool? _macAutofillOn;

  /// Only set by tests, for example to replace Argon2 where it takes too long.
  final KdbxFormat? _kdbxFormatOverride;
  late final KdbxFormat kdbxFormat =
      _kdbxFormatOverride ?? KdbxFormat(FlutterArgon2());
  KdbxBlocDelegate? delegate;

  final _openedFiles = BehaviorSubject<OpenedKdbxFiles>.seeded(
    OpenedKdbxFiles({}),
  );
  Map<KdbxFile, KdbxOpenedFile> get _openedFilesByKdbxFile => {
    for (final opened in _openedFiles.value.values) opened.kdbxFile: opened,
  };
  // A stored UUID survives locking so we can offer a biometric unlock.
  // Only live vaults opened with the stored credentials or explicitly
  // enrolled this session may contribute credentials to a later rewrite.
  final _storedQuickUnlockIds = <String>{};
  final _openedFilesQuickUnlock = <FileSource>{};

  Iterable<MapEntry<FileSource, KdbxFile>> get openedFilesWithSources =>
      _openedFiles.value.entries.map(
        (entry) => MapEntry(entry.key, entry.value.kdbxFile),
      );

  OpenedKdbxFiles get openedFiles => _openedFiles.value;
  List<KdbxFile> get openedFilesKdbx =>
      _openedFiles.value.values.map((value) => value.kdbxFile).toList();
  ValueStream<OpenedKdbxFiles> get openedFilesChanged => _openedFiles.stream;

  Future<int>? _quickUnlockCheckRunning;
  int _unlockEpoch = 0;

  /// Different after every lock, also if it kept the files open.
  int get lockEpoch => _unlockEpoch;

  /// A lock also revokes credentials submitted before the first read finishes.
  void cancelPendingUnlocks() {
    _unlockEpoch++;
  }

  void dispose() {
    _openedFiles.close();
    _duplicateUuidsPendingChanged.close();
    _unfinishedSavesChanged.close();
    _accessRequiredChanged.close();
    offlineCopies.dispose();
    //    super.dispose();
  }

  Future<KdbxOpenedFile> updateOpenedFile(
    KdbxOpenedFile file,
    OpenedFileUpdater updater,
  ) => _withAutofillTransition(
    (_liveFileFor(file) ?? file).kdbxFile,
    () => _updateOpenedFile(file, updater),
  );

  /// What [file] is open as right now, or null if it is not open.
  ///
  /// Follow a [saveAs] by identity, then a reopened vault by source, so an
  /// AutoFill opt-out also reaches the current handle.
  KdbxOpenedFile? _liveFileFor(KdbxOpenedFile file) =>
      _openedFileFor(file.kdbxFile) ?? _openedFiles.value[file.fileSource];

  Future<KdbxOpenedFile> _updateOpenedFile(
    KdbxOpenedFile file,
    OpenedFileUpdater updater,
  ) async {
    // [file] is whatever the caller is holding, and callers hold it across
    // other operations: `ManageFile` keeps its `_file` through its own rename,
    // the v4 upgrade's save and a return from the master password screen,
    // because `didUpdateWidget` only compares sources by uuid. So nothing but
    // the update itself may come out of it — not the name, not the open
    // [KdbxFile], and above all not [KdbxOpenedFile.kdbxFileContent], which
    // reinstated the content the file was read from and made the rename's save
    // invisible to [_isCurrentLoad].
    //
    // Looked up twice because a save can install newer content while the app
    // data is being written.
    final base = _liveFileFor(file) ?? file;
    final updatedFile = (base.openedFile.toBuilder()..update(updater)).build();
    if (!base.openedFile.autofillEnabledOrDefault ||
        updatedFile.autofillEnabledOrDefault) {
      return _applyFileUpdate(base, updatedFile, updater);
    }

    return _withAutofillRevoked(base.openedFile.uuid, (revoked) {
      if (!revoked) {
        // Unlike a close, this can simply be tried again, and the switch must
        // not read "off" while AutoFill still offers the vault.
        throw const AutofillRevocationException();
      }
      return _applyFileUpdate(base, updatedFile, updater);
    });
  }

  Future<T> _withAutofillTransition<T>(
    KdbxFile file,
    Future<T> Function() action,
  ) {
    if (!_hasAutofillMirror) {
      return action();
    }
    return (_autofillTransitions[file] ??= Lock()).synchronized(action);
  }

  /// Passes whether the mirror is gone to [completeChange], which decides if
  /// the change goes ahead without that. Set [removeKeyOnFailure] only when it
  /// always does.
  Future<T> _withAutofillRevoked<T>(
    String uuid,
    Future<T> Function(bool revoked) completeChange, {
    bool removeKeyOnFailure = false,
  }) async {
    _autofillRevocations.update(uuid, (count) => count + 1, ifAbsent: () => 1);
    try {
      // Revoke before changing settings or closing. Saves cannot republish
      // this mirror until the change completes.
      return await completeChange(
        await _removeAutofillCopy(
          uuid,
          removeKeyOnFailure: removeKeyOnFailure,
        ),
      );
    } finally {
      final pending = _autofillRevocations[uuid]!;
      if (pending == 1) {
        _autofillRevocations.remove(uuid);
      } else {
        _autofillRevocations[uuid] = pending - 1;
      }
    }
  }

  /// UUIDs of vaults whose AutoFill copy still has to be removed.
  ///
  /// [AppData.autofillCopiesToRemove] is only what survives a restart. What
  /// keeps a copy from being removed, such as a full disk, can keep that from
  /// being written as well.
  late final Future<Set<String>> _autofillCopiesToRemove = () async {
    try {
      return {...?(await appDataBloc.load()).autofillCopiesToRemove};
    } catch (e, stackTrace) {
      _logger.warning('Unable to load pending removals.', e, stackTrace);
      return <String>{};
    }
  }();

  /// [change] returns whether it changed anything. Never throws.
  Future<void> _changeAutofillCopiesToRemove(
    bool Function(Set<String> uuids) change,
  ) async {
    final uuids = await _autofillCopiesToRemove;
    if (!change(uuids)) {
      return;
    }
    try {
      await appDataBloc.update(
        (b, _) => b.autofillCopiesToRemove = SetBuilder<String>(uuids),
      );
    } catch (e, stackTrace) {
      _logger.warning('Unable to store pending removals.', e, stackTrace);
    }
  }

  /// See [AutofillMirror.removeFile] for [removeKeyOnFailure].
  Future<bool> _removeAutofillCopy(
    String uuid, {
    required bool removeKeyOnFailure,
  }) async {
    final removed = await autofillMirror.removeFile(
      uuid,
      removeKeyOnFailure: removeKeyOnFailure,
    );
    if (removed && _hasAutofillMirror) {
      await _changeAutofillCopiesToRemove((uuids) => uuids.remove(uuid));
    }
    return removed;
  }

  /// Stops AutoFill from offering the vault [uuid], which the user removes from
  /// the list. It usually is locked, and no longer there to be switched off.
  ///
  /// The other vaults stay available, also those which are locked. Never throws.
  Future<void> hideFromAutofill(String uuid) async {
    _hiddenVaults.add(uuid);
    final revoked = await _removeAutofillCopy(uuid, removeKeyOnFailure: true);
    final removed = await _identities.synchronized(
      () => autofillIdentities.removeVault(uuid),
    );
    if (!removed) {
      // Publishing without it removes it as well. A system which cannot
      // remove one vault cannot keep the locked ones either. Losing those
      // until they are opened is better than keeping the names of this one.
      await _publishAutofillIdentities();
    }
    await onAutofillChanged?.call(hidden: uuid);
    if (!revoked) {
      await _reportAutofillCopiesLeft({uuid});
    }
  }

  Future<void> _reportAutofillCopiesLeft(Set<String> left) async {
    await _changeAutofillCopiesToRemove((uuids) {
      final before = uuids.length;
      uuids.addAll(left);
      return uuids.length != before;
    });
    delegate?.autofillCopyNotRemoved();
  }

  /// Called when the app starts and whenever the user returns to it.
  Future<void> refreshAutofill() async {
    if (AuthPassPlatform.isMacOS && macAutofill == null) {
      final mac = await MacAutofill.load();
      autofillMirror
        ..macAutofill = mac
        ..mayPublish = () async =>
            await autofillIdentities.isEnabled() ?? false;
      autofillIdentities.macAutofill = mac;
    }
    await retryAutofillRemovals();
    if (macAutofill != null) {
      await followMacAutofillSwitch(await autofillIdentities.isEnabled());
    }
  }

  /// macOS turns AutoFill on and off in System Settings and does not tell us.
  ///
  /// Copies the open vaults once it is on, and removes every copy once it is
  /// off. Null changes nothing: we could not ask.
  @visibleForTesting
  Future<void> followMacAutofillSwitch(bool? isOn) async {
    analytics.trackAutofillState(isOn);
    if (isOn == null || isOn == _macAutofillOn) {
      return;
    }
    if (!isOn) {
      // Tried again next time if a copy may be left.
      _macAutofillOn = await autofillMirror.clear() ? false : null;
      await autofillMirror.noteSwitchedOn(false);
      return;
    }
    _macAutofillOn = true;
    for (final file in _openedFiles.value.values.toList()) {
      await _syncAutofillMirror(file, file.kdbxFileContent.content);
    }
    // After the copies, or the extension could say that no vault is open.
    await autofillMirror.noteSwitchedOn(true);
  }

  /// Removes the AutoFill copies which could not be removed when their vault
  /// was closed or moved.
  Future<void> retryAutofillRemovals() async {
    if (!_hasAutofillMirror) {
      return;
    }
    KdbxOpenedFile? openForAutofill(String uuid) =>
        _openedFiles.value.values.firstWhereOrNull(
          (file) =>
              file.openedFile.uuid == uuid &&
              !_hiddenVaults.contains(uuid) &&
              file.openedFile.autofillEnabledOrDefault,
        );

    final uuids = await _autofillCopiesToRemove;
    for (final uuid in uuids.toList()) {
      // An open vault wants its copy. Closing it removes that again. One
      // which was opened and locked while this was busy keeps it as well.
      if (!uuids.contains(uuid) ||
          openForAutofill(uuid) != null ||
          !await _removeAutofillCopy(uuid, removeKeyOnFailure: true)) {
        continue;
      }
      final opened = openForAutofill(uuid);
      if (opened != null) {
        // Opened in the meantime, and the copy removed may have been its own.
        await _syncAutofillMirror(opened, opened.kdbxFileContent.content);
      }
    }
  }

  Future<KdbxOpenedFile> _applyFileUpdate(
    KdbxOpenedFile base,
    OpenedFile updatedFile,
    OpenedFileUpdater updater,
  ) async {
    await appDataBloc.update((b, data) {
      b.previousFiles.map((f) {
        if (!f.isSameFileAs(base.openedFile)) {
          return f;
        }
        //          return (f.toBuilder()..update(updater)).build();
        return updatedFile;
      });
    });
    // The second lookup. Everything published below comes from it, and the
    // update is re-applied on top of whatever it carries, so that a save, a
    // rename or a `saveAs` that completed while this method was awaiting is
    // kept rather than rolled back to [base]. Publishing [base] here is how
    // this method undid a save twice over: the content object it reinstated
    // was the one the file was read from, which is indistinguishable — to
    // [_isCurrentLoad] — from a file nobody has saved.
    final current = _liveFileFor(base);
    if (current == null) {
      // Keep the new setting without reopening a vault that the user closed.
      _logger.info('${base.fileSource} is not open. Not publishing it.');
      return KdbxOpenedFile(
        fileSource: base.fileSource,
        openedFile: updatedFile,
        kdbxFile: base.kdbxFile,
        kdbxFileContent: base.kdbxFileContent,
        acceptedOrigin: base._acceptedOrigin,
      );
    }
    final newFile = KdbxOpenedFile(
      fileSource: current.fileSource,
      openedFile: (current.openedFile.toBuilder()..update(updater)).build(),
      kdbxFile: current.kdbxFile,
      kdbxFileContent: current.kdbxFileContent,
      acceptedOrigin: current._acceptedOrigin,
    );
    _openedFiles.add(
      OpenedKdbxFiles({
        ..._openedFiles.value._files,
        current.fileSource: newFile,
      }),
    );
    final wasAutofillEnabled = current.openedFile.autofillEnabledOrDefault;
    final isAutofillEnabled = newFile.openedFile.autofillEnabledOrDefault;
    if (wasAutofillEnabled != isAutofillEnabled) {
      if (isAutofillEnabled) {
        await _mirrorFile(
          newFile.openedFile,
          newFile.kdbxFileContent.content,
          canTakePasskeys: newFile.canTakePasskeys,
        );
      }
      await _publishAutofillIdentities();
    }
    _logger.info('Updated ${newFile.fileSource}.');
    return newFile;
  }

  static List<Credentials> _passwordAttempts(
    String password,
    Uint8List? keyFile,
  ) => [
    Credentials.composite(
      password.isEmpty ? null : ProtectedValue.fromString(password),
      keyFile,
    ),
    if (password.isEmpty) ...[
      Credentials.composite(ProtectedValue.fromString(password), keyFile),
    ],
  ];

  /// Closing a vault in these states could discard an edit or race a write.
  bool get preserveOnLock => openedFilesKdbx.any(
    (file) =>
        file.isDirty ||
        file.saveLock.locked ||
        (_activeSaves[file] ?? 0) > 0 ||
        _pendingForms[file]?.isNotEmpty == true,
  );

  /// Decrypts [bytes] only to compare them with the [open] file, whose master
  /// password they often have. Throws [KdbxInvalidKeyException] if not.
  ///
  /// The result is not one of the [openedFiles], and nothing about it is
  /// stored. The caller has to dispose it, and must drop it once the files are
  /// locked. Null if they were locked in the meantime.
  Future<KdbxFile?> readForComparison(
    Uint8List bytes, {
    required KdbxFile open,
  }) => _readForComparison(bytes, [open.credentials]);

  /// Like [readForComparison], for a password typed in by the user.
  Future<KdbxFile?> readForComparisonWithPassword(
    Uint8List bytes, {
    required String password,
    Uint8List? keyFile,
  }) => _readForComparison(bytes, _passwordAttempts(password, keyFile));

  Future<KdbxFile?> _readForComparison(
    Uint8List bytes,
    List<Credentials> attempts,
  ) async {
    final epoch = _unlockEpoch;
    for (final credentials in attempts) {
      final KdbxFile file;
      try {
        file = await kdbxFormat.read(bytes, credentials);
      } on KdbxInvalidKeyException {
        if (epoch != _unlockEpoch) {
          return null;
        }
        if (credentials == attempts.last) {
          rethrow;
        }
        continue;
      }
      if (epoch != _unlockEpoch) {
        file.dispose();
        return null;
      }
      return file;
    }
    throw StateError('No credentials.'); // NON-NLS
  }

  /// Android remembers that AuthPass may use a file which the user has chosen.
  /// Gives that up for a file which was only read once. An open or recent file
  /// with the same [identifier] still needs it.
  Future<void> forgetAndroidDocument(String identifier) async {
    try {
      final appData = await appDataBloc.load();
      if (appData.recentAndroidDocument(identifier) != null ||
          openedFiles.values.any(
            (opened) => opened.openedFile.isAndroidDocument(identifier),
          )) {
        return;
      }
      await FilePickerWritable().disposeIdentifier(identifier);
    } catch (e) {
      // The message can have the location of the file.
      _logger.warning('Unable to forget a chosen file: ${e.runtimeType}');
    }
  }

  /// Reauthenticate a retained editor without reading or overwriting storage.
  bool verifyForResume(KdbxFile file, String password, Uint8List? keyFile) {
    if (_openedFileFor(file) == null) {
      return false;
    }
    try {
      final expected = file.credentials.getHash();
      return _passwordAttempts(password, keyFile).any(
        (attempt) => constantTimeAreEqual(expected, attempt.getHash()),
      );
    } catch (_) {
      // Unsupported credentials or a malformed key file must stay private.
      return false;
    }
  }

  /// Like [openFile], for a password typed in by the user.
  ///
  /// A kdbx file can be locked with an *empty password* (the password is part
  /// of the composite key, hashed as the empty string) or with no password at
  /// all (only a key file, or nothing). Both look the same in an empty password
  /// field. So an empty password is tried as "no password" first, and then as
  /// an empty password, before the credentials are reported as invalid.
  Stream<OpenFileResult> openFileWithPassword(
    FileSource file, {
    required String password,
    Uint8List? keyFile,
    bool addToQuickUnlock = false,
  }) async* {
    final epoch = _unlockEpoch;
    final attempts = _passwordAttempts(password, keyFile);
    for (final credentials in attempts) {
      if (epoch != _unlockEpoch) {
        return;
      }
      var yielded = false;
      try {
        await for (final result in openFile(
          file,
          credentials,
          addToQuickUnlock: addToQuickUnlock,
        )) {
          if (result.kdbxOpenedFile case final opened? when !yielded) {
            unawaited(MasterPasswordRating.rate(opened.kdbxFile, password));
            unawaited(masterPasswordTyped(opened.fileSource));
          }
          yielded = true;
          yield result;
        }
        return;
      } on KdbxInvalidKeyException {
        // Only a failure of the very first unlock is a wrong guess; later
        // yields are the same file reloaded in the background.
        if (yielded || credentials == attempts.last) {
          rethrow;
        }
        _logger.fine(
          '$file: Invalid key without password, trying with an empty password.',
        );
      }
    }
  }

  /// Who types the master password of [source] anyway doesn't have to practise.
  Future<void> masterPasswordTyped(FileSource source) async {
    try {
      final data = await appDataBloc.load();
      if (data.recentFileByUuid(source.uuid)?.setup != null) {
        await appDataBloc.updateSetup(
          source.uuid,
          (b) => Practise.typed(b, clock.now()),
        );
      }
    } catch (error) {
      _logger.warning('Unable to note the practise. ${error.runtimeType}');
    }
  }

  Stream<OpenFileResult> openFile(
    FileSource file,
    Credentials credentials, {
    bool addToQuickUnlock = false,
  }) async* {
    final epoch = _unlockEpoch;
    KdbxOpenedFile? installed;
    await for (final fileContent in file.content()) {
      if (epoch != _unlockEpoch) {
        return;
      }
      _logger.finer('$file got from ${fileContent.source}');
      final loadStopwatch = Stopwatch()..start();
      final wasInstalled = installed;
      if (wasInstalled != null) {
        // Returning cancels content() at its yield, before it caches a
        // download overtaken by a save, reload, lock or change of source.
        if (!_isCurrentLoad(file, wasInstalled)) {
          return;
        }
        // An in-memory cache can be followed by an older disk cache.
        if (fileContent.source != FileContentSource.origin) {
          continue;
        }
        if (ByteUtils.eq(
          wasInstalled._acceptedOrigin.content,
          fileContent.content,
        )) {
          // A new revision can describe identical bytes. Keep the buffer
          // against which we cached the AutoFill key.
          installed = _recordAcceptedContent(
            _openedFiles.value[file]!,
            fileContent,
            replacesVaultBytes: false,
          );
          continue;
        }
      }
      loadStopwatch.stop();
      final unlockStopwatch = Stopwatch()..start();
      final openedFile = wasInstalled == null
          ? await _openFileContent(
              file,
              credentials,
              fileContent,
              addToQuickUnlock,
              epoch,
            )
          : await _refreshFromOrigin(file, wasInstalled, fileContent);
      if (epoch != _unlockEpoch ||
          openedFile == null ||
          (wasInstalled != null && !_isCurrentLoad(file, openedFile))) {
        // A save can also overtake the mirror or recent-file update after
        // publication. Cancel the download before it writes the disk cache.
        return;
      }
      installed = openedFile;
      addToQuickUnlock = false;

      // With unsaved changes, it isn't what the storage has.
      if (!openedFile.kdbxFile.hasChangesToSave) {
        final attachments = VaultAttachments.of(openedFile.kdbxFile);
        if (_isInAuthPassCloud(file) || attachments.inUse.isNotEmpty) {
          unawaited(
            Future.delayed(
              const Duration(seconds: 2),
              () => _tellAttachments(
                openedFile.kdbxFile,
                file,
                fileContent,
                attachments,
              ),
            ),
          );
        }
      }

      yield OpenFileResult(
        kdbxOpenedFile: openedFile,
        fileContent: fileContent,
        unlockStopwatch: unlockStopwatch..stop(),
        loadStopwatch: loadStopwatch,
      );
    }
    _logger.finer('$file: Done.');
  }

  /// A setting can rebuild the wrapper while a download is in flight.
  /// Only the same live vault and the same accepted revision may use it.
  bool _isCurrentLoad(FileSource source, KdbxOpenedFile opened) {
    final current = _openedFiles.value[source];
    return current != null &&
        identical(current.kdbxFile, opened.kdbxFile) &&
        identical(current._acceptedOrigin, opened._acceptedOrigin) &&
        !_saveAttempted.contains(current.kdbxFile) &&
        (_activeDownloads[current.kdbxFile] ?? 0) == 0;
  }

  /// How often [reload] is downloading a database. Until that is done, it can
  /// still turn out that there is no connection, and nothing changed.
  final _activeDownloads = Expando<int>();

  // An editor can hold text which has yet to reach the KDBX model. Keep
  // separate holds for multiple screens displaying the same database.
  final _pendingForms = Expando<Set<Object>>();
  final _needsReconciliation = Expando<bool>();

  /// How many upgrades of a database failed although storage can have them.
  final _unconfirmedUpgrades = Expando<int>();

  /// The master passwords the stored database can have after a change failed.
  /// Nobody can tell whether a write whose response was lost was stored.
  final _possibleCredentials = Expando<Set<Credentials>>();
  final _backgroundRevision = Expando<Object>();

  /// Release the hold once the editor commits its fields or is disposed.
  VoidCallback holdBackgroundRefresh(KdbxFile file) {
    final forms = _pendingForms[file] ??= <Object>{};
    final token = Object();
    forms.add(token);
    return () => forms.remove(token);
  }

  /// A new identity tells live editors to rebuild their field controllers.
  Object? backgroundRevision(KdbxFile file) => _backgroundRevision[file];

  void _invalidateEditors(KdbxFile file) {
    _backgroundRevision[file] = Object();
    clearEntryByUuidLookup();
  }

  /// Runs [change] on the open [file], but does not save it. An editor which is
  /// open for one of its entries shows the new values afterwards, instead of
  /// putting the previous ones back.
  void changeEntries(KdbxFile file, VoidCallback change) {
    _checkPendingForms(file);
    change();
    _invalidateEditors(file);
  }

  void _checkPendingForms(KdbxFile file) {
    if (_pendingForms[file]?.isNotEmpty == true) {
      throw StorageConflictException('Uncommitted editor changes'); // NON-NLS
    }
  }

  /// Decrypts what is stored for the open [file]. The result has another
  /// master password if a failed change of it did reach storage. See
  /// [_adoptStoredCredentials].
  ///
  /// Must not be called during a save. While the master password is being
  /// changed, [file] has the new one, which is taken back if that fails.
  Future<KdbxFile> _readStored(KdbxFile file, Uint8List bytes) async {
    final credentials = file.credentials;
    try {
      return await kdbxFormat.read(bytes, credentials);
    } on KdbxInvalidKeyException {
      for (final possible in [...?_possibleCredentials[file]]) {
        if (identical(possible, credentials)) {
          continue;
        }
        try {
          return await kdbxFormat.read(bytes, possible);
        } on KdbxInvalidKeyException {
          continue;
        }
      }
      rethrow;
    }
  }

  /// Makes further saves of [file] keep the master password of [stored].
  /// Returns whether [file] had another one. Then [_passwordChangeConfirmed]
  /// has to follow.
  ///
  /// Must not be called during a save, like [_readStored].
  bool _adoptStoredCredentials(KdbxFile file, KdbxFile stored) {
    if (identical(stored.credentials, file.credentials)) {
      return false;
    }
    file.credentials = stored.credentials;
    _possibleCredentials[file] = null;
    return true;
  }

  Future<void> _passwordChangeConfirmed(FileSource source) async {
    delegate?.passwordChangeConfirmed(source);
    await _updateQuickUnlockPassword(source);
  }

  /// Stores the new master password of an open database for quick unlock.
  Future<void> _updateQuickUnlockPassword(FileSource source) async {
    try {
      await _updateQuickUnlockStore(ifRequiredFor: source);
    } on Exception catch (e, stackTrace) {
      // Don't retry the new password on an unrelated enrollment.
      _openedFilesQuickUnlock.remove(source);
      _quickUnlockNotSaved(e, stackTrace);
    }
  }

  Future<KdbxOpenedFile?> _refreshFromOrigin(
    FileSource source,
    KdbxOpenedFile opened,
    FileContent origin,
  ) async {
    final file = opened.kdbxFile;
    // Until we accept the new revision, a save must reconcile it before
    // writing, including on WebDAV servers which supply no ETag.
    _needsReconciliation[opened._acceptedOrigin] = true;
    bool canApply() =>
        _isCurrentLoad(source, opened) &&
        _pendingForms[file]?.isNotEmpty != true &&
        !file.saveLock.locked;
    if (!canApply()) {
      return null;
    }

    if (!file.isDirty) {
      final refresh = await file.prepareRefresh(origin.content);
      if (!canApply()) {
        return null;
      }
      if (!file.isDirty) {
        try {
          if (refresh.apply() == null) {
            return null;
          }
        } on KdbxMergeException catch (error) {
          // kdbx 2.8 exposes neither a typed duplicate error nor the
          // downloaded tree. Only decrypt twice on this exceptional path.
          if (error.message != nonNls('Duplicate live UUID')) {
            rethrow;
          }
          final remote = await kdbxFormat.read(
            origin.content,
            file.credentials,
          );
          try {
            if (!canApply()) {
              return null;
            }
            if (!_deferDuplicateRepair(opened, remote)) {
              rethrow;
            }
            return null;
          } finally {
            remote.dispose();
          }
        }
        if (_hasAutofillMirror) {
          _autofillKeys[origin.content] = file.transformedKeyCredentials;
          _forgetAutofillKey(opened.kdbxFileContent);
        }
        return _acceptBackgroundChange(source, origin, exact: true);
      }
      // An edit landed during decryption. Discard the replacement plan
      // and read a merge input only on this race.
    }

    final remote = await kdbxFormat.read(origin.content, file.credentials);
    try {
      if (!canApply() || !file.isDirty) {
        return null;
      }
      if (_deferDuplicateRepair(opened, remote)) {
        return null;
      }
      mergeStoredFile(file, remote);
    } finally {
      remote.dispose();
    }
    // The merged tree has unsaved work. Only advance the save precondition.
    return _acceptBackgroundChange(source, origin, exact: false);
  }

  /// Replaces an open database without unsaved changes with [origin]. Returns
  /// false if [isCurrent] does not hold any more after [origin] was decrypted.
  Future<bool> _replaceWithOrigin(
    KdbxOpenedFile opened,
    FileContent origin,
    bool Function() isCurrent,
  ) async {
    final file = opened.kdbxFile;
    final refresh = await file.prepareRefresh(origin.content);
    if (!isCurrent() || refresh.apply() == null) {
      return false;
    }
    if (_hasAutofillMirror) {
      _autofillKeys[origin.content] = file.transformedKeyCredentials;
      _forgetAutofillKey(opened.kdbxFileContent);
    }
    await _acceptBackgroundChange(opened.fileSource, origin, exact: true);
    return true;
  }

  Future<KdbxOpenedFile> _acceptBackgroundChange(
    FileSource source,
    FileContent origin, {
    required bool exact,
  }) async {
    final current = _openedFiles.value[source]!;
    _invalidateEditors(current.kdbxFile);
    final updated = _recordAcceptedContent(
      current,
      origin,
      replacesVaultBytes: exact,
      databaseName: current.kdbxFile.body.meta.databaseName.get(),
    );
    if (exact && _hasAutofillMirror) {
      await _syncAutofillMirror(updated, origin.content);
    }
    await _updateRecentName(current, updated);
    return updated;
  }

  /// Takes over the name of a database which was renamed elsewhere.
  Future<void> _updateRecentName(
    KdbxOpenedFile current,
    KdbxOpenedFile updated,
  ) async {
    final source = updated.fileSource;
    if (updated.openedFile.name != current.openedFile.name) {
      // Only carry the name into Recents. A setting could have changed since
      // the cached version was opened, or the file could have been renamed.
      await appDataBloc.update<void>((builder, data) {
        final opened = _openedFiles.value[source];
        if (opened != null &&
            identical(opened.kdbxFile, updated.kdbxFile) &&
            opened.openedFile.name == updated.openedFile.name) {
          builder.previousFiles.map(
            (recent) =>
                recent.uuid == source.uuid &&
                    recent.isSameFileAs(current.openedFile)
                ? recent.rebuild((b) => b.name = updated.openedFile.name)
                : recent,
          );
        }
      });
    }
  }

  /// Databases a save has been started on since they were opened.
  ///
  /// Sticky on purpose: an entry goes in when a save begins and comes out
  /// only when the file is closed ([close]) or everything is
  /// ([closeAllFiles]). Nothing releases it when a save finishes, succeeds or
  /// fails. [close] cannot reach a [KdbxFile] which is no longer in
  /// [_openedFiles], so [closeAllFiles] clears the set outright rather than
  /// removing the files it finds — otherwise a save on a stale [KdbxFile],
  /// which marks it and then throws out of [fileForKdbxFile], would keep that
  /// database in memory, decrypted, for as long as the app runs.
  ///
  /// Sticky rather than released when the save returns, because the end of a
  /// save is not a moment at which the file becomes safe to replace again:
  ///
  ///  * a write that throws *after* the bytes reached the origin — a dropped
  ///    response, a timeout after the PUT — never installs the content it
  ///    wrote, and for a save that never dirtied the file that leaves nothing
  ///    whatsoever to tell it apart from a file nobody has touched;
  ///  * anything throwing between the write returning and the content being
  ///    installed leaves the same gap, which is what made the statement order
  ///    inside [_saveFile] load-bearing;
  ///  * and once a database has been saved at all, content the origin handed
  ///    us *before* that save is stale by definition, whatever happened next.
  ///
  /// Keyed by [KdbxFile], not [FileSource], because a rename is
  /// `saveAs(file, fileSource.copyWithDatabaseName(name))`: the source being
  /// written to is a different object from the one the [openFile] loop is
  /// watching, while the database is the same one. An earlier attempt at this
  /// guard counted writes on the [FileSource] and was blind to exactly that.
  ///
  /// [reload] is marked too. It does not write anywhere, but the merge it ends
  /// with changes the open database, so whatever the origin handed out before
  /// it is stale.
  final _saveAttempted = Set<KdbxFile>.identity();

  void _markSaveAttempted(KdbxFile file) => _saveAttempted.add(file);

  // The KDBX lock only covers serialization and writing. Conflict preflight
  // and recording a Save As destination can also race an automatic close.
  // Count overlapping calls separately from the sticky background-load mark.
  final _activeSaves = Expando<int>();

  /// By the bytes of a save, the attachments in it, until AuthPass Cloud knows.
  final _savedAttachments = Expando<VaultAttachments>();

  /// The attachments of which AuthPass Cloud has said that they are gone.
  final _goneAttachments = Expando<Set<String>>();

  /// The names which AuthPass Cloud wants to get rid of, by their attachment.
  final _attachmentNames = Expando<Map<String, String>>();

  /// Those of a vault which is elsewhere, once AuthPass Cloud keeps them.
  final _keptAttachments = Expando<Set<String>>();

  /// Completes once a vault is open from the place where [_saveAs] puts it, or
  /// that failed. A save which starts meanwhile has to wait, or it would only
  /// reach the old place.
  final _moves = Expando<Completer<void>>();

  void _endMove(KdbxFile file) {
    _moves[file]?.complete();
    _moves[file] = null;
  }

  /// What a [FileSource] had when its vault moved away.
  final _leftBehind = Expando<Uint8List>();

  /// For each [KdbxFile], until a page has shown how it ended.
  final secondPlaceSaves = Expando<SecondPlaceSave>();

  /// Marks [file] before [save] runs, and leaves the mark in place afterwards.
  Future<T> _markedSave<T>(KdbxFile file, Future<T> Function() save) async {
    _markSaveAttempted(file);
    _activeSaves[file] = (_activeSaves[file] ?? 0) + 1;
    try {
      return await save();
    } finally {
      _activeSaves[file] = _activeSaves[file]! - 1;
    }
  }

  /// The copy of the interrupted save which left [stored], which could not be
  /// read.
  ///
  /// Throws a [KdbxInvalidKeyException] if [credentials] are not the ones of
  /// that save, as a damaged file cannot always tell. Without enough memory,
  /// nothing is known about the copy.
  Future<RecoveryCopy?> _usableRecoveryCopy(
    FileSource file,
    Credentials credentials,
    Uint8List stored,
  ) async {
    final copy = await file.findRecoveryCopy(stored);
    if (copy == null) {
      return null;
    }
    try {
      (await kdbxFormat.read(copy.bytes, credentials)).dispose();
      return copy;
    } on KdbxInvalidKeyException {
      rethrow;
    } on NotEnoughMemoryException {
      rethrow;
    } catch (e, stackTrace) {
      _logger.warning('Cannot read the recovery copy.', e, stackTrace);
      return null;
    }
  }

  /// Stores the copy again which the save was about to store.
  ///
  /// Throws a [StorageConflictException] if the file is not the damaged one any
  /// more.
  Future<void> restoreInterruptedSave(
    InterruptedSaveException interrupted,
  ) async {
    final source = interrupted.fileSource;
    // Updates the cache too, so the next attempt opens what is there now.
    final current = await source.content().last;
    if (!ByteUtils.eq(current.content, interrupted.stored)) {
      throw StorageConflictException('File has changed'); // NON-NLS
    }
    await source.contentWrite(interrupted.copy.bytes, metadata: null);
  }

  /// Install the first snapshot. Subsequent yields use [_refreshFromOrigin].
  Future<KdbxOpenedFile?> _openFileContent(
    FileSource file,
    Credentials credentials,
    FileContent fileContent,
    bool addToQuickUnlock,
    int epoch,
  ) async {
    final readArgs = KdbxReadArgs(fileContent.content, credentials);
    //    final kdbxReadFile = await compute(
    //        staticReadKdbxFile, readArgs,
    //        debugLabel: 'readKdbxFile');
    final kdbxReadFile = await readKdbxFile(kdbxFormat, readArgs);
    final kdbxReadFileException = kdbxReadFile.exception;
    if (kdbxReadFileException != null) {
      if (kdbxReadFile.exceptionType == (NotEnoughMemoryException).toString()) {
        // This says nothing about the file, so don't offer to restore a copy.
        throw const NotEnoughMemoryException();
      }
      final copy = await _usableRecoveryCopy(
        file,
        credentials,
        fileContent.content,
      );
      if (epoch != _unlockEpoch) {
        return null;
      }
      if (copy != null) {
        // The file can have been read into the cache a while ago.
        final current = await file.content().last;
        if (epoch != _unlockEpoch) {
          return null;
        }
        if (!ByteUtils.eq(current.content, fileContent.content)) {
          return _openFileContent(
            file,
            credentials,
            current,
            addToQuickUnlock,
            epoch,
          );
        }
        throw InterruptedSaveException(
          fileSource: file,
          stored: fileContent.content,
          copy: copy,
        );
      }
      final mapping = <Type, Exception Function()>{
        KdbxInvalidKeyException: () => KdbxInvalidKeyException(),
        KdbxCorruptedFileException: () => KdbxCorruptedFileException(''),
      }.map((key, value) => MapEntry(key.toString(), value));
      final exception = mapping[kdbxReadFile.exceptionType!];
      if (exception != null) {
        throw exception();
      }
      throw kdbxReadFileException;
    }
    final kdbxFile = kdbxReadFile.file!;
    final unfinishedSave = await _findUnfinishedSave(
      file,
      kdbxFile,
      fileContent.content,
    );
    await file.wasOpened(fileContent.content);
    if (epoch != _unlockEpoch) {
      kdbxFile.dispose();
      return null;
    }

    // make sure kdbxFile is not already opened with another FileSource.
    final openedUuid = kdbxFile.body.rootGroup.uuid;
    for (final openedFile in _openedFiles.value.values) {
      if (openedFile.kdbxFile.body.rootGroup.uuid == openedUuid &&
          openedFile.fileSource != file) {
        throw FileAlreadyOpenException(
          newFileSource: file,
          newFile: kdbxFile,
          openFileSource: openedFile.fileSource,
          openFile: openedFile.kdbxFile,
        );
      }
    }

    final recent = _hasAutofillMirror || onAutofillChanged != null
        ? (await appDataBloc.load()).previousFiles
        : null;
    final openedFile = await appDataBloc.openedFile(
      file,
      name: kdbxFile.body.meta.databaseName.get(),
      defaultColor: _defaultNextColor(),
    );
    // That also put it back into the list.
    _hiddenVaults.remove(openedFile.uuid);
    if (epoch != _unlockEpoch) {
      kdbxFile.dispose();
      return null;
    }
    clearEntryByUuidLookup();
    final kdbxOpenedFile = KdbxOpenedFile(
      fileSource: file,
      openedFile: openedFile,
      kdbxFile: kdbxFile,
      kdbxFileContent: fileContent,
    );
    if (file is FileSourceCloudStorage &&
        fileContent.source != FileContentSource.origin) {
      // A save can beat the very first GET. A cached revision alone cannot
      // protect that write on a server with no conditional PUT support.
      _needsReconciliation[fileContent] = true;
    }
    if (_hasAutofillMirror) {
      _autofillKeys[fileContent.content] = kdbxFile.transformedKeyCredentials;
    }
    _openedFiles.add(
      OpenedKdbxFiles({
        ..._openedFiles.value._files,
        file: kdbxOpenedFile,
      }),
    );
    analytics.events.trackOpenFile();
    analytics.trackStorage(StorageOperation.open, StorageBackend.of(file));

    try {
      if (addToQuickUnlock) {
        await _addToQuickUnlock(file, kdbxFile, epoch);
      }
      final current = _openedFileFor(kdbxFile);
      if (recent != null && current != null) {
        await _replaceAutofillCopies(current, [
          for (final old in recent) ...[
            if (old.uuid != openedFile.uuid &&
                old.isSameFileAs(openedFile)) ...[
              old.uuid,
            ],
          ],
        ]);
        if (_hasAutofillMirror) {
          await _removeUnknownAutofillCopies();
        }
      }
      if (_hasAutofillMirror && current != null) {
        final uuid = current.openedFile.uuid;
        if (current.openedFile.autofillEnabledOrDefault) {
          // The vault is back, so its copy is wanted again.
          await _changeAutofillCopiesToRemove((uuids) => uuids.remove(uuid));
          await _syncAutofillMirror(kdbxOpenedFile, fileContent.content);
        } else if (!await _removeAutofillCopy(uuid, removeKeyOnFailure: true)) {
          // A stale mirror left by an interrupted opt-out on older builds.
          await _changeAutofillCopiesToRemove((uuids) => uuids.add(uuid));
        }
      }
    } finally {
      // Last, with the file registered and nothing left to await. Not earlier:
      // everything above this line can take a while - quick unlock writes to
      // the keystore, and the autofill mirror does real file and keychain i/o
      // on iOS - and frames are produced throughout, so a watcher told about
      // the file then would ask from the route stack the unlock flow is about
      // to replace. Which is also why this is not published on
      // [openedFilesChanged]: being open and being ready to be asked about are
      // two different things.
      //
      // In a `finally` because the file is registered as open above whether or
      // not either of those succeeded, and a file which is open has to be
      // asked about.
      _reportDuplicateUuids(file, kdbxFile.duplicateUuidsOnOpen);
      if (unfinishedSave != null && _openedFileFor(kdbxFile) != null) {
        _unfinishedSaves[file] = unfinishedSave;
        _unfinishedSavesChanged.add(null);
      }
    }
    return kdbxOpenedFile;
  }

  /// Nothing updates a copy whose vault is not in the app data any more: the user
  /// forgot it, or the app ended before [_replaceAutofillCopies].
  Future<void> _removeUnknownAutofillCopies() async {
    try {
      final manifest = await autofillMirror.readManifest();
      final known = {
        for (final file in (await appDataBloc.load()).previousFiles) ...[
          file.uuid,
        ],
        for (final file in _openedFiles.value.values) ...[
          file.openedFile.uuid,
        ],
      };
      for (final entry in manifest.entries) {
        if (!known.contains(entry.fileUuid) &&
            !await _removeAutofillCopy(
              entry.fileUuid,
              removeKeyOnFailure: true,
            )) {
          await _changeAutofillCopiesToRemove(
            (uuids) => uuids.add(entry.fileUuid),
          );
        }
      }
    } catch (e, stackTrace) {
      _logger.warning('Unable to check the AutoFill copies.', e, stackTrace);
    }
  }

  /// The user chose the file of [opened] again, which gave it another uuid. The
  /// copies under the [old] ones would never be updated again.
  Future<void> _replaceAutofillCopies(
    KdbxOpenedFile opened,
    List<String> old,
  ) async {
    for (final uuid in old) {
      if (_openedFiles.value.values.any(
        (file) => file.openedFile.uuid == uuid,
      )) {
        continue;
      }
      await onAutofillChanged?.call(closed: uuid);
      if (!_hasAutofillMirror) {
        continue;
      }
      // First, so that the extension adds nothing more under this uuid.
      if (!await _removeAutofillCopy(uuid, removeKeyOnFailure: true)) {
        await _changeAutofillCopiesToRemove((uuids) => uuids.add(uuid));
      }
      // The place could have another vault by now.
      await autofillMirror.moveWaitingPasskeys(
        uuid,
        opened.openedFile.uuid,
        onlyFor: opened.kdbxFile,
      );
    }
  }

  /// Saves which were interrupted before they changed the open file, and which
  /// still have to be put to the user.
  ///
  /// Only queued, for the same reason as [_duplicateUuidsPending]. Keeps the
  /// copy itself, as a save can happen before the user is asked.
  final _unfinishedSaves = <FileSource, UnfinishedSave>{};

  /// Copies the user does not want, which the next save of the file removes.
  /// A save must not remove one the user was never asked about.
  final _declinedSaves = <FileSource, RecoveryCopy>{};

  /// Copies whose changes were merged into the open file, which the next save
  /// of it removes. For this instance only: a file which is opened again does
  /// not have the changes if they were not saved.
  final _mergedSaves = Expando<RecoveryCopy>();

  final _unfinishedSavesChanged = StreamController<void>.broadcast();

  Stream<void> get unfinishedSavesChanged => _unfinishedSavesChanged.stream;

  /// Whether the user still has to be asked, see [takeUnfinishedSave].
  bool get hasUnfinishedSaves => _unfinishedSaves.isNotEmpty;

  /// The interrupted save which is newer than the opened [file], which is
  /// intact and was read from [stored].
  Future<UnfinishedSave?> _findUnfinishedSave(
    FileSource source,
    KdbxFile file,
    Uint8List stored,
  ) async {
    if (file.duplicateUuidsOnOpen.isNotEmpty) {
      // They have to be repaired before anything is merged. The copies are
      // still there when the repaired file is opened.
      return null;
    }
    for (final copy in await source.findUnfinishedSaves(stored)) {
      if (ByteUtils.eq(copy.bytes, stored)) {
        continue;
      }
      try {
        final save = await _compareWithCopy(source, file, stored, copy);
        if (save != null) {
          return save;
        }
        // What was opened can come from the cache, and storage can have been
        // damaged since then.
        final current = await source.content(updateCache: false).last;
        if (ByteUtils.eq(current.content, stored)) {
          await source.forgetRecoveryCopy(copy);
        }
      } catch (e, stackTrace) {
        // It can have another master password.
        _logger.warning('Cannot offer the unfinished save.', e, stackTrace);
      }
    }
    return null;
  }

  /// Null if the [copy] has no changes which are missing in the [file]. Throws
  /// if it cannot be read.
  Future<UnfinishedSave?> _compareWithCopy(
    FileSource source,
    KdbxFile file,
    Uint8List stored,
    RecoveryCopy copy,
  ) async {
    final unfinished = await kdbxFormat.read(copy.bytes, file.credentials);
    try {
      if (unfinished.duplicateUuidsOnOpen.isNotEmpty) {
        throw StateError('The copy has duplicate entries.'); // NON-NLS
      }
      // The comparison changes it, so this must not be the open file.
      final base = await kdbxFormat.read(stored, file.credentials);
      try {
        if (!hasChangesMissingIn(base, unfinished)) {
          return null;
        }
        return UnfinishedSave(
          copy,
          // Does the same to another instance of the file as
          // [restoreUnfinishedSave]. It is not always merged by looking for
          // changes.
          changes: _tryToTell(() {
            base.merge(unfinished);
            return KdbxComparison.of(file, base);
          }),
          fileSavedAt: await source.lastSavedAt(),
          lastChangeInFile: _tryToTell(() => lastChangeIn(file)),
        );
      } finally {
        base.dispose();
      }
    } finally {
      unfinished.dispose();
    }
  }

  /// For what is only shown. The changes have to be offered even without it.
  T? _tryToTell<T>(T? Function() find) {
    try {
      return find();
    } catch (e, stackTrace) {
      _logger.warning('Cannot tell the changes.', e, stackTrace);
      return null;
    }
  }

  /// The next save to ask the user about, taken off the queue. Hand it back
  /// with [returnUnfinishedSave] if the question did not reach the user.
  (FileSource, UnfinishedSave)? takeUnfinishedSave() {
    if (_unfinishedSaves.isEmpty) {
      return null;
    }
    final source = _unfinishedSaves.keys.first;
    return (source, _unfinishedSaves.remove(source)!);
  }

  /// Does nothing for a file which was closed since. Opening it finds the copy
  /// again.
  void returnUnfinishedSave(FileSource source, UnfinishedSave save) {
    if (!_isOpen(source)) {
      return;
    }
    _unfinishedSaves[source] = save;
    _unfinishedSavesChanged.add(null);
  }

  /// The user does not want the changes of the [save]. Its copy is still there
  /// until the file is saved, and offered again if it is opened before that.
  void declineUnfinishedSave(FileSource source, UnfinishedSave save) {
    if (_isOpen(source)) {
      _declinedSaves[source] = save.copy;
    }
  }

  /// Merges what the interrupted save was about to store into the open file,
  /// like a version from another device, and saves it.
  ///
  /// If this fails, the copy is still there. The user is asked again, unless
  /// only saving failed: then the open file has the changes, so there is
  /// nothing left to decline.
  Future<void> restoreUnfinishedSave(
    FileSource source,
    UnfinishedSave save,
  ) async {
    final file = fileForFileSource(source)?.kdbxFile;
    if (file == null) {
      throw StateError('The file is not open any more.'); // NON-NLS
    }
    try {
      await _mergeUnfinishedSave(file, save.copy);
    } catch (_) {
      returnUnfinishedSave(source, save);
      rethrow;
    }
    await saveFile(file);
  }

  Future<void> _mergeUnfinishedSave(KdbxFile file, RecoveryCopy copy) async {
    final unfinished = await kdbxFormat.read(copy.bytes, file.credentials);
    try {
      _markSaveAttempted(file);
      await file.saveLock.synchronized(() {
        // Throws if it was closed in the meantime.
        fileForKdbxFile(file);
        _checkPendingForms(file);
        mergeStoredFile(file, unfinished, isCurrent: false);
        _mergedSaves[file] = copy;
        _invalidateEditors(file);
      });
    } finally {
      unfinished.dispose();
    }
  }

  /// File sources which were found to contain several live entries sharing a
  /// uuid, and which still have to be put to the user.
  ///
  /// Only queued here, never asked about from inside the open: unlocking
  /// replaces the whole route stack as soon as the open returns, which would
  /// take an already pushed dialog with it. `DuplicateUuidWatcher` drains this
  /// once there is a route stack which stays.
  final _duplicateUuidsPending = <FileSource>{};

  /// File sources the user has already been asked about, so that a second
  /// [FileContent] from the same source (cache, then remote) does not ask
  /// twice. Cleared when the file is closed, so reopening it asks again.
  final _duplicateUuidsAnswered = <FileSource>{};

  /// Fires whenever something is put on [_duplicateUuidsPending].
  ///
  /// A notifier of its own, rather than letting `DuplicateUuidWatcher` take
  /// `openedFilesChanged` as its cue: a file is registered as open long before
  /// this bloc is ready to have it asked about, and a watcher woken by the
  /// earlier of the two asks from a route which is about to be thrown away.
  final _duplicateUuidsPendingChanged = StreamController<void>.broadcast();

  Stream<void> get duplicateUuidsPendingChanged =>
      _duplicateUuidsPendingChanged.stream;

  // Keep only identifiers for the unaccepted download. A new accepted
  // revision invalidates the report, even if the same vault stays open.
  final _remoteDuplicates = Expando<Set<KdbxUuid>>();

  /// The dialog can concern the download even when the open cache is clean.
  Set<KdbxUuid> duplicateUuidsForRepair(KdbxFile file) {
    final opened = _openedFileFor(file);
    return {
      ...file.findDuplicateUuidObjects().keys,
      if (opened != null) ...{
        ...?_remoteDuplicates[opened._acceptedOrigin],
      },
    };
  }

  // A normal merge skips extra incoming copies. That would lose their
  // contents on the next save. Wait for consent to fold them into history.
  bool _deferDuplicateRepair(KdbxOpenedFile opened, KdbxFile remote) {
    final file = opened.kdbxFile;
    if (file.body.rootGroup.uuid != remote.body.rootGroup.uuid ||
        (remote.duplicateUuidsOnOpen.isEmpty &&
            file.duplicateUuidsOnOpen.isEmpty)) {
      return false;
    }
    _remoteDuplicates[opened._acceptedOrigin] = remote.duplicateUuidsOnOpen;
    final duplicates = duplicateUuidsForRepair(file);
    if (duplicates.isEmpty) {
      return false;
    }
    _needsReconciliation[opened._acceptedOrigin] = true;
    _reportDuplicateUuids(opened.fileSource, duplicates);
    return true;
  }

  /// Notices a file which carries several live entries sharing one uuid, which
  /// no kdbx file should contain (see [KdbxFile.duplicateUuidsOnOpen]). A merge
  /// bug in kdbx up to 2.5.0 produced exactly this, but any program which wrote
  /// the file could have, and we cannot tell which one did. The file is
  /// perfectly usable, but merging it will not work properly until it is
  /// repaired, so the user is offered [repairDuplicateUuidEntries].
  void _reportDuplicateUuids(FileSource file, Set<KdbxUuid> uuids) {
    if (uuids.isEmpty) {
      return;
    }
    _logger.severe(
      '$file contains ${uuids.length} uuid(s) shared by more than one live '
      'entry: ${uuids.join(', ')}',
    );
    if (_duplicateUuidsAnswered.contains(file)) {
      _logger.fine('Already asked about $file, not asking again.');
      return;
    }
    if (_duplicateUuidsPending.add(file)) {
      _duplicateUuidsPendingChanged.add(null);
    }
  }

  /// The next file source to warn the user about, taken off the queue, or
  /// `null` when there is nothing left to ask about.
  ///
  /// Only `DuplicateUuidWatcher` should call this: taking a file source off
  /// the queue counts as having asked, so whoever calls it has to go through
  /// with it - or hand it back with [returnPendingDuplicateUuidReport].
  FileSource? takePendingDuplicateUuidReport() {
    if (_duplicateUuidsPending.isEmpty) {
      return null;
    }
    final fileSource = _duplicateUuidsPending.first;
    _duplicateUuidsPending.remove(fileSource);
    _duplicateUuidsAnswered.add(fileSource);
    return fileSource;
  }

  /// Puts a file source back on the queue, for a question which never reached
  /// the user: a dialog destroyed by navigation rather than answered.
  ///
  /// Taking silence for a "no" is what made this whole area hard to get right,
  /// so the one safe reading of an unanswered dialog is to ask again. Does
  /// nothing for a file which has been closed since, because closing it
  /// cleared both sets already.
  void returnPendingDuplicateUuidReport(FileSource file) {
    if (!_duplicateUuidsAnswered.remove(file)) {
      return;
    }
    _logger.fine('$file was never actually asked about, queueing it again.');
    _duplicateUuidsPending.add(file);
    _duplicateUuidsPendingChanged.add(null);
  }

  /// Folds entries which share a uuid into the newest of them (keeping the
  /// others as history revisions) and saves the file.
  ///
  /// Destructive, and only ever called after the user agreed to it - see
  /// `offerDuplicateUuidRepair`. Returns the repaired uuids, empty if there
  /// was nothing to repair after all.
  ///
  /// Throws [DuplicateUuidRepairNotSavedException] when the entries were
  /// folded together but the file could not be saved, which is not the same
  /// as a failed repair: the database in memory is the repaired one.
  Future<List<KdbxUuid>> repairDuplicateUuidEntries(KdbxFile file) async {
    final opened = fileForKdbxFile(file);
    _checkPendingForms(file);
    if (file.saveLock.locked || (_activeSaves[file] ?? 0) > 0) {
      throw StorageConflictException('Save in progress'); // NON-NLS
    }
    return _markedSave(file, () async {
      final repaired = <KdbxUuid>{};
      try {
        if (_needsReconciliation[opened._acceptedOrigin] == true) {
          // A cache prompt can be answered before the first GET finishes.
          await _reconcileForRepair(opened, repaired);
        } else {
          repaired.addAll(file.mergeDuplicateUuidEntries());
          if (repaired.isNotEmpty) {
            _invalidateEditors(file);
            await _saveFile(file);
          }
        }
      } catch (error, stackTrace) {
        if (repaired.isEmpty) {
          rethrow;
        }
        throw DuplicateUuidRepairNotSavedException(
          repaired.toList(),
          error,
          stackTrace,
        );
      }
      return repaired.toList();
    });
  }

  /// Repair both inputs before merging. Only count a remote repair once
  /// its entries and history have reached the live file.
  Future<void> _reconcileForRepair(
    KdbxOpenedFile opened,
    Set<KdbxUuid> repaired,
  ) async {
    final file = opened.kdbxFile;
    final source = opened.fileSource;
    void checkCurrent() {
      _checkPendingForms(file);
      final current = _openedFileFor(file);
      if (current?.fileSource != source ||
          !identical(current?._acceptedOrigin, opened._acceptedOrigin) ||
          file.saveLock.locked ||
          _activeSaves[file] != 1) {
        throw StorageConflictException('Stale repair'); // NON-NLS
      }
    }

    final origin = await source.content(updateCache: false).last;
    checkCurrent();
    if (origin.source != FileContentSource.origin) {
      throw StorageConflictException('Origin unavailable'); // NON-NLS
    }
    final remote = await _readStored(file, origin.content);
    var passwordChanged = false;
    try {
      checkCurrent();
      if (remote.body.rootGroup.uuid != file.body.rootGroup.uuid ||
          [file, remote].any(
            (vault) => vault
                .findDuplicateUuidObjects()
                .values
                .expand((copies) => copies)
                .any((o) => o is! KdbxEntry),
          )) {
        throw StorageConflictException('Cannot repair database'); // NON-NLS
      }
      final remoteRepairs = remote.mergeDuplicateUuidEntries();
      final exact = !file.isDirty;
      if (exact) {
        // A clean cache must reflect removals even without deletion records.
        final bytes = remoteRepairs.isEmpty
            ? origin.content
            : await remote.save();
        checkCurrent();
        if (file.isDirty) {
          throw StorageConflictException('Edit during repair'); // NON-NLS
        }
        // Both trees must be indexable for in-place refresh. Folding a
        // duplicate in a clean cache is preparation for replacement, not a
        // user edit to merge back into an already repaired origin.
        if (file.mergeDuplicateUuidEntries().isNotEmpty) {
          file.markClean(file.dirtyObjects);
          _invalidateEditors(file);
        }
        final refresh = await file.prepareRefresh(bytes);
        checkCurrent();
        if (refresh.apply() == null) {
          throw StorageConflictException('Stale repair'); // NON-NLS
        }
        if (_hasAutofillMirror && remoteRepairs.isEmpty) {
          _forgetAutofillKey(opened.kdbxFileContent);
          _autofillKeys[bytes] = file.transformedKeyCredentials;
        }
      } else {
        repaired.addAll(file.mergeDuplicateUuidEntries());
        if (remoteRepairs.isEmpty) {
          mergeStoredFile(file, remote);
        } else {
          _mergeRepairedOrigin(file, remote);
        }
      }
      passwordChanged = _adoptStoredCredentials(file, remote);
      repaired.addAll(remoteRepairs);
      if (repaired.isEmpty) {
        // Another device repaired it. Apply the download without writing
        // anything, even if the user has unsaved local edits.
        await _acceptBackgroundChange(source, origin, exact: exact);
        if (passwordChanged) {
          await _passwordChangeConfirmed(source);
        }
        return;
      }
    } finally {
      remote.dispose();
    }
    _invalidateEditors(file);
    // Save against the revision we just reconciled. A failed PUT can be
    // retried without merging the broken revision again.
    _recordAcceptedContent(
      _openedFileFor(file)!,
      origin,
      replacesVaultBytes: false,
      databaseName: file.body.meta.databaseName.get(),
    );
    if (passwordChanged) {
      await _passwordChangeConfirmed(source);
    }
    await _saveFile(file);
  }

  /// kdbx protects locally rescued revisions until their first save, but
  /// prunes incoming history during merge. Defer that pruning for this one
  /// synchronous merge so the only copy of a rescued password reaches disk.
  void _mergeRepairedOrigin(KdbxFile file, KdbxFile remote) {
    final meta = file.body.meta;
    final items = meta.historyMaxItems.get();
    final size = meta.historyMaxSize.get();
    try {
      if (items != null && items >= 0) {
        meta.historyMaxItems.set(-1);
      }
      if (size != null && size >= 0) {
        meta.historyMaxSize.set(-1);
      }
      mergeStoredFile(file, remote);
    } finally {
      if (items != null && items >= 0) {
        meta.historyMaxItems.set(items);
      }
      if (size != null && size >= 0) {
        meta.historyMaxSize.set(size);
      }
    }
  }

  /// Throws a [Kdbx4UpgradeException] if [file] cannot be upgraded right now.
  void checkKdbx4Upgrade(KdbxFile file) => _checkKdbx4Upgrade(file);

  /// [ownSaves] is the number of active saves which belong to the upgrade.
  KdbxOpenedFile _checkKdbx4Upgrade(KdbxFile file, {int ownSaves = 0}) {
    final opened = _openedFileFor(file);
    if (opened == null) {
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.changed);
    }
    if (file.header.version >= KdbxVersion.V4) {
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.alreadyUpgraded);
    }
    if (!opened.fileSource.supportsWrite) {
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.readOnly);
    }
    if (file.saveLock.locked || (_activeSaves[file] ?? 0) > ownSaves) {
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.changed);
    }
    if (file.isDirty || _pendingForms[file]?.isNotEmpty == true) {
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.unsavedChanges);
    }
    if (file.findDuplicateUuidObjects().isNotEmpty) {
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.duplicateEntries);
    }
    return opened;
  }

  /// Loads the current file from where it is stored, so that a copy can be
  /// made of exactly that file before [upgradeToKdbx4].
  ///
  /// A newer version in storage replaces the open one. There are no unsaved
  /// changes which could get lost.
  Future<Kdbx4UpgradePlan> prepareKdbx4Upgrade(KdbxFile file) async {
    final opened = _checkKdbx4Upgrade(file);
    KdbxOpenedFile checkCurrent() {
      final current = _checkKdbx4Upgrade(file);
      if (current.fileSource != opened.fileSource ||
          !identical(current._acceptedOrigin, opened._acceptedOrigin)) {
        throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.changed);
      }
      return current;
    }

    final origin = await _loadForKdbx4Upgrade(opened.fileSource);
    if (!ByteUtils.eq(origin.content, opened._acceptedOrigin.content)) {
      // If it cannot replace the open one, the next save has to merge it.
      _needsReconciliation[opened._acceptedOrigin] = true;
    }
    final current = checkCurrent();
    if (ByteUtils.eq(origin.content, current._acceptedOrigin.content) &&
        ByteUtils.eq(origin.content, current.kdbxFileContent.content)) {
      // The same bytes can have a new revision.
      _recordAcceptedContent(current, origin, replacesVaultBytes: false);
      return Kdbx4UpgradePlan(file: file, original: origin);
    }
    final bool replaced;
    try {
      replaced = await _replaceWithOrigin(current, origin, () {
        checkCurrent();
        return true;
      });
    } on Kdbx4UpgradeException {
      rethrow;
    } catch (error, stackTrace) {
      // The message can contain a part of the decrypted file.
      _logger.severe(
        'Unable to open the current file. ${error.runtimeType}',
        null,
        stackTrace,
      );
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.unavailable);
    }
    if (!replaced) {
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.changed);
    }
    // Another device can have upgraded it.
    _checkKdbx4Upgrade(file);
    return Kdbx4UpgradePlan(file: file, original: origin);
  }

  Future<FileContent> _loadForKdbx4Upgrade(FileSource source) async {
    try {
      final origin = await source.content(updateCache: false).last;
      if (origin.source == FileContentSource.origin) {
        return origin;
      }
    } catch (error, stackTrace) {
      _logger.warning('Unable to load the current file.', error, stackTrace);
    }
    throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.unavailable);
  }

  /// Converts a second instance of the database, compares it with the original
  /// and only then saves it. Returns the number of entries it contains.
  ///
  /// Throws a [Kdbx4UpgradeException] if it was not saved. The open database
  /// is not touched before storage has acknowledged the new file, so it is
  /// then still the old one.
  Future<int> upgradeToKdbx4(Kdbx4UpgradePlan plan) async {
    _checkKdbx4Upgrade(plan.file);
    return _markedSave(plan.file, () => _upgradeToKdbx4(plan));
  }

  Future<int> _upgradeToKdbx4(Kdbx4UpgradePlan plan) async {
    final file = plan.file;
    KdbxOpenedFile checkCurrent() {
      final opened = _checkKdbx4Upgrade(file, ownSaves: 1);
      if (!identical(opened._acceptedOrigin, plan.original)) {
        throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.changed);
      }
      return opened;
    }

    final source = checkCurrent().fileSource;
    // Saving the copy can take a while, and not every storage notices by
    // itself that it is about to overwrite a newer file.
    final origin = await _loadForKdbx4Upgrade(source);
    if (!ByteUtils.eq(origin.content, plan.originalBytes)) {
      _needsReconciliation[plan.original] = true;
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.changed);
    }
    checkCurrent();
    final converted = await convertToKdbx4(
      kdbxFormat,
      plan.originalBytes,
      file.credentials,
    );
    checkCurrent();
    // Decrypt what will replace the open database now, because nothing may
    // fail any more once the file is written.
    final KdbxRefresh refresh;
    try {
      refresh = await file.prepareRefresh(converted.bytes);
    } catch (error, stackTrace) {
      checkCurrent();
      _logger.severe(
        'Unable to open the upgraded file. ${error.runtimeType}',
        null,
        stackTrace,
      );
      throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.checkFailed);
    }
    checkCurrent();

    final elapsed = Stopwatch()..start();
    final saved = await file.saveLock.synchronized(() async {
      final FileContent saved;
      try {
        if (await source.wasReplaced(origin)) {
          throw StorageConflictException('Origin was replaced'); // NON-NLS
        }
        saved = await source.contentWrite(
          converted.bytes,
          metadata: origin.metadata,
          useCachedMetadata: false,
        );
      } on StorageConflictException {
        throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.changed);
      } catch (_) {
        // The file source has logged the error. Storage can have the upgraded
        // file anyway, so the next save has to look at it first.
        _needsReconciliation[plan.original] = true;
        _unconfirmedUpgrades[file] = (_unconfirmedUpgrades[file] ?? 0) + 1;
        throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.notSaved);
      }
      // A save can be waiting for this lock, with an edit made during the
      // write. It must not turn the stored file into KDBX 3 again.
      continueAsKdbx4(file);
      final current = _openedFileFor(file);
      if (current != null) {
        _recordAcceptedContent(current, saved);
      }
      return saved;
    });
    elapsed.stop();

    // It can have been closed or locked during the write.
    if (_openedFileFor(file) != null) {
      await _openUpgradedFile(file, refresh, source, saved);
    }
    analytics.events.trackSave();
    analytics.trackTiming('saveFile', elapsed.elapsedMilliseconds);
    return converted.entryCount;
  }

  /// Replaces the open database after its upgraded file [saved] was written.
  Future<void> _openUpgradedFile(
    KdbxFile file,
    KdbxRefresh refresh,
    FileSource source,
    FileContent saved,
  ) async {
    var replaced = false;
    try {
      replaced = refresh.apply() != null;
    } catch (error, stackTrace) {
      _logger.severe(
        'Unable to show the upgraded file. ${error.runtimeType}',
        null,
        stackTrace,
      );
    }
    if (!replaced) {
      // Edited during the write. The next save adds the edit to the new file,
      // see [continueAsKdbx4].
      return;
    }
    if (_hasAutofillMirror) {
      _autofillKeys[saved.content] = file.transformedKeyCredentials;
    }
    try {
      await _acceptBackgroundChange(source, saved, exact: true);
    } catch (error, stackTrace) {
      // The file is upgraded and saved. This must not look like a failure.
      _logger.severe(
        'Unable to update the app after the upgrade. ${error.runtimeType}',
        null,
        stackTrace,
      );
    }
  }

  /// Refreshes this database's copy in the app group container.
  ///
  /// [bytes] must be the content that was actually read from or written to the
  /// file source. Re-serializing here would rotate the kdf salt again and
  /// strand the key we are about to cache.
  ///
  /// Never rethrows: autofill is a convenience, and failing to mirror must not
  /// fail the open or the save that triggered it.
  Future<void> _syncAutofillMirror(
    KdbxOpenedFile file,
    Uint8List bytes,
  ) async {
    final current = _openedFileFor(file.kdbxFile);
    if (current == null ||
        current.fileSource != file.fileSource ||
        !identical(current.kdbxFileContent.content, bytes) ||
        !current.openedFile.autofillEnabledOrDefault) {
      return;
    }
    await _mirrorFile(
      current.openedFile,
      bytes,
      canTakePasskeys: current.canTakePasskeys,
    );
    await _publishAutofillIdentities();
  }

  /// Writes the copy and the cached key, without asking whether it should.
  ///
  /// Never fatal: a publication failure leaves the prior revision available.
  Future<void> _mirrorFile(
    OpenedFile openedFile,
    Uint8List bytes, {
    required bool canTakePasskeys,
  }) async {
    if (_autofillRevocations.containsKey(openedFile.uuid) ||
        _hiddenVaults.contains(openedFile.uuid)) {
      return;
    }
    // Wanted again, however it came to be: a retry after the vault is locked
    // must not take for a leftover what AutoFill was switched on for, or what
    // a Save As brought back under this UUID.
    //
    // Awaited only after the write is queued. A close which begins in between
    // the check above and the write would otherwise queue its removal first,
    // and the vault would be published after it was closed.
    final wanted = _changeAutofillCopiesToRemove(
      (uuids) => uuids.remove(openedFile.uuid),
    );
    var mirrored = false;
    try {
      mirrored = await autofillMirror.syncFile(
        fileUuid: openedFile.uuid,
        name: openedFile.name,
        credentials: _autofillKeys[bytes],
        bytes: bytes,
        canTakePasskeys: canTakePasskeys,
      );
    } catch (e, stackTrace) {
      _logger.warning('Unable to update the autofill mirror.', e, stackTrace);
    }
    await wanted;
    if (!mirrored && macAutofill != null && _macAutofillOn != true) {
      // Not turned on, which is no failure.
      return;
    }
    analytics.events.trackAutofillMirror(success: mirrored);
  }

  /// Advertises every entry of every enabled vault to iOS.
  ///
  /// Republished as a whole set rather than incrementally, because this is the
  /// only place that knows which vaults are currently enabled — and an entry
  /// that was deleted, or a vault that was switched off, has to stop being
  /// offered. Cheap: names and usernames only, no decryption beyond what is
  /// already in memory.
  ///
  /// The entries of a locked vault are not known here. Its copy still fills, so
  /// what was published for it stays.
  ///
  /// Only what the mirror actually holds is advertised. Being enabled and open
  /// is not enough — mirroring can fail, quietly and by design, and a
  /// suggestion for a vault the extension has no copy of goes nowhere when the
  /// user taps it. The manifest is the extension's own view, so intersecting
  /// with it is what keeps the two stores from disagreeing.
  ///
  /// Never throws, and the catch is here rather than at the four call sites
  /// because all four are in the middle of something the user asked for: an
  /// open, a save, the autofill toggle, a close. [AutofillMirror.readManifest]
  /// reaches the filesystem before its own try, which is how opening a
  /// database on the web came to fail until #432 — and on iOS a container that
  /// cannot be reached throws `FileSystemException` just the same.
  /// [AutofillIdentities.publish] catches only `PlatformException`, so a
  /// missing plugin would get through it as well.
  ///
  /// [closed] is the uuid of a vault which was just closed.
  Future<void> _publishAutofillIdentities({String? closed}) async {
    try {
      await onAutofillChanged?.call(closed: closed);
      await _identities.synchronized(_publishIdentities);
    } catch (e, stackTrace) {
      _logger.warning(
        'Unable to refresh the autofill suggestions.',
        e,
        stackTrace,
      );
    }
  }

  Future<void> _publishIdentities() async {
    final mirrored = (await autofillMirror.readManifest()).entries
        .map((e) => e.fileUuid)
        .toSet();
    final enabled = <String, KdbxFile>{
      for (final file in _openedFiles.value.values)
        if (file.openedFile.autofillEnabledOrDefault &&
            mirrored.contains(file.openedFile.uuid)) ...{
          file.openedFile.uuid: file.kdbxFile,
        },
    };
    final waiting = {
      for (final uuid in enabled.keys) ...{
        uuid: [
          for (final passkey in await autofillMirror.waitingPasskeys(
            uuid,
          )) ...[
            passkey.entry,
          ],
        ],
      },
    };
    Set<String> closed() => mirrored.difference({
      for (final file in _openedFiles.value.values) ...{
        file.openedFile.uuid,
      },
    });
    final wanted = closed().isEmpty
        ? const <String>{}
        : await _wantedAutofillCopies();
    // Last, as one can have been hidden or locked since the manifest was read.
    final notOpen = closed();
    enabled.removeWhere(
      (uuid, _) => _hiddenVaults.contains(uuid) || notOpen.contains(uuid),
    );
    final locked = {
      for (final uuid in notOpen.intersection(wanted)) ...{
        if (!_hiddenVaults.contains(uuid) &&
            !_autofillRevocations.containsKey(uuid)) ...{
          uuid,
        },
      },
    };
    await autofillIdentities.publish(
      enabled,
      waiting: waiting,
      keep: locked,
    );
  }

  /// The uuids of the vaults in the list which AutoFill may offer. A copy alone
  /// does not say that, because removing it can have failed.
  Future<Set<String>> _wantedAutofillCopies() async {
    final data = await appDataBloc.load();
    final leftovers = await _autofillCopiesToRemove;
    return {
      for (final file in data.previousFiles) ...{
        if (file.autofillEnabledOrDefault &&
            !leftovers.contains(file.uuid)) ...{
          file.uuid,
        },
      },
    };
  }

  /// Records the origin snapshot the open vault can safely save against.
  ///
  /// Speculative downloads can update a source's memory cache while the user
  /// is still editing an older revision. Saves use this accepted snapshot.
  KdbxOpenedFile _recordAcceptedContent(
    KdbxOpenedFile openedFile,
    FileContent content, {
    bool replacesVaultBytes = true,
    String? databaseName,
  }) {
    _forgetOfflineCopy(openedFile.fileSource);
    final updated = KdbxOpenedFile(
      fileSource: openedFile.fileSource,
      openedFile:
          databaseName == null || databaseName == openedFile.openedFile.name
          ? openedFile.openedFile
          : openedFile.openedFile.rebuild((b) => b.name = databaseName),
      kdbxFile: openedFile.kdbxFile,
      kdbxFileContent: replacesVaultBytes
          ? content
          : openedFile.kdbxFileContent,
      acceptedOrigin: content,
    );
    _openedFiles.add(
      OpenedKdbxFiles({
        ..._openedFiles.value._files,
        updated.fileSource: updated,
      }),
    );
    return updated;
  }

  /// Refreshes the mirrored vault and its key after a save rotates the KDF salt.
  Future<void> _syncAutofillMirrorAfterSave(
    KdbxFile file,
    Uint8List bytes,
  ) async {
    final openedFile = _openedFileFor(file);
    if (openedFile != null) {
      await _syncAutofillMirror(openedFile, bytes);
    }
  }

  Color? _defaultNextColor() {
    for (final color in AuthPassTheme.defaultColorOrder) {
      if (!openedFiles.values.any(
        (file) => file.openedFile.colorCode == color.toARGB32(),
      )) {
        return color;
      }
    }
    return null;
  }

  /// Replace the store using only approved open vaults and the one
  /// currently being enrolled. Leave the prior record intact on cancel.
  Future<void> _updateQuickUnlockStore({
    FileSource? ifRequiredFor,
    FileSource? include,
  }) async {
    if (ifRequiredFor != null) {
      if (!_openedFilesQuickUnlock.contains(ifRequiredFor)) {
        return;
      }
    }
    final openedFiles = _openedFiles.value;
    final credentials = <FileSource, Credentials>{
      for (final entry in openedFiles.entries) ...{
        if (entry.key == include ||
            _openedFilesQuickUnlock.contains(entry.key)) ...{
          entry.key: entry.value.kdbxFile.credentials,
        },
      },
    };
    await quickUnlockStorage.updateQuickUnlockFile(credentials);
    _storedQuickUnlockIds
      ..clear()
      ..addAll(credentials.keys.map((source) => source.uuid));
  }

  /// Stores the password of the open vault [source] for quick unlock. Returns
  /// whether that worked. The [delegate] tells the user if it did not.
  Future<bool> enableQuickUnlock(FileSource source) async {
    final file = _openedFiles.value[source]?.kdbxFile;
    return file != null && await _addToQuickUnlock(source, file, _unlockEpoch);
  }

  Future<bool> _addToQuickUnlock(
    FileSource source,
    KdbxFile file,
    int epoch,
  ) async {
    // A later save must not enroll a vault whose prompt was canceled.
    try {
      await _updateQuickUnlockStore(include: source);
      if (_openedFileFor(file) == null) {
        return false;
      }
      _openedFilesQuickUnlock.add(source);
      return true;
    } on Exception catch (e, stackTrace) {
      // The vault is open already. A keystore which cannot store the
      // password must not lock the user out of it.
      _quickUnlockNotSaved(
        e,
        stackTrace,
        notify: epoch == _unlockEpoch && _openedFileFor(file) != null,
        onCanceled: () => delegate?.quickUnlockSetupCanceled(),
      );
      return false;
    }
  }

  /// Quick unlock is a shortcut into a vault which has already been opened,
  /// saved or moved, so failing to store it never fails that operation.
  void _quickUnlockNotSaved(
    Exception error,
    StackTrace stackTrace, {
    bool notify = true,
    void Function()? onCanceled,
  }) {
    if (error is AuthException &&
        error.code == AuthExceptionCode.userCanceled) {
      _logger.info('User canceled saving quick unlock.');
      if (notify) {
        onCanceled?.call();
      }
      return;
    }
    _logger.severe('Unable to save quick unlock.', error, stackTrace);
    if (notify) {
      delegate?.quickUnlockSetupFailed();
    }
  }

  /// The stored record still names the file a vault was moved away from. Quick
  /// unlock would open that old copy on the next start, and the user would edit
  /// the wrong file. Taking out one vault needs the write which just failed, so
  /// the whole record goes. The next enrollment stores the other open vaults
  /// again.
  Future<void> _forgetQuickUnlockAfterMove() async {
    try {
      await quickUnlockStorage.updateQuickUnlockFile({});
      _storedQuickUnlockIds.clear();
    } on Exception catch (e, stackTrace) {
      _logger.severe('Unable to remove quick unlock.', e, stackTrace);
    }
  }

  bool _isOpen(FileSource file) => _openedFiles.value.containsKey(file);

  /// Vaults which are open with their copy for reading offline, because the
  /// user has to choose them in their storage first. That needs an explanation.
  /// For a missing sign-in, [offlineCopies] is enough.
  ///
  /// Only queued, for the same reason as [_duplicateUuidsPending].
  final _accessRequired = <FileSourceCloudStorage>{};

  final _accessRequiredChanged = StreamController<void>.broadcast();

  Stream<void> get accessRequiredChanged => _accessRequiredChanged.stream;

  /// Has the user asked for access to [source], see [takeAccessRequired].
  void requireAccess(FileSourceCloudStorage source) {
    _accessRequired.add(source);
    _accessRequiredChanged.add(null);
  }

  /// The next open vault to ask the user about, which is then forgotten here.
  FileSourceCloudStorage? takeAccessRequired() {
    while (_accessRequired.isNotEmpty) {
      final source = _accessRequired.first;
      _accessRequired.remove(source);
      if (_isOpen(source)) {
        return source;
      }
    }
    return null;
  }

  /// Asks to choose [source], if its storage works like that.
  void _requireChoice(FileSource source) {
    if (source is FileSourceCloudStorage &&
        source.provider is CloudStorageFileChooser) {
      requireAccess(source);
    }
  }

  /// Vaults which are open with their copy for reading offline, because the
  /// current version couldn't be loaded.
  final offlineCopies = ValueNotifier<Map<FileSourceCloudStorage, OfflineCopy>>(
    const {},
  );

  void _forgetOfflineCopy(FileSource source) {
    if (offlineCopies.value.containsKey(source)) {
      offlineCopies.value = {...offlineCopies.value}..remove(source);
    }
  }

  /// Notes that the current version of the open [source] couldn't be loaded.
  Future<void> addOfflineCopy(FileSource source, OfflineReason reason) =>
      _addOfflineCopy(
        source,
        _openedFiles.value[source]?._acceptedOrigin,
        reason,
      );

  /// [accepted] is what was open when loading started.
  Future<void> _addOfflineCopy(
    FileSource source,
    FileContent? accepted,
    OfflineReason reason, {
    bool needsUser = false,
  }) async {
    if (source is! FileSourceCloudStorage) {
      return;
    }
    final savedAt = await source.copySavedAt();
    // A save can have reached the storage meanwhile.
    final current = _openedFiles.value[source]?._acceptedOrigin;
    if (current != null && identical(current, accepted)) {
      offlineCopies.value = {
        ...offlineCopies.value,
        source: OfflineCopy(
          savedAt: savedAt,
          reason: reason,
          signInMarker: source.provider.signInMarker,
          needsUser: needsUser,
        ),
      };
    }
  }

  void _setOfflineReason(
    FileSourceCloudStorage source,
    OfflineReason reason, {
    bool needsUser = false,
  }) {
    final copy = offlineCopies.value[source];
    final signInMarker = source.provider.signInMarker;
    if (copy != null &&
        (copy.reason != reason ||
            copy.needsUser != needsUser ||
            !identical(copy.signInMarker, signInMarker))) {
      offlineCopies.value = {
        ...offlineCopies.value,
        source: OfflineCopy(
          savedAt: copy.savedAt,
          reason: reason,
          signInMarker: signInMarker,
          needsUser: needsUser,
        ),
      };
    }
  }

  Future<OfflineLoadResult>? _offlineCopiesLoading;

  /// Whether [_offlineCopiesLoading] includes those with
  /// [OfflineCopy.needsUser].
  bool _isLoadingAllOfflineCopies = false;

  /// Loads the current version of all [offlineCopies]. Those which could not be
  /// loaded stay in there. Changes made meanwhile are kept, but not saved.
  ///
  /// Leaves out what waits for the user, except in the storage [regained],
  /// which the user just gave access to.
  ///
  /// Without [all], leaves out those with [OfflineCopy.needsUser].
  ///
  /// Throws if something else is wrong than what [OfflineReason] has.
  Future<OfflineLoadResult> loadOfflineCopies({
    CloudStorageProvider? regained,
    bool all = true,
  }) async {
    while ((regained != null || (all && !_isLoadingAllOfflineCopies)) &&
        _offlineCopiesLoading != null) {
      // Has possibly left out those which can be loaded now.
      try {
        await _offlineCopiesLoading;
      } catch (_) {
        // Whoever started that gets the error.
      }
    }
    if (_offlineCopiesLoading == null) {
      _isLoadingAllOfflineCopies = all;
    }
    return await (_offlineCopiesLoading ??= _loadOfflineCopies(
      regained,
      all: all,
    ).whenComplete(() => _offlineCopiesLoading = null));
  }

  /// Whether asking the storage again makes sense without the user.
  static bool _canLoadAgain(FileSourceCloudStorage source, OfflineCopy copy) =>
      !copy.reason.needsSignIn ||
      // Somebody can have signed in since, for example to save another vault.
      (source.provider.isAuthenticated &&
          !identical(source.provider.signInMarker, copy.signInMarker) &&
          source.provider is! CloudStorageFileChooser);

  Future<OfflineLoadResult> _loadOfflineCopies(
    CloudStorageProvider? regained, {
    required bool all,
  }) async {
    var result = OfflineLoadResult.done;
    (Object, StackTrace)? failed;
    for (final MapEntry(key: source, value: copy)
        in offlineCopies.value.entries.toList()) {
      if ((!_canLoadAgain(source, copy) || (copy.needsUser && !all)) &&
          !identical(source.provider, regained)) {
        continue;
      }
      final opened = _openedFiles.value[source];
      if (opened == null) {
        _forgetOfflineCopy(source);
        continue;
      }
      // Somebody can lock AuthPass meanwhile, and open the copy again.
      bool isOpen() =>
          identical(_openedFiles.value[source]?.kdbxFile, opened.kdbxFile);
      try {
        final loaded = await _loadOfflineCopy(source, opened);
        if (!isOpen()) {
          continue;
        }
        if (loaded == OfflineLoadResult.done) {
          _forgetOfflineCopy(source);
          continue;
        }
        _setOfflineReason(
          source,
          // The user did their part, so AuthPass tries again by itself.
          copy.reason.needsSignIn ? OfflineReason.notLoaded : copy.reason,
          needsUser: loaded == OfflineLoadResult.needsRepair,
        );
        if (result == OfflineLoadResult.done) {
          result = loaded;
        }
      } catch (e, stackTrace) {
        if (OfflineReason.of(e) case final reason?) {
          _logger.fine('$source is still a copy. ($reason)');
          if (!isOpen()) {
            continue;
          }
          _setOfflineReason(
            source,
            reason,
            needsUser: reason == OfflineReason.moved,
          );
          switch (reason) {
            case OfflineReason.noConnection:
              result = OfflineLoadResult.offline;
            case OfflineReason.serverTrouble:
              if (result != OfflineLoadResult.offline) {
                result = OfflineLoadResult.serverTrouble;
              }
            case OfflineReason.otherAccount || OfflineReason.moved:
              // The notice explains it.
              break;
            case OfflineReason.noAccess:
              if (copy.reason != reason) {
                _requireChoice(source);
              }
            case OfflineReason.notLoaded:
              throw StateError('$reason comes from no error.');
          }
          continue;
        }
        // This can be the page for signing in to a wireless network.
        _logger.warning('Unable to load $source again.', e, stackTrace);
        if (isOpen()) {
          _setOfflineReason(
            source,
            copy.reason == OfflineReason.noConnection
                ? OfflineReason.noConnection
                : OfflineReason.notLoaded,
            needsUser: e is KdbxInvalidKeyException,
          );
          failed ??= (e, stackTrace);
        }
      }
    }
    if (failed case (final error, final stackTrace)?) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    return result;
  }

  Future<OfflineLoadResult> _loadOfflineCopy(
    FileSourceCloudStorage source,
    KdbxOpenedFile opened,
  ) async {
    final file = opened.kdbxFile;
    bool isBusy() =>
        _pendingForms[file]?.isNotEmpty == true || file.saveLock.locked;
    if (isBusy()) {
      return OfflineLoadResult.editing;
    }
    if (await _mustFollow(source)) {
      return await _follow(source);
    }
    if (!file.isDirty && !_saveAttempted.contains(file)) {
      // Merging would leave something to save, although nobody changed it.
      if (await _refreshOfflineCopy(source, opened)) {
        return OfflineLoadResult.done;
      }
      if (!identical(_openedFiles.value[source]?.kdbxFile, file)) {
        // Somebody closed it meanwhile.
        return OfflineLoadResult.done;
      }
      if (isBusy()) {
        return OfflineLoadResult.editing;
      }
    }
    try {
      return await reload(opened).last == ReloadStatus.error
          ? OfflineLoadResult.needsRepair
          : OfflineLoadResult.done;
    } on StorageConflictException {
      // Somebody started to edit an entry meanwhile.
      return OfflineLoadResult.editing;
    }
  }

  /// Whether the server of [source] has another address, and the vault still has
  /// to be found there or to be merged with what is there.
  static Future<bool> _mustFollow(FileSourceCloudStorage source) async =>
      source.hasNewPlace || await source.findNewPlace() != null;

  /// Call this after the server of [provider] got another address. Looks for the
  /// open vaults at their new places. Those which aren't there stay open with
  /// what this device has of them, see [offlineCopies]. Never throws.
  ///
  /// A vault which isn't open does the same the next time somebody opens it.
  Future<void> followMovedVaults(CloudStorageProvider provider) async {
    for (final opened in _openedFiles.value.values.toList()) {
      final source = opened.fileSource;
      if (source is FileSourceCloudStorage &&
          identical(source.provider, provider)) {
        await _followOrKeepCopy(
          source,
          _openedFiles.value[source]?._acceptedOrigin,
        );
      }
    }
  }

  /// [accepted] is what was open when loading started.
  Future<void> _followOrKeepCopy(
    FileSourceCloudStorage source,
    FileContent? accepted,
  ) async {
    var reason = OfflineReason.notLoaded;
    var needsUser = false;
    try {
      if (!await _mustFollow(source)) {
        return;
      }
      switch (await _follow(source)) {
        case OfflineLoadResult.done:
          return;
        case final result:
          needsUser = result == OfflineLoadResult.needsRepair;
      }
    } catch (e) {
      // Only the type, as the message can have the location of the file.
      _logger.info('Unable to follow $source. ${e.runtimeType}');
      reason = OfflineReason.of(e) ?? reason;
      needsUser = reason == OfflineReason.moved;
    }
    await _addOfflineCopy(source, accepted, reason, needsUser: needsUser);
  }

  /// One after the other for each vault, as a save can need it meanwhile.
  final _following = <FileSourceCloudStorage, Future<OfflineLoadResult>>{};

  /// Looks for the open vault from [source] at the new address of its server,
  /// and takes over what is there. Throws a [StorageMovedException] if there is
  /// no such vault, or nobody can tell. Everything is as before then.
  Future<OfflineLoadResult> _follow(FileSourceCloudStorage source) =>
      _following[source] ??= _lookAtNewPlace(source).whenComplete(() {
        // Without returning it, as this would wait for itself.
        unawaited(_following.remove(source));
      });

  Future<OfflineLoadResult> _lookAtNewPlace(
    FileSourceCloudStorage source,
  ) async {
    final place = await source.findNewPlace() ?? source.fileInfo;
    final origin = await source.loadFrom(place);
    final opened = _openedFiles.value[source];
    if (opened == null) {
      return OfflineLoadResult.done;
    }
    final file = opened.kdbxFile;
    final KdbxFile stored;
    // A save can be changing the master password.
    while (file.saveLock.locked) {
      await file.saveLock.synchronized(() {});
    }
    try {
      stored = await _readStored(file, origin.content);
    } on NotEnoughMemoryException {
      // Then nobody knows which vault it is.
      rethrow;
    } catch (e) {
      // Not a vault, or one with another master password.
      _logger.info('Nobody knows what is at the new place. (${e.runtimeType})');
      throw StorageMovedException(source);
    }
    final bool isNewer;
    final bool hasOtherPassword;
    final KdbxOpenedFile current;
    try {
      if (stored.body.rootGroup.uuid != file.body.rootGroup.uuid) {
        _logger.info('There is another vault at the new place.');
        throw StorageMovedException(source);
      }
      // A save to the old server can still be running. What it stored there is
      // missing here, and its answer has a version of the old server.
      final latest = await file.saveLock.synchronized(() {
        final latest = _openedFiles.value[source];
        if (latest == null || !identical(latest.kdbxFile, file)) {
          return null;
        }
        // Its version means nothing on this server. So each save which waits,
        // and the next one, has to merge, whatever happens to the rest of this.
        _needsReconciliation[latest._acceptedOrigin] = true;
        source.moveTo(place);
        return latest;
      });
      if (latest == null) {
        return OfflineLoadResult.done;
      }
      current = latest;
      hasOtherPassword = !identical(stored.credentials, file.credentials);
      // Somebody can have copied an older version to the new server.
      isNewer = _hasMore(stored, file);
    } finally {
      stored.dispose();
    }
    final accepted = current._acceptedOrigin;

    if (!isNewer &&
        !hasOtherPassword &&
        !file.isDirty &&
        !ByteUtils.eq(accepted.content, origin.content) &&
        await _refreshFromOrigin(source, current, origin) != null) {
      await _placeFollowed(source, origin);
      return OfflineLoadResult.done;
    }
    final latest = _openedFiles.value[source];
    if (latest == null || !identical(latest.kdbxFile, file)) {
      return OfflineLoadResult.done;
    }
    final ReloadStatus status;
    try {
      status = await reload(
        latest,
        downloaded: (accepted: accepted, origin: origin),
      ).last;
    } on StorageConflictException {
      // Somebody started to edit an entry meanwhile.
      return OfflineLoadResult.editing;
    }
    if (status == ReloadStatus.error) {
      return OfflineLoadResult.needsRepair;
    }
    if (!identical(_openedFiles.value[source]?._acceptedOrigin, origin)) {
      // A save was faster.
      return OfflineLoadResult.done;
    }
    if (isNewer && !file.hasChangesToSave) {
      // Nobody changed it here, but only this device has it.
      file.body.meta.modify(() {});
    }
    await _placeFollowed(source, origin);
    return OfflineLoadResult.done;
  }

  static bool _hasMore(KdbxFile stored, KdbxFile file) {
    try {
      return hasChangesMissingIn(stored, file);
    } on KdbxMergeException {
      // Merging finds out what has to be repaired.
      return true;
    }
  }

  /// [stored] is at the new place of [source], and open. What isn't there yet
  /// must be found again after a start, so the old place stays until a save.
  Future<void> _placeFollowed(
    FileSourceCloudStorage source,
    FileContent stored,
  ) async {
    final opened = _openedFiles.value[source];
    if (opened == null || opened.kdbxFile.hasChangesToSave) {
      return;
    }
    if (identical(opened._acceptedOrigin, stored)) {
      await source.keepCopyOfNewPlace(stored);
    }
    await _storePlace(source);
  }

  Future<void> _storePlace(FileSourceCloudStorage source) async {
    if (source.hasEarlierCopy) {
      // It is found again after the next start.
      return;
    }
    try {
      await appDataBloc.storePlace(source);
      source.placeStored();
      if (_openedFiles.value[source] case final opened?) {
        _openedFiles.add(
          OpenedKdbxFiles({
            ..._openedFiles.value._files,
            opened.fileSource: KdbxOpenedFile(
              fileSource: opened.fileSource,
              openedFile: opened.openedFile.rebuild(
                (b) => b.sourcePath = OpenedFile.cloudSourcePath(source),
              ),
              kdbxFile: opened.kdbxFile,
              kdbxFileContent: opened.kdbxFileContent,
              acceptedOrigin: opened._acceptedOrigin,
            ),
          }),
        );
      }
    } catch (e) {
      // It is found again after the next start.
      _logger.warning('Unable to store a place. (${e.runtimeType})');
    }
  }

  /// Loads the current version like opening the vault with a connection does.
  /// Returns false if that is only possible by merging.
  Future<bool> _refreshOfflineCopy(
    FileSourceCloudStorage source,
    KdbxOpenedFile opened,
  ) async {
    final content = await source.content().last;
    final current = _openedFiles.value[source];
    if (current == null || !_isCurrentLoad(source, opened)) {
      return false;
    }
    if (ByteUtils.eq(current._acceptedOrigin.content, content.content)) {
      _recordAcceptedContent(current, content, replacesVaultBytes: false);
      return true;
    }
    return await _refreshFromOrigin(source, current, content) != null;
  }

  /// See [holdChangesWhile].
  final _changeHolds = <bool Function()>[];

  /// Keeps [loadChange] away from all vaults as long as [isBusy] returns true.
  /// Call the result to end that.
  VoidCallback holdChangesWhile(bool Function() isBusy) {
    _changeHolds.add(isBusy);
    return () => _changeHolds.remove(isBusy);
  }

  /// For each accepted content, the stored version which doesn't have to be
  /// loaded again: it was the same, or nobody could read it.
  final _settledVersions = Expando<String>();

  /// The [CloudStorageProvider.signInMarker] which the storage of a vault
  /// refused. Asking again and again with a wrong password can lock an account.
  final _refusedSignIns = Expando<(Object?,)>();

  /// Completes once [loadChange] is done with what it has downloaded. A save
  /// which starts meanwhile has to wait, or it would notice in the middle that
  /// the stored version is another one than when it started.
  final _changesApplied = Expando<Completer<void>>();

  bool _mustWaitWithChange(KdbxFile file) =>
      _pendingForms[file]?.isNotEmpty == true ||
      file.saveLock.locked ||
      (_activeSaves[file] ?? 0) > 0 ||
      (_activeDownloads[file] ?? 0) > 0 ||
      _moves[file] != null ||
      _changeHolds.any((isBusy) => isBusy());

  /// Looks whether the open vault from [source] was changed elsewhere, for
  /// example on another device, and loads the new version then. Changes which
  /// were not saved yet are merged and stay unsaved.
  ///
  /// Only downloads the vault if its version differs, as far as the storage
  /// tells. Never throws, as nobody asked for this. The next save still finds
  /// out whatever this doesn't.
  Future<LoadedChange> loadChange(FileSource source) async {
    final opened = _openedFiles.value[source];
    if (opened == null ||
        source.changeCheck == ChangeCheck.none ||
        // These are loaded by [loadOfflineCopies].
        offlineCopies.value.containsKey(source) ||
        // Something has to be repaired or saved first.
        opened.kdbxFile.duplicateUuidsOnOpen.isNotEmpty ||
        _possibleCredentials[opened.kdbxFile] != null) {
      return LoadedChange.none;
    }
    if (_mustWaitWithChange(opened.kdbxFile)) {
      return LoadedChange.waiting;
    }
    final signIn = source is FileSourceCloudStorage
        ? source.provider.signInMarker
        : null;
    if (_refusedSignIns[source] case (final refused,)?
        when identical(refused, signIn)) {
      return LoadedChange.unavailable;
    }
    _refusedSignIns[source] = null;

    final accepted = opened._acceptedOrigin;
    final String version;
    final FileContent origin;
    try {
      String? stored;
      if (source.changeCheck == ChangeCheck.version) {
        stored = await source.loadVersion();
        if (stored == null || _isSettled(source, accepted, stored)) {
          return LoadedChange.none;
        }
      }
      origin = await source.loadOrigin().timeout(_changeTimeout);
      version = stored ?? _digest(origin.content);
    } catch (e) {
      if (e is StorageAccessRequiredException) {
        _refusedSignIns[source] = (
          source is FileSourceCloudStorage
              ? source.provider.signInMarker
              : null,
        );
      }
      // Only the type, as the message can have the location of the file.
      _logger.info('Unable to look for changes of $source. ${e.runtimeType}');
      return LoadedChange.unavailable;
    }
    if (_isSettled(source, accepted, version)) {
      return LoadedChange.none;
    }
    final file = opened.kdbxFile;
    if (_changesApplied[file] != null) {
      return LoadedChange.waiting;
    }
    final applied = _changesApplied[file] = Completer<void>();
    try {
      return await _applyChange(source, opened, origin, version);
    } finally {
      _changesApplied[file] = null;
      applied.complete();
    }
  }

  /// For the whole download. Without a limit, a lost connection could keep
  /// AuthPass from ever looking again.
  static const _changeTimeout = Duration(minutes: 2);

  bool _isSettled(FileSource source, FileContent accepted, String version) =>
      _settledVersions[accepted] == version ||
      source.versionOf(accepted) == version;

  static String _digest(Uint8List bytes) =>
      base64.encode(SHA256Digest().process(bytes));

  /// Takes over [origin], which has [version], for [loadChange].
  Future<LoadedChange> _applyChange(
    FileSource source,
    KdbxOpenedFile opened,
    FileContent origin,
    String version,
  ) async {
    final file = opened.kdbxFile;
    final accepted = opened._acceptedOrigin;
    // Settings can rebuild the wrapper at any time.
    KdbxOpenedFile? current() {
      final current = _openedFiles.value[source];
      return current != null &&
              identical(current.kdbxFile, file) &&
              identical(current._acceptedOrigin, accepted)
          ? current
          : null;
    }

    LoadedChange loaded(LoadedChange result) {
      _settledVersions[origin] = version;
      // Another save can have been faster, and has something newer.
      if (identical(_openedFiles.value[source]?._acceptedOrigin, origin)) {
        source.keepCopy(origin);
      }
      return result;
    }

    try {
      final before = current();
      if (before == null) {
        // Closed, or a save or reload was faster and has something newer.
        return LoadedChange.none;
      }
      if (_mustWaitWithChange(file)) {
        return LoadedChange.waiting;
      }
      if (ByteUtils.eq(origin.content, accepted.content)) {
        if (mapEquals(origin.metadata, accepted.metadata)) {
          _settledVersions[accepted] = version;
          return LoadedChange.none;
        }
        // The next save needs the new revision.
        _recordAcceptedContent(before, origin, replacesVaultBytes: false);
        return loaded(LoadedChange.none);
      }
      // Until this is loaded, a save has to merge it first, also in a storage
      // which wouldn't notice.
      _needsReconciliation[accepted] = true;
      if (!file.hasChangesToSave) {
        if (file.isDirty) {
          // Only the counter of a failed save.
          file.markClean([], customData: true);
        }
        try {
          final replaced = await _replaceWithOrigin(
            before,
            origin,
            () => current() != null && !_mustWaitWithChange(file),
          );
          if (replaced) {
            return loaded(LoadedChange.replaced);
          }
          return current() == null ? LoadedChange.none : LoadedChange.waiting;
        } on KdbxMergeException {
          // Merging finds out what has to be repaired.
        }
      }
      final latest = current();
      if (latest == null) {
        return LoadedChange.none;
      }
      final status = await reload(
        latest,
        downloaded: (accepted: accepted, origin: origin),
      ).last;
      switch (status) {
        case ReloadStatus.merged:
          return loaded(
            file.hasChangesToSave ? LoadedChange.merged : LoadedChange.replaced,
          );
        case ReloadStatus.error:
          _settledVersions[accepted] = version;
          return LoadedChange.none;
        case ReloadStatus.downloading ||
            ReloadStatus.decrypting ||
            ReloadStatus.didNotChange:
          return LoadedChange.none;
      }
    } on StorageConflictException {
      // Somebody started to edit an entry meanwhile.
      return LoadedChange.waiting;
    } catch (e, stackTrace) {
      if (identical(_openedFiles.value[source]?._acceptedOrigin, origin)) {
        // For example only the copy for AutoFill failed.
        _logger.warning('Unable to finish loading $source.', e, stackTrace);
        return loaded(LoadedChange.replaced);
      }
      // For example another master password, or a file which another program is
      // still writing. That has another version once it is complete.
      _logger.info('Unable to read the change of $source. ${e.runtimeType}');
      _settledVersions[accepted] = version;
      return LoadedChange.none;
    }
  }

  Future<void> continueLoadInBackground(
    StreamIterator<OpenFileResult> openIt, {
    @NonNls required String debugName,
    required FileSource fileSource,
  }) async {
    final accepted = _openedFiles.value[fileSource]?._acceptedOrigin;
    try {
      while (await openIt.moveNext()) {
        final r = openIt.current;
        _logger.fine('load:$debugName new data from ${r.fileContent!.source}');
      }
    } catch (e, stackTrace) {
      if (e is StorageMovedException) {
        await _followOrKeepCopy(e.source, accepted);
        return;
      }
      if (OfflineReason.of(e) case final reason?) {
        _logger.info('Only the copy of $fileSource is open. ($reason)');
        await _addOfflineCopy(fileSource, accepted, reason);
        if (reason == OfflineReason.noAccess) {
          _requireChoice(fileSource);
        }
        return;
      }
      _logger.severe(
        'Error while loading subsequent data from $fileSource.',
        e,
        stackTrace,
      );
      rethrow;
    }
    _logger.fine('load:$debugName finished.');
  }

  /// The open vaults which open without typing the master password.
  Iterable<KdbxOpenedFile> get openedWithQuickUnlock => openedFiles.values
      .where((file) => _openedFilesQuickUnlock.contains(file.fileSource));

  bool hasQuickUnlockOpen() => _storedQuickUnlockIds.isNotEmpty;

  Future<int> reopenQuickUnlock(
    AppLocalizations loc, [
    TaskProgress? progress,
  ]) => _quickUnlockCheckRunning ??= (() async {
    final epoch = _unlockEpoch;
    try {
      _logger.finer('Checking quick unlock.');
      final unlockFiles = await quickUnlockStorage.loadQuickUnlockFile(
        appDataBloc,
      );
      if (epoch != _unlockEpoch) {
        return 0;
      }
      _storedQuickUnlockIds
        ..clear()
        ..addAll(unlockFiles.keys.map((source) => source.uuid));
      var filesOpened = 0;
      var failed = false;
      for (final file in unlockFiles.entries.where(
        (entry) => !_isOpen(entry.key),
      )) {
        if (epoch != _unlockEpoch) {
          return 0;
        }
        try {
          //              progress.progressLabel = 'Loading $fileLabel';
          //              await file.key.contentPreCache();
          progress?.progressLabel = loc.openFileProgress(
            file.key.displayName,
            filesOpened + 1,
            unlockFiles.length,
          );
          final open = StreamIterator(openFile(file.key, file.value));
          if (!await open.moveNext()) {
            continue;
          }
          if (epoch != _unlockEpoch) {
            await open.cancel();
            return 0;
          }
          _openedFilesQuickUnlock.add(file.key);
          filesOpened++;
          unawaited(
            continueLoadInBackground(
              open,
              debugName:
                  '${file.key.displayName} … (${filesOpened + 1} / ${unlockFiles.length})',
              fileSource: file.key,
            ),
          );
        } catch (e, stackTrace) {
          failed = true;
          _logger.severe(
            'Panic, error while trying to open file from '
            'quick unlock. ignoring file for now. ${file.key}',
            e,
            stackTrace,
          );
        }
      }
      if (epoch != _unlockEpoch) {
        return 0;
      }
      analytics.events.trackQuickUnlock(switch ((failed, filesOpened)) {
        (true, 0) => QuickUnlockResult.failure,
        (true, _) => QuickUnlockResult.partial,
        (false, 0) => QuickUnlockResult.empty,
        (false, _) => QuickUnlockResult.success,
      });
      return filesOpened;
    } on Exception catch (e, stackTrace) {
      // Includes the PlatformException of a keystore which can no longer use
      // its key. The password still opens the vault.
      if (e is AuthException && e.code == AuthExceptionCode.userCanceled) {
        analytics.events.trackQuickUnlock(QuickUnlockResult.canceled);
        _logger.info('User canceled quick unlock.');
        return 0;
      }
      analytics.events.trackQuickUnlock(QuickUnlockResult.failure);
      _logger.severe('Error during quick unlock.', e, stackTrace);
      return 0;
    }
  })().whenComplete(() => _quickUnlockCheckRunning = null);

  Future<void> close(KdbxFile file) =>
      _withAutofillTransition(file, () => _close(file));

  Future<void> _close(KdbxFile file) async {
    _logger.fine('Close file.');
    analytics.events.trackCloseFile();
    final openedFile = fileForKdbxFile(file);
    final uuid = openedFile.openedFile.uuid;
    var fileSource = openedFile.fileSource;
    try {
      await _withAutofillRevoked(uuid, (revoked) async {
        final current = _openedFileFor(file);
        if (current == null) {
          return;
        }
        fileSource = current.fileSource;
        clearEntryByUuidLookup();
        _openedFiles.add(
          OpenedKdbxFiles(
            Map.from(_openedFiles.value._files)..remove(current.fileSource),
          ),
        );
        file.dispose();
        _forgetAutofillKey(current.kdbxFileContent);
        _saveAttempted.remove(file);
        _newEntries.removeWhere((_, created) => identical(created.file, file));
        _duplicateUuidsPending.remove(current.fileSource);
        _duplicateUuidsAnswered.remove(current.fileSource);
        _unfinishedSaves.remove(current.fileSource);
        _declinedSaves.remove(current.fileSource);
        _accessRequired.remove(current.fileSource);
        _forgetOfflineCopy(current.fileSource);
        await _publishAutofillIdentities(closed: uuid);
        if (!revoked) {
          await _reportAutofillCopiesLeft({uuid});
        }
      }, removeKeyOnFailure: true);
    } finally {
      final currentSource = _openedFileFor(file)?.fileSource ?? fileSource;
      if (_openedFilesQuickUnlock.remove(currentSource) ||
          _storedQuickUnlockIds.contains(currentSource.uuid)) {
        await _updateQuickUnlockStore();
      }
    }
  }

  Future<void> closeAllFiles({required bool clearQuickUnlock}) async {
    cancelPendingUnlocks();
    _logger.finer('Closing all files, clearing quick unlock.');
    final files = _openedFiles.value;
    clearEntryByUuidLookup();
    _openedFiles.add(OpenedKdbxFiles({}));
    for (final file in files.values) {
      file.kdbxFile.dispose();
      _forgetAutofillKey(file.kdbxFileContent);
    }
    // Cleared rather than removed one by one, because a mark can outlive
    // [_openedFiles]: a save on a [KdbxFile] which is not open any more marks
    // it and then throws out of [fileForKdbxFile], and [close] can no longer
    // reach it. Nothing is open after this, so nothing has a background load
    // left to be protected from, and anything still in the set is an orphan.
    _saveAttempted.clear();
    _newEntries.clear();
    _duplicateUuidsPending.clear();
    _duplicateUuidsAnswered.clear();
    _unfinishedSaves.clear();
    _declinedSaves.clear();
    _accessRequired.clear();
    offlineCopies.value = const {};
    _openedFilesQuickUnlock.clear();
    if (clearQuickUnlock) {
      final closed = {
        for (final file in files.values) ...{
          file.openedFile.uuid,
        },
        ..._storedQuickUnlockIds,
      };
      // clear all quick unlock data.
      _storedQuickUnlockIds.clear();
      // The autofill mirror keeps exactly the same company as quick unlock:
      // both are a cached way in that outlives the app, so "close everything
      // and forget how to get back in" has to mean both or it means neither.
      // Locking, which keeps quick unlock, keeps the mirror for the same
      // reason — autofill working while the app is locked is the point of it.
      final revoked = await autofillMirror.clear();
      await quickUnlockStorage.updateQuickUnlockFile({});
      await _identities.synchronized(() => autofillIdentities.publish({}));
      await onAutofillChanged?.call(everythingClosed: true);
      if (!revoked) {
        final manifest = await autofillMirror.readManifest();
        await _reportAutofillCopiesLeft({
          ...closed,
          ...manifest.entries.map((entry) => entry.fileUuid),
        });
      }
      analytics.events.trackCloseAllFiles(count: files.length);
    } else {
      // The macOS extension must ask for Touch ID again. See above for why the
      // copies stay.
      await autofillMirror.markLocked();
      analytics.events.trackLockAllFiles(count: files.length);
    }
  }

  static Future<ReadFileResponse> staticReadKdbxFile(
    KdbxReadArgs readArgs,
  ) async {
    initIsolate();
    final kdbxFormat = KdbxFormat(FlutterArgon2());
    return readKdbxFile(kdbxFormat, readArgs);
  }

  static Future<ReadFileResponse> readKdbxFile(
    KdbxFormat kdbxFormat,
    KdbxReadArgs readArgs,
  ) async {
    try {
      _logger.finer('reading kdbx file ...');
      final fileContent = readArgs.content;
      final kdbxFile = await kdbxFormat.read(fileContent, readArgs.credentials);
      _logger.finer('done reading');
      return ReadFileResponse(kdbxFile, null, null);
    } catch (e, stackTrace) {
      _logger.warning('Error while reading kdbx file.', e, stackTrace);
      return ReadFileResponse(null, e.toString(), e.runtimeType.toString());
    }
  }

  /// Creates a new file in the application document directory by the given name.
  /// Throws a [FileExistsException] if a file of the same name already exists.
  /// With [fill], the file already has content when it is stored for the first
  /// time.
  Future<FileSource> createFile({
    required String password,
    required String databaseName,
    bool openAfterCreate = false,
    CloudStorageSaveTarget? target,
    void Function(KdbxFile file)? fill,
  }) async {
    final epoch = _unlockEpoch;
    assert(!(databaseName.endsWith(AppConstants.kdbxExtension)));
    final credentials = Credentials(ProtectedValue.fromString(password));
    final kdbxFile = kdbxFormat.create(
      credentials,
      databaseName,
      generator: Env.AuthPass,
    );
    VaultProtection.standard.applyTo(kdbxFile);
    fill?.call(kdbxFile);
    final bytes = await _saveFileToBytes<Uint8List>(
      kdbxFile,
      (bytes) async => bytes,
    );
    FileSource fileSource;
    if (target == null) {
      final localSource = await _localFileSourceForDbName(databaseName);
      await localSource.contentWrite(bytes, metadata: <String, dynamic>{});
      fileSource = localSource;
    } else {
      final entity = await target.provider.reach(
        () => target.provider.createEntity(
          CloudStorageSelectorSaveResult(
            target.parent,
            _fileNameForDbName(databaseName),
          ),
          bytes,
        ),
      );
      fileSource = entity;
    }
    analytics.events.trackCreateFile();
    analytics.trackStorage(
      StorageOperation.create,
      StorageBackend.of(fileSource),
    );
    // The upload can finish after a lock. Keep the newly created file,
    // but do not start a fresh unlock with the pre-lock password.
    if (openAfterCreate && epoch == _unlockEpoch) {
      await openFile(fileSource, credentials).drain<void>();
    }
    return fileSource;
  }

  String _fileNameForDbName(String databaseName) =>
      [databaseName, AppConstants.kdbxExtension].join();

  Future<FileSource> _localFileSourceForDbName(String databaseName) async {
    if (AuthPassPlatform.isWeb) {
      _logger.finer('in web mode - using FileSourceWeb.');
      return FileSourceWeb(
        databaseName: databaseName,
        uuid: AppDataBloc.createUuid(),
      );
    }
    final fileName = _fileNameForDbName(databaseName);
    final appDir = await PathUtils().getAppDocDirectory(ensureCreated: true);
    final localSource = FileSourceLocal(
      appDir.childFile(fileName),
      databaseName: databaseName,
      uuid: AppDataBloc.createUuid(),
    );
    if (localSource.file.existsSync()) {
      throw FileExistsException(path: localSource.file.path);
    }
    return localSource;
  }

  /// Creates a new password entry in [file] (default: the primary kdbx file),
  /// and adds it to [group] (default: main root group).
  KdbxEntry createEntry({
    KdbxFile? file,
    KdbxGroup? group,
  }) {
    file ??= group?.file;
    if (file == null) {
      if (openedFilesKdbx.isEmpty) {
        return throw StateError('No kdbxfiles are open. Specify a file.');
      }
      file = openedFilesKdbx.first;
    }
    final rootGroup = group ?? file.body.rootGroup;
    final entry = KdbxEntry.create(file, rootGroup);
    rootGroup.addEntry(entry);
    _newEntries[entry] = _NewEntry(
      file: file,
      parent: rootGroup,
      lastModified: entry.times.lastModificationTime.get(),
      parentData: _groupData(rootGroup),
    );
    return entry;
  }

  /// Entries created by [createEntry] which were not yet handed to
  /// [discardUntouchedNewEntry].
  final _newEntries = HashMap<KdbxEntry, _NewEntry>.identity();

  /// Whether [entry] was just created and is open for the first time.
  bool isNewEntry(KdbxEntry entry) => _newEntries.containsKey(entry);

  /// Removes [entry] again, if it was created by [createEntry] and nothing was
  /// entered since: it is still blank, was never saved and was not moved.
  /// Meant to be called once the user is done with the entry, so that pressing
  /// the add button and going back does not leave an empty entry behind.
  ///
  /// The unsaved state that adding the entry created is dropped with it, on
  /// the entry and on its group, so a file that had nothing else to save is
  /// clean again and the save indicator goes away. Anything else the user has
  /// touched stays unsaved. Returns `true` if the entry was removed.
  bool discardUntouchedNewEntry(KdbxEntry entry) {
    final created = _newEntries.remove(entry);
    if (created == null) {
      return false;
    }
    final parent = created.parent;
    if (!entry.isDirty ||
        entry.parent != parent ||
        !parent.entries.contains(entry) ||
        entry.times.lastModificationTime.get() != created.lastModified ||
        !_isBlank(entry)) {
      return false;
    }
    final file = entry.file;
    // The group might have been renamed or got another icon while the entry
    // was open. That change is the user's, and it is still unsaved.
    final parentUntouched = _groupData(parent) == created.parentData;
    // Records no deleted object, because nothing outside this session ever
    // held the entry - see `KdbxObject.isKnownOutsideThisSession`.
    file.deletePermanently(entry);
    // Only these two, so anything else the user has edited is still waiting to
    // be saved. The group is left out when it carries a change of its own: a
    // rename while the entry was open is the user's, and clearing it would
    // leave it unsaved with nothing left to prompt for it.
    file.markClean([
      entry,
      if (parentUntouched) ...[parent],
    ]);
    return true;
  }

  /// Remembers where the new entries among [objects] are now, after a change to
  /// the groups around them. Nobody moved the entries themselves, so they still
  /// go away if nothing is entered.
  void followNewEntries(Iterable<KdbxObject> objects) {
    for (final entry in objects.whereType<KdbxEntry>()) {
      final parent = entry.parent;
      if (_newEntries[entry] case final created? when parent != null) {
        _newEntries[entry] = _NewEntry(
          file: created.file,
          parent: parent,
          lastModified: created.lastModified,
          // The group has other changes to save.
          parentData: null,
        );
      }
    }
  }

  @visibleForTesting
  int get newEntryCount => _newEntries.length;

  /// Stops remembering [entry] as new, without touching it. For when its file
  /// is not open any more, so [discardUntouchedNewEntry] must not act on it,
  /// and for one which was filled in without its form.
  void forgetNewEntry(KdbxEntry entry) => _newEntries.remove(entry);

  /// What the group itself holds (name, notes, icon, ...), as opposed to its
  /// entries, subgroups and times. The times are not usable to see whether the
  /// group was edited: they are only stored to the second.
  static String _groupData(KdbxGroup group) => group.node.childElements
      .where((e) => !_groupStructureNodes.contains(e.name.local))
      .map((e) => e.toXmlString())
      .join();

  @NonNls
  static const _groupStructureNodes = {'Entry', 'Group', 'Times'};

  static bool _isBlank(KdbxEntry entry) =>
      entry.history.isEmpty &&
      entry.binaryEntries.isEmpty &&
      entry.stringEntries.every((e) => e.value?.getText()?.isEmpty ?? true);

  /// Wrapper around [file.save()], which adds a bit of meta data
  /// before storing it, unless [stampSettings] is false.
  Future<T> _saveFileToBytes<T>(
    KdbxFile file,
    FileSaveCallback<T> saveBytes, {
    bool stampSettings = true,
  }) async {
    if (stampSettings) {
      final generator = file.body.meta.generator.get();
      if (generator == null || generator.isEmpty) {
        file.body.meta.generator.set(nonNls('AuthPass (save)'));
      }
      final String saveCounter =
          file.body.meta.customData[saveCountKey] ?? nonNls('0');
      final newCounter = (int.tryParse(saveCounter) ?? 0) + 1;
      // Counting saves is no reason to turn a KDBX 4.0 file into 4.1.
      file.body.meta.customData.setKeepingVersion(
        saveCountKey,
        newCounter.toString(),
      );
      _rememberCloudAttachments(file);
    }
    return await file.saveTo((bytes) async {
      _savedAttachments[bytes] = VaultAttachments.of(file);
      if (_hasAutofillMirror) {
        _autofillKeys[bytes] = file.transformedKeyCredentials;
      }
      final saved = await saveBytes(bytes);
      if (_openedFileFor(file) == null) {
        // Closed or locked while the bytes were being written. Nothing will
        // mirror them, and the file source goes on caching them.
        _autofillKeys[bytes] = null;
      }
      return saved;
    });
  }

  /// Notes the name and the entry of each attachment in AuthPass Cloud in the
  /// vault. The server doesn't know them, and once somebody removes an
  /// attachment from its entry, nothing else would say what it was.
  void _rememberCloudAttachments(KdbxFile file) {
    final attachments = VaultAttachments.of(file);
    void remember(String id, String data) => file.body.meta.customData
        .setKeepingVersion(cloudAttachmentKeyPrefix + id, data);
    for (final MapEntry(key: id, value: attachment)
        in <MapEntry<String, VaultAttachment>>[
          ...attachments.inUse.entries,
          ...attachments.earlier.entries,
        ]) {
      remember(id, attachment.toCustomData());
    }
    for (final MapEntry(key: id, value: name)
        in (_attachmentNames[file] ?? const <String, String>{}).entries) {
      if (attachments[id] == null) {
        remember(
          id,
          VaultAttachment(
            name: name,
            entryName: CharConstants.empty,
          ).toCustomData(),
        );
      }
    }
    for (final id in _goneAttachments[file] ?? const <String>{}) {
      if (attachments.remembered.containsKey(id)) {
        remember(id, VaultAttachments.forgotten);
      }
    }
  }

  /// Tells AuthPass Cloud which attachments the vault with [content] needs, so
  /// that nobody deletes them, and that it can delete what was never saved.
  Future<void> _tellAttachments(
    KdbxFile file,
    FileSource source,
    FileContent content,
    VaultAttachments attachments,
  ) async {
    try {
      final cloud = authPassCloud;
      if (cloud == null || !cloud.isAuthenticated) {
        return;
      }
      if (source is FileSourceCloudStorage && _isInAuthPassCloud(source)) {
        final (:gone, :names) = await cloud.reach(
          () => cloud.tellAttachments(source, content, attachments),
        );
        (_goneAttachments[file] ??= {}).addAll(gone);
        // The next save stores them. They are no reason for one.
        _attachmentNames[file] = names;
        return;
      }
      final kept = _keptAttachments[file] ??= {};
      final added = attachments.inUse.keys.toSet().difference(kept);
      if (added.isNotEmpty) {
        await cloud.reach(() => cloud.restoreAttachments(added));
        kept.addAll(added);
      }
    } catch (e) {
      // The next time the vault is opened or saved does it as well. Only the
      // type, as the message can contain the response.
      _logger.info('Unable to tell about attachments. (${e.runtimeType})');
    }
  }

  static bool _isInAuthPassCloud(FileSource source) =>
      source is FileSourceCloudStorage &&
      source.provider is AuthPassCloudProvider;

  void _tellSavedAttachments(
    KdbxFile file,
    FileSource source,
    FileContent saved,
  ) {
    final attachments = _savedAttachments[saved.content];
    if (attachments != null) {
      // Saving somewhere else gets here twice.
      _savedAttachments[saved.content] = null;
      unawaited(_tellAttachments(file, source, saved, attachments));
    }
  }

  /// A background edit must never submit another editor's changes or
  /// launch a merge while the user is in the receiving app.
  bool canAddAutofillLink(KdbxFile file) {
    final opened = _openedFileFor(file);
    return opened != null &&
        opened.fileSource.supportsWrite &&
        opened.openedFile.autofillEnabledOrDefault &&
        _needsReconciliation[opened._acceptedOrigin] != true &&
        _pendingForms[file]?.isNotEmpty != true &&
        !file.isDirty &&
        !file.saveLock.locked;
  }

  @NonNls
  Future<bool> addAutofillLink(KdbxEntry entry, String link) async {
    if (!link.startsWith('androidapp://') || !_canLink(entry, link)) {
      return false;
    }
    return _addConfirmedUrl(entry, link);
  }

  /// Adds the website a person confirmed for [entry] in Chrome. It becomes
  /// the main URL if there is none yet, and never replaces one. A login of
  /// another website is refused.
  @NonNls
  Future<bool> addAutofillWebsite(KdbxEntry entry, String origin) async {
    if (!_canLink(entry, origin) ||
        !HumanAutofillMatcher(frameOrigin: origin).canRemember(entry)) {
      return false;
    }
    return _addConfirmedUrl(
      entry,
      origin,
      asMain: entry.getString(KdbxKeyCommon.URL)?.getText()?.isEmpty ?? true,
    );
  }

  /// A person confirmed [url] for what [entry] contains now. So it is not added
  /// to another version of the entry, which may have been loaded meanwhile.
  Future<bool> _addConfirmedUrl(
    KdbxEntry entry,
    String url, {
    bool asMain = false,
  }) {
    final modified = entry.times.lastModificationTime.get();
    final fields = _filledFields(entry);
    return _addAutofill(
      entry.file,
      () => _addAutofillUrl(entry, url, asMain: asMain),
      canRetry: () =>
          _canEditForAutofill(entry) &&
          (entry.autofillUrls.contains(url) ||
              entry.times.lastModificationTime.get() == modified &&
                  mapEquals(_filledFields(entry), fields)),
    );
  }

  /// Leaves out empty fields and the protection of the others, which other
  /// apps can change without an edit.
  static Map<KdbxKey, String> _filledFields(KdbxEntry entry) => {
    for (final MapEntry(:key, :value) in entry.stringEntries) ...{
      if (value?.getText() case final text? when text.isNotEmpty) ...{
        key: text,
      },
    },
  };

  /// Runs [add], which must take back its change if it was not saved. If the
  /// file was changed elsewhere, this loads the new version and tries again.
  /// Nothing else is unsaved here, so there is nothing to merge.
  Future<bool> _addAutofill(
    KdbxFile file,
    Future<_AutofillSave> Function() add, {
    required bool Function() canRetry,
  }) async {
    var result = await add();
    if (result == _AutofillSave.conflict &&
        await refreshForSavedEntry(file) &&
        canRetry()) {
      result = await add();
    }
    return result == _AutofillSave.saved;
  }

  bool _canEditForAutofill(KdbxEntry entry) =>
      canAddAutofillLink(entry.file) &&
      !entry.isRemovedByMerge &&
      !entry.isInRecycleBin();

  bool _canLink(KdbxEntry entry, String url) =>
      _canEditForAutofill(entry) && !entry.autofillUrls.contains(url);

  /// Creates and saves a login for [origin]. Returns null, and leaves no
  /// entry behind, if storage did not accept it.
  ///
  /// Asks [isNew] before each attempt. A newer version of the file, which this
  /// loads if it has to, can have the same login already.
  @NonNls
  Future<KdbxEntry?> createAutofillLogin(
    KdbxFile file, {
    required String origin,
    required String username,
    required String password,
    bool Function()? isNew,
  }) async {
    bool canCreate() => canAddAutofillLink(file) && (isNew?.call() ?? true);
    if (!canCreate()) {
      return null;
    }
    KdbxEntry? saved;
    await _addAutofill(file, () async {
      final entry = createEntry(file: file);
      final created = _newEntries.remove(entry)!;
      entry
        ..setString(KdbxKeyCommon.TITLE, PlainValue(Uri.parse(origin).host))
        ..setString(KdbxKeyCommon.URL, PlainValue(origin))
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue(username))
        ..setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString(password),
        );
      final result = await _saveAutofill(file);
      if (result == _AutofillSave.saved) {
        saved = entry;
        return result;
      }
      final parent = created.parent;
      final parentUntouched = _groupData(parent) == created.parentData;
      file.deletePermanently(entry);
      file.markClean([
        entry,
        if (parentUntouched) ...[parent],
      ]);
      return result;
    }, canRetry: canCreate);
    return saved;
  }

  /// Saves [file] and tells whether storage has its current state now, or
  /// whether it changed elsewhere. Never merges.
  ///
  /// [takeBack] is called while no other save can run, if storage did not
  /// accept the write. If the save fails before that, it is not called.
  Future<_AutofillSave> _saveAutofill(
    KdbxFile file, {
    VoidCallback? takeBack,
    VoidCallback? onWritten,
  }) async {
    var written = false;
    try {
      // A failed save would leave a stamp behind as an unsaved change of the
      // settings, which nothing can take back.
      await _markedSave(
        file,
        () => _saveFile(
          file,
          allowMerge: false,
          stampSettings: false,
          onWritten: () {
            written = true;
            onWritten?.call();
          },
          onGivenUp: () {
            if (!written) {
              takeBack?.call();
            }
          },
        ),
      );
      return _AutofillSave.saved;
    } catch (e) {
      // Analytics or mirror updates can fail after storage acknowledged
      // the write. Rolling it back in memory would undo it on the next save.
      return written
          ? _AutofillSave.saved
          : e is StorageConflictException
          ? _AutofillSave.conflict
          : _AutofillSave.failed;
    }
  }

  /// Like [canAddAutofillLink], but a waiting download does not matter. The
  /// save merges it first, and nobody is editing here. Neither does the save
  /// counter, which a failed save leaves changed. Any other unsaved setting
  /// does, above all a master password whose change could not be saved.
  bool canAddSavedEntry(KdbxFile file) => savedEntryProblem(file) == null;

  /// Why [canAddSavedEntry] is false, or null.
  SavedEntryProblem? savedEntryProblem(KdbxFile file) {
    final opened = _openedFileFor(file);
    if (opened == null) {
      return SavedEntryProblem.failed;
    }
    if (!opened.openedFile.autofillEnabledOrDefault) {
      return SavedEntryProblem.excluded;
    }
    if (!opened.fileSource.supportsWrite) {
      return SavedEntryProblem.readOnly;
    }
    if (file.duplicateUuidsOnOpen.isNotEmpty) {
      return SavedEntryProblem.failed;
    }
    // While a save runs, what it stores still counts as unsaved.
    if (file.saveLock.locked || (_activeSaves[file] ?? 0) != 0) {
      return SavedEntryProblem.busy;
    }
    if (_pendingForms[file]?.isNotEmpty == true || file.hasChangesToSave) {
      return SavedEntryProblem.unsavedEdits;
    }
    return null;
  }

  /// Loads the current file from where it lives, so that a decision about a new
  /// entry is not made on an old copy. Returns whether [addSavedEntry] can
  /// follow. False without a connection to a cloud file.
  ///
  /// This replaces the open copy instead of merging, because a merge leaves
  /// unsaved changes which look like edits of the user.
  Future<bool> refreshForSavedEntry(KdbxFile file) async =>
      await prepareSavedEntry(file) == null;

  /// Like [refreshForSavedEntry], but returns what is in the way, or null.
  Future<SavedEntryProblem?> prepareSavedEntry(KdbxFile file) async {
    // The refresh after opening a cached file can finish first. What was
    // downloaded here may then be older, so start again.
    SavedEntryProblem? problem;
    for (var attempt = 0; attempt < 3; attempt++) {
      final accepted = _openedFileFor(file)?._acceptedOrigin;
      problem = await _prepareSavedEntry(file);
      if (problem == null ||
          identical(_openedFileFor(file)?._acceptedOrigin, accepted)) {
        return problem;
      }
    }
    return problem;
  }

  Future<SavedEntryProblem?> _prepareSavedEntry(KdbxFile file) async {
    final opened = _openedFileFor(file);
    final problem = savedEntryProblem(file);
    if (opened == null || problem != null) {
      return problem;
    }
    final source = opened.fileSource;
    final accepted = opened._acceptedOrigin;
    bool isCurrent() {
      final current = _openedFileFor(file);
      return current != null &&
          current.fileSource == source &&
          identical(current._acceptedOrigin, accepted) &&
          canAddSavedEntry(file);
    }

    final FileContent origin;
    try {
      origin = await source.content(updateCache: false).last;
    } catch (_) {
      // The file source has logged a failed download.
      return SavedEntryProblem.unreachable;
    }
    if (origin.source != FileContentSource.origin) {
      return SavedEntryProblem.unreachable;
    }
    try {
      if (!isCurrent()) {
        return savedEntryProblem(file) ?? SavedEntryProblem.failed;
      }
      if (ByteUtils.eq(origin.content, accepted.content)) {
        if (!mapEquals(origin.metadata, accepted.metadata)) {
          // The same bytes can have a new revision, and storage only accepts
          // the next save with that one. Settings of the vault can have changed
          // since the download started.
          _recordAcceptedContent(
            _openedFileFor(file)!,
            origin,
            replacesVaultBytes: false,
          );
        }
        return null;
      }
      // Without an ETag, only this makes the next save merge the new file.
      _needsReconciliation[accepted] = true;
      if (file.isDirty) {
        // Only the counter of a failed save, see [savedEntryProblem]. It must
        // not keep the new file from being loaded.
        file.markClean([], customData: true);
      }
      if (!await _replaceWithOrigin(opened, origin, isCurrent)) {
        return savedEntryProblem(file) ?? SavedEntryProblem.failed;
      }
    } catch (_) {
      // For example another master password.
      return SavedEntryProblem.failed;
    }
    return savedEntryProblem(file);
  }

  /// Replaces the password of [entry] and saves it where the file lives. Never
  /// merges, because the user agreed to change the entry as it is now.
  ///
  /// Returns null only once storage has acknowledged it. Otherwise the entry has
  /// its old password, time and history again, and nothing is left to save.
  /// After [SavedEntryProblem.changed] the user has to be asked again. Loading
  /// what is there then may take [loadLimit].
  Future<SavedEntryProblem?> updateSavedPassword(
    KdbxEntry entry,
    String password, {
    required Duration loadLimit,
  }) => replaceSavedPassword(
    entry,
    ProtectedValue.fromString(password),
    loadLimit: loadLimit,
  );

  /// Like [updateSavedPassword], also for an entry which had no password.
  Future<SavedEntryProblem?> replaceSavedPassword(
    KdbxEntry entry,
    StringValue? password, {
    required Duration loadLimit,
  }) async {
    final file = entry.file;
    final problem = savedEntryProblem(file);
    if (problem != null) {
      return problem;
    }
    if (entry.isRemovedByMerge || entry.isInRecycleBin()) {
      return SavedEntryProblem.changed;
    }
    final before = _openedFileFor(file)?._acceptedOrigin;
    final result = await _saveAutofillField(
      entry,
      KdbxKeyCommon.PASSWORD,
      password,
    );
    switch (result) {
      case _AutofillSave.saved:
        return null;
      case _AutofillSave.failed:
        return SavedEntryProblem.failed;
      case _AutofillSave.conflict:
        final problem = await prepareSavedEntry(file).timeout(
          loadLimit,
          onTimeout: () => SavedEntryProblem.unreachable,
        );
        if (problem != null) {
          return problem;
        }
        final accepted = _openedFileFor(file)?._acceptedOrigin;
        // If it is still the same file, there is nothing new to decide, and
        // asking again could go on forever.
        return before == null ||
                accepted == null ||
                ByteUtils.eq(before.content, accepted.content)
            ? SavedEntryProblem.failed
            : SavedEntryProblem.changed;
    }
  }

  /// Adds an entry to the root group and saves it where the file lives.
  /// [fill] must set its fields synchronously.
  ///
  /// Returns true only once storage has acknowledged the entry. Otherwise the
  /// entry is removed again and leaves nothing to save behind.
  Future<bool> addSavedEntry(
    KdbxFile file,
    void Function(KdbxEntry entry) fill,
  ) async => await _addSavedEntry(file, fill, allowMerge: true) == null;

  /// Like [addSavedEntry], but never merges, because the other version can have
  /// the same login already. Returns null once it is saved. After
  /// [SavedEntryProblem.changed], [prepareSavedEntry] loads that version.
  Future<SavedEntryProblem?> addSavedLogin(
    KdbxFile file,
    void Function(KdbxEntry entry) fill,
  ) => _addSavedEntry(file, fill, allowMerge: false);

  Future<SavedEntryProblem?> _addSavedEntry(
    KdbxFile file,
    void Function(KdbxEntry entry) fill, {
    required bool allowMerge,
  }) async {
    final problem = savedEntryProblem(file);
    if (problem != null) {
      return problem;
    }
    final group = file.body.rootGroup;
    final entry = KdbxEntry.create(file, group);
    fill(entry);
    group.addEntry(entry);
    final groupData = _groupData(group);
    var written = false;
    var conflict = false;
    var takenBack = false;
    void takeBack() {
      if (written || takenBack) {
        return;
      }
      takenBack = true;
      if (_openedFileFor(file) != null && !entry.isRemovedByMerge) {
        final untouched = _groupData(group) == groupData;
        file.deletePermanently(entry);
        file.markClean([
          entry,
          if (untouched) ...[group],
        ]);
      }
    }

    try {
      // As in [_saveAutofill], a failed save must not leave a stamp behind.
      await _markedSave(
        file,
        () => _saveFile(
          file,
          allowMerge: allowMerge,
          stampSettings: false,
          onWritten: () => written = true,
          // Another save can be waiting, and must not store the entry.
          onGivenUp: takeBack,
        ),
      );
    } catch (e) {
      // Analytics or mirror updates can fail after storage acknowledged the
      // write. The file source has logged any other error.
      conflict = e is StorageConflictException;
    }
    takeBack();
    if (written && !entry.isRemovedByMerge) {
      return null;
    }
    return conflict ? SavedEntryProblem.changed : SavedEntryProblem.failed;
  }

  /// Deletes an entry for good which [addSavedLogin] has added, and saves the
  /// file where it lives. Never merges. The caller has to make sure that nobody
  /// has changed the entry since.
  ///
  /// Returns null only once storage has acknowledged it. Otherwise the entry is
  /// back, and nothing is left to save. After [SavedEntryProblem.changed],
  /// [prepareSavedEntry] loads the other version.
  Future<SavedEntryProblem?> removeSavedEntry(KdbxEntry entry) async {
    final file = entry.file;
    final problem = savedEntryProblem(file);
    if (problem != null) {
      return problem;
    }
    final group = entry.parent;
    if (group == null || entry.isRemovedByMerge) {
      return SavedEntryProblem.changed;
    }
    final groupData = _groupData(group);
    var written = false;
    var takenBack = false;
    void takeBack() {
      if (written || takenBack) {
        return;
      }
      takenBack = true;
      if (_openedFileFor(file) == null || entry.parent != null) {
        return;
      }
      final untouched = _groupData(group) == groupData;
      // Also drops the record of the deletion, which would delete it elsewhere.
      file.restore(entry, into: group.isRemovedByMerge ? null : group);
      file.markClean([
        entry,
        if (untouched) ...[group],
      ]);
    }

    file.deletePermanently(entry);
    // Another save can be waiting, and must not store this either.
    final result = await _saveAutofill(
      file,
      takeBack: takeBack,
      onWritten: () => written = true,
    );
    takeBack();
    return switch (result) {
      _AutofillSave.saved => null,
      _AutofillSave.conflict => SavedEntryProblem.changed,
      _AutofillSave.failed => SavedEntryProblem.failed,
    };
  }

  @NonNls
  static KdbxKey _extraUrlKey(KdbxEntry entry) {
    var index = 1;
    var key = KdbxKey('KP2A_URL');
    while (entry.getString(key) != null) {
      key = KdbxKey('KP2A_URL_${index++}');
    }
    return key;
  }

  Future<_AutofillSave> _addAutofillUrl(
    KdbxEntry entry,
    String url, {
    bool asMain = false,
  }) async {
    if (entry.autofillUrls.contains(url)) {
      // The version which was just loaded already has it.
      return _AutofillSave.saved;
    }
    final key = asMain ? KdbxKeyCommon.URL : _extraUrlKey(entry);
    return _saveAutofillField(entry, key, PlainValue(url));
  }

  /// Sets one field and saves the file. Takes the change back if it was not
  /// saved.
  Future<_AutofillSave> _saveAutofillField(
    KdbxEntry entry,
    KdbxKey key,
    StringValue? value,
  ) async {
    final before = _entryData(entry);
    final previous = entry.getString(key);
    final history = entry.history.toList();
    final modified = entry.times.lastModificationTime.get();
    var takenBack = false;
    void takeBack() {
      if (takenBack) {
        return;
      }
      takenBack = true;
      // Do not leave a failed value active, or undo a subsequent user edit.
      if (identical(entry.getString(key), value)) {
        entry.setString(key, previous);
      }
      if (entry.file.dirtyObjects.contains(entry) &&
          !entry.isRemovedByMerge &&
          listEquals(_entryData(entry), before)) {
        // Nothing else changed, so there is nothing to save either. With its
        // new time the entry would win a merge against a real edit made on
        // another device.
        entry.history
          ..clear()
          ..addAll(history);
        entry.times.lastModificationTime.set(modified);
        entry.file.markClean([entry]);
      }
    }

    entry.setString(key, value);
    // Another save can be waiting, and must not store the value either.
    final result = await _saveAutofill(entry.file, takeBack: takeBack);
    if (result != _AutofillSave.saved) {
      takeBack();
    }
    return result;
  }

  @NonNls
  static const _entryStructureNodes = {'String', 'Binary', 'Times', 'History'};

  /// What a person can edit about [entry], and where it is. Leaves out the
  /// times and history that every change updates by itself.
  static List<Object?> _entryData(KdbxEntry entry) => [
    entry.parent,
    for (final field in entry.stringEntries) ...[
      (field.key, field.value),
    ],
    for (final binary in entry.binaryEntries) ...[
      (binary.key, binary.value),
    ],
    for (final custom in entry.customData.entries) ...[
      (custom.key, custom.value),
    ],
    entry.times.expires.get(),
    entry.times.expiryTime.get(),
    for (final node in entry.node.childElements) ...[
      if (!_entryStructureNodes.contains(node.name.local)) ...[
        node.toXmlString(),
      ],
    ],
  ];

  /// How long this device needs for the work of [protection].
  Future<Duration> measureProtection(VaultProtection protection) async {
    const length = 32;
    final elapsed = Stopwatch()..start();
    await kdbxFormat.argon2.argon2Async(
      Argon2Arguments(
        ByteUtils.randomBytes(length),
        ByteUtils.randomBytes(length),
        protection.memory ~/ 1024,
        protection.rounds,
        length,
        protection.threads,
        0,
        0x13,
      ),
    );
    return elapsed.elapsed;
  }

  /// [updateCredentials] and [updateProtection] replace those of [file] only if
  /// it was saved.
  Future<FileContent> saveFile(
    KdbxFile file, {
    FileSource? toFileSource,
    Credentials? updateCredentials,
    VaultProtection? updateProtection,
  }) => _markedSave(
    file,
    () => _saveFile(
      file,
      toFileSource: toFileSource,
      updateCredentials: updateCredentials,
      updateProtection: updateProtection,
    ),
  );

  /// Nothing may be saved at the new place of [source] before AuthPass knows that
  /// it is the same vault.
  Future<void> _followToSave(FileSourceCloudStorage source) async {
    switch (await _follow(source)) {
      case OfflineLoadResult.editing:
        throw StorageConflictException('Uncommitted editor changes'); // NON-NLS
      case OfflineLoadResult.needsRepair:
        throw StorageConflictException('Duplicate entries'); // NON-NLS
      case OfflineLoadResult.done ||
          OfflineLoadResult.offline ||
          OfflineLoadResult.serverTrouble:
        break;
    }
  }

  Future<FileContent> _saveFile(
    KdbxFile file, {
    FileSource? toFileSource,
    Credentials? updateCredentials,
    VaultProtection? updateProtection,
    bool allowMerge = true,
    bool stampSettings = true,
    VoidCallback? onWritten,
    // Called inside the lock after a failed write, but not after a conflict if
    // [allowMerge] is set.
    VoidCallback? onGivenUp,
  }) async {
    if (toFileSource == null) {
      if (fileForKdbxFile(file).fileSource
          case final FileSourceCloudStorage source
          when await _mustFollow(source)) {
        await _followToSave(source);
      }
    }
    // A save takes these from the open file when it is its turn. So the new
    // ones must not be there before the waiting saves are done.
    final waits = updateCredentials != null || updateProtection != null;
    Completer<void>? running() =>
        _changesApplied[file] ?? (toFileSource == null ? _moves[file] : null);
    while (running() != null || waits && file.saveLock.locked) {
      await (running()?.future ?? file.saveLock.synchronized(() {}));
    }
    final fileSource = toFileSource ?? fileForKdbxFile(file).fileSource;
    final openedAtStart = _openedFileFor(file);
    final acceptedAtStart =
        openedAtStart != null && openedAtStart.fileSource == fileSource
        ? openedAtStart._acceptedOrigin
        : null;
    final deferred =
        acceptedAtStart != null &&
        _needsReconciliation[acceptedAtStart] == true;
    if (deferred) {
      _checkPendingForms(file);
    }
    Map<String, String?>? placeOf() => switch (fileSource) {
      FileSourceCloudStorage(:final fileInfo) => fileInfo,
      _ => null,
    };
    Map<String, String?>? downloadedFrom;

    Future<FileContent> write(
      Uint8List bytes, {
      FileContent? mergedOrigin,
    }) async {
      final opened = _openedFileFor(file);
      // Reload commits under the same lock as this serialization. A close
      // can still remove the file while it is being serialized.
      final previous =
          mergedOrigin ??
          (opened != null && opened.fileSource == fileSource
              ? opened._acceptedOrigin
              : acceptedAtStart);
      if (mergedOrigin == null &&
          previous != null &&
          _needsReconciliation[previous] == true) {
        // Found out while this save waited for its turn. Not every storage
        // would notice.
        throw StorageConflictException('Origin has changed'); // NON-NLS
      }
      if (mergedOrigin != null && !identical(placeOf(), downloadedFrom)) {
        // Its version belongs to another server.
        throw StorageConflictException('Origin has moved'); // NON-NLS
      }
      if (previous != null && await fileSource.wasReplaced(previous)) {
        throw StorageConflictException('Origin was replaced'); // NON-NLS
      }
      final saved = await fileSource.contentWrite(
        bytes,
        metadata: previous?.metadata,
        useCachedMetadata: previous == null,
      );
      onWritten?.call();
      if (fileSource is FileSourceCloudStorage && fileSource.hasNewPlace) {
        await _storePlace(fileSource);
      }
      final current = _openedFileFor(file);
      if (current != null && current.fileSource == fileSource) {
        // Keep this inside saveTo's lock so the next save uses this revision.
        _recordAcceptedContent(current, saved);
        _possibleCredentials[file] = null;
        if (_mergedSaves[file] case final copy?) {
          _mergedSaves[file] = null;
          await fileSource.forgetRecoveryCopy(copy);
        }
      }
      if (_declinedSaves.remove(fileSource) case final copy?) {
        await fileSource.forgetRecoveryCopy(copy);
      }
      return saved;
    }

    Future<FileContent> persist({FileContent? origin}) async {
      final storedCredentials = file.credentials;

      /// Storage still has the old password, unless only the response was
      /// lost. So keep that one, and find out before the next write.
      void undoPasswordChange(Object error) {
        if (updateCredentials == null ||
            !identical(file.credentials, updateCredentials)) {
          return;
        }
        file.credentials = storedCredentials;
        if (error is StorageConflictException) {
          return;
        }
        (_possibleCredentials[file] ??= {}).addAll([
          storedCredentials,
          updateCredentials,
        ]);
        final opened = _openedFileFor(file);
        if (opened != null) {
          _needsReconciliation[opened._acceptedOrigin] = true;
        }
      }

      var storedKdf = updateProtection == null
          ? null
          : file.header.readKdfParameters;

      /// Like [undoPasswordChange]. The next save takes the settings from
      /// storage if the new ones are there after all.
      void undoProtectionChange(Object error) {
        final before = storedKdf;
        if (before == null) {
          return;
        }
        // Only once, because the next save can have written others since.
        storedKdf = null;
        // The last derived key belongs to the salt of the failed save. With the
        // salt from before, it would claim to fit the stored file.
        KdfField.salt.write(
          before,
          ByteUtils.randomBytes(KdfField.salt.read(before)?.length ?? 32),
        );
        file.header.writeKdfParameters(before);
        final opened = _openedFileFor(file);
        if (error is! StorageConflictException && opened != null) {
          _needsReconciliation[opened._acceptedOrigin] = true;
        }
      }

      // The preflight may fail before any write. Leave the password needed
      // to read the origin in place until we actually start serializing.
      if (updateCredentials != null) {
        file.credentials = updateCredentials;
      }
      updateProtection?.applyTo(file);
      final elapsed = Stopwatch()..start();
      final FileContent ret;
      try {
        ret = await _saveFileToBytes(
          file,
          (bytes) async {
            try {
              return await write(bytes, mergedOrigin: origin);
            } catch (e) {
              // Still inside the lock. Another save can be waiting for it, and
              // must not write the new password.
              undoPasswordChange(e);
              undoProtectionChange(e);
              if (!allowMerge || e is! StorageConflictException) {
                onGivenUp?.call();
              }
              rethrow;
            }
          },
          stampSettings: stampSettings,
        );
      } catch (e) {
        undoPasswordChange(e);
        undoProtectionChange(e);
        rethrow;
      }
      elapsed.stop();
      _tellSavedAttachments(file, fileSource, ret);
      await _syncAutofillMirrorAfterSave(file, ret.content);
      analytics.events.trackSave();
      analytics.trackTiming('saveFile', elapsed.elapsedMilliseconds);
      if (updateCredentials != null) {
        await _updateQuickUnlockPassword(fileSource);
      }
      return ret;
    }

    if (!deferred) {
      try {
        return await persist();
      } on StorageConflictException catch (e, stackTrace) {
        if (!allowMerge) {
          rethrow;
        }
        _logger.fine('Conflict while saving. Checking origin.', e, stackTrace);
      } on StorageMovedException catch (e) {
        if (toFileSource != null ||
            updateCredentials != null ||
            updateProtection != null ||
            onGivenUp != null) {
          rethrow;
        }
        // The server got its new address while this waited for its turn.
        await _followToSave(e.source);
        return await _saveFile(
          file,
          allowMerge: allowMerge,
          stampSettings: stampSettings,
          onWritten: onWritten,
        );
      }
    }

    // A deferred refresh takes the conflict path before the first PUT.
    // While fetching, a different editor can acquire a hold, or another
    // save, reload or close can retire the revision we started from.
    void checkCurrent() {
      _checkPendingForms(file);
      final current = _openedFileFor(file);
      if (acceptedAtStart != null &&
          (current?.fileSource != fileSource ||
              !identical(current?._acceptedOrigin, acceptedAtStart) ||
              file.saveLock.locked)) {
        throw StorageConflictException('Stale save attempt'); // NON-NLS
      }
    }

    /// What storage has now, if another save or a reload replaced the revision
    /// we started from and nothing is left to save. Null otherwise, and always
    /// for a new password or protection, which only its own write can store.
    FileContent? storedByOther() {
      final current = _openedFileFor(file);
      if (acceptedAtStart == null ||
          updateCredentials != null ||
          updateProtection != null ||
          current == null ||
          current.fileSource != fileSource ||
          identical(current._acceptedOrigin, acceptedAtStart) ||
          file.isDirty) {
        return null;
      }
      return current._acceptedOrigin;
    }

    downloadedFrom = placeOf();
    final content = await fileSource.content(updateCache: false).last;
    if (content.source != FileContentSource.origin) {
      throw StorageConflictException('Origin unavailable'); // NON-NLS
    }
    if (acceptedAtStart != null &&
        (ByteUtils.eq(content.content, acceptedAtStart.content) ||
            fileSource.isLeftover(content.content, acceptedAtStart.content))) {
      checkCurrent();
      return persist(origin: content);
    }
    if (!allowMerge) {
      throw StorageConflictException('Origin has changed'); // NON-NLS
    }
    while (file.saveLock.locked) {
      await file.saveLock.synchronized(() {});
    }
    if (storedByOther() case final stored?) {
      onWritten?.call();
      return stored;
    }
    // Another save can have replaced what was downloaded, even with another
    // master password.
    checkCurrent();
    final KdbxFile remoteFile;
    try {
      // Another file than the open one never got a password which failed.
      remoteFile = acceptedAtStart == null
          ? await kdbxFormat.read(content.content, file.credentials)
          : await _readStored(file, content.content);
    } on NotEnoughMemoryException {
      rethrow;
    } catch (e, stackTrace) {
      Error.throwWithStackTrace(
        StoredFileUnreadableException(fileSource.displayName, e),
        stackTrace,
      );
    }
    final MergeContext mergeResult;
    final bool passwordChanged;
    try {
      // The same again, as another save can have started while decrypting.
      while (file.saveLock.locked) {
        await file.saveLock.synchronized(() {});
      }
      if (storedByOther() case final stored?) {
        onWritten?.call();
        return stored;
      }
      checkCurrent();
      if (acceptedAtStart != null &&
          _deferDuplicateRepair(openedAtStart!, remoteFile)) {
        throw StorageConflictException('Duplicate entries'); // NON-NLS
      }
      mergeResult = mergeStoredFile(file, remoteFile);
      passwordChanged =
          acceptedAtStart != null && _adoptStoredCredentials(file, remoteFile);
      _invalidateEditors(file);
    } finally {
      remoteFile.dispose();
    }
    try {
      final ret = await persist(origin: content);
      delegate?.conflictMerged(fileSource, file, mergeResult);
      analytics.events.trackSaveConflict(success: true);
      if (passwordChanged && updateCredentials == null) {
        await _passwordChangeConfirmed(fileSource);
      }
      return ret;
    } catch (e) {
      analytics.events.trackSaveConflict(success: false);
      if (passwordChanged) {
        await _passwordChangeConfirmed(fileSource);
      }
      rethrow;
    }
  }

  KdbxOpenedFile fileForKdbxFile(KdbxFile file) =>
      _openedFilesByKdbxFile[file] ??
      (() {
        throw StateError('Missing file source for kdbxFile.');
      })();

  KdbxOpenedFile? fileForFileSource(FileSource fileSource) =>
      _openedFiles.value[fileSource];

  /// The entry [file] is open under right now, or null if it is not open.
  ///
  /// Matches the KDBX object by identity, including after [saveAs] changes
  /// the source it is open under.
  KdbxOpenedFile? _openedFileFor(KdbxFile file) {
    for (final opened in _openedFiles.value.values) {
      if (identical(opened.kdbxFile, file)) {
        return opened;
      }
    }
    return null;
  }

  /// Where [file] was opened from, or null if it is not open any more - unlike
  /// [fileForKdbxFile], which throws a `StateError`. For the callers which run
  /// long after the action they belong to, such as a snackbar's undo.
  FileSource? fileSourceForKdbxFile(KdbxFile file) =>
      _openedFilesByKdbxFile[file]?.fileSource;

  Future<KdbxOpenedFile> saveAs(
    KdbxOpenedFile oldFile,
    FileSource output,
  ) => _saveAs(
    oldFile.kdbxFile,
    () async => (
      output,
      await _saveFile(oldFile.kdbxFile, toFileSource: output),
    ),
    destinationUuid: output.uuid,
  );

  /// Goes on with [stored] if that is the same vault as [opened], with what
  /// both have. Returns null if it is another one, which changes nothing.
  ///
  /// It is the same if the key of [opened] opens it, and if its root group has
  /// the same id. That one is made at random with each new vault.
  Future<KdbxOpenedFile?> joinIfSame(
    KdbxOpenedFile opened,
    FileSource stored,
  ) async {
    if (fileForFileSource(stored) != null) {
      // Open next to this one, so there is nothing to go on with.
      return null;
    }
    final file = opened.kdbxFile;
    final content = await stored.content().last;
    if (content.source != FileContentSource.origin) {
      throw LoadFileException('Origin unavailable'); // NON-NLS
    }
    final KdbxFile other;
    try {
      other = await kdbxFormat.read(content.content, file.credentials);
    } on NotEnoughMemoryException {
      // Then nobody knows which vault it is.
      rethrow;
    } catch (e) {
      // Mostly another master password.
      _logger.info('Another vault. (${e.runtimeType})');
      return null;
    }
    try {
      if (other.body.rootGroup.uuid != file.body.rootGroup.uuid) {
        return null;
      }
      return await _saveAs(file, () async {
        while (file.saveLock.locked) {
          await file.saveLock.synchronized(() {});
        }
        _checkPendingForms(file);
        mergeStoredFile(file, other);
        _invalidateEditors(file);
        return (stored, await _saveFile(file, toFileSource: stored));
      }, destinationUuid: stored.uuid);
    } finally {
      other.dispose();
    }
  }

  Future<KdbxOpenedFile> _saveAs(
    KdbxFile file,
    Future<(FileSource, FileContent)> Function() writeDestination, {
    String? destinationUuid,
  }) => _markedSave(
    file,
    () => _withAutofillTransition(file, () async {
      final oldFile = fileForKdbxFile(file);
      Future<KdbxOpenedFile> move() async {
        // Without AutoFill, two of them can be asked for at once.
        while (_moves[file] != null) {
          await _moves[file]!.future;
        }
        final current = fileForKdbxFile(file);
        final own = _moves[file] = Completer<void>();
        try {
          final (output, content) = await writeDestination();
          return await _savedAs(current, output, content);
        } finally {
          if (_moves[file] == own) {
            _endMove(file);
          }
        }
      }

      final oldUuid = oldFile.openedFile.uuid;
      if (!_hasAutofillMirror || oldUuid == destinationUuid) {
        return move();
      }

      var revoked = false;
      final KdbxOpenedFile moved;
      try {
        moved = await _withAutofillRevoked(oldUuid, (removed) async {
          revoked = removed;
          final moved = await move();
          if (!revoked) {
            // Only now is the original no longer in use. Had the write
            // failed, it would still be open and need its key.
            revoked = await _removeAutofillCopy(
              oldUuid,
              removeKeyOnFailure: true,
            );
          }
          return moved;
        });
      } catch (_) {
        final active = _openedFileFor(file);
        if (revoked && active != null) {
          // A failed destination write can leave the original vault open.
          // Restore its accepted bytes and their matching key.
          await _syncAutofillMirror(active, active.kdbxFileContent.content);
        }
        rethrow;
      }
      await autofillMirror.moveWaitingPasskeys(oldUuid, moved.openedFile.uuid);
      if (!revoked) {
        // First, or the suggestions of the original stay as if it were locked.
        await _reportAutofillCopiesLeft({oldUuid});
      }
      await _syncAutofillMirror(moved, moved.kdbxFileContent.content);
      return moved;
    }),
  );

  Future<KdbxOpenedFile> _savedAs(
    KdbxOpenedFile oldFile,
    FileSource output,
    FileContent fileContent,
  ) async {
    fileForKdbxFile(oldFile.kdbxFile);
    final oldSource = oldFile.fileSource;
    final databaseName = oldFile.kdbxFile.body.meta.databaseName.get();
    final newOpenedFile = await appDataBloc.openedFile(
      output,
      name: databaseName,
      oldFile: oldFile.openedFile,
    );
    _hiddenVaults.remove(newOpenedFile.uuid);
    // Close All detaches vaults without waiting for destination writes or
    // app data. A late Save As must not reopen one and publish its mirror.
    final replaced = fileForKdbxFile(oldFile.kdbxFile);
    if (!identical(
      replaced.kdbxFileContent.content,
      fileContent.content,
    )) {
      // The source left behind keeps caching what was last written to it.
      _forgetAutofillKey(replaced.kdbxFileContent);
    }
    final newFile = KdbxOpenedFile(
      fileSource: output,
      openedFile: newOpenedFile,
      kdbxFile: oldFile.kdbxFile,
      kdbxFileContent: fileContent,
    );
    _openedFiles.add(
      OpenedKdbxFiles({
        ...Map.fromEntries(
          _openedFiles.value._files.entries.where(
            (entry) => entry.key != oldSource,
          ),
        ),
        newFile.fileSource: newFile,
      }),
    );
    _tellSavedAttachments(newFile.kdbxFile, output, fileContent);
    _leftBehind[oldSource] = replaced.kdbxFileContent.content;
    _endMove(newFile.kdbxFile);
    // Only the file which was left can have another password.
    _possibleCredentials[newFile.kdbxFile] = null;
    // Quick unlock is keyed by file source, so it has to follow the move.
    if (_openedFilesQuickUnlock.remove(oldSource)) {
      try {
        await _updateQuickUnlockStore(include: output);
        if (_openedFileFor(newFile.kdbxFile)?.fileSource == output) {
          _openedFilesQuickUnlock.add(output);
        }
      } on Exception catch (e, stackTrace) {
        final forget = oldSource.uuid != output.uuid;
        if (forget) {
          await _forgetQuickUnlockAfterMove();
        }
        _quickUnlockNotSaved(
          e,
          stackTrace,
          // Once the record is gone, the password is needed after a cancel too.
          onCanceled: () => forget
              ? delegate?.quickUnlockSetupFailed()
              : delegate?.quickUnlockSetupCanceled(),
        );
      }
    }
    // Everything else keyed by the source has to follow it too, or [close]
    // removes the new source and leaves the old entry behind for the life of
    // the process. For these two that means a database the user answered
    // "later" for is never asked about again, even on reopening the original
    // file, which is the opposite of what [_duplicateUuidsAnswered] promises.
    if (_duplicateUuidsPending.remove(oldSource)) {
      _duplicateUuidsPending.add(output);
    }
    if (_duplicateUuidsAnswered.remove(oldSource)) {
      _duplicateUuidsAnswered.add(output);
    }
    if (_unfinishedSaves.remove(oldSource) case final save?) {
      _unfinishedSaves[output] = save;
    }
    // Belongs to the old file, which was not saved.
    _declinedSaves.remove(oldSource);
    // What is open now is what was just saved.
    _forgetOfflineCopy(oldSource);
    analytics.trackStorage(StorageOperation.saveAs, StorageBackend.of(output));
    return newFile;
  }

  Future<KdbxOpenedFile> saveAsNewFile(
    KdbxOpenedFile oldFile,
    CloudStorageSelectorSaveResult createFileInfo,
    CloudStorageProvider cs,
  ) => _saveAs(
    oldFile.kdbxFile,
    () => _saveFileToBytes(oldFile.kdbxFile, (bytes) async {
      final entity = await cs.reach(
        () => cs.createEntity(createFileInfo, bytes),
      );
      final lastContent = entity.lastContent!;
      assert(bytes == lastContent.content);
      return (entity, lastContent);
    }),
  );

  /// Whether [source] is directly in the folder where a new vault starts. On
  /// some computers that is the one for documents, which has other files, too.
  Future<bool> isInOwnFolder(FileSource source) async {
    if (source is! FileSourceLocal ||
        source.filePickerIdentifier != null ||
        source.macOsSecureBookmark != null) {
      return false;
    }
    final folder = await PathUtils().getAppDocDirectory(ensureCreated: false);
    final path = folder.fileSystem.path;
    return path.equals(folder.path, path.dirname(source.file.path)) &&
        source.file.existsSync();
  }

  /// Deletes [old], the file from which [vault] moved to another place. Before
  /// that it reads the vault there again, and throws if it isn't complete, or
  /// if something was written to [old] since.
  Future<void> deleteMovedFile(
    KdbxOpenedFile vault,
    FileSourceLocal old,
  ) async {
    if (!await isInOwnFolder(old) || fileForFileSource(old) != null) {
      throw StateError('Not a file which was left behind.'); // NON-NLS
    }
    final stored = await fileForKdbxFile(
      vault.kdbxFile,
    ).fileSource.content(updateCache: false).last;
    if (stored.source != FileContentSource.origin ||
        !ByteUtils.eq(
          stored.content,
          fileForKdbxFile(vault.kdbxFile).kdbxFileContent.content,
        )) {
      throw StateError('The vault in the other place differs.'); // NON-NLS
    }
    final leftBehind = _leftBehind[old];
    if (leftBehind == null ||
        !ByteUtils.eq(await old.file.readAsBytes(), leftBehind)) {
      throw StateError('The old file was changed.'); // NON-NLS
    }
    await old.file.delete();
    await appDataBloc.update((builder, data) {
      builder.previousFiles.removeWhere((other) => other.uuid == old.uuid);
    });
  }

  /// The current state of [file] as an encrypted database, including changes
  /// which were not saved yet.
  ///
  /// This is no save: nothing is written anywhere, and unsaved changes stay
  /// unsaved. It still counts as a save attempt, see [_saveAttempted]: a
  /// download of the file which is still running is not applied any more. The
  /// next save or reload merges it.
  Future<Uint8List> copyToBytes(KdbxFile file) => _markedSave(file, () async {
    late final Uint8List copy;
    try {
      await _saveFileToBytes<void>(
        file,
        (bytes) async {
          copy = bytes;
          // Returning would mark all changes as saved.
          throw const _OnlyCopied();
        },
        stampSettings: false,
      );
    } on _OnlyCopied {
      // Expected, see above.
    }
    return copy;
  });

  final _savingAsPickedFile = Set<KdbxFile>.identity();

  /// Lets [create] ask for a new file and write the database to it. Returns
  /// null if the user canceled that, or if this is already running for the
  /// database. Otherwise another file picker would open after the first.
  ///
  /// The database has to be the first and only thing written. Google Drive on
  /// Android drops a new file which is written again before it was uploaded.
  Future<KdbxOpenedFile?> saveAsPickedFile(
    KdbxOpenedFile oldFile,
    Future<FileSource?> Function(Uint8List bytes) create,
  ) async {
    if (!_savingAsPickedFile.add(oldFile.kdbxFile)) {
      return null;
    }
    try {
      final saved = await _saveAs(
        oldFile.kdbxFile,
        () => _saveFileToBytes(
          oldFile.kdbxFile,
          (bytes) async {
            final output = await create(bytes);
            if (output == null) {
              throw const _SaveAsCanceled();
            }
            return (output, output.lastContent!);
          },
          // Canceling must not leave a changed file behind.
          stampSettings: false,
        ),
      );
      analytics.events.trackSave();
      return saved;
    } on _SaveAsCanceled {
      return null;
    } finally {
      _savingAsPickedFile.remove(oldFile.kdbxFile);
    }
  }

  Future<FileSource> saveLocally(FileSource? source) async {
    final file = _openedFiles.value[source];
    if (file == null) {
      throw StateError('file for $source is not open.');
    }
    final databaseName = file.kdbxFile.body.meta.databaseName.get()!;
    final localSource = await _localFileSourceForDbName(databaseName);
    return (await saveAs(file, localSource)).fileSource;
  }

  Map<String, KdbxEntry>? _entryUuidLookup;

  KdbxEntry? findEntryByUuid(String uuid) {
    final entryUuidLookup = _entryUuidLookup ??= Map.fromEntries(
      openedFilesKdbx.expand(
        (file) => file.body.rootGroup.getAllEntries().map(
          (e) => MapEntry(e.uuid.uuid, e),
        ),
      ),
    );

    return entryUuidLookup[uuid];
  }

  void clearEntryByUuidLookup() => _entryUuidLookup = null;

  /// Loads the stored version of [file] and merges it. With [downloaded], that
  /// is already here, together with what was accepted when it was loaded.
  Stream<ReloadStatus> reload(
    KdbxOpenedFile file, {
    ({FileContent accepted, FileContent origin})? downloaded,
  }) async* {
    // The merge below works on the open database itself, so unsaved edits are
    // merged along with everything else and stay dirty. Do not serialize the
    // file first: `KdbxFile.save` marks every object clean, and there is no
    // way to mark them dirty again from here (`KdbxFile.dirtyObject` alone
    // leaves the objects themselves clean, so a later save could never clear
    // the file again).
    //
    // A reload merges origin content into the open database, which makes
    // anything the origin handed out earlier stale as surely as a save would,
    // so a background load must not take this file for one nobody has touched.
    // The mark stays for the rest of the file's life. If the download fails,
    // the file is as untouched as before.
    final startingContent =
        downloaded?.accepted ??
        _openedFileFor(file.kdbxFile)?._acceptedOrigin ??
        file._acceptedOrigin;
    final unconfirmedUpgrades = _unconfirmedUpgrades[file.kdbxFile];
    final FileContent reloadedContent;
    _activeDownloads[file.kdbxFile] =
        (_activeDownloads[file.kdbxFile] ?? 0) + 1;
    try {
      yield ReloadStatus.downloading;
      reloadedContent =
          downloaded?.origin ?? await file.fileSource.content().last;
      _markSaveAttempted(file.kdbxFile);
    } finally {
      _activeDownloads[file.kdbxFile] = _activeDownloads[file.kdbxFile]! - 1;
    }
    assert(reloadedContent.source == FileContentSource.origin);
    final KdbxFile? remoteFile;
    if (ByteUtils.eq(reloadedContent.content, startingContent.content)) {
      remoteFile = null;
    } else {
      yield ReloadStatus.decrypting;
      while (file.kdbxFile.saveLock.locked) {
        await file.kdbxFile.saveLock.synchronized(() {});
      }
      if (!identical(
        _openedFileFor(file.kdbxFile)?._acceptedOrigin,
        startingContent,
      )) {
        // A save has replaced what was downloaded, maybe even with another
        // master password.
        yield ReloadStatus.didNotChange;
        return;
      }
      try {
        remoteFile = await _replaceWithUpgraded(
          file,
          startingContent,
          reloadedContent,
        );
      } catch (_) {
        // The next save must not replace a file nobody could look into, even
        // without an ETag. Its password can have been changed elsewhere.
        _needsReconciliation[startingContent] = true;
        rethrow;
      }
      if (remoteFile == null) {
        yield ReloadStatus.merged;
        return;
      }
    }

    // Keep the merge and its revision together with respect to saveTo. A
    // save or another reload may have moved the base while this was reading.
    KdbxOpenedFile? previous;
    KdbxOpenedFile? updated;
    var passwordChanged = false;
    final status = await file.kdbxFile.saveLock.synchronized(() {
      final current = _openedFileFor(file.kdbxFile);
      if (current == null ||
          current.fileSource != file.fileSource ||
          !identical(current._acceptedOrigin, startingContent)) {
        return ReloadStatus.didNotChange;
      }
      if (remoteFile != null) {
        // A pending form or failed merge can leave this revision in use.
        // Require reconciliation on the next save even without an ETag.
        _needsReconciliation[startingContent] = true;
        _checkPendingForms(file.kdbxFile);
        if (_deferDuplicateRepair(current, remoteFile)) {
          return ReloadStatus.error;
        }
        final wasKdbx3 = file.kdbxFile.header.version < KdbxVersion.V4;
        mergeStoredFile(file.kdbxFile, remoteFile);
        if (wasKdbx3 && file.kdbxFile.header.version >= KdbxVersion.V4) {
          // Only this copy has everything, and AutoFill needs a save. The merge
          // can leave nothing unsaved, or only custom data, which is not enough
          // to offer a save. See [KdbxFileUnsavedChanges.hasChangesToSave].
          file.kdbxFile.body.meta.modify(() {});
        }
        passwordChanged = _adoptStoredCredentials(file.kdbxFile, remoteFile);
        _invalidateEditors(file.kdbxFile);
      }
      previous = current;
      updated = _recordAcceptedContent(
        current,
        reloadedContent,
        replacesVaultBytes: false,
        databaseName: remoteFile == null
            ? null
            : file.kdbxFile.body.meta.databaseName.get(),
      );
      if (_unconfirmedUpgrades[file.kdbxFile] != unconfirmedUpgrades) {
        // This was downloaded before the upgrade could reach storage.
        _needsReconciliation[reloadedContent] = true;
      }
      return remoteFile == null
          ? ReloadStatus.didNotChange
          : ReloadStatus.merged;
    });
    if ((previous, updated) case (final before?, final after?)) {
      await _updateRecentName(before, after);
    }
    if (passwordChanged) {
      await _passwordChangeConfirmed(file.fileSource);
    }
    yield status;
  }

  /// Replaces a KDBX 3 database with [origin] if another device upgraded it,
  /// and the open one has nothing which is missing there. Otherwise returns
  /// the decrypted [origin], which has to be merged.
  ///
  /// AutoFill only gets a copy of bytes which were read or written as a whole.
  /// So after a merge it would have to wait for a save.
  Future<KdbxFile?> _replaceWithUpgraded(
    KdbxOpenedFile file,
    FileContent accepted,
    FileContent origin,
  ) async {
    final kdbxFile = file.kdbxFile;
    final stored = await _readStored(kdbxFile, origin.content);
    bool isCurrent() {
      final current = _openedFileFor(kdbxFile);
      return current != null &&
          current.fileSource == file.fileSource &&
          identical(current._acceptedOrigin, accepted) &&
          _pendingForms[kdbxFile]?.isNotEmpty != true &&
          !kdbxFile.isDirty &&
          !kdbxFile.saveLock.locked;
    }

    if (kdbxFile.header.version >= KdbxVersion.V4 ||
        stored.header.version < KdbxVersion.V4 ||
        !isCurrent() ||
        stored.duplicateUuidsOnOpen.isNotEmpty ||
        kdbxFile.findDuplicateUuidObjects().isNotEmpty) {
      return stored;
    }
    // If this fails, the next save must not overwrite what is stored now.
    _needsReconciliation[accepted] = true;
    if (!hasChangesMissingIn(stored, kdbxFile) &&
        await _replaceWithOrigin(
          _openedFileFor(kdbxFile)!,
          origin,
          isCurrent,
        )) {
      return null;
    }
    // The comparison changed the first one.
    return kdbxFormat.read(origin.content, stored.credentials);
  }

  Future<AttachmentProvider> attachmentProviderForFileSource(
    KdbxFile file,
  ) async {
    final appData = await appDataBloc.store.load();
    if (!appData.authPassCloudAttachmentsOrDefault) {
      _logger.info('AuthPass Cloud Attachments disabled.');
      return AttachmentProviderLocal();
    }
    final openedFile = fileForKdbxFile(file);
    final fs = openedFile.fileSource;
    if (fs is! FileSourceCloudStorage) {
      return AttachmentProviderLocal();
    }
    final provider = fs.provider;
    if (provider is! AuthPassCloudProvider) {
      return AttachmentProviderLocal();
    }
    return AttachmentProviderAuthPassCloud(
      fs: fs,
      provider: provider,
    );
  }

  /// The content of an attachment. What is in AuthPass Cloud is loaded from
  /// there, no matter where the vault is and what the settings say: they only
  /// decide about new attachments.
  ///
  /// Throws [StorageUnreachableException] without a connection, and what
  /// [AuthPassCloudProvider.loadAttachment] throws.
  Future<Uint8List> readAttachment(KdbxBinary binary) async {
    final info = attachmentInfo(binary);
    return info == null ? binary.value : await readCloudAttachment(info);
  }

  /// Like [readAttachment], also for one which is no longer in a vault.
  Future<Uint8List> readCloudAttachment(AuthPassExternalAttachment info) async {
    final cloud = authPassCloud!;
    return await cloud.reach(() => cloud.loadAttachment(info));
  }

  AuthPassCloudProvider? get authPassCloud => cloudStorageBloc
      .availableCloudStorage
      .whereType<AuthPassCloudProvider>()
      .firstOrNull;

  /// Returns null if the content of the attachment is in the vault.
  AuthPassExternalAttachment? attachmentInfo(KdbxBinary binary) =>
      AuthPassExternalAttachment.of(binary);
}

extension KdbxFileUnsavedChanges on KdbxFile {
  /// Whether to offer the user to save the file. Custom data does not count,
  /// because a failed save leaves the save counter in there changed.
  bool get hasChangesToSave => dirtyObjects.isNotEmpty || body.meta.isDirty;
}

/// Decides where new attachments go. [KdbxBloc.readAttachment] reads them.
abstract class AttachmentProvider {
  /// Throws [StorageUnreachableException] or [CloudSignInRequiredException] if
  /// it should go to AuthPass Cloud, but can't.
  Future<void> attachFile({
    required KdbxEntry entry,
    required String fileName,
    required Uint8List bytes,
  });
}

class AttachmentProviderLocal extends AttachmentProvider {
  @override
  Future<void> attachFile({
    required KdbxEntry entry,
    required String fileName,
    required Uint8List bytes,
  }) async {
    entry.createBinary(
      isProtected: false,
      name: fileName,
      bytes: bytes,
    );
  }
}

class AttachmentProviderAuthPassCloud extends AttachmentProvider {
  AttachmentProviderAuthPassCloud({
    required this.provider,
    required this.fs,
  });

  final AuthPassCloudProvider provider;
  final FileSourceCloudStorage fs;

  @override
  Future<void> attachFile({
    required KdbxEntry entry,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final attached = await attachFileToCloud(
      entry: entry,
      fileName: fileName,
      bytes: bytes,
    );
    if (attached) {
      return;
    }
    entry.createBinary(
      isProtected: false,
      name: fileName,
      bytes: bytes,
    );
  }

  Future<bool> attachFileToCloud({
    required KdbxEntry entry,
    required String fileName,
    required Uint8List bytes,
  }) async {
    _logger.info('Lets try AuthPass Cloud Attachments.');
    try {
      final attachmentInfo = await provider.reach(
        () => provider.createAttachment(
          fileSource: fs,
          bytes: bytes,
        ),
      );
      final info = [
        attachmentInfo.identifier,
        json.encode(attachmentInfo.toJson()),
      ].join();
      entry.createBinary(
        isProtected: false,
        name: fileName,
        bytes: utf8.encode(info),
      );
      return true;
    } on StorageUnreachableException catch (e) {
      _logger.info('Unable to upload attachment. ${e.details}');
      rethrow;
    } on CloudSignInRequiredException {
      _logger.info('Unable to upload attachment without a sign in.');
      rethrow;
    } catch (e, stackTrace) {
      _logger.severe('Error while uploading attachment.', e, stackTrace);
      rethrow;
    }
  }
}

/// Why a vault is only open with its copy for reading offline.
enum OfflineReason {
  noConnection,

  /// The user has to sign in to the storage, or to choose the vault there.
  noAccess,

  /// The account which is signed in doesn't have the vault.
  otherAccount,

  /// The server has another address, and AuthPass didn't find the vault there.
  moved,

  /// The storage has a problem itself, see [isServerTrouble].
  serverTrouble,

  /// The user has access, but the current version isn't open yet for another
  /// reason. For example, it has a new master password. Never from [of].
  notLoaded;

  /// Whether only the user can help, with another sign-in.
  bool get needsSignIn => this == noAccess || this == otherAccount;

  /// Null if something else is wrong, which the copy is no answer to.
  static OfflineReason? of(Object error) => switch (error) {
    StorageUnreachableException() => noConnection,
    StorageOtherAccountException() => otherAccount,
    StorageAccessRequiredException() => noAccess,
    StorageMovedException() => moved,
    _ when isServerTrouble(error) => serverTrouble,
    _ => null,
  };
}

/// What this device has of a vault, see [KdbxBloc.offlineCopies].
class OfflineCopy {
  const OfflineCopy({
    required this.savedAt,
    required this.reason,
    this.signInMarker,
    this.needsUser = false,
  });

  /// When the copy was the same as the stored file, if that is known.
  final DateTime? savedAt;
  final OfflineReason reason;

  /// The [CloudStorageProvider.signInMarker] when AuthPass got [reason]. With
  /// [OfflineReason.noAccess], the storage doesn't accept that sign-in any more.
  /// Trying again with a wrong password can lock an account.
  final Object? signInMarker;

  /// Whether the current version has another master password or needs a repair.
  /// Waiting doesn't help then, and trying would only decrypt it for nothing.
  final bool needsUser;
}

/// How [KdbxBloc.loadOfflineCopies] ended.
enum OfflineLoadResult {
  done,

  /// At least one storage still can't be reached.
  offline,

  /// At least one storage still has a problem.
  serverTrouble,

  /// A vault has to wait, because somebody edits an entry or saves.
  editing,

  /// Entries of a vault share a UUID. AuthPass asks about that by itself.
  needsRepair,
}

/// How [KdbxBloc.loadChange] ended.
enum LoadedChange {
  /// There is nothing new, or nothing AuthPass can load.
  none,

  /// The new version replaced the open one.
  replaced,

  /// The new version is merged with what isn't saved yet.
  merged,

  /// Somebody is editing or saving, or an app waits for a login. So this has to
  /// be tried again soon.
  waiting,

  /// The storage didn't answer, or refused to.
  unavailable,
}

enum ReloadStatus {
  error,
  downloading,
  decrypting,
  didNotChange,
  merged,
}

class KdbxReadArgs {
  KdbxReadArgs(this.content, this.credentials);

  final Uint8List content;
  final Credentials credentials;
}
