import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'util/kdbx3_fixture.dart';
import 'util/kdbx4_upgrade_util.dart';

void main() {
  const saveCounter = 'codeux.design.authpass.save';

  KdbxFile createFile() {
    final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Synthetic');
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    file.body.rootGroup.addEntry(entry);
    entry.setString(KdbxKeyCommon.TITLE, PlainValue('Login'));
    return file;
  }

  Future<KdbxFile> editAndSaveTwice(KdbxFile file) async {
    final harness = await UpgradeHarness.open(await file.save());
    for (final url in ['first', 'second']) {
      harness.entry().setString(KdbxKeyCommon.URL, PlainValue(url));
      await harness.bloc.saveFile(harness.file);
    }
    final stored = await harness.readStored();
    expect(stored.body.meta.customData[saveCounter], '2');
    return stored;
  }

  test('counting saves keeps a KDBX 4.0 file at 4.0', () async {
    final stored = await editAndSaveTwice(createFile());
    expect(stored.header.version, KdbxVersion.V4);
    expect(stored.body.meta.customData.lastModificationTime(saveCounter), null);
  });

  test('remembers the name of a cloud attachment which is removed', () async {
    final harness = await UpgradeHarness.open(await createFile().save());
    final info = AuthPassExternalAttachment(
      attachmentId: 'synthetic-id',
      secret: 'synthetic-secret',
      format: AttachmentFormat.gzipChaCha7539,
      size: 1,
    );
    final entry = harness.entry()
      ..createBinary(
        isProtected: false,
        name: 'in cloud.txt',
        bytes: utf8.encode('${info.identifier}${json.encode(info)}'),
      )
      ..createBinary(
        isProtected: false,
        name: 'in vault.txt',
        bytes: Uint8List(1),
      )
      ..createBinary(
        isProtected: false,
        name: 'only looks like it.txt',
        bytes: utf8.encode('${info.identifier}no JSON'),
      );
    await harness.bloc.saveFile(harness.file);

    entry.setString(KdbxKeyCommon.TITLE, PlainValue('Renamed'));
    await harness.bloc.saveFile(harness.file);
    entry.removeBinary(KdbxKey('in cloud.txt'));
    await harness.bloc.saveFile(harness.file);

    final stored = await harness.readStored();
    final remembered = Map.fromEntries(
      stored.body.meta.customData.entries.where(
        (item) => item.key.startsWith(cloudAttachmentKeyPrefix),
      ),
    );
    expect(remembered.keys.single, '${cloudAttachmentKeyPrefix}synthetic-id');
    expect(json.decode(remembered.values.single), {
      'name': 'in cloud.txt',
      'entry': 'Renamed',
      'file': info.toJson().map((k, v) => MapEntry(k, v)),
    });
    expect(stored.header.version, KdbxVersion.V4);
  });

  test('a KDBX 4.1 file stays 4.1 and keeps its new data', () async {
    final file = createFile();
    final icon = KdbxCustomIcon(
      uuid: KdbxUuid.random(),
      data: Uint8List.fromList([1, 2, 3]),
    );
    file.body.meta.addCustomIcon(icon);
    file.body.meta.setCustomIconName(icon.uuid, 'Synthetic icon');
    final stored = await editAndSaveTwice(file);
    expect(stored.header.version, KdbxVersion.V4_1);
    expect(stored.body.meta.customIcons[icon.uuid]?.name, 'Synthetic icon');
  });
}
