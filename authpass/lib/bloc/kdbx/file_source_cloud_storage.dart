import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/unknown_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/safe_file_write.dart';
import 'package:file/file.dart';
import 'package:kdbx/kdbx.dart' show ByteUtils;
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('file_source_cloud_storage');

// Old caches still work for offline reads, but their independently written
// revision metadata cannot be trusted. The identity of this marker keeps it
// distinct from any metadata received from a provider.
@NonNls
const _unverifiedLegacyMetadata = <String, dynamic>{'legacyCache': true};

const _headerSize = 2 * Uint32List.bytesPerElement;

const _cacheName = 'cloud_storage_cache'; // NON-NLS

const _stagingPrefix = '.cloud-cache-'; // NON-NLS
const _stagedName = 'record'; // NON-NLS

/// The storage of [source] needs something from the user before AuthPass can
/// read or write it. `CloudStorageAuthentication.regainAccess` asks for it.
class StorageAccessRequiredException extends AuthenticationException {
  StorageAccessRequiredException(this.source)
    : super('No access to ${source.provider.displayName}.'); // NON-NLS

  final FileSourceCloudStorage source;

  @NonNls
  @override
  String toString() => details;
}

/// Somebody is signed in, but their account doesn't have [source]. The
/// `CloudOtherAccountScreen` explains it.
class StorageOtherAccountException extends StorageAccessRequiredException {
  StorageOtherAccountException(super.source);
}

/// The server of [source] has another address by now. AuthPass first has to find
/// out whether the vault is there, see [KdbxBloc.followMovedVaults]. It can also
/// have looked already, and found nothing or something else.
class StorageMovedException extends LoadFileException {
  StorageMovedException(this.source)
    : super('The vault is not at its new place.'); // NON-NLS

  final FileSourceCloudStorage source;
}

/// Where the file of a vault is.
class _Place {
  _Place(this.fileInfo);

  Map<String, String?> fileInfo;

  /// See [FileSourceCloudStorage.hasNewPlace].
  bool isNew = false;

  /// See [FileSourceCloudStorage.hasEarlierCopy].
  bool hasEarlierCopy = false;
}

class FileSourceCloudStorage extends FileSource {
  FileSourceCloudStorage({
    required CloudStorageProvider provider,
    required Map<String, String?> fileInfo,
    String? databaseName,
    required String uuid,
    FileContent? initialCachedContent,
  }) : this._(
         provider: provider,
         place: _Place(fileInfo),
         databaseName: databaseName,
         uuid: uuid,
         initialCachedContent: initialCachedContent,
       );

  FileSourceCloudStorage._({
    required this.provider,
    required _Place place,
    super.databaseName,
    required super.uuid,
    super.initialCachedContent,
  }) : _place = place;

  /// Without a connection, this copy is all there is. So it must not be where
  /// the system cleans up.
  Future<Directory> _getCacheDir() => provider.pathUtil.getPersistentDirectory(
    subNamespace: _cacheName,
  );

  /// Where the copy was before version 2.0. It moves with the next write.
  Future<Directory> _getOldCacheDir() =>
      provider.pathUtil.getTemporaryDirectory(subNamespace: _cacheName);

  final CloudStorageProvider provider;

  /// The same for all copies of this source, so that none of them is left
  /// behind at the old place.
  final _Place _place;

  Map<String, String?> get fileInfo => _place.fileInfo;

  /// Whether the server moved and the vault was found at its new place, but the
  /// list of recent vaults still has the old one. Until [placeStored], this
  /// device can have something which only was at the old place.
  bool get hasNewPlace => _place.isNew;

  /// The list of recent vaults has the place of this source now.
  void placeStored() => _place.isNew = false;

  /// Whether the copy for reading offline is still the one from before
  /// [moveTo]. Its version belongs to the earlier place and can mean something
  /// else at the new one, so the two must never be stored together.
  bool get hasEarlierCopy => _place.hasEarlierCopy;

  /// Where the vault should be now, if its server has another address and nobody
  /// looked there. Null if there is nothing to look for. Throws a
  /// [StorageMovedException] if nobody can know the place.
  Future<Map<String, String?>?> findNewPlace() async {
    try {
      return switch (provider) {
        final CloudStorageOnServer server => await server.findMovedFile(
          fileInfo,
        ),
        _ => null,
      };
    } on FileMovedException catch (_, stackTrace) {
      Error.throwWithStackTrace(StorageMovedException(this), stackTrace);
    }
  }

