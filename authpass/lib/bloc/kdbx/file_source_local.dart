import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/safe_file_write.dart';
import 'package:authpass/utils/uuid_util.dart';
import 'package:clock/clock.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:kdbx/kdbx.dart' show ByteUtils;
import 'package:logging/logging.dart';
import 'package:macos_secure_bookmarks/macos_secure_bookmarks.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('file_source_local');

const fileSystem = LocalFileSystem();

const _androidProviderPrefix = 'com.android.'; // NON-NLS

/// Apps which offer their files in the file picker of Android.
const _androidStorageApps = {
  'com.google.android.apps.docs': 'Google Drive', // NON-NLS
  'com.microsoft.skydrive': 'OneDrive', // NON-NLS
  'com.dropbox': 'Dropbox', // NON-NLS
  'org.nextcloud': 'Nextcloud', // NON-NLS
};

const _iCloudDrive = 'iCloud Drive'; // NON-NLS

class FileSourceLocal extends FileSource {
  FileSourceLocal(
    this.file, {
    super.databaseName,
    required super.uuid,
    this.macOsSecureBookmark,
    this.filePickerIdentifier,
    super.initialCachedContent,
    DateTime? createdAt,
  }) : _createdAt = createdAt;

  /// Lets the user choose where to create a file with [bytes]. Returns null if
  /// that was canceled.
  static Future<FileSourceLocal?> createWithFilePicker({
    required String fileName,
    required Uint8List bytes,
    required String uuid,
    String? databaseName,
  }) async {
    final fileInfo = await FilePickerWritable().openFileForCreate(
      fileName: fileName,
      writer: (file) async {
        await file.writeAsBytes(bytes, flush: true);
      },
    );
    if (fileInfo == null) {
      _logger.info('User cancelled file picker.');
      return null;
    }
    return FileSourceLocal(
      localFile(fileInfo.fileName ?? fileName),
      databaseName: databaseName,
      uuid: uuid,
      filePickerIdentifier: fileInfo.toJsonString(),
      initialCachedContent: FileContent(
        bytes,
        null,
        FileContentSource.memoryCache,
      ),
      createdAt: clock.now(),
    );
  }

  static File localFile(String path) => (const LocalFileSystem()).file(path);

  final File file;

  /// on macos a secure bookmark is required, if we are in a sandbox.
  final String? macOsSecureBookmark;

  /// stores the complete json [FileInfo] from [FilePickerWritable]
  /// for backward compatibility might also only contains [FileInfo.identifier]
  final String? filePickerIdentifier;

  /// When [createWithFilePicker] created the file. Not known after a restart.
  final DateTime? _createdAt;

  /// How long to wait before looking whether a new file is still there. It took
  /// Google Drive up to three seconds to drop one.
  @visibleForTesting
  static Duration createdFileCheckDelay = const Duration(seconds: 5);

  @visibleForTesting
  static RecoveryCopies recoveryCopies = RecoveryCopies();

  FileInfo? _filePickerInfo;

  FileInfo? get filePickerInfo {
    if (_filePickerInfo != null) {
      return _filePickerInfo;
    }
    if (filePickerIdentifier != null &&
        filePickerIdentifier!.startsWith(CharConstants.curlyOpen)) {
      return _filePickerInfo = FileInfo.fromJson(
        json.decode(filePickerIdentifier!) as Map<String, dynamic>,
      );
    }
    return null;
  }

  @NonNls
  @override
  String get typeDebug => '$runtimeType:$typeDebugFilePicker';

  /// Never throws, because the log uses it.
  @NonNls
  String get typeDebugFilePicker {
    try {
      final uri = filePickerInfo?.uri;
      if (uri == null) {
        return macOsSecureBookmark != null ? 'macos' : 'internal';
      }
      if (AuthPassPlatform.isIOS && uri.contains('CloudDocs')) {
        return 'icloud';
      }
      final parsed = Uri.parse(uri);
      return '${parsed.scheme}:${parsed.host}';
    } catch (_) {
      return 'unreadable';
    }
  }

  @override
  Stream<FileContent> load() async* {
    yield await _accessFile((f) async => FileContent(await f.readAsBytes()));
  }

