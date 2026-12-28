import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_passkey/waiting_passkey.dart';
import 'package:autofill_shared/autofill_manifest.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_foundation/path_provider_foundation.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';
import 'package:uuid/uuid.dart';

final _logger = Logger('autofill_mirror');

/// Keeps a copy of the vaults enabled for autofill where the credential
/// provider extension can reach them.
///
/// The extension cannot resolve the security scoped bookmarks the app opens
/// files with, and it cannot ask the app for anything — the app is usually not
/// running. So the app mirrors each enabled vault into the shared app group
/// container and caches the post-KDF transformed key in a shared keychain
/// access group. See docs/autofill/plan.md.
///
/// The extension never changes a copy. On iOS it puts each new passkey into a
/// file of its own beside them, see [waitingPasskeys].
///
/// iOS, and macOS builds with an AutoFill extension. Every method is a no-op
/// elsewhere.
class AutofillMirror {
  AutofillMirror({
    required Future<String?> Function() appGroup,
    PathProviderFoundation? pathProvider,
    BiometricStorage? biometricStorage,
  }) : _loadAppGroup = appGroup,
       _pathProvider = pathProvider,
       _biometricStorage = biometricStorage ?? BiometricStorage();

  /// Set on macOS once it is known that this build has an extension.
  MacAutofill? macAutofill;

  /// Asked before every publication. On macOS copies are only made after the
  /// user turned AutoFill on.
  Future<bool> Function()? mayPublish;

  /// Asks the iOS build for its app group, e.g. `group.design.codeux.authpass`.
  final Future<String?> Function() _loadAppGroup;

  String? _appGroupCache;

  /// The app group of this build, or null if it has none. Doubles as the
  /// keychain access group: an app group identifier is a valid
  /// `kSecAttrAccessGroup` and, unlike a `keychain-access-groups` entry, needs
  /// no team id prefix.
  ///
  /// Never replace a missing one with a default. It could be the group of
  /// another installed AuthPass.
  Future<String?> _appGroup() async {
    if (macAutofill case final mac?) {
      return mac.appGroup;
    }
    final group = _appGroupCache ??= await _loadAppGroup();
    return group == null || group.isEmpty ? null : group;
  }

  /// For the keychain, which would otherwise use the group of the app alone.
  Future<String> _keychainGroup() async =>
      await _appGroup() ??
      (throw StateError('This build has no app group.')); // NON-NLS

  /// Constructed lazily, and only on iOS. `path_provider_foundation` is
  /// FFI-based and `dlopen`s Foundation.framework the moment it is
  /// instantiated — so building it eagerly here, as this constructor once
  /// did, made every database open on *Android* fail with "Failed to load
  /// dynamic library '/System/Library/Frameworks/Foundation.framework'". The
  /// platform check in [container] has to run before this exists.
  PathProviderFoundation? _pathProvider;
  final BiometricStorage _biometricStorage;

  /// New accounts belong to immutable revisions. Adding and deleting them
  /// needs no biometric prompt. Only the extension reads the cached keys.
  @NonNls
  static const _keyStorePrefix = 'AutofillTransformedKeys_';

  @NonNls
  static const _vaultsDirName = 'vaults';

  @NonNls
  static const _revisionsDirName = 'vaults/revisions';

  @NonNls
  static const _vaultExtension = '.kdbx';

  /// Names shared with AutofillVaultStore.swift in the iOS extension.
  @NonNls
  static const _waitingDirName = 'new_passkeys';

  @NonNls
  static const _waitingKeyPrefix = 'AutofillNewPasskey_';

  /// Names shared with AutofillFiles.swift in the macOS extension.
  @NonNls
  static const lockMarkerFileName = 'autofill_lock';

  @NonNls
  static const settingsFileName = 'autofill_settings.json';

  @NonNls
  static const switchedOnFileName = 'autofill_switched_on';

  // Only the app writes. Serialize its read-modify-publish sequences so two
  // vaults cannot replace the same manifest from different starting points.
  static final _writes = Lock();

  Directory? _containerCache;

