import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/browser/database.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:kdbx/kdbx.dart';
import 'package:path/path.dart' as p;

// Only the build and tests run this generator. No vault creation at unlock.
Future<void> main(List<String> arguments) async {
  final pins = await generateSamples(Directory(arguments.single));
  stdout.write(
    base64Encode(utf8.encode('DEMO_FILES=${pins.values.join(':')}')),
  );
}

Future<Map<Database, String>> generateSamples(Directory directory) async {
  final pins = <Database, String>{};
  for (final db in Database.values) {
    final file = KdbxFormat().create(db.credentials, db.label);
    try {
      final root = file.body.rootGroup;
      final sites = file.createGroup(parent: root, name: 'Sites');
      final logins = file.createGroup(parent: sites, name: 'Logins');
      KdbxEntry account(
        KdbxGroup group,
        String name, {
        String host = 'login.example.com',
        String? code,
      }) {
        final entry = KdbxEntry.create(file, group)
          ..setString(KdbxKeyCommon.URL, PlainValue('$host:8443'))
          ..setString(KdbxKeyCommon.USER_NAME, PlainValue('$name@example.com'))
          ..setString(
            KdbxKeyCommon.PASSWORD,
            ProtectedValue.fromString('demo-$name'),
          );
        if (code != null) {
          // The public test seed of RFC 6238.
          entry.setString(
            KdbxKey('otp'),
            ProtectedValue.fromString(
              'otpauth://totp/sample?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&$code',
            ),
          );
        }
        group.addEntry(entry);
        return entry;
      }

      if (db == Database.personal) {
        final personal = account(
          logins,
          'personal',
          code: 'digits=6&period=30',
        );
        final passkey = Passkey.generate(
          relyingParty: 'login.example.com',
          username: 'personal@example.com',
          userHandle: Uint8List.fromList(utf8.encode('personal')),
          algorithms: const [-7],
        );
        KdbxPasskey.write(
          personal,
          passkey,
          origin: 'https://login.example.com:8443',
        );
        // What the website knows about it, for checking a signature.
        await File(p.join(directory.path, 'passkey.json')).writeAsString(
          jsonEncode({
            'id': base64Encode(passkey.credentialId),
            'publicKey': base64Encode(await passkey.key.spkiPublicKey()),
          }),
        );
        account(root, 'elsewhere', host: 'unrelated.test');
        final trash = file.getRecycleBinOrCreate();
        account(file.createGroup(parent: trash, name: 'Old'), 'deleted');
      } else {
        account(sites, 'shared', host: 'accounts.example.com');
        account(
          logins,
          'work',
          host: 'http://login.example.com',
          code: 'digits=8&period=15',
        );
        final hidden = file.createGroup(parent: root, name: 'Hidden');
        hidden.enableSearching.set(false);
        account(file.createGroup(parent: hidden, name: 'Nested'), 'hidden');
      }
      final bytes = await file.save();
      final destination = File(p.join(directory.path, db.filename));
      await destination.create(exclusive: true);
      await destination.writeAsBytes(bytes);
      pins[db] = fingerprint(bytes);
    } finally {
      file.dispose();
    }
  }
  return pins;
}