  Future<T> _accessFile<T>(Future<T> Function(File file) cb) async {
    if ((AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) &&
        filePickerIdentifier != null) {
      final oldFileInfo = filePickerInfo;
      final identifier = oldFileInfo?.identifier ?? filePickerIdentifier!;
      return await FilePickerWritable().readFile(
        identifier: identifier,
        reader: (fileInfo, file) async {
          _logger.finest('Got uri: ${fileInfo.uri}');
          if (fileInfo.identifier != identifier) {
            _logger.severe('Identifier changed. panic. $this');
          }
          return await cb(fileSystem.file(file.path));
        },
      );
    } else if (AuthPassPlatform.isMacOS && macOsSecureBookmark != null) {
      final resolved = await SecureBookmarks().resolveBookmark(
        macOsSecureBookmark!,
      );
      _logger.finer('Reading from secure  bookmark. ($resolved)');
      if (resolved != file) {
        _logger.warning(
          'Stored secure bookmark resolves to a different file than'
          ' we originally opened. $this',
        );
      }
      final access = await SecureBookmarks()
          .startAccessingSecurityScopedResource(resolved);
      _logger.fine('startAccessingSecurityScopedResource: $access');
      try {
        return await cb(fileSystem.file(resolved.path));
      } finally {
        await SecureBookmarks().stopAccessingSecurityScopedResource(resolved);
      }
    } else if (AuthPassPlatform.isIOS && !file.existsSync()) {
      // On iOS we must not store the absolute path, but since we do, try to
      // load it relative from application support.
      _logger.fine(
        'iOS file ${file.path} no longer exists, checking new paths',
      );
      final docDir = (await PathUtils().getAppDocDirectory(
        ensureCreated: true,
      )).childFile(file.basename);
      if (docDir.existsSync()) {
        _logger.fine('${file.path} exists at ${docDir.path}.');
        return cb(docDir);
      }

      final newFile = (await PathUtils().getAppDataDirectory()).childFile(
        file.basename,
      );
      _logger.fine(
        'iOS file ${file.path} no longer exists, checking ${newFile.path}',
      );
      if (newFile.existsSync()) {
        _logger.fine('... exists, moving to ${docDir.path}');
        final renamed = newFile.renameSync(docDir.path);
        return cb(renamed);
      }
    }
    return cb(file);
  }

  @override
  String get displayPath => filePickerInfo?.uri ?? file.absolute.path;

  @override
  String? storageName(AppLocalizations loc) {
    if (filePickerIdentifier == null) {
      return loc.databaseStorageDevice;
    }
    // The system file picker also offers files of cloud storage apps. Only the
    // document providers which are part of Android are known to be local.
    final uri = Uri.tryParse(filePickerInfo?.uri ?? CharConstants.empty);
    if (uri != null && uri.host.startsWith(_androidProviderPrefix)) {
      return loc.databaseStorageDevice;
    }
    return null;
  }

  @override
  String location(AppLocalizations loc) {
    if (filePickerIdentifier == null) {
      if (AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS) {
        // Everything else is chosen with the file picker.
        return loc.vaultLocationApp;
      }
      return folderLocation(loc, file.absolute.path);
    }
    try {
      final uri = Uri.parse(filePickerInfo?.uri ?? filePickerIdentifier!);
      // On a Mac, a file which was opened in the Finder has this as well.
      final isFile = uri.isScheme('file') && uri.host.isEmpty; // NON-NLS
      // Another app can send an address which is no path, with a `#` in it.
      final isPath = isFile && !uri.hasQuery && !uri.hasFragment;
      if (isPath && !AuthPassPlatform.isIOS) {
        return folderLocation(loc, uri.toFilePath());
      }
      return pickedLocation(loc, uri);
    } on FormatException {
      return loc.vaultLocationOther;
    }
  }

  /// The location of a file on a computer.
  @visibleForTesting
  @NonNls
  static String folderLocation(
    AppLocalizations loc,
    String filePath, {
    path.Context? context,
  }) {
    final paths = context ?? path.context;
    final folders = paths.split(paths.dirname(filePath)).skip(1).toList();
    if (_iCloudLocation(loc, folders) case final location?) {
      return location;
    }
    // The sandbox of the Mac app, which nobody finds under this name.
    if (folders.contains('Containers') && folders.contains('Library')) {
      return loc.vaultLocationApp;
    }
    final withoutName =
        // Flatpak only shows its own link to the file, in `/run/user/1000/doc`.
        paths.isWithin('/run/user', filePath) ||
        // The home folder has the name of the user.
        folders.length > 1 &&
            const {'home', 'Users'}.contains(folders[folders.length - 2]);
    return FileSource.locationInFolder(
      loc,
      loc.databaseStorageDevice,
      withoutName ? null : folders.lastOrNull,
    );
  }

