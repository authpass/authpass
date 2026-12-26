import 'dart:convert';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

final _logger = Logger('authpass.cloud_storage_helper');

/// Common functionality shared across all cloud storages,
/// right now simply storing of oauth tokens.
class CloudStorageHelper implements CloudStorageHelperBase {
  CloudStorageHelper(this.env, this.pathUtil, this.analytics);

  final Env env;
  @override
  final PathUtil pathUtil;
  @override
  final Analytics analytics;
  BiometricStorageFile? _storageFile;

  /// All providers share one record, so changes must not overlap.
  final _lock = Lock();

  Future<BiometricStorageFile> _getStorageFile() async =>
      _storageFile ??= await BiometricStorage().getStorage(
        nonNls('${env.storageNamespace ?? ''}CloudProviderCreds'),
        options: StorageFileInitOptions(authenticationRequired: false),
      );

  Future<Map<String, dynamic>> _readDataMap() async {
    final file = await _getStorageFile();
    final data = await file.read();
    if (data == null) {
      return <String, dynamic>{};
    }
    try {
      return json.decode(data) as Map<String, dynamic>;
    } catch (e, stackTrace) {
      // Never log or rethrow `e`: a [FormatException] quotes part of its input,
      // which holds the credentials of all providers. Starting over with an
      // empty map also lets the next login store its credentials again.
      _logger.severe(
        'Unable to read stored cloud storage credentials (${e.runtimeType}). '
        'Ignoring them.',
        null,
        stackTrace,
      );
      return <String, dynamic>{};
    }
  }

  Future<void> _writeDataMap(Map<String, dynamic> dataMap) async {
    final file = await _getStorageFile();
    await file.write(json.encode(dataMap));
  }

  @override
  Future<String?> loadCredentials(String cloudStorageId) async {
    final Object? credentials = (await _lock.synchronized(
      _readDataMap,
    ))[cloudStorageId];
    if (credentials is String?) {
      return credentials;
    }
    _logger.severe(
      'Stored credentials for $cloudStorageId are not a string '
      '(${credentials.runtimeType}). Ignoring them.',
    );
    return null;
  }

  @override
  Future<void> saveCredentials(String cloudStorageId, String data) =>
      _lock.synchronized(() async {
        final dataMap = await _readDataMap();
        dataMap[cloudStorageId] = data;
        await _writeDataMap(dataMap);
      });

  @override
  Future<void> deleteCredentials(String cloudStorageId) =>
      _lock.synchronized(() async {
        final dataMap = await _readDataMap();
        if (dataMap.containsKey(cloudStorageId)) {
          dataMap.remove(cloudStorageId);
          await _writeDataMap(dataMap);
        }
      });
}
