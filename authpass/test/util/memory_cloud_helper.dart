import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryPathUtil extends Fake implements PathUtil {
  final _files = MemoryFileSystem();

  @override
  Future<Directory> getPersistentDirectory({
    required String subNamespace,
  }) async => _files.directory('/data').create();

  @override
  Future<Directory> getTemporaryDirectory({String? subNamespace}) async =>
      _files.directory('/cache').create();
}

/// Keeps the sign-in of a storage and the copies of its vaults in memory.
class MemoryCloudHelper extends Fake implements CloudStorageHelperBase {
  String? credentials;

  @override
  final PathUtil pathUtil = _MemoryPathUtil();

  @override
  Future<String?> loadCredentials(String cloudStorageId) async => credentials;

  @override
  Future<void> saveCredentials(String cloudStorageId, String data) async {
    credentials = data;
  }

  @override
  Future<void> saveSignIn(
    String cloudStorageId,
    String data, {
    required StorageAccount account,
  }) => saveCredentials(cloudStorageId, data);

  @override
  Future<StorageAccount?> loadAccount(String cloudStorageId) async => null;
}