  /// The location of a file which was chosen in the file picker of a phone.
  @visibleForTesting
  @NonNls
  static String pickedLocation(AppLocalizations loc, Uri uri) {
    if (uri.isScheme('file')) {
      final segments = uri.pathSegments;
      return _iCloudLocation(
            loc,
            segments.take(segments.length - 1).toList(),
          ) ??
          loc.vaultLocationFilesApp;
    }
    if (!uri.isScheme('content')) {
      return loc.vaultLocationOther;
    }
    if (uri.host.startsWith(_androidProviderPrefix)) {
      if (uri.host == 'com.android.providers.downloads.documents') {
        return loc.vaultLocationDownloads;
      }
      // Such as `primary:Documents/Private/vault.kdbx`. Others only have a
      // number.
      final folders = uri.host == 'com.android.externalstorage.documents'
          ? (uri.pathSegments.lastOrNull ?? '').split(':').last.split('/')
          : const <String>[];
      return FileSource.locationInFolder(
        loc,
        loc.databaseStorageDevice,
        folders.length < 2 ? null : folders[folders.length - 2],
      );
    }
    for (final MapEntry(:key, :value) in _androidStorageApps.entries) {
      if (uri.host == key || uri.host.startsWith('$key.')) {
        return value;
      }
    }
    return loc.vaultLocationOther;
  }

  @NonNls
  static String? _iCloudLocation(AppLocalizations loc, List<String> folders) {
    final root = folders.indexOf('com~apple~CloudDocs');
    return root < 0
        ? null
        : FileSource.locationInFolder(
            loc,
            _iCloudDrive,
            folders.skip(root + 1).lastOrNull,
          );
  }

  @override
  String get displayNameFromPath =>
      filePickerInfo?.fileName ?? path.basenameWithoutExtension(displayPath);

  /// Shared with the copy under another name, as it is the same file.
  var _lastWrite = _LastWrite();

  @override
  Future<bool> wasReplaced(FileContent accepted) => _accessFile(
    (f) async =>
        f.existsSync() &&
        !ByteUtils.eq(await f.readAsBytes(), accepted.content),
  );

  /// Not every file can be replaced as a whole. If the disk is full, a write
  /// in place leaves a part of the new file, which can end in the old one.
  @override
  bool isLeftover(Uint8List current, Uint8List previous) {
    final failed = _lastWrite.failed;
    if (failed == null ||
        ByteUtils.eq(current, failed) ||
        ByteUtils.eq(current, previous)) {
      return false;
    }
    bool matches(Uint8List bytes, int index) =>
        index < bytes.length && bytes[index] == current[index];
    var written = 0;
    while (written < current.length && matches(failed, written)) {
      written++;
    }
    if (written == current.length) {
      return true;
    }
    if (current.length != previous.length) {
      return false;
    }
    while (written < current.length && matches(previous, written)) {
      written++;
    }
    return written == current.length;
  }

