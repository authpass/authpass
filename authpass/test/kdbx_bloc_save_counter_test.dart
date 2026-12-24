import 'dart:typed_data';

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
