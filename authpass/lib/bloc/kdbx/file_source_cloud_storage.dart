import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/utils/safe_file_write.dart';
import 'package:clock/clock.dart';
import 'package:file/file.dart';
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('file_source_cloud_storage');

@NonNls
const _jsonMetadata = 'metadata';
@NonNls
const _jsonCacheDate = 'cacheDate';
@NonNls
const _jsonCacheSize = 'cacheSize';

class FileContentCached {
  FileContentCached({
    required this.metadata,
    required this.cacheDate,
    required this.cacheSize,
  }) : assert(cacheDate.isUtc);
  factory FileContentCached.fromJson(Map<String, dynamic> json) =>
      FileContentCached(
        metadata: json[_jsonMetadata] as Map<String, dynamic>?,
        cacheDate: DateTime.fromMillisecondsSinceEpoch(
          json[_jsonCacheDate] as int,
          isUtc: true,
        ),
        cacheSize: json[_jsonCacheSize] as int?,
      );

  final Map<String, dynamic>? metadata;
  final DateTime cacheDate;
  final int? cacheSize;

  Map<String, Object?> toJson() => {
    _jsonMetadata: metadata,
    _jsonCacheDate: cacheDate.millisecond,
    _jsonCacheSize: cacheSize,
  };

  @override
  String toString() => toJson().toString();
}

class FileSourceCloudStorage extends FileSource {
  FileSourceCloudStorage({
    required this.provider,
    required this.fileInfo,
    super.databaseName,
    required super.uuid,
    super.initialCachedContent,
  });

  static Directory? _cacheDir;

  Future<Directory> _getCacheDir() => provider.pathUtil.getTemporaryDirectory(
    subNamespace: 'cloud_storage_cache',
  );

  final CloudStorageProvider provider;

  final Map<String, String?> fileInfo;

  @NonNls
  @override
  String get typeDebug => '$runtimeType:${provider.id}';

  @override
  String get displayNameFromPath => provider.displayNameFromPath(fileInfo);

  @override
  String get displayPath => provider.displayPath(fileInfo);

  @NonNls
  File _cacheMetadataFile(Directory cacheDir) =>
      cacheDir.childFile('$uuid.kdbx.json');
  @NonNls
  File _cacheKdbxFile(Directory cacheDir) => cacheDir.childFile('$uuid.kdbx');

  @override
  Stream<FileContent> load() async* {
    // first try to load from cache.
    final cacheDir = _cacheDir ??= await _getCacheDir();
    final metadataFile = _cacheMetadataFile(cacheDir);
    final kdbxFile = _cacheKdbxFile(cacheDir);
    bool yieldedCachedVersion = false;
    try {
      if (metadataFile.existsSync()) {
        final cacheInfo = FileContentCached.fromJson(
          json.decode(await metadataFile.readAsString())
              as Map<String, dynamic>,
        );
        final content = await kdbxFile.readAsBytes();
        if (content.length != cacheInfo.cacheSize) {
          throw StateError(
            'Cached size does not match size in '
            'cache file. ${content.length} vs $cacheInfo',
          );
        }
        yield FileContent(content, cacheInfo.metadata, FileContentSource.cache);
        yieldedCachedVersion = true;
      }
    } catch (e, stackTrace) {
      _logger.severe('Error while loading cached kdbx file', e, stackTrace);
    }

    // after cache got loaded, download new version.
    _logger.finer('loading ${toString()}');
    try {
      final freshContent = await provider.loadFile(fileInfo);
      yield freshContent;
      unawaited(_writeCache(freshContent));
    } on LoadFileException catch (e, stackTrace) {
      _logger.severe(
        'Error while loading file from provider ${toString()}',
        e,
        stackTrace,
      );
      throw LoadFileException(
        'Error while loading from cloud storage. ${toStringDisplay()} ${yieldedCachedVersion ? 'Using cached version!' : ''}',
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

  Future<void> _writeCache(FileContent freshContent) async {
    assert(freshContent.source == FileContentSource.origin);
    try {
      final cacheDir = _cacheDir ??= await _getCacheDir();
      final metadataFile = _cacheMetadataFile(cacheDir);
      final kdbxFile = _cacheKdbxFile(cacheDir);
      final cacheInfo = FileContentCached(
        metadata: freshContent.metadata,
        cacheDate: clock.now().toUtc(),
        cacheSize: freshContent.content.length,
      );
      _logger.finer('Writing cache ${metadataFile.path}');
      // Content first, metadata second. The metadata carries the revision a
      // save checks for conflicts against; with the old order, a write that
      // failed after the metadata left new metadata next to old content, and
      // an offline edit of that content would then overwrite the newer remote
      // file without merging (the size check only catches it when the lengths
      // differ). This way round, a failure leaves old metadata next to new
      // content, which at worst makes the next save merge needlessly.
      await writeFileSafely(kdbxFile, freshContent.content);
      await writeFileSafely(
        metadataFile,
        utf8.encode(json.encode(cacheInfo.toJson())),
      );
      _logger.finer('Done: Written cache ${metadataFile.path}');
    } catch (e, stackTrace) {
      _logger.severe('Error while writing cache for $uuid', e, stackTrace);
    }
  }

  @override
  bool get supportsWrite => true;

  @override
  Future<Map<String, dynamic>> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    final metadata = await provider.saveFile(fileInfo, bytes, previousMetadata);
    await _writeCache(FileContent(bytes, metadata));
    return metadata;
  }

  @override
  FileSourceIcon get displayIcon => provider.displayIcon;

  @override
  FileSource copyWithDatabaseName(String databaseName) =>
      FileSourceCloudStorage(
        provider: provider,
        fileInfo: fileInfo,
        uuid: uuid,
        databaseName: databaseName,
        initialCachedContent: cached,
      );
}