  @override
  Future<Map<String, dynamic>?> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    _lastWrite.failed = bytes;
    await _write(bytes);
    _lastWrite.failed = null;
    return null;
  }

  Future<void> _write(Uint8List bytes) async {
    if (!_isOverwrittenInPlace) {
      return _writeFile(bytes);
    }
    try {
      await recoveryCopies.keep(
        await _document(),
        bytes,
        previous: await _accessFile((f) => f.readAsBytes()),
      );
    } catch (e, stackTrace) {
      // Not saving at all would be worse than saving without a copy.
      _logger.warning('Unable to keep a recovery copy.', e, stackTrace);
    }
    await _writeFile(bytes);
    try {
      await recoveryCopies.saved(await _accessFile((f) => f.readAsBytes()));
    } catch (e, stackTrace) {
      _logger.warning('Keeping the recovery copy.', e, stackTrace);
    }
  }

  /// Whether a save cannot replace this file as a whole.
  ///
  /// On iOS, the file picker does. See also [writeFileSafely].
  bool get _isOverwrittenInPlace => filePickerIdentifier != null
      ? !AuthPassPlatform.isIOS
      : AuthPassPlatform.isMacOS && macOsSecureBookmark != null;

  /// Identifies the file which a save overwrites in place.
  Future<String> _document() async {
    final identifier = filePickerInfo?.uri ?? filePickerIdentifier;
    // The bookmark follows a file which is moved or renamed, [file] does not.
    return identifier ?? await _accessFile((f) async => f.absolute.path);
  }

  @override
  Future<DateTime?> lastSavedAt() async {
    if (filePickerIdentifier != null) {
      // Only a temporary copy can be read, which has another date.
      return null;
    }
    try {
      return await _accessFile((f) => f.lastModified());
    } catch (e, stackTrace) {
      _logger.warning('Unable to read the date of the file.', e, stackTrace);
      return null;
    }
  }

  /// The file picker of a phone has no date for a file. It only makes a
  /// temporary copy.
  @override
  ChangeCheck get changeCheck =>
      filePickerIdentifier != null &&
          (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid)
      ? ChangeCheck.reading
      : ChangeCheck.version;

  /// The date and the size. Without the file, there is no version.
  @override
  Future<String?> loadVersion() => _accessFile((f) async {
    // A network drive can take a while to answer.
    // ignore: avoid_slow_async_io
    final stat = await f.stat();
    return stat.type == FileSystemEntityType.notFound
        ? null
        : '${stat.modified.microsecondsSinceEpoch}:${stat.size}'; // NON-NLS
  });

  @override
  Future<RecoveryCopy?> findRecoveryCopy(Uint8List stored) async {
    if (!_isOverwrittenInPlace) {
      return null;
    }
    try {
      return await recoveryCopies.find(await _document(), stored);
    } catch (e, stackTrace) {
      _logger.warning('Unable to read the recovery copy.', e, stackTrace);
      return null;
    }
  }

  @override
  Future<List<RecoveryCopy>> findUnfinishedSaves(Uint8List stored) async {
    if (!_isOverwrittenInPlace) {
      return const [];
    }
    try {
      return await recoveryCopies.findUnfinished(await _document(), stored);
    } catch (e, stackTrace) {
      _logger.warning('Unable to read the recovery copies.', e, stackTrace);
      return const [];
    }
  }

  @override
  Future<void> forgetRecoveryCopy(RecoveryCopy copy) async {
    if (!_isOverwrittenInPlace) {
      return;
    }
    try {
      await recoveryCopies.forget(await _document(), copy);
    } catch (e, stackTrace) {
      _logger.warning('Unable to remove the recovery copy.', e, stackTrace);
    }
  }

  @override
  Future<void> wasOpened(Uint8List stored) async {
    if (!_isOverwrittenInPlace) {
      return;
    }
    try {
      await recoveryCopies.opened(await _document(), stored);
    } catch (e, stackTrace) {
      _logger.warning('Unable to update the recovery copy.', e, stackTrace);
    }
  }

  Future<void> _writeFile(Uint8List bytes) async {
    if (filePickerIdentifier != null) {
      _logger.finer('Writing into file with file picker.');
      final identifier = filePickerInfo?.identifier ?? filePickerIdentifier;
      await createFileInNewTempDirectory(
        [displayNameFromPath, AppConstants.kdbxExtension].join(),
        (f) async {
          await f.writeAsBytes(bytes, flush: true);
          final fileInfo = await FilePickerWritable().writeFileWithIdentifier(
            identifier!,
            f,
          );
          if (fileInfo.identifier != identifier) {
            _logger.severe('Panic, fileIdentifier changed. must no happen.');
          }
        },
      );
      await _checkCreatedFile();
    } else {
      _logger.finer('Writing into file directly.');
      await _accessFile((f) async {
        if (AuthPassPlatform.isMacOS && macOsSecureBookmark != null) {
          // A file-scoped grant need not include the parent directory. Keep
          // the bookmarked file's identity so the saved bookmark still works.
          await f.writeAsBytes(bytes, flush: true);
          return;
        }
        await writeFileSafely(f, bytes);
      });
    }
  }

  /// Fails if the storage dropped a new file because it was written again.
  ///
  /// Google Drive on Android accepts a second write right after the first one.
  /// Moments later its upload fails, the file is gone and the access revoked.
  Future<void> _checkCreatedFile() async {
    final createdAt = _createdAt;
    final info = filePickerInfo;
    if (createdAt == null ||
        info == null ||
        clock.now().difference(createdAt) > const Duration(minutes: 1)) {
      return;
    }
    final uri = Uri.parse(info.uri);
    if (!uri.isScheme('content') || // NON-NLS
        uri.host.startsWith(_androidProviderPrefix)) {
      return;
    }
    await Future<void>.delayed(createdFileCheckDelay);
    await FilePickerWritable().readFile(
      identifier: info.identifier,
      reader: (_, _) async {},
    );
  }

  static Future<T> createFileInNewTempDirectory<T>(
    String baseName,
    Future<T> Function(File tempFile) callback,
  ) async {
    if (baseName.length > 30) {
      baseName = baseName.substring(0, 30);
    }
    final tempDirBase = await PathUtils().getTemporaryDirectory();
    final tempDir = tempDirBase.childDirectory(UuidUtil.createUuid());
    await tempDir.create(recursive: true);
    final tempFile = tempDir.childFile(baseName);
    try {
      return await callback(tempFile);
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } on FileSystemException catch (error, stackTrace) {
        // The file was used by now, so this is no reason to fail.
        _logger.warning('Error while deleting temp dir.', error, stackTrace);
      }
    }
  }

  @override
  bool get supportsWrite => true;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.hdd;

  @override
  FileSource copyWithDatabaseName(String databaseName) => FileSourceLocal(
    file,
    databaseName: databaseName,
    uuid: uuid,
    macOsSecureBookmark: macOsSecureBookmark,
    filePickerIdentifier: filePickerIdentifier,
    createdAt: _createdAt,
  ).._lastWrite = _lastWrite;
}

class _LastWrite {
  /// What the last write should have stored, if it failed.
  Uint8List? failed;
}
