import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/platform.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('file_source');

enum FileSourceIcon {
  hdd,
  externalLink,
  dropbox,
  googleDrive,
  webDav,
  oneDrive,
  authPass,
}

/// See [FileSource.changeCheck].
enum ChangeCheck {
  /// It isn't possible, or not worth it.
  none,

  /// [FileSource.loadVersion] tells it.
  version,

  /// Only reading the whole file tells it. The system can have to download it
  /// for that, so this must not happen often.
  reading,
}

abstract class FileSource {
  FileSource({
    required this.databaseName,
    required this.uuid,
    FileContent? initialCachedContent,
  }) : _cached = initialCachedContent;

  FileContent? _cached;

  @protected
  @visibleForTesting
  FileContent? get cached => _cached;

  /// the last read or written content.
  FileContent? get lastContent => cached;

  final String uuid;

  /// If known should return the name of the database, null otherwise.
  @protected
  final String? databaseName;

  /// Returns the database name, or if it is not know the bare file name.
  String get displayName => databaseName ?? displayNameFromPath;

  FileSourceIcon get displayIcon;

  /// The database name to display if [databaseName] is unknown.
  @protected
  String get displayNameFromPath;

  /// Exact path to the file source.
  String get displayPath;

  /// Where the file is, in words. People recognize it by this, while
  /// [displayPath] is exact.
  String location(AppLocalizations loc) =>
      storageNameOnScreen(loc) ?? loc.vaultLocationOther;

  /// [storage] with the [folder] in there, if there is one.
  @protected
  static String locationInFolder(
    AppLocalizations loc,
    String storage,
    String? folder,
  ) => folder == null || folder.isEmpty
      ? storage
      : loc.vaultLocationFolder(storage, folder);

  /// Where the file is stored, for example the name of a cloud storage.
  /// Returns null if this is not known.
  String? storageName(AppLocalizations loc) => null;

  /// Like [storageName], and tells several accounts of a storage apart, for
  /// example by the address of a server. Only for the screen: personal data, must
  /// never be logged or sent anywhere.
  String? storageNameOnScreen(AppLocalizations loc) => storageName(loc);

  /// [displayPath], with the account if the path alone could be the same in
  /// another one. Only for the screen, like [storageNameOnScreen].
  String get pathOnScreen => displayPath;

  /// Tells where changes are saved if that is not the file the user knows.
  /// Returns null if there is nothing to explain.
  String? saveNotice(AppLocalizations loc) => null;

  /// The account which is used to access the storage. It is not necessarily the
  /// owner of the file, because files can be shared.
  ///
  /// Never throws. Returns null if there is no account or it is not available.
  Future<String?> loadStorageAccount() async => null;

  /// whether this file source supports saving of changes.
  bool get supportsWrite;

  /// The metadata which was fetched on the last call to [content].
  @protected
  Map<String, dynamic>? get previousMetadata => _cached!.metadata;

  String get typeDebug => runtimeType.toString();

  FileSource copyWithDatabaseName(String databaseName);

  @protected
  Stream<FileContent> load();

