import 'dart:convert';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';
// The package only creates new files as KDBX 4.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_header.dart';

/// A master password together with a key file.
Credentials kdbx3FixtureCredentials() => Credentials.composite(
  ProtectedValue.fromString('synthetic'),
  utf8.encode('synthetic key file'),
);

/// A synthetic KDBX 3 file with two entries, a group, history, attachments,
/// icons, custom data and a deleted object.
Future<Uint8List> createKdbx3Fixture({bool compressed = true}) async {
  final header = KdbxHeader.createV3();
  if (!compressed) {
    header.fields[HeaderFields.CompressionFlags] = HeaderField(
      HeaderFields.CompressionFlags,
      Uint8List(4),
    );
  }
  final file = KdbxFormat().create(
    kdbx3FixtureCredentials(),
    'Synthetic',
    header: header,
  );
  final root = file.body.rootGroup;
  final icon = KdbxCustomIcon(
    uuid: KdbxUuid.random(),
    data: Uint8List.fromList([1, 2, 3]),
  );
  file.body.meta
    ..addCustomIcon(icon)
    // KDBX 3 has no date for this.
    ..customData.setKeepingVersion('plugin', 'database');

  final group = file.createGroup(parent: root, name: 'Group');
  final entry = KdbxEntry.create(file, group);
  group.addEntry(entry);
  entry
    ..setString(KdbxKeyCommon.TITLE, PlainValue('Login'))
    ..setString(KdbxKeyCommon.USER_NAME, PlainValue('user <&> ü'))
    ..setString(
      KdbxKeyCommon.PASSWORD,
      ProtectedValue.fromString('old password'),
    )
    ..setString(KdbxKey('Custom'), PlainValue(' with spaces '))
    ..setString(KdbxKey('Empty'), PlainValue(''))
    ..customIcon = icon
    ..createBinary(
      isProtected: true,
      name: 'a.txt',
      bytes: utf8.encode('file a'),
    )
    ..createBinary(
      isProtected: false,
      name: 'b.txt',
      bytes: utf8.encode('file b'),
    );
  entry.customData['plugin'] = 'entry';
  entry.times.creationTime.set(DateTime.utc(2001, 2, 3, 4, 5, 6));
  entry.times.expires.set(true);
  entry.times.expiryTime.set(DateTime.utc(2030));

  final other = KdbxEntry.create(file, root);
  root.addEntry(other);
  other.setString(KdbxKeyCommon.TITLE, PlainValue('Other'));
  file.ctx.addDeletedObject(KdbxUuid.random(), DateTime.utc(2010));

  // An edit after a save moves the old version to the history.
  await file.save();
  entry.setString(
    KdbxKeyCommon.PASSWORD,
    ProtectedValue.fromString('new password'),
  );
  return file.save();
}
