import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kdbx/kdbx.dart';

import 'kdbx4_upgrade_util.dart';
import 'setup_util.dart';

/// Without files of the system, which never answer in a widget test.
class MemoryPaths extends Fake implements PathUtil {
  final _files = MemoryFileSystem();

  @override
  Future<Directory> getPersistentDirectory({
    required String subNamespace,
  }) async => _files.directory('/data').create();

  @override
  Future<Directory> getTemporaryDirectory({String? subNamespace}) async =>
      _files.directory('/cache').create();
}

/// Has parts which nobody should see in a message.
const offlineDetails = 'www.storage.example';

/// Like the error of the http package, which is both of these.
class _LookupFailed extends http.ClientException implements SocketException {
  _LookupFailed()
    : super(
        "Failed host lookup: '$offlineDetails'",
        Uri.https(offlineDetails, 'secret-file-id'),
      );

  @override
  Null get address => null;

  @override
  Null get osError => null;

  @override
  Null get port => null;
}

/// A cloud storage which can lose its connection.
class OfflineStorage extends Fake implements CloudStorageProvider {
  OfflineStorage({this.displayName = 'Test Drive'});

  final files = <String, Uint8List>{};
  final _revisions = <String, int>{};

  /// The ids of the files which somebody saved.
  final saved = <String>[];

  bool offline = false;

  /// An answer of the server which isn't about the connection.
  Exception? refusal;

  /// Whether signing in works.
  bool acceptsSignIn = true;

  /// Who was signed in last.
  String? lastAccount;

  @override
  Future<String?> loadLastAccountName() async => lastAccount;

  /// How often somebody started to sign in.
  int signIns = 0;

  /// The connection is lost right after something was saved.
  bool loseResponse = false;

  /// Holds back loading until it completes.
  Completer<void>? loadGate;

  /// Holds back a save until it completes.
  Completer<void>? saveGate;

  /// How often somebody tried without a connection.
  int failed = 0;

  /// How often somebody tried to load a file.
  int loads = 0;

  /// How often somebody only asked for the version of a file.
  int versionChecks = 0;

  /// False for a storage which doesn't tell the version.
  bool knowsVersions = true;

  void _connect() {
    if (offline) {
      failed++;
      throw _LookupFailed();
    }
    if (!isAuthenticated) {
      throw StorageSignInRequiredException('synthetic');
    }
    if (refusal case final refusal?) {
      throw refusal;
    }
  }

  void changeElsewhere(String id, Uint8List bytes) {
    files[id] = bytes;
    _revisions.update(id, (old) => old + 1, ifAbsent: () => 1);
  }

  Map<String, dynamic> _metadata(String id) => {'revision': _revisions[id]};

  @override
  final String displayName;

  @override
  String get id => 'offline-storage';

  @override
  String get type => id;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.webDav;

  @override
  final PathUtil pathUtil = MemoryPaths();

  @override
  Object? signInMarker = Object();

  @override
  bool get isAuthenticated => signInMarker != null;

  /// Signs in or out, always anew.
  set isAuthenticated(bool value) => signInMarker = value ? Object() : null;

  @override
  bool isSupported() => true;

  @override
  Future<bool> startAuth<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(PromptUserForCode<RESULT, DATA> prompt) async {
    signIns++;
    if (!acceptsSignIn) {
      return false;
    }
    return isAuthenticated = true;
  }

  @override
  Future<String?> loadAccountName() async => null;

  /// Whose vaults these are, if the account doesn't have them.
  FileAccount fileAccount = const FileAccount();

  @override
  Future<FileAccount> loadFileAccount(Map<String, String?> fileInfo) async =>
      fileAccount;

  @override
  Future<void> forgetFile(Map<String, String?> fileInfo) async {}

  @override
  String displayPath(Map<String, String?> fileInfo) => '/${fileInfo['id']}';

  @override
  String displayNameFromPath(Map<String, String?> fileInfo) => fileInfo['id']!;

  @override
  bool refusesOutdatedWrite(Map<String, dynamic>? previousMetadata) =>
      previousMetadata != null;

  @override
  FileSourceCloudStorage toFileSourceFromFileInfo(
    Map<String, String?> fileInfo, {
    required String uuid,
    required FileContent? initialCachedContent,
    String? databaseName,
  }) => FileSourceCloudStorage(
    provider: this,
    fileInfo: fileInfo,
    uuid: uuid,
    databaseName: databaseName,
    initialCachedContent: initialCachedContent,
  );

  @override
  Future<FileContent> loadFile(Map<String, String?> fileInfo) async {
    loads++;
    await loadGate?.future;
    _connect();
    final id = fileInfo['id']!;
    return FileContent(files[id]!, _metadata(id));
  }

  @override
  Future<String?> loadVersion(Map<String, String?> fileInfo) async {
    versionChecks++;
    _connect();
    return knowsVersions ? '${_revisions[fileInfo['id']]}' : null;
  }

  @override
  String? versionOf(FileContent content) =>
      content.metadata?['revision']?.toString();

  @override
  Future<Map<String, dynamic>> saveFile(
    Map<String, String?> fileInfo,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    await saveGate?.future;
    _connect();
    final id = fileInfo['id']!;
    if (previousMetadata?['revision'] != _revisions[id]) {
      throw StorageConflictException('synthetic');
    }
    changeElsewhere(id, bytes);
    saved.add(id);
    if (loseResponse) {
      offline = true;
      _connect();
    }
    return _metadata(id);
  }