  /// The app group container, or null when there is none — every platform
  /// except iOS and macOS, and builds whose entitlements lack the group.
  ///
  /// Answered without `dart:io`, which throws rather than reporting a platform
  /// on the web. Every other method funnels through here, so this one check
  /// keeps the whole mirror inert elsewhere.
  /// A lookup error propagates so revocation can report that it failed.
  Future<Directory?> container() async {
    if (_containerCache != null) {
      return _containerCache;
    }
    if (macAutofill case final mac?) {
      return _containerCache = Directory(mac.container);
    }
    if (!AuthPassPlatform.isIOS) {
      return null;
    }
    final group = await _appGroup();
    if (group == null) {
      _logger.warning('This build does not name its app group.');
      return null;
    }
    final provider = _pathProvider ??= PathProviderFoundation();
    final path = await provider.getContainerPath(appGroupIdentifier: group);
    if (path == null) {
      _logger.warning(
        'No container for $group — is the app group entitlement '
        'missing from this build?',
      );
      return null;
    }
    return _containerCache = Directory(path);
  }

  Future<bool> get isAvailable async {
    try {
      return await container() != null;
    } catch (e, stackTrace) {
      _logger.warning('Unable to resolve app group container.', e, stackTrace);
      return false;
    }
  }

  /// Writes [bytes] and their transformed key so the extension can
  /// open it, and records it in the manifest.
  ///
  /// [bytes] is the exact content written to (or read from) the file source,
  /// so the mirror always matches a revision that really exists — writing
  /// freshly serialized bytes would rotate the salts again and invalidate the
  /// key we just cached.
  ///
  /// Silently does nothing when there is no container. Never throws for
  /// autofill reasons: failing to mirror must not fail a save.
  Future<bool> syncFile({
    required String fileUuid,
    required String name,
    required TransformedKeyCredentials? credentials,
    required Uint8List bytes,
    bool canTakePasskeys = false,
  }) => _writes.synchronized(() async {
    try {
      final dir = await container();
      if (dir == null || credentials == null) {
        return false;
      }
      if (await mayPublish?.call() == false) {
        return false;
      }
      final previous = await _readManifest(dir);
      final revision = 'revision-${const Uuid().v4()}'; // NON-NLS
      final fileName =
          '$_revisionsDirName/$revision$_vaultExtension'; // NON-NLS
      final vault = File(p.join(dir.path, fileName));
      final next = previous.withEntry(
        AutofillManifestEntry(
          fileUuid: fileUuid,
          name: name,
          fileName: fileName,
          updatedAt: DateTime.now().toUtc(),
          kdfFingerprint: credentials.kdfFingerprint,
          revision: revision,
          canTakePasskeys: canTakePasskeys,
        ),
      );
      try {
        await vault.parent.create(recursive: true);
        // The extension cannot discover this file until the manifest commit.
        await vault.writeAsBytes(bytes, flush: true);
        await _storeKey(revision, credentials);
        await _publishManifest(dir, next);
      } catch (e, stackTrace) {
        _logger.warning(
          'Unable to publish $fileUuid for autofill.',
          e,
          stackTrace,
        );
        await _cleanVaults(dir, previous);
        return false;
      }
      await _removeLegacyEntry(dir, previous.byFileUuid(fileUuid));
      await _cleanVaults(dir, next);
      _logger.fine('Mirrored $fileUuid (${bytes.length} bytes) for autofill.');
      return true;
    } catch (e, stackTrace) {
      _logger.warning(
        'Unable to mirror $fileUuid for autofill.',
        e,
        stackTrace,
      );
      return false;
    }
  });

