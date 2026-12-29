import 'dart:io';

import 'package:authpass/browser/database.dart';
import 'package:kdbx/kdbx.dart';
import 'package:path/path.dart' as p;

// Run only on a just-built smoke kit. Never log KDBX values or exceptions.
Future<void> main(List<String> arguments) async {
  try {
    for (final db in Database.values) {
      final path = p.join(arguments.single, 'Resources', db.filename);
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
          if (entry.getString(KdbxKeyCommon.URL)?.getText() !=
                  'https://login.example.com:8443' ||
              entry.getString(KdbxKeyCommon.PASSWORD)?.getText()?.isNotEmpty !=
                  true) {
            exit(1);
          }
        } else if (created.isNotEmpty) {
          exit(1);
        }
      } finally {
        file.dispose();
      }
    }
    stdout.writeln('Reopened both vaults. New login saved only in Personal.');
  } on Object {
    stderr.writeln('Synthetic vault verification failed');
    exitCode = 1;
  }
}
