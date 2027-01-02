import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/unknown_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../util/kdbx4_upgrade_util.dart';
import '../util/memory_cloud_helper.dart';
import '../util/test_util.dart';

class _Biometrics extends Fake implements BiometricStorage {
  _Biometrics(this.stored);

  final String stored;

  @override
  Future<String?> read(String name, PromptInfo promptInfo) async => stored;
}

OpenedFile _vault(String name, String storageId) => OpenedFile(
  (b) => b
    ..uuid = name
    ..name = name
    ..sourceType = OpenedFilesSourceType.CloudStorage
    ..sourcePath = json.encode({
      OpenedFile.SOURCE_CLOUD_STORAGE_ID: storageId,
      OpenedFile.SOURCE_CLOUD_STORAGE_DATA: {
        'id': '/dav/$name.kdbx',
        'name': '$name.kdbx',
        'path': '/$name.kdbx',
      },
    }),
);

/// What a newer version left behind, for example with a second account of a
/// storage which only has one here.
void main() {
  const further = 'AuthPassCloudProvider:5d0c';
  late CloudStorageBloc storages;

  setUp(() {
    // On a Mac, this starts the Google Sign-In plugin, which tests don't have.
    storages = runZonedGuarded(
      () => CloudStorageBloc(
        TestEnv(EnvSecrets.nullSecrets),
        MemoryCloudHelper().pathUtil,
        MockAnalytics() as Analytics,
      ),
      (error, _) => expect(error, isA<UnimplementedError>()),
    )!;
  });

  FileSourceCloudStorage sourceOf(String storageId) =>
      _vault('Work', storageId).toFileSource(storages)
          as FileSourceCloudStorage;

  test('a known storage is the one which is offered', () {
    final source = sourceOf('WebDavProvider');
    expect(source.provider, same(storages.providerById('WebDavProvider')));
    expect(source.isStorageUnknown, isFalse);
  });

  test('a further account looks like its storage, but is not used as it', () {
    final source = sourceOf(further);
    expect(source.isStorageUnknown, isTrue);
    final known = storages.providerById('AuthPassCloudProvider')!;
    expect(source.provider, isNot(known));
    expect(source.provider.displayName, known.displayName);
    expect(source.displayIcon, FileSourceIcon.authPass);
  });

  test('another kind of storage has a name as well', () {
    final source = sourceOf('OtherProvider');
    expect(source.isStorageUnknown, isTrue);
    expect(source.provider.displayName, isNotEmpty);
    expect(source.displayPath, '/Work.kdbx');
  });

  test('a newer version finds the vault again', () {
    final vault = _vault('Work', further);
    final again = OpenedFile.fromFileSource(
      vault.toFileSource(storages),
      'Work',
    );
    expect(json.decode(again.sourcePath), json.decode(vault.sourcePath));
  });

  test('not even the copy for reading offline opens', () async {
    final source = sourceOf(further);
    FileSourceCloudStorage(
      // The same copies, as they only depend on the id of the vault.
      provider: storages.providerById('WebDavProvider')!,
      fileInfo: source.fileInfo,
      uuid: source.uuid,
    ).keepCopy(FileContent(Uint8List(3), const {}));
    await pumpEventQueue();
    expect(await source.copySavedAt(), isNotNull);

    await expectLater(
      source.content(),
      emitsInOrder([emitsError(isA<UnknownStorageException>()), emitsDone]),
    );

    // Hiding the vault removes it, like for any other.
    await source.deleteCache();
    expect(await source.copySavedAt(), isNull);
  });

  test('Quick Unlock opens the other vaults', () async {
    final hash = base64.encode(
      Credentials(ProtectedValue.fromString('synthetic')).getHash(),
    );
    final quickUnlock = QuickUnlockStorage(
      storageFile: BiometricStorageFile(
        _Biometrics(json.encode({'Work': hash, 'Family': hash})),
        'fixture',
        PromptInfo.defaultValues,
      ),
      cloudStorageBloc: storages,
      env: TestEnv(EnvSecrets.nullSecrets),
      analytics: MockAnalytics() as Analytics,
    );
    final appData = FakeAppDataBloc()
      ..appData = AppData(
        (b) => b.previousFiles.addAll([
          _vault('Work', further),
          _vault('Family', 'WebDavProvider'),
        ]),
      );
    final unlocked = await quickUnlock.loadQuickUnlockFile(appData);
    expect(unlocked.keys.map((source) => source.uuid), ['Family']);
  });
}
