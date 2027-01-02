import 'dart:convert';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

final _logger = Logger('test_util');

const fs = LocalFileSystem();

@GenerateMocks([KdbxBloc])
class TestUtil {
  late final kdbxFormat = KdbxFormat();

  static Directory basePath() {
    final dir = fs.currentDirectory;
    if (dir.path.endsWith('test')) {
      return dir.parent;
    }
    return dir;
  }

  static File filePath(String relativePath) {
    return basePath().childFile(relativePath);
  }

  static Future<Env> createEnv() async {
    final secretsFile = filePath('test/_testSecrets.json');
    _logger.fine('Using ${secretsFile.absolute}');
    // Read synchronously, deliberately. `testWidgets` runs its body inside a
    // `FakeAsync` zone, where real I/O never completes - the test just hangs
    // until the 10 minute timeout. The file only exists where blackbox has
    // decrypted it (CI), so an async read here is a hang that no local run
    // without the key can show.
    final secretJson = secretsFile.existsSync()
        ? secretsFile.readAsStringSync()
        : '{}';

    return TestEnv(
      EnvSecretsFake.fromJson(json.decode(secretJson) as Map<String, dynamic>),
    );
  }

  KdbxFile createFile() {
    return kdbxFormat.create(
      Credentials(ProtectedValue.fromString('asdf')),
      'asdf',
    );
  }
}

class MockAnalytics implements Analytics {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class CloudStorageHelperMock implements CloudStorageHelperBase {
  CloudStorageHelperMock();
  //  @override
  //  final Env env;

  @override
  final Analytics analytics = MockAnalytics();

  File get _file => TestUtil.filePath('test/_cloudStorageHelper.json');
  Map<String, String>? __storage;
  Future<Map<String, String>> _storage() async =>
      __storage ??= await (() async {
        final storage = <String, String>{};
        if (_file.existsSync()) {
          _logger.fine('Loading from $_file');
          // Synchronously, for the reason given in [TestUtil.createEnv].
          storage.addAll(
            (json.decode(_file.readAsStringSync()) as Map)
                .cast<String, String>(),
          );
        } else {
          _logger.severe(
            'Unable to find cloud storage file at ${_file.absolute}',
          );
        }
        return storage;
      })();

  @override
  Future<String?> loadCredentials(String cloudStorageId) async {
    return (await _storage())[cloudStorageId];
  }

  @override
  Future<void> saveCredentials(String cloudStorageId, String data) async {
    _logger.info('Saving for $cloudStorageId: $data');
    final storage = await _storage();
    storage[cloudStorageId] = data;
    await _file.writeAsString(json.encode(storage));
  }

  @override
  Future<void> saveSignIn(
    String cloudStorageId,
    String data, {
    required StorageAccount account,
  }) => saveCredentials(cloudStorageId, data);

  @override
  Future<StorageAccount?> loadAccount(String cloudStorageId) async => null;

  @override
  Future<void> deleteCredentials(String cloudStorageId) async {
    final storage = await _storage();
    storage.remove(cloudStorageId);
    await _file.writeAsString(json.encode(storage));
  }

  @override
  final PathUtil pathUtil = TestPathUtil();
}

class TestPathUtil extends PathUtil {
  Directory? _tempDirector;

  @override
  Future<Directory> getTemporaryDirectory({String? subNamespace}) async {
    return _tempDirector ??= await fs.systemTempDirectory.createTemp();
  }

  @override
  Future<Directory> getCacheDirectory({String? subNamespace}) async =>
      getTemporaryDirectory(subNamespace: subNamespace);

  @override
  Future<Directory> getPersistentDirectory({
    required String subNamespace,
  }) async => (await getTemporaryDirectory())
      .childDirectory('persistent')
      .childDirectory(subNamespace)
      .create(recursive: true);
}

class EnvSecretsFake extends Fake implements EnvSecrets {
  EnvSecretsFake(this.microsoftClientId);
  EnvSecretsFake.fromJson(Map<String, dynamic> map)
    : microsoftClientId = map['microsoftClientId'] as String?;

  @override
  final String? microsoftClientId;
}

class TestEnv extends Env {
  TestEnv(this.secrets) : super(EnvType.development);

  @override
  Future<AppInfo> getAppInfo() {
    throw UnimplementedError();
  }

  @override
  String get oauthRedirectUri => 'https://test.authpass.app/oauth';

  @override
  bool get oauthRedirectUriSupported => true;

  @override
  final EnvSecrets secrets;

  @override
  String get storageNamespaceFromEnvironment => '';
}
