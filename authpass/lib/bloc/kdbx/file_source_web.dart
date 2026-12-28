import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/constants.dart';
import 'package:file_selector/file_selector.dart' show XFile;
import 'package:kdbx/kdbx.dart' show ByteUtils;
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:web/web.dart' as web;

final _logger = Logger('file_source_web');

/// A database in the storage of the browser.
///
/// A web page cannot write to a file the user chose. So such a file is only
/// read once, and the first save stores a copy of it in the browser.
class FileSourceWeb extends FileSource {
  FileSourceWeb({
    required String super.databaseName,
    required super.uuid,
    this.fileName,
    super.initialCachedContent,
  }) : _pickedContent = null;

  FileSourceWeb._picked({
    required String super.databaseName,
    required super.uuid,
    required this.fileName,
    required Uint8List? pickedContent,
    super.initialCachedContent,
  }) : _pickedContent = pickedContent;

  /// Reads the [file] which the user chose in the file picker of the browser.
  static Future<FileSourceWeb> fromPickedFile(
    XFile file, {
    required String uuid,
  }) async => FileSourceWeb._picked(
    databaseName: path.basenameWithoutExtension(file.name),
    uuid: uuid,
    // The path is only a `blob:` URL.
    fileName: file.name,
    pickedContent: await file.readAsBytes(),
  );

  /// Whether the browser has a copy of the database with this [uuid]. A chosen
  /// file has none before it was saved.
  static bool isStored(String uuid) =>
      _SimpleKeyValueStore.instance.contains(uuid);

  /// Every vault the browser has a copy of, whether or not AuthPass still knows
  /// anything else about it.
  static List<String> get storedUuids =>
      _SimpleKeyValueStore.instance.vaultKeys();

  /// Another tab changed what the browser stores.
  static Stream<void> get changesInOtherTabs =>
      web.EventStreamProviders.storageEvent.forTarget(web.window);

  /// Deletes the copy in the browser. There may be no other one.
  static void deleteStored(String uuid) =>
      _SimpleKeyValueStore.instance.delete(uuid);

  /// Name of the file the user chose. Null if the database was created here.
  final String? fileName;

  /// The file the user chose, until there is a stored copy.
  final Uint8List? _pickedContent;

  @override
  FileSource copyWithDatabaseName(String databaseName) => FileSourceWeb._picked(
    databaseName: databaseName,
    uuid: uuid,
    fileName: fileName,
    pickedContent: _pickedContent,
    initialCachedContent: cached,
  );

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.hdd;

  @override
  String get displayNameFromPath => databaseName ?? CharConstants.empty;

  @override
  String get displayPath => fileName ?? displayNameFromPath;

  @override
  String storageName(AppLocalizations loc) => loc.databaseStorageDevice;

  /// A chosen file is not in the browser before it was saved.
  @override
  String location(AppLocalizations loc) =>
      _pickedContent != null && !isStored(uuid)
      ? storageName(loc)
      : loc.vaultLocationBrowser;

  @override
  String saveNotice(AppLocalizations loc) => loc.fileSavedInBrowserOnly;

  @override
  Stream<FileContent> load() async* {
    final picked = _pickedContent;
    if (picked != null && !isStored(_keyBytes)) {
      yield FileContent(picked);
      return;
    }
    yield FileContent(await _SimpleKeyValueStore.instance.read(_keyBytes));
  }

  /// Another tab can have saved it.
  @override
  Future<bool> wasReplaced(FileContent accepted) async {
    try {
      final stored = await _SimpleKeyValueStore.instance.read(_keyBytes);
      return !ByteUtils.eq(stored, accepted.content);
    } on LoadFileNotFoundException {
      return false;
    }
  }

  @override
  bool get supportsWrite => true;

  @override
  Future<Map<String, dynamic>?> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    await _SimpleKeyValueStore.instance.write(_keyBytes, bytes);
    return <String, dynamic>{};
  }

  String get _keyBytes => uuid;
}

class _SimpleKeyValueStore {
  _SimpleKeyValueStore._() {
    _init();
  }

  static final instance = _SimpleKeyValueStore._();

  void _init() {}

  /// How every KDBX file starts, as [write] stores it. The settings of the app
  /// are in the same storage.
  static const _vaultPrefix = 'A9mimmf7'; // NON-NLS

  bool contains(String key) => web.window.localStorage.getItem(key) != null;

  List<String> vaultKeys() {
    final storage = web.window.localStorage;
    return [
      for (var i = 0; i < storage.length; i++) ...[
        if (storage.key(i) case final key?) ...[
          if (storage.getItem(key)?.startsWith(_vaultPrefix) ?? false) ...[
            key,
          ],
        ],
      ],
    ];
  }

  void delete(String key) => web.window.localStorage.removeItem(key);

  Future<void> write(String key, Uint8List bytes) async {
    try {
      web.window.localStorage.setItem(key, base64.encode(bytes));
    } catch (error, stackTrace) {
      // Browsers only offer a few megabytes. A failed write keeps what was
      // stored before.
      _logger.warning('Unable to write to localStorage.', error, stackTrace);
      throw StorageException.unknown(
        'The browser could not store the file. ' // NON-NLS
        'It may be too large for the storage of the browser.', // NON-NLS
      );
    }
  }

  Future<Uint8List> read(String key) async {
    final value = web.window.localStorage.getItem(key);
    if (value == null) {
      throw LoadFileNotFoundException(
        'This browser has no copy of the file. ' // NON-NLS
        'If it is on your device, open it from there again.', // NON-NLS
      );
    }
    return base64.decode(value);
  }
}