  /// Reads the file at [place], which came from [findNewPlace]. Throws a
  /// [StorageMovedException] if there is none.
  Future<FileContent> loadFrom(Map<String, String?> place) async {
    try {
      return await provider.reach(() => provider.loadFile(place));
    } on LoadFileNotFoundException catch (_, stackTrace) {
      Error.throwWithStackTrace(StorageMovedException(this), stackTrace);
    } on LoadFileException catch (e, stackTrace) {
      _throwIfAccessRequired(e, stackTrace);
      rethrow;
    }
  }

  /// This is the vault which is now at [place].
  void moveTo(Map<String, String?> place) => _place
    ..fileInfo = place
    ..isNew = true
    ..hasEarlierCopy = true;

  /// Whether only a newer version of AuthPass can open this vault.
  bool get isStorageUnknown => provider is UnknownStorageProvider;

  @NonNls
  @override
  String get typeDebug => '$runtimeType:${provider.id}';

  @override
  String get displayNameFromPath => provider.displayNameFromPath(fileInfo);

  @override
  String get displayPath => provider.displayPath(fileInfo);

  @override
  String storageName(AppLocalizations loc) => provider.displayName;

  @override
  String storageNameOnScreen(AppLocalizations loc) => provider.nameOnScreen;

  @NonNls
  @override
  String get pathOnScreen => '${provider.nameOnScreen}: $displayPath';

  @NonNls
  @override
  String location(AppLocalizations loc) {
    final names = displayPath
        // On Windows, the paths of WebDAV have backslashes.
        .split(RegExp(r'[/\\]'))
        .where((name) => name.isNotEmpty)
        .toList();
    var folder = names.length < 2 ? null : names[names.length - 2];
    // OneDrive has `/drive/root:/My%20Folder/vault.kdbx`.
    final root = names.indexWhere((name) => name.endsWith('root:'));
    if (folder != null && root >= 0) {
      folder = root >= names.length - 2 ? null : _decoded(folder);
    }
    return FileSource.locationInFolder(loc, storageNameOnScreen(loc), folder);
  }

  static String _decoded(String name) {
    try {
      return Uri.decodeComponent(name);
    } on ArgumentError {
      return name;
    } on FormatException {
      return name;
    }
  }

  @override
  Future<String?> loadStorageAccount() async {
    try {
      return await provider.loadAccountName();
    } catch (e) {
      // Only log the type, the message can contain the response.
      _logger.info('Unable to load account name. (${e.runtimeType})');
      return null;
    }
  }

  @NonNls
  File _cacheFile(Directory cacheDir) => cacheDir.childFile('$uuid.cache-v2');

  @NonNls
  File _oldCacheFile(Directory cacheDir) => cacheDir.childFile('$uuid.kdbx');

  Future<FileContent?> _readCache() async =>
      await _readCacheFrom(await _getCacheDir()) ??
      await _readCacheFrom(await _getOldCacheDir());

  @NonNls
  Future<FileContent?> _readCacheFrom(Directory directory) async {
    final file = _cacheFile(directory);
    if (file.existsSync()) {
      final record = await file.readAsBytes();
      if (record.length < _headerSize) {
        throw const FormatException('Incomplete cloud cache header');
      }
      final header = ByteData.sublistView(record);
      final metadataEnd = _headerSize + header.getUint32(0);
      final contentSize = header.getUint32(Uint32List.bytesPerElement);
      if (metadataEnd + contentSize != record.length) {
        throw const FormatException('Incomplete cloud cache record');
      }
      final metadataJson = utf8.decode(
        Uint8List.sublistView(record, _headerSize, metadataEnd),
      );
      return FileContent(
        Uint8List.sublistView(record, metadataEnd),
        json.decode(metadataJson) as Map<String, dynamic>?,
        FileContentSource.cache,
      );
    }

    final legacyMetadata = directory.childFile('$uuid.kdbx.json');
    if (!legacyMetadata.existsSync()) {
      return null;
    }
    final legacyInfo =
        json.decode(await legacyMetadata.readAsString())
            as Map<String, dynamic>;
    final bytes = await _oldCacheFile(directory).readAsBytes();
    if (bytes.length != legacyInfo['cacheSize']) {
      throw const FormatException('Incomplete legacy cloud cache');
    }
    return FileContent(
      bytes,
      _unverifiedLegacyMetadata,
      FileContentSource.cache,
    );
  }

