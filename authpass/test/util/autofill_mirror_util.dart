import 'dart:async';
import 'dart:io';

import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Keeps its copies in [directory], on every platform.
class TestMirror extends AutofillMirror {
  TestMirror(
    this.directory,
    BiometricStorage storage, {
    super.appGroup = _testGroup,
  }) : super(biometricStorage: storage);

  static Future<String?> _testGroup() async => 'group.test';

  final Directory directory;
  bool failResolution = false;

  @override
  Future<Directory?> container() async {
    if (failResolution) {
      throw const FileSystemException('Synthetic app group lookup failure');
    }
    return directory;
  }
}

class TestKeychain extends Fake implements BiometricStorage {
  final items = <String, String>{};
  final groups = <String?>{};
  Completer<void>? writeStarted;
  Completer<void>? releaseWrite;

  @override
  Future<BiometricStorageFile> getStorage(
    String name, {
    StorageFileInitOptions? options,
    bool forceInit = false,
    PromptInfo promptInfo = PromptInfo.defaultValues,
  }) async {
    groups.add(options?.darwinKeychainAccessGroup);
    return BiometricStorageFile(this, name, promptInfo);
  }

  @override
  Future<void> write(String name, String content, PromptInfo promptInfo) async {
    final gate = releaseWrite;
    writeStarted?.complete();
    writeStarted = null;
    releaseWrite = null;
    await gate?.future;
    items[name] = content;
  }

  @override
  Future<bool?> delete(String name, PromptInfo promptInfo) async {
    items.remove(name);
    return true;
  }

  @override
  Future<bool> dispose(String name, PromptInfo promptInfo) async => true;
}