  /// Drops a vault from the manifest. Returns false if revocation could not
  /// be committed and the previous revision may still be available.
  ///
  /// With [removeKeyOnFailure] the key of that revision is deleted in this
  /// case. The keychain does not need the disk space a manifest does, and the
  /// extension skips a vault without a key. Only for a vault which goes away
  /// whether or not this succeeds: one which stays enabled needs its key.
  Future<bool> removeFile(
    String fileUuid, {
    bool removeKeyOnFailure = false,
  }) => _writes.synchronized(() async {
    AutofillManifestEntry? old;
    try {
      final dir = await container();
      if (dir == null) {
        return true;
      }
      final manifest = await _readManifest(dir);
      old = manifest.byFileUuid(fileUuid);
      if (old == null) {
        await _cleanVaults(dir, manifest);
        return true;
      }
      final next = manifest.withoutFileUuid(fileUuid);
      await _publishManifest(dir, next);
      await _removeLegacyEntry(dir, old);
      await _cleanVaults(dir, next);
      return true;
    } catch (e, stackTrace) {
      _logger.warning('Unable to un-mirror $fileUuid.', e, stackTrace);
      if (removeKeyOnFailure && old != null) {
        await _removeKeys([old]);
        // The unchanged manifest does not tell an unlocked extension.
        await markLocked();
      }
      return false;
    }
  });

  /// Revokes every vault. Returns false if the previous manifest may still
  /// be available to the extension. The keys of the vaults it lists are
  /// deleted even then, as in [removeFile].
  Future<bool> clear() => _writes.synchronized(() async {
    var entries = <AutofillManifestEntry>[];
    try {
      final dir = await container();
      if (dir == null) {
        return true;
      }
      // Read only to find legacy pairs by name. Revoking everything must not
      // wait on a manifest this version cannot parse - one written by a newer
      // build, say - or it could never be revoked from here at all.
      try {
        entries = (await _readManifest(dir)).entries;
      } catch (e, stackTrace) {
        _logger.warning(
          'Replacing an unreadable autofill manifest.',
          e,
          stackTrace,
        );
      }
      final empty = AutofillManifest(entries: []);
      await _publishManifest(dir, empty);
      for (final entry in entries) {
        await _removeLegacyEntry(dir, entry);
      }
      await _cleanVaults(dir, empty);
      return true;
    } catch (e, stackTrace) {
      _logger.warning('Unable to clear the autofill mirror.', e, stackTrace);
      await _removeKeys(entries);
      await markLocked();
      return false;
    }
  });

  /// Ends the time in which the macOS extension fills without Touch ID. The
  /// copies stay, so that it can be unlocked again.
  ///
  /// The extension only looks for a difference, in the content or the date.
  /// Never throws, and does not wait for a publication in progress.
  Future<void> markLocked() async {
    if (macAutofill == null) {
      return;
    }
    File? marker;
    try {
      final dir = await container();
      if (dir == null) {
        return;
      }
      marker = File(p.join(dir.path, lockMarkerFileName));
      await _replace(marker, const Uuid().v4());
    } catch (e, stackTrace) {
      _logger.warning('Unable to write the lock marker.', e, stackTrace);
      if (marker != null) {
        await _touchLockMarker(marker);
      }
    }
  }

  /// Changes the marker on a full disk, where no content can be written.
  Future<void> _touchLockMarker(File marker) async {
    try {
      if (!marker.existsSync()) {
        await marker.create();
      }
      await marker.setLastModified(DateTime.now());
      // The extension watches the folder, which a new date does not change.
      final moved = await marker.rename('${marker.path}.moved'); // NON-NLS
      await moved.rename(marker.path);
    } catch (e, stackTrace) {
      _logger.warning('Unable to change the lock marker.', e, stackTrace);
    }
  }

  /// Leaves a note that the app knows whether AutoFill is on.
  ///
  /// macOS can start the extension before the app has noticed. Without the note
  /// the extension says that AuthPass has to be opened first, instead of that
  /// there is no database. Never throws: only that message depends on it.
  Future<void> noteSwitchedOn(bool isOn) async {
    try {
      final dir = await container();
      if (dir == null) {
        return;
      }
      final note = File(p.join(dir.path, switchedOnFileName));
      if (isOn) {
        await note.create();
      } else if (note.existsSync()) {
        await note.delete();
      }
    } catch (e, stackTrace) {
      _logger.warning('Unable to note the AutoFill switch.', e, stackTrace);
    }
  }

