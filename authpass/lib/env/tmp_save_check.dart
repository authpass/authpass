// Temporary, removed before merging: saves a file the way the app saves a local
// vault, and records in CHECK_DIR what happened.
import 'dart:io' as io;

import 'package:authpass/utils/safe_file_write.dart';
import 'package:file/local.dart';
import 'package:logging/logging.dart';

Future<void> main() async {
  final dir = io.Platform.environment['CHECK_DIR']!;
  final lines = <String>[];
  Logger.root.onRecord.listen((record) {
    lines.add('log ${record.level.name}: ${record.message}');
  });
  var code = 1;
  try {
    final vault = const LocalFileSystem().file('$dir/vault.kdbx');
    await vault.writeAsBytes([1, 2, 3], flush: true);
    await writeFileSafely(vault, [4, 5, 6, 7]);
    lines.add('SAVED ${await vault.readAsBytes()}');
    code = 0;
  } catch (error) {
    lines.add('FAILED ${error.runtimeType}: $error');
  }
  await io.File('$dir/result.txt').writeAsString(lines.join('\n'), flush: true);
  io.exit(code);
}
