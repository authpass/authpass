import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:path/path.dart' as p;

import 'database.dart';

// Each signed build pins the exact encrypted bytes of its two resources.
// Neither the launcher nor the browser supplies a path or a digest.
class SampleFiles {
  SampleFiles(this.directory, this.pins);

  factory SampleFiles.bundled() {
    final binary = File(Platform.resolvedExecutable).parent;
    final contents = Platform.isWindows ? binary : binary.parent;
    final pins = const String.fromEnvironment('DEMO_FILES').split(':');
    return SampleFiles(
      Directory(p.join(contents.path, 'Resources')),
      Map.fromIterables(Database.values, pins),
    );
  }

  final Directory directory;
  final Map<Database, String> pins;

  // A stable extension ID must not extend an existing database grant to
  // freshly generated files in another build.
  String identity(Set<Database> scope) =>
      scope.map((db) => '${db.name}=${pins[db]!}').join(',');

  // Synchronous so the last check and the socket write share one event turn.
  // The generated files are under 2 KiB. Bound reads even after replacement.
  Uint8List? _read(Database db) {
    final path = p.join(directory.path, db.filename);
    try {
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      final handle = File(path).openSync();
      try {
        final bytes = handle.readSync(8192);
        return bytes.length < 8192 && fingerprint(bytes) == pins[db]
            ? bytes
            : null;
      } finally {
        handle.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  bool current(Map<Database, KdbxFile> opened) => opened.entries.every(
    (item) => !item.value.isDirty && _read(item.key) != null,
  );

  Future<KdbxFile?> open(Database db) async {
    final bytes = _read(db);
    if (bytes == null) {
      return null;
    }
    // Same reader as an ordinary AuthPass open, without registering recent
    // files, quick unlock, cloud storage or credential provider mirrors.
    final result = await KdbxBloc.readKdbxFile(
      KdbxFormat(),
      KdbxReadArgs(bytes, db.credentials),
    );
    return result.file;
  }
}

Iterable<KdbxEntry> searchableEntries(KdbxGroup group) sync* {
  if (group == group.file.recycleBin || group.enableSearching.get() == false) {
    return;
  }
  for (final entry in group.entries) {
    // This prototype has no reference resolver. Never show or release a
    // literal KeePass field reference or assume a field exists.
    if (entry.getString(KdbxKeyCommon.PASSWORD) != null &&
        const [
          KdbxKeyCommon.USER_NAME,
          KdbxKeyCommon.URL,
        ].every((key) {
          final value = entry.getString(key)?.getText();
          return value != null &&
              value.isNotEmpty &&
              !_reference.hasMatch(value);
        })) {
      yield entry;
    }
  }
  for (final child in group.groups) {
    yield* searchableEntries(child);
  }
}

final _reference = RegExp('{REF:', caseSensitive: false);

// Only reveal the chosen password after approval and only when requested.
String? samplePasswordForFill(KdbxEntry entry) {
  final value = entry.getString(KdbxKeyCommon.PASSWORD)?.getText();
  return value == null || value.isEmpty || _reference.hasMatch(value)
      ? null
      : value;
}