  /// Seconds for which the macOS extension reuses one Touch ID.
  Future<int> reuseSeconds() async {
    try {
      final dir = await container();
      if (dir == null) {
        return MacAutofill.defaultReuseSeconds;
      }
      final file = File(p.join(dir.path, settingsFileName));
      if (!file.existsSync()) {
        return MacAutofill.defaultReuseSeconds;
      }
      final seconds = switch (json.decode(await file.readAsString())) {
        {'reuseSeconds': final int seconds} => seconds, // NON-NLS
        _ => 0,
      };
      return MacAutofill.reuseChoices.contains(seconds) ? seconds : 0;
    } catch (e, stackTrace) {
      // What the extension does as well.
      _logger.warning('Unable to read the AutoFill settings.', e, stackTrace);
      return 0;
    }
  }

  /// Throws if it could not be stored.
  Future<void> setReuseSeconds(int seconds) async {
    final dir = (await container())!;
    await _replace(
      File(p.join(dir.path, settingsFileName)),
      json.encode({'reuseSeconds': seconds}), // NON-NLS
    );
  }

  Future<void> _replace(File file, String content) async {
    final staged = File('${file.path}.next'); // NON-NLS
    await staged.writeAsString(content, flush: true);
    await staged.rename(file.path);
  }

  /// What the mirror holds, or an empty manifest.
  ///
  /// An unreadable manifest is shown as empty. Writers propagate I/O and
  /// format version errors before altering any published revision.
  Future<AutofillManifest> readManifest() async {
    try {
      final dir = await container();
      if (dir == null) {
        return AutofillManifest(entries: []);
      }
      return await _readManifest(dir);
    } catch (e, stackTrace) {
      _logger.warning(
        'Unable to read the autofill manifest.',
        e,
        stackTrace,
      );
      return AutofillManifest(entries: []);
    }
  }

  File _manifestFile(Directory dir) =>
      File(p.join(dir.path, AutofillManifest.fileName));

