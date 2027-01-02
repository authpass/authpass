import 'dart:convert';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_account_records.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

final _logger = Logger('authpass.cloud_storage_helper');

/// Common functionality shared across all cloud storages, which is storing their
/// sign-ins. Those of the first accounts are in one record. Each further account
/// has its own, see [StorageAccountRecords].
class CloudStorageHelper implements CloudStorageHelperBase {
  CloudStorageHelper(this.env, this.pathUtil, this.analytics);

  final Env env;
  @override
  final PathUtil pathUtil;
  @override
  final Analytics analytics;
  final _records = <String, BiometricStorageFile>{};

  /// All providers share one record, so changes must not overlap.
  final _lock = Lock();

  late final accounts = StorageAccountRecords(_openRecord, _lock);

  @NonNls
  static const _sharedRecord = 'CloudProviderCreds';

  Future<BiometricStorageFile> _openRecord(String name) async =>
      _records[name] ??= await BiometricStorage().getStorage(
        nonNls('${env.storageNamespace ?? ''}$name'),
        options: StorageFileInitOptions(authenticationRequired: false),
      );

  Future<Map<String, dynamic>> _readDataMap() async {
    final file = await _openRecord(_sharedRecord);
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
    final file = await _openRecord(_sharedRecord);
    await file.write(json.encode(dataMap));
  }

  @override
  Future<StorageAccount?> loadAccount(String cloudStorageId) =>
      accounts.loadAccount(cloudStorageId);

  @override
  Future<String?> loadCredentials(String cloudStorageId) async {
    if (CloudStorageProvider.isFurtherAccount(cloudStorageId)) {
      return await accounts.loadSignIn(cloudStorageId);
    }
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
  Future<void> saveCredentials(String cloudStorageId, String data) {
    if (CloudStorageProvider.isFurtherAccount(cloudStorageId)) {
      return accounts.saveSignIn(cloudStorageId, data);
    }
    return _lock.synchronized(() async {
      final dataMap = await _readDataMap();
      dataMap[cloudStorageId] = data;
      await _writeDataMap(dataMap);
    });
  }

  @override
  Future<void> saveSignIn(
    String cloudStorageId,
    String data, {
    required StorageAccount account,
  }) async {
    try {
      await saveCredentials(cloudStorageId, data);
    } on RemovedAccountException {
      // AutoFill on Android runs next to the app, so it must not change the list
      // of accounts.
      if (AndroidPopupSession.isAutofill) {
        rethrow;
      }
      await accounts.add(cloudStorageId, account: account, signIn: data);
      return;
    }
    try {
      await accounts.saveAccount(cloudStorageId, account);
    } catch (e) {
      // Nothing is lost: it was there before, or the sign-in has it as well.
      _logger.warning('Unable to remember an account (${e.runtimeType}).');
    }
  }

  @override
  Future<void> deleteCredentials(String cloudStorageId) {
    if (CloudStorageProvider.isFurtherAccount(cloudStorageId)) {
      return accounts.deleteSignIn(cloudStorageId);
    }
    return _lock.synchronized(() async {
      final dataMap = await _readDataMap();
      if (dataMap.containsKey(cloudStorageId)) {
        dataMap.remove(cloudStorageId);
        await _writeDataMap(dataMap);
      }
    });
  }
}
