// Writes the synthetic vaults for the prototype, and the keys that open them.
//
//   dart --packages=<package_config.json> generate_vaults.dart <output folder>
//
// The keys open nothing but these files. The passwords are made up.

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';

Future<void> main(List<String> args) async {
  for (final count in [2000, 5000]) {
    await _write(args.single, count);
  }
}

Future<void> _write(String folder, int count) async {
  final format = KdbxFormat();
  final file = format.create(
    Credentials(ProtectedValue.fromString('prototype')),
    'AutoFill prototype',
  );
  final random = Random(42);
  final icons = [
    for (var i = 0; i < 30; i++)
      KdbxCustomIcon(
        uuid: KdbxUuid.random(),
        data: Uint8List.fromList(
          List.generate(24 * 1024, (_) => random.nextInt(256)),
        ),
      ),
  ];
  icons.forEach(file.body.meta.addCustomIcon);

  final group = file.body.rootGroup;
  KdbxEntry add(String title, String user, String password, String url) {
    final entry = KdbxEntry.create(file, group);
    group.addEntry(entry);
    entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
    entry.setString(KdbxKeyCommon.USER_NAME, PlainValue(user));
    entry.setString(
      KdbxKeyCommon.PASSWORD,
      ProtectedValue.fromString(password),
    );
    entry.setString(KdbxKeyCommon.URL, PlainValue(url));
    return entry;
  }

  for (var i = 0; i < count - 2; i++) {
    add(
      'Account $i',
      'user$i@example.com',
      'synthetic password $i',
      'https://site$i.example.com',
    ).customIcon = icons[i % icons.length];
  }
  final suggestions = [
    for (final name in ['anna', 'ben'])
      add(
        'Test page $name',
        '$name-$count',
        'secret-of-$name-$count',
        'http://localhost:8765',
      ),
  ];

  final bytes = await file.save();
  final key = file.transformedKeyCredentials!;
  File('$folder/vault_$count.kdbx').writeAsBytesSync(bytes);
  File('$folder/vault_$count.json').writeAsStringSync(
    json.encode({
      'transformedKey': base64.encode(key.transformedKey),
      'kdfFingerprint': key.kdfFingerprint,
      'suggestions': [
        for (final entry in suggestions)
          {
            'uuid': entry.uuid.uuid,
            'username': entry.getString(KdbxKeyCommon.USER_NAME)!.getText(),
          },
      ],
    }),
  );
  stdout.writeln('vault_$count.kdbx: ${bytes.length ~/ 1024} KB');
}