  Future<AutofillManifest> _readManifest(Directory dir) async {
    final String encoded;
    try {
      encoded = await _manifestFile(dir).readAsString();
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode != 2) {
        rethrow;
      }
      return AutofillManifest(entries: []);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(encoded);
    } on FormatException catch (error, stackTrace) {
      // Older versions overwrote this file directly. Restore the index when
      // opening a vault after a legacy write left incomplete JSON.
      _logger.warning(
        'The autofill manifest contains invalid JSON.', // NON-NLS
        error,
        stackTrace,
      );
      return AutofillManifest(entries: []);
    }
    return AutofillManifest.fromJson(
      (decoded as Map<Object?, Object?>).cast<String, Object?>(),
    );
  }

  Future<void> _publishManifest(
    Directory dir,
    AutofillManifest manifest,
  ) => _replace(_manifestFile(dir), manifest.encode());

  Future<void> _cleanVaults(Directory dir, AutofillManifest manifest) async {
    final active = manifest.entries.map((entry) => entry.keyId).toSet();
    await _cleanDirectory(
      Directory(p.join(dir.path, _revisionsDirName)),
      active,
    );
    // A legacy filename preserves its generated UUID. If the app was killed
    // just after the manifest switch, this is where cleanup finds the old key.
    await _cleanDirectory(
      Directory(p.join(dir.path, _vaultsDirName)),
      active,
      legacy: true,
    );
  }

  Future<void> _cleanDirectory(
    Directory directory,
    Set<String> active, {
    bool legacy = false,
  }) async {
    try {
      if (!directory.existsSync()) {
        return;
      }
      await for (final file in directory.list(followLinks: false)) {
        final keyId = p.basenameWithoutExtension(file.path);
        if (file is File &&
            p.extension(file.path) == _vaultExtension &&
            !active.contains(keyId) &&
            (!legacy || Uuid.isValidUUID(fromString: keyId))) {
          await _removeRevision(keyId, file);
        }
      }
    } catch (e, stackTrace) {
      _logger.warning('Unable to scan old autofill revisions.', e, stackTrace);
    }
  }

  Future<void> _removeLegacyEntry(
    Directory dir,
    AutofillManifestEntry? entry,
  ) async {
    if (entry == null || entry.revision != null) {
      return;
    }
    final fileName = '${_sanitize(entry.fileUuid)}$_vaultExtension'; // NON-NLS
    await _removeRevision(
      entry.fileUuid,
      File(p.join(dir.path, _vaultsDirName, fileName)),
    );
  }

  Future<void> _removeRevision(String keyId, File file) async {
    try {
      // Keep the file as a cleanup record if the keychain is unavailable.
      await _deleteKey(keyId);
      if (file.existsSync()) {
        await file.delete();
      }
    } catch (e, stackTrace) {
      _logger.warning('Unable to remove an autofill revision.', e, stackTrace);
    }
  }

  // --- new passkeys of the extension -----------------------------------------

  /// The uuids of the vaults with new passkeys. A vault can have another uuid by
  /// now. Never throws.
  Future<List<String>> vaultsWithWaitingPasskeys() async {
    try {
      final dir = await container();
      final folder = dir == null
          ? null
          : Directory(p.join(dir.path, _waitingDirName));
      if (folder == null || !folder.existsSync()) {
        return const [];
      }
      return [
        for (final item in folder.listSync(followLinks: false)) ...[
          if (item is Directory) ...[
            p.basename(item.path),
          ],
        ],
      ];
    } catch (e, stackTrace) {
      _logger.warning('Unable to look for new passkeys.', e, stackTrace);
      return const [];
    }
  }

  /// After a vault got another uuid. With [onlyFor], passkeys of another vault
  /// stay, and those which cannot be read. Never throws.
  Future<void> moveWaitingPasskeys(
    String fromUuid,
    String toUuid, {
    KdbxFile? onlyFor,
  }) async {
    try {
      final dir = await container();
      if (dir == null || fromUuid == toUuid) {
        return;
      }
      Directory folder(String uuid) =>
          Directory(p.join(dir.path, _waitingDirName, _sanitize(uuid)));
      final from = folder(fromUuid);
      if (!from.existsSync()) {
        return;
      }
      final files = onlyFor == null
          ? from.listSync(followLinks: false)
          : [
              for (final passkey in await waitingPasskeys(fromUuid)) ...[
                if (WaitingPasskey.isFor(onlyFor, passkey.entry)) ...[
                  passkey._file,
                ],
              ],
            ];
      final to = await folder(toUuid).create(recursive: true);
      for (final file in files) {
        if (file is File) {
          await file.rename(p.join(to.path, p.basename(file.path)));
        }
      }
    } catch (e, stackTrace) {
      _logger.warning('Unable to move new passkeys.', e, stackTrace);
    }
  }

  /// Sets aside the new passkeys which nobody can open any more, because the key
  /// is missing or the file is damaged. Returns whether there were any, so that
  /// the user is told once. Never throws.
  Future<bool> setAsideUnreadablePasskeys(String fileUuid) async {
    var found = false;
    await _readWaiting(fileUuid, (file) async {
      await file.rename('${file.path}.unreadable'); // NON-NLS
      found = true;
    });
    return found;
  }

  /// The passkeys which the iOS extension created for a vault and which are not
  /// in it yet. Leaves out what cannot be read. Never throws.
  Future<List<WaitingPasskeyFile>> waitingPasskeys(String fileUuid) =>
      _readWaiting(fileUuid, null);

  Future<List<WaitingPasskeyFile>> _readWaiting(
    String fileUuid,
    Future<void> Function(File file)? onUnreadable,
  ) async {
    final waiting = <WaitingPasskeyFile>[];
    try {
      final dir = await container();
      if (dir == null) {
        return waiting;
      }
      final folder = Directory(
        p.join(dir.path, _waitingDirName, _sanitize(fileUuid)),
      );
      if (!folder.existsSync()) {
        return waiting;
      }
      await for (final file in folder.list(followLinks: false)) {
        if (file is! File || p.extension(file.path) != _vaultExtension) {
          continue;
        }
        final id = p.basenameWithoutExtension(file.path);
        try {
          final secret = await _waitingKey(id, (store) => store.read());
          // The extension stores the key first, so it does not come later.
          if (secret == null) {
            await onUnreadable?.call(file);
            continue;
          }
          final bytes = await file.readAsBytes();
          final KdbxEntry entry;
          try {
            entry = await WaitingPasskey.open(
              bytes,
              secret: base64.decode(secret),
            );
          } on FormatException {
            _logger.warning('A new passkey is damaged.');
            await onUnreadable?.call(file);
            continue;
          }
          waiting.add(WaitingPasskeyFile._(id, file, entry));
        } catch (_) {
          // Without the error. Perhaps it can be read later.
          _logger.warning('Unable to read a new passkey.');
        }
      }
    } catch (e, stackTrace) {
      _logger.warning('Unable to look for new passkeys.', e, stackTrace);
    }
    return waiting;
  }

  /// Only once the saved vault has the passkey. Never throws.
  Future<void> removeWaitingPasskey(WaitingPasskeyFile passkey) async {
    try {
      // In this order. A key without its file is of no use to anybody.
      await passkey._file.delete();
      await _waitingKey(passkey.id, (store) => store.delete());
    } catch (e, stackTrace) {
      _logger.warning('Unable to remove a saved passkey.', e, stackTrace);
    }
  }

  /// The extension asks for Face ID before it uses such a key. The app does not
  /// need to, because the vault is open.
  @NonNls
  Future<T> _waitingKey<T>(
    String id,
    Future<T> Function(BiometricStorageFile store) action,
  ) async {
    final store = await _biometricStorage.getStorage(
      '$_waitingKeyPrefix$id',
      options: StorageFileInitOptions(
        authenticationRequired: false,
        darwinKeychainAccessGroup: await _keychainGroup(),
      ),
    );
    try {
      return await action(store);
    } finally {
      await store.dispose();
    }
  }

  // --- the transformed key cache ---------------------------------------------

  /// The keychain item one cached key lives in: one per revision, or per file
  /// uuid for a pair an older version wrote.
  ///
  /// `biometryCurrentSet` and `WhenPasscodeSetThisDeviceOnly` — the default
  /// `darwinBiometricOnly` in `biometric_storage`, taken deliberately. So a key
  /// never leaves this device, cannot be reached with the passcode, and does
  /// not survive re-enrolling Face ID. It is also only as powerful as the vault
  /// revision it belongs to: the next save rotates the kdf salt and strands it.
  @NonNls
  Future<BiometricStorageFile> _keyStore(String keyId) async =>
      await _biometricStorage.getStorage(
        '$_keyStorePrefix$keyId',
        options: StorageFileInitOptions(
          darwinKeychainAccessGroup: await _keychainGroup(),
        ),
      );

  /// Succeeds when there is no such key.
  Future<void> _deleteKey(String keyId) async {
    final store = await _keyStore(keyId);
    try {
      await store.delete();
    } finally {
      await store.dispose();
    }
  }

  /// Leaves the copies and the manifest as they are. Never throws.
  Future<void> _removeKeys(Iterable<AutofillManifestEntry> entries) async {
    for (final entry in entries) {
      try {
        await _deleteKey(entry.keyId);
      } catch (e, stackTrace) {
        _logger.warning('Unable to remove an autofill key.', e, stackTrace);
      }
    }
  }

  @NonNls
  Future<void> _storeKey(
    String keyId,
    TransformedKeyCredentials credentials,
  ) async {
    final store = await _keyStore(keyId);
    try {
      await store.write(
        json.encode({
          'transformedKey': base64.encode(
            credentials.transformedKey,
          ), // NON-NLS
          'kdfFingerprint': credentials.kdfFingerprint, // NON-NLS
        }),
      );
    } finally {
      await store.dispose();
    }
  }

  /// File uuids are generated, but they end up in a path — do not trust them.
  static String _sanitize(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_'); // NON-NLS
}

/// One passkey of [AutofillMirror.waitingPasskeys].
class WaitingPasskeyFile {
  WaitingPasskeyFile._(this.id, this._file, this.entry);

  final String id;
  final File _file;
  final KdbxEntry entry;
}
