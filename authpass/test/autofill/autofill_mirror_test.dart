import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/mac_autofill.dart';
import 'package:autofill_shared/autofill_manifest.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:path/path.dart' as p;

void main() {
  const accountPrefix = 'AutofillTransformedKeys_';
  final format = KdbxFormat();
  late Directory container;
  late _TestKeychain keys;
  late AutofillMirror mirror;
  late KdbxFile vault;

  setUp(() async {
    container = await Directory.systemTemp.createTemp('autofill-mirror-test');
    keys = _TestKeychain();
    mirror = _TestMirror(container, keys)
      ..macAutofill = MacAutofill(
        appGroup: 'group.test',
        container: container.path,
      );
    vault = format.create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Before',
    );
    final initial = await vault.save();
    expect(
      await mirror.syncFile(
        fileUuid: 'one',
        name: 'Vault',
        credentials: vault.transformedKeyCredentials,
        bytes: initial,
      ),
      isTrue,
    );
  });

  tearDown(() async {
    await container.delete(recursive: true);
  });

  Future<String?> readVault(String uuid) async {
    // Independent reader, matching the extension's manifest and key lookup.
    final index = File(p.join(container.path, AutofillManifest.fileName));
    final entry = AutofillManifest.parse(
      await index.readAsString(),
    ).byFileUuid(uuid)!;
    final key =
        json.decode(keys.items['$accountPrefix${entry.keyId}']!)
            as Map<String, dynamic>;
    expect(key['kdfFingerprint'], entry.kdfFingerprint);
    final opened = await format.read(
      await File(p.join(container.path, entry.fileName)).readAsBytes(),
      TransformedKeyCredentials(
        transformedKey: base64.decode(key['transformedKey'] as String),
        kdfFingerprint: entry.kdfFingerprint,
      ),
    );
    return opened.body.meta.databaseName.get();
  }

  Future<({Uint8List bytes, TransformedKeyCredentials credentials})>
  saveRevision(String name) async {
    vault.body.meta.databaseName.set(name);
    final bytes = await vault.save();
    return (bytes: bytes, credentials: vault.transformedKeyCredentials!);
  }

  test('a read during publication can open the previous revision', () async {
    final previous = (await mirror.readManifest()).entries.single;
    final second = await saveRevision('After');
    final writeStarted = keys.writeStarted = Completer<void>();
    final releaseWrite = keys.releaseWrite = Completer<void>();
    final saving = mirror.syncFile(
      fileUuid: 'one',
      name: 'Vault',
      credentials: second.credentials,
      bytes: second.bytes,
    );
    await writeStarted.future;
    try {
      expect(await readVault('one'), 'Before');
    } finally {
      releaseWrite.complete();
    }

    expect(await saving, isTrue);
    expect(await readVault('one'), 'After');
    expect(keys.items.containsKey('$accountPrefix${previous.keyId}'), isFalse);
    expect(
      File(p.join(container.path, previous.fileName)).existsSync(),
      isFalse,
    );
  });

  group('on iOS', () {
    String? appGroup;
    late AutofillMirror mirror;

    setUp(() {
      keys.items.clear();
      keys.groups.clear();
      mirror = _TestMirror(container, keys, appGroup: () async => appGroup);
    });

    Future<bool> publish() async {
      final revision = await saveRevision('iOS');
      return await mirror.syncFile(
        fileUuid: 'two',
        name: 'Vault',
        credentials: revision.credentials,
        bytes: revision.bytes,
      );
    }

    test('the keys are in the group of the build', () async {
      appGroup = 'group.test.debug';
      expect(await publish(), isTrue);
      expect(keys.items, hasLength(1));
      expect(keys.groups, {'group.test.debug'});
    });

    for (final missing in [null, '']) {
      test('nothing is shared if the group is "$missing"', () async {
        appGroup = missing;
        expect(await publish(), isFalse);
        expect(keys.items, isEmpty);
        expect(keys.groups, isEmpty);
        final manifest = await mirror.readManifest();
        expect(manifest.byFileUuid('two'), isNull);
      });
    }
  });

  test('tells the extension which vaults can take a passkey', () async {
    expect(
      (await mirror.readManifest()).entries.single.canTakePasskeys,
      isFalse,
    );
    final second = await saveRevision('After');
    await mirror.syncFile(
      fileUuid: 'one',
      name: 'Vault',
      credentials: second.credentials,
      bytes: second.bytes,
      canTakePasskeys: true,
    );
    expect(
      (await mirror.readManifest()).entries.single.canTakePasskeys,
      isTrue,
    );
  });

  test(
    'failed manifest publication leaves the vault readable and retryable',
    () async {
      final stagingPath = p.join(
        container.path,
        '${AutofillManifest.fileName}.next',
      );
      final blocked = await Directory(stagingPath).create();
      final second = await saveRevision('After');
      Future<bool> publish() => mirror.syncFile(
        fileUuid: 'one',
        name: 'Vault',
        credentials: second.credentials,
        bytes: second.bytes,
      );

      expect(await publish(), isFalse);
      expect(await readVault('one'), 'Before');
      expect(keys.items, hasLength(1));
      await blocked.delete();

      expect(await publish(), isTrue);
      expect(await readVault('one'), 'After');
      expect(keys.items, hasLength(1));
    },
  );

  test(
    'overlapping publications preserve both vaults and their own keys',
    () async {
      final second = await saveRevision('Second');
      final third = await saveRevision('Third');
      final writeStarted = keys.writeStarted = Completer<void>();
      final releaseWrite = keys.releaseWrite = Completer<void>();
      final savingFirst = mirror.syncFile(
        fileUuid: 'one',
        name: 'Vault',
        credentials: second.credentials,
        bytes: second.bytes,
      );
      await writeStarted.future;
      final savingSecond = mirror.syncFile(
        fileUuid: 'two',
        name: 'Other Vault',
        credentials: third.credentials,
        bytes: third.bytes,
      );
      releaseWrite.complete();

      expect(await savingFirst, isTrue);
      expect(await savingSecond, isTrue);
      expect(await readVault('one'), 'Second');
      expect(await readVault('two'), 'Third');

      await mirror.removeFile('one');
      expect((await mirror.readManifest()).byFileUuid('one'), isNull);
      expect(await readVault('two'), 'Third');
      expect(keys.items, hasLength(1));
      await mirror.clear();
      expect((await mirror.readManifest()).entries, isEmpty);
      expect(keys.items, isEmpty);
    },
  );

  test('recovers from incomplete JSON left by an older app', () async {
    final index = File(p.join(container.path, AutofillManifest.fileName));
    await index.writeAsString('{"version":1,"entries":[');
    final second = await saveRevision('Recovered');
    expect(
      await mirror.syncFile(
        fileUuid: 'one',
        name: 'Vault',
        credentials: second.credentials,
        bytes: second.bytes,
      ),
      isTrue,
    );
    expect(await readVault('one'), 'Recovered');
    expect(keys.items, hasLength(1));
  });

  test('failed revocation keeps the published pair until retry', () async {
    final old = (await mirror.readManifest()).entries.single;
    final blocked = await Directory(
      p.join(container.path, '${AutofillManifest.fileName}.next'),
    ).create();

    expect(await mirror.removeFile('one'), isFalse);
    expect(await readVault('one'), 'Before');
    expect(keys.items.containsKey('$accountPrefix${old.keyId}'), isTrue);
    await blocked.delete();

    expect(await mirror.removeFile('one'), isTrue);
    expect((await mirror.readManifest()).entries, isEmpty);
    expect(keys.items, isEmpty);
  });

  test('a vault which goes away loses its key when its copy stays', () async {
    final second = await saveRevision('Second');
    expect(
      await mirror.syncFile(
        fileUuid: 'two',
        name: 'Other Vault',
        credentials: second.credentials,
        bytes: second.bytes,
      ),
      isTrue,
    );
    final left = (await mirror.readManifest()).byFileUuid('one')!;
    final blocked = await Directory(
      p.join(container.path, '${AutofillManifest.fileName}.next'),
    ).create();

    expect(await mirror.removeFile('one', removeKeyOnFailure: true), isFalse);
    expect((await mirror.readManifest()).byFileUuid('one'), isNotNull);
    expect(keys.items.containsKey('$accountPrefix${left.keyId}'), isFalse);
    expect(await readVault('two'), 'Second');
    await blocked.delete();

    // The key being gone already must not keep the copy from going as well.
    expect(await mirror.removeFile('one', removeKeyOnFailure: true), isTrue);
    expect((await mirror.readManifest()).byFileUuid('one'), isNull);
    expect(File(p.join(container.path, left.fileName)).existsSync(), isFalse);
    expect(await readVault('two'), 'Second');
  });

  test('cleans a legacy pair left after the manifest switch', () async {
    const uuid = '975a1cde-ff44-491a-a017-d9c40f740399';
    final revision = await saveRevision('Migrated');
    expect(
      await mirror.syncFile(
        fileUuid: uuid,
        name: 'Migrated vault',
        credentials: revision.credentials,
        bytes: revision.bytes,
      ),
      isTrue,
    );
    final current = (await mirror.readManifest()).byFileUuid(uuid)!;
    final legacy = File(p.join(container.path, 'vaults', '$uuid.kdbx'));
    await legacy.writeAsBytes(revision.bytes);
    keys.items['$accountPrefix$uuid'] =
        keys.items['$accountPrefix${current.keyId}']!;

    // The index already points at the new account, as it would after a
    // process interruption between publishing and cleaning the legacy pair.
    expect(await mirror.removeFile('another-vault'), isTrue);
    expect(await readVault(uuid), 'Migrated');
    expect(legacy.existsSync(), isFalse);
    expect(keys.items.containsKey('$accountPrefix$uuid'), isFalse);
  });

  test(
    'a failed clear reports failure and a retry revokes the vault',
    () async {
      final blocked = await Directory(
        p.join(container.path, '${AutofillManifest.fileName}.next'),
      ).create();

      expect(await mirror.clear(), isFalse);
      expect((await mirror.readManifest()).entries, hasLength(1));
      expect(keys.items, isEmpty);
      await blocked.delete();

      expect(await mirror.clear(), isTrue);
      expect((await mirror.readManifest()).entries, isEmpty);
      expect(keys.items, isEmpty);
    },
  );

  // A manifest this version refuses to parse must not make "revoke
  // everything" impossible: that is the one way out the user has left.
  test('clear revokes a mirror whose manifest cannot be read', () async {
    final index = File(p.join(container.path, AutofillManifest.fileName));
    final published = AutofillManifest.parse(await index.readAsString());
    await index.writeAsString(
      json.encode({...published.toJson(), 'version': 99}),
    );
    expect(await mirror.removeFile('one'), isFalse);

    expect(await mirror.clear(), isTrue);
    expect((await mirror.readManifest()).entries, isEmpty);
    expect(keys.items, isEmpty);
    expect(
      File(
        p.join(container.path, published.entries.single.fileName),
      ).existsSync(),
      isFalse,
    );
  });

  test('a container lookup failure is never reported as revocation', () async {
    final coldMirror = _TestMirror(container, keys)..failResolution = true;
    expect(await coldMirror.removeFile('one'), isFalse);
    expect(await coldMirror.clear(), isFalse);
    expect(await readVault('one'), 'Before');

    coldMirror.failResolution = false;
    expect(await coldMirror.clear(), isTrue);
    expect(keys.items, isEmpty);
  });

  test('every lock leaves another marker, even on a full disk', () async {
    final marker = File(
      p.join(container.path, AutofillMirror.lockMarkerFileName),
    );
    await mirror.markLocked();
    final first = await marker.readAsString();
    await mirror.markLocked();
    final second = await marker.readAsString();
    expect(second, isNot(first));
    expect(await readVault('one'), 'Before');

    // Stands in for a disk that takes no new content. Every lock has to be
    // seen, not only the first, and even if there never was a marker.
    await Directory('${marker.path}.next').create();
    final old = DateTime(2020);
    for (var i = 0; i < 2; i++) {
      marker.setLastModifiedSync(old);
      await mirror.markLocked();
      expect(await marker.readAsString(), second);
      expect(marker.lastModifiedSync().isAfter(old), isTrue);
    }
    await marker.delete();
    await mirror.markLocked();
    expect(marker.existsSync(), isTrue);
  });

  test('writes no lock marker where no macOS extension reads it', () async {
    mirror.macAutofill = null;
    await mirror.markLocked();
    expect(
      File(
        p.join(container.path, AutofillMirror.lockMarkerFileName),
      ).existsSync(),
      isFalse,
    );
  });

  test(
    'a vault which cannot be removed still ends the unlocked time',
    () async {
      final marker = File(
        p.join(container.path, AutofillMirror.lockMarkerFileName),
      );
      await Directory(
        p.join(container.path, '${AutofillManifest.fileName}.next'),
      ).create();
      expect(await mirror.removeFile('one'), isFalse);
      expect(marker.existsSync(), isFalse);
      expect(await mirror.removeFile('one', removeKeyOnFailure: true), isFalse);
      final removed = await marker.readAsString();
      expect(await mirror.clear(), isFalse);
      expect(await marker.readAsString(), isNot(removed));
    },
  );

  test('copies nothing before AutoFill is turned on', () async {
    var isOn = false;
    mirror.mayPublish = () async => isOn;
    final revision = await saveRevision('After');
    Future<bool> publish() => mirror.syncFile(
      fileUuid: 'two',
      name: 'Vault',
      credentials: revision.credentials,
      bytes: revision.bytes,
    );
    expect(await publish(), isFalse);
    expect((await mirror.readManifest()).byFileUuid('two'), isNull);
    expect(keys.items, hasLength(1));
    isOn = true;
    expect(await publish(), isTrue);
  });

  test('notes for the extension whether AutoFill is on', () async {
    final note = File(
      p.join(container.path, AutofillMirror.switchedOnFileName),
    );
    for (final isOn in [false, true, true, false]) {
      await mirror.noteSwitchedOn(isOn);
      expect(note.existsSync(), isOn);
    }
    // Must not throw, whatever happens.
    await (_TestMirror(container, keys)..failResolution = true).noteSwitchedOn(
      true,
    );
    expect(note.existsSync(), isFalse);
  });

  test('stores how long Touch ID may be reused', () async {
    expect(await mirror.reuseSeconds(), 60);
    for (final seconds in MacAutofill.reuseChoices) {
      await mirror.setReuseSeconds(seconds);
      expect(await mirror.reuseSeconds(), seconds);
    }
    final file = File(p.join(container.path, AutofillMirror.settingsFileName));
    // As the extension: anything unknown asks every time.
    for (final content in ['broken', '{}', '{"reuseSeconds": 99999}']) {
      await file.writeAsString(content);
      expect(await mirror.reuseSeconds(), 0);
    }
  });
}

class _TestMirror extends AutofillMirror {
  _TestMirror(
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

class _TestKeychain extends Fake implements BiometricStorage {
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