  /// Nothing the user does helps if this build doesn't support the storage.
  void _throwIfAccessRequired(LoadFileException e, StackTrace stackTrace) {
    if (e is FileMovedException) {
      Error.throwWithStackTrace(StorageMovedException(this), stackTrace);
    }
    if (e is FileNotInAccountException) {
      Error.throwWithStackTrace(StorageOtherAccountException(this), stackTrace);
    }
    if ((e is StorageSignInRequiredException ||
            e is StorageFileChoiceRequiredException) &&
        provider.isSupported()) {
      Error.throwWithStackTrace(
        StorageAccessRequiredException(this),
        stackTrace,
      );
    }
  }

  @override
  Stream<FileContent> load() async* {
    if (isStorageUnknown) {
      // Not even the copy: what somebody changes there could never be saved.
      throw UnknownStorageException();
    }
    FileContent? cachedVersion;
    try {
      cachedVersion = await _readCache();
    } catch (e, stackTrace) {
      _logger.severe('Error while loading cached kdbx file', e, stackTrace);
    }
    if (cachedVersion != null) {
      yield cachedVersion;
    }

    // after cache got loaded, download new version.
    _logger.finer('loading ${toString()}');
    try {
      final freshContent = await provider.reach(
        () => provider.loadFile(fileInfo),
      );
      yield freshContent;
      if (!hasNewPlace) {
        unawaited(_writeCache(freshContent));
      }
    } on StorageUnreachableException catch (e) {
      _logger.info('Unable to load ${toString()}. ${e.details}');
      rethrow;
    } on CloudSignInRequiredException catch (e, stackTrace) {
      _logger.info('Unable to load ${toString()}. ${e.details}');
      Error.throwWithStackTrace(
        StorageAccessRequiredException(this),
        stackTrace,
      );
    } on StorageServerException catch (e) {
      _logger.info('Unable to load ${toString()}. ${e.message}');
      rethrow;
    } on FileNotInAccountException catch (e, stackTrace) {
      _logger.info('Unable to load ${toString()}. ${e.message}');
      _throwIfAccessRequired(e, stackTrace);
    } on FileMovedException catch (e, stackTrace) {
      _logger.info('Unable to load ${toString()}. ${e.message}');
      _throwIfAccessRequired(e, stackTrace);
    } on LoadFileException catch (e, stackTrace) {
      _logger.severe(
        'Error while loading file from provider ${toString()}',
        e,
        stackTrace,
      );
      _throwIfAccessRequired(e, stackTrace);
      // Without the name, as somebody can post this error in the forum.
      throw LoadFileException(
        'Error while loading from cloud storage.${cachedVersion != null ? ' Using cached version!' : ''}', // NON-NLS
      ).causedBy(e, stackTrace);
    } catch (e, stackTrace) {
      _logger.severe(
        'Error while loading file from provider ${toString()}',
        e,
        stackTrace,
      );
      rethrow;
    }
  }

  /// When the copy for reading offline was last the same as the stored file.
  /// Never throws. Returns null if there is no copy, or nobody knows.
  Future<DateTime?> copySavedAt() async {
    try {
      for (final directory in [await _getCacheDir(), await _getOldCacheDir()]) {
        for (final file in [
          _cacheFile(directory),
          _oldCacheFile(directory),
        ]) {
          if (file.existsSync()) {
            return file.lastModifiedSync();
          }
        }
      }
    } catch (e, stackTrace) {
      _logger.warning('Unable to look at the copy of $uuid', e, stackTrace);
    }
    return null;
  }

  /// Which version of the stored file the copy for reading offline is. Never
  /// throws. Returns null if there is no copy, or nobody knows.
  Future<String?> loadCopyVersion() async {
    try {
      final copy = await _readCache();
      return copy == null ? null : versionOf(copy);
    } catch (e, stackTrace) {
      _logger.warning('Unable to read the copy of $uuid', e, stackTrace);
      return null;
    }
  }

  /// Removes the copy for reading offline, because nobody wants the vault here
  /// any more.
  Future<void> deleteCache() async {
    await _deleteCacheFrom(await _getCacheDir());
    await _deleteCacheFrom(await _getOldCacheDir());
    await provider.forgetFile(fileInfo);
  }

  @NonNls
  Future<void> _deleteCacheFrom(Directory directory) async {
    for (final file in [
      _cacheFile(directory),
      _oldCacheFile(directory),
      directory.childFile('$uuid.kdbx.json'),
    ]) {
      if (file.existsSync()) {
        await file.delete();
      }
    }
  }