  @override
  Future<FileSource> createEntity(
    CloudStorageSelectorSaveResult saveAs,
    Uint8List bytes,
  ) async {
    _connect();
    throw UnimplementedError();
  }

  FileSourceCloudStorage source(String id, {String? name}) =>
      FileSourceCloudStorage(
        provider: this,
        fileInfo: {'id': id},
        uuid: 'uuid-$id',
        databaseName: name ?? id,
      );
}

/// Like Google Drive, where the user chooses each vault.
class ChoosingStorage extends OfflineStorage
    implements CloudStorageFileChooser {
  ChoosingStorage({super.displayName});

  /// The ids of the files AuthPass has no access to.
  final missing = <String>{};

  @override
  Future<FileContent> loadFile(Map<String, String?> fileInfo) async {
    if (missing.contains(fileInfo['id'])) {
      loads++;
      throw StorageFileChoiceRequiredException('synthetic');
    }
    return super.loadFile(fileInfo);
  }

  @override
  Future<String?> loadVersion(Map<String, String?> fileInfo) async {
    if (missing.contains(fileInfo['id'])) {
      versionChecks++;
      throw StorageFileChoiceRequiredException('synthetic');
    }
    return super.loadVersion(fileInfo);
  }

  @override
  Future<CloudStorageEntity?> chooseFile<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    CloudStorageEntity? again,
  }) async {
    missing.remove(again!.id);
    return again;
  }
}

/// Like WebDAV, where the server can get another address.
class MovingStorage extends OfflineStorage implements CloudStorageOnServer {
  @override
  String? accountName;

  @override
  bool isOneOfSeveral = false;

  /// The id of every vault at the new address, once there is one.
  String? movedTo;

  void _checkPlace(Map<String, String?> fileInfo) {
    if (movedTo != null && fileInfo['move'] == null) {
      throw FileMovedException();
    }
  }

  @override
  Future<Map<String, String?>?> findMovedFile(
    Map<String, String?> fileInfo,
  ) async => movedTo == null || fileInfo['move'] != null
      ? null
      : {'id': movedTo, 'move': 'synthetic'};

  @override
  Future<FileContent> loadFile(Map<String, String?> fileInfo) async {
    _checkPlace(fileInfo);
    if (!files.containsKey(fileInfo['id'])) {
      throw LoadFileNotFoundException('synthetic');
    }
    return super.loadFile(fileInfo);
  }

  @override
  Future<Map<String, dynamic>> saveFile(
    Map<String, String?> fileInfo,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    _checkPlace(fileInfo);
    return super.saveFile(fileInfo, bytes, previousMetadata);
  }
}

/// The master password is `synthetic`.
Credentials offlineCredentials() =>
    Credentials(ProtectedValue.fromString('synthetic'));

/// Vaults in an [OfflineStorage], each with an entry `Entry <id>`. This device
/// has a copy of each.
class OfflineHarness {
  OfflineHarness._(this._harness, this.storage, this.sources);

  static Future<OfflineHarness> create([
    List<String> ids = const ['Vault'],
    OfflineStorage? otherStorage,
  ]) async {
    final storage = otherStorage ?? OfflineStorage();
    for (final id in ids) {
      final file = KdbxFormat().create(offlineCredentials(), id);
      file.body.rootGroup.addEntry(
        KdbxEntry.create(file, file.body.rootGroup)
          ..setString(KdbxKeyCommon.TITLE, PlainValue('Entry $id')),
      );
      storage.changeElsewhere(id, await file.save());
      await storage.source(id).content().drain<void>();
    }
    // The copy is written in the background.
    await pumpEventQueue();
    return OfflineHarness._(
      await UpgradeHarness.create(
        UpgradeFileSource(Uint8List(0)),
        quickUnlock: RecordingQuickUnlock(),
      ),
      storage,
      [for (final id in ids) storage.source(id)],
    );
  }

  final UpgradeHarness _harness;
  final OfflineStorage storage;
  final List<FileSourceCloudStorage> sources;

  KdbxBloc get bloc => _harness.bloc;

  /// Opens all vaults the way unlocking does: whoever opens a vault gets its
  /// copy, and the rest is loaded in the background.
  Future<void> open() async {
    for (final source in sources) {
      final results = StreamIterator(
        bloc.openFile(source, offlineCredentials()),
      );
      await results.moveNext();
      await bloc.continueLoadInBackground(
        results,
        debugName: 'test',
        fileSource: source,
      );
    }
  }

  KdbxFile file([int index = 0]) =>
      bloc.fileForFileSource(sources[index])!.kdbxFile;

  KdbxEntry entry([int index = 0]) => file(index).body.rootGroup.entries.first;

  Future<KdbxFile> readStored([String id = 'Vault']) =>
      KdbxFormat().read(storage.files[id]!, offlineCredentials());

  /// Another device adds an entry.
  Future<void> addElsewhere(String title, {String id = 'Vault'}) async {
    final file = await readStored(id);
    file.body.rootGroup.addEntry(
      KdbxEntry.create(file, file.body.rootGroup)
        ..setString(KdbxKeyCommon.TITLE, PlainValue(title)),
    );
    storage.changeElsewhere(id, await file.save());
  }
}

/// The titles of all entries of [file].
List<String?> titlesOf(KdbxFile file) => [
  for (final entry in file.body.rootGroup.getAllEntries()) ...[entry.label],
]..sort((a, b) => a!.compareTo(b!));
