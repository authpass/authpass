import 'dart:convert';
import 'dart:io';

import 'package:authpass/browser/database.dart';
import 'package:kdbx/kdbx.dart';
import 'package:path/path.dart' as p;

// Run only on a just-built smoke kit. Never log KDBX values or exceptions.
Future<void> main() async {
  try {
    // The test driver sends the kit path and a digest over a private pipe.
    // Keep the generated password out of command lines, logs and files.
    final input = jsonDecode(await stdin.transform(utf8.decoder).join());
    final (kit, expected) = switch (input) {
      [final String directory, final String digest] => (directory, digest),
      _ => throw const FormatException(),
    };
    for (final db in Database.values) {
      final path = p.join(kit, 'Resources', db.filename);
      final file = await KdbxFormat().read(
        await File(path).readAsBytes(),
        db.credentials,
      );
      try {
        final created = file.body.rootGroup.getAllEntries().where(
          (entry) =>
              entry.getString(KdbxKeyCommon.USER_NAME)?.getText() ==
              'created@example.com',
        );
        if (db == Database.personal) {
          final entry = created.single;
          final password = entry.getString(KdbxKeyCommon.PASSWORD)?.getText();
          if (entry.getString(KdbxKeyCommon.URL)?.getText() !=
                  'https://login.example.com:8443' ||
              password == null ||
              password.isEmpty ||
              fingerprint(utf8.encode(password)) != expected) {
            exit(1);
          }
        } else if (created.isNotEmpty) {
          exit(1);
        }
      } finally {
        file.dispose();
      }
    }
    stdout.writeln('Verified the filled password in Personal only.');
  } on Object {
    stderr.writeln('Synthetic vault verification failed');
    exitCode = 1;
  }
}