  Future<void> _writeCache(FileContent freshContent) async {
    assert(freshContent.source == FileContentSource.origin);
    final place = fileInfo;
    Directory? staging;
    try {
      final directory = await _getCacheDir();
      final file = _cacheFile(directory);
      final metadata = utf8.encode(json.encode(freshContent.metadata));
      final header = ByteData(_headerSize)
        ..setUint32(0, metadata.length)
        ..setUint32(Uint32List.bytesPerElement, freshContent.content.length);
      staging = await directory.createTemp(_stagingPrefix);
      final staged = staging.childFile(_stagedName);
      final output = await staged.open(mode: FileMode.writeOnly);
      try {
        await output.writeFrom(header.buffer.asUint8List());
        await output.writeFrom(metadata);
        await output.writeFrom(freshContent.content);
        await output.flush();
      } finally {
        await output.close();
      }
      // The cache must never fall back to writing the live record in place.
      final saved = await staged.rename(file.path);
      if (identical(place, fileInfo)) {
        _place.hasEarlierCopy = false;
      }
      await removeAbandonedStaging(
        saved,
        directoryPrefix: _stagingPrefix,
        stagedName: _stagedName,
      );
      await _deleteCacheFrom(await _getOldCacheDir());
    } catch (e, stackTrace) {
      _logger.severe('Error while writing cache for $uuid', e, stackTrace);
    } finally {
      if (staging != null) {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException catch (error, stackTrace) {
          _logger.warning(
            'Error removing cloud cache staging directory',
            error,
            stackTrace,
          ); // NON-NLS
        }
      }
    }
  }

  /// Not while the vault [hasNewPlace]: then the copy can have something which
  /// is missing there, and nobody would find it after a start.
  @override
  void keepCopy(FileContent loaded) {
    if (hasNewPlace) {
      return;
    }
    super.keepCopy(loaded);
    unawaited(_writeCache(loaded));
  }

  /// Like [keepCopy] for a vault which [hasNewPlace], once everything is there.
  Future<void> keepCopyOfNewPlace(FileContent loaded) async {
    super.keepCopy(loaded);
    await _writeCache(loaded);
  }

  @override
  bool get supportsWrite => true;

  @override
  Future<Map<String, dynamic>> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    if (identical(previousMetadata, _unverifiedLegacyMetadata)) {
      // Use the ordinary conflict flow to download and merge the origin
      // before ever saving edits made against an unverified legacy snapshot.
      throw StorageConflictException(
        'Legacy cloud cache has no verified revision',
      ); // NON-NLS
    }
    final Map<String, dynamic> metadata;
    try {
      metadata = await provider.reach(
        () => provider.saveFile(fileInfo, bytes, previousMetadata),
      );
    } on LoadFileException catch (e, stackTrace) {
      _throwIfAccessRequired(e, stackTrace);
      rethrow;
    }
    await _writeCache(FileContent(bytes, metadata));
    return metadata;
  }

  /// A connection can die while AuthPass is in the background, and then never
  /// answers.
  static const _versionTimeout = Duration(seconds: 20);

  /// In a browser, a storage can only renew its sign-in with another window.
  @override
  ChangeCheck get changeCheck =>
      AuthPassPlatform.isWeb ? ChangeCheck.none : ChangeCheck.version;

  @override
  Future<String?> loadVersion() async {
    try {
      return await provider.reach(
        () => provider.loadVersion(fileInfo).timeout(_versionTimeout),
      );
    } on CloudSignInRequiredException catch (_, stackTrace) {
      Error.throwWithStackTrace(
        StorageAccessRequiredException(this),
        stackTrace,
      );
    } on LoadFileException catch (e, stackTrace) {
      _throwIfAccessRequired(e, stackTrace);
      rethrow;
    }
  }

  @override
  String? versionOf(FileContent content) =>
      identical(content.metadata, _unverifiedLegacyMetadata)
      ? null
      : provider.versionOf(content);

  @override
  Future<bool> wasReplaced(FileContent accepted) async {
    if (provider.refusesOutdatedWrite(accepted.metadata)) {
      return false;
    }
    try {
      final stored = await provider.reach(() => provider.loadFile(fileInfo));
      return !ByteUtils.eq(stored.content, accepted.content);
    } on LoadFileNotFoundException {
      return false;
    } on LoadFileException catch (e, stackTrace) {
      _throwIfAccessRequired(e, stackTrace);
      rethrow;
    }
  }

  @override
  FileSourceIcon get displayIcon => provider.displayIcon;

  @override
  FileSource copyWithDatabaseName(String databaseName) =>
      FileSourceCloudStorage._(
        provider: provider,
        place: _place,
        uuid: uuid,
        databaseName: databaseName,
        initialCachedContent: cached,
      );
}