  /// Should write the given contents to the file. when there was a previous
  /// call to [load] which returned [FileContent.metadata], this will be passe
  /// into [previousMetadata]
  @protected
  Future<Map<String, dynamic>?> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  );

  Future<void> contentPreCache() async => await content().last;

  Stream<FileContent> content({bool updateCache = true}) async* {
    if (_cached != null) {
      //  memory cache is perfectly fine.
      yield _cached!;
    }
    await for (final content in load()) {
      if (!updateCache) {
        yield content;
        continue;
      }
      final previous = _cached;
      final next = FileContent(
        content.content,
        content.metadata,
        FileContentSource.memoryCache,
      );
      if (previous == null) {
        // The first result can be edited and saved while the stream is paused
        // at its yield. Its revision must be available to that save.
        _cached = next;
      }
      yield content;
      if (previous != null && identical(_cached, previous)) {
        _cached = next;
      }
    }
  }

  /// What is stored now. Nobody knows yet whether it can be opened, so every
  /// copy stays as it is until [keepCopy]. Throws the same as [content].
  Future<FileContent> loadOrigin() =>
      // This stops before [load] would replace a copy.
      load().firstWhere((loaded) => loaded.source == FileContentSource.origin);

  /// Makes [content] start with [loaded], which came from [loadOrigin].
  @mustCallSuper
  void keepCopy(FileContent loaded) => _cached = FileContent(
    loaded.content,
    loaded.metadata,
    FileContentSource.memoryCache,
  );

  /// Whether storage has another file than the [accepted] one by now, which
  /// [write] would replace without noticing.
  ///
  /// A storage which refuses such a write by itself returns false.
  Future<bool> wasReplaced(FileContent accepted) async => false;

  /// How to notice that somebody else changed the file while it is open.
  ChangeCheck get changeCheck => ChangeCheck.none;

  /// The version which is stored now, without reading the file. Returns null if
  /// the storage doesn't tell. Throws the same as [content].
  ///
  /// Only for [ChangeCheck.version].
  Future<String?> loadVersion() async => null;

  /// The version of [content] in the words of [loadVersion]. Returns null if
  /// nobody knows. The stored file can be the same nevertheless.
  String? versionOf(FileContent content) => null;

  /// Whether [current] is only what a failed [write] over [previous] left
  /// behind. Nothing in there is worth keeping, and it cannot be decrypted.
  bool isLeftover(Uint8List current, Uint8List previous) => false;

  /// When the file was last written, if the storage tells. Never throws.
  Future<DateTime?> lastSavedAt() async => null;

  /// What a save was about to store when it was interrupted and left [stored],
  /// if this file has to be overwritten in place. Never throws.
  Future<RecoveryCopy?> findRecoveryCopy(Uint8List stored) async => null;

  /// What interrupted saves were about to store and can still be missing in
  /// [stored], an intact database. The last one is first. Never throws.
  Future<List<RecoveryCopy>> findUnfinishedSaves(Uint8List stored) async =>
      const [];

  /// Removes a [copy] whose changes are stored, or not wanted. Never throws.
  Future<void> forgetRecoveryCopy(RecoveryCopy copy) async {}

  /// Has to be called when this file had [stored], which could be opened. Never
  /// throws.
  Future<void> wasOpened(Uint8List stored) async {}

  /// Writes [bytes] with the supplied or last observed provider metadata.
  ///
  /// Set [useCachedMetadata] to `false` when [metadata] comes from an accepted
  /// snapshot and must take precedence even when it is `null`.
  Future<FileContent> contentWrite(
    Uint8List bytes, {
    required Map<String, dynamic>? metadata,
    bool useCachedMetadata = true,
  }) async {
    _logger.finer('Writing content to $typeDebug ($runtimeType) $this');
    try {
      final previousMetadata = useCachedMetadata
          ? metadata ?? _cached?.metadata
          : metadata;
      final newMetadata = await write(bytes, previousMetadata);
      return _cached = FileContent(
        bytes,
        newMetadata,
        FileContentSource.memoryCache,
      );
    } catch (e, stackTrace) {
      _logger.severe(
        'Error while writing into $typeDebug ($runtimeType) $this',
        e,
        stackTrace,
      );
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) {
    if (other is FileSource) {
      return other.uuid == uuid;
    }
    return super == other;
  }

  @override
  int get hashCode => uuid.hashCode;

  /// For the user. The log must not name the file, so use [toString] there.
  @NonNls
  String toStringDisplay() => '[$displayName]($displayPath)';

  @NonNls
  @override
  String toString() => '$typeDebug{uuid: $uuid}';
}

class FileSourceUrl extends FileSource {
  FileSourceUrl(this.url, {super.databaseName, required super.uuid});

  @NonNls
  static const _webCorsProxy = 'https://cors-anywhere.herokuapp.com/';

  final Uri? url;

  Uri? get _url =>
      AuthPassPlatform.isWeb && !url.toString().contains(_webCorsProxy)
      ? Uri.parse([_webCorsProxy, url].join())
      : url;

  @override
  Stream<FileContent> load() async* {
    final response = await http.readBytes(_url!);
    yield FileContent(response);
  }

  @override
  String get displayPath => Uri(
    scheme: url!.scheme,
    host: url!.host,
    path: url!.path,
  ).toString(); //url.replace(queryParameters: <String, dynamic>{}, fragment: '').toString();

  @override
  String storageName(AppLocalizations loc) => loc.databaseStorageUrl;

  @override
  String location(AppLocalizations loc) =>
      url!.host.isEmpty ? storageName(loc) : loc.vaultLocationUrl(url!.host);

  @override
  String get displayNameFromPath => path.basenameWithoutExtension(url!.path);

  @override
  Future<Map<String, dynamic>> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    throw UnsupportedError('Cannot write to urls.');
  }

  @override
  bool get supportsWrite => false;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.externalLink;

  @override
  FileSource copyWithDatabaseName(String databaseName) => FileSourceUrl(
    url,
    uuid: uuid,
    databaseName: databaseName,
  );
}
