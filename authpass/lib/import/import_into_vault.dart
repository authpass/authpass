import 'package:authpass/import/password_export.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Adds everything in [export] to the [file], in groups named like the folders.
/// Does not save it.
///
/// The [file] has to be new. It has to be saved even if it is not dirty.
Future<void> importIntoVault(PasswordExport export, KdbxFile file) async {
  final groups = _Groups(file);
  final sinceFrame = Stopwatch()..start();
  for (final exported in export.entries) {
    if (sinceFrame.elapsedMilliseconds > 8) {
      // Thousands of entries take seconds. The app must not freeze meanwhile.
      await Future<void>.delayed(Duration.zero);
      sinceFrame.reset();
    }
    final group = groups.of(exported.folder);
    final entry = KdbxEntry.create(file, group);
    group.addEntry(entry);
    _fill(entry, exported);
    if (file.dirtyObjects.length > 100) {
      // kdbx copies all of them after every change, which takes minutes for
      // some ten thousand entries.
      file.markClean(file.dirtyObjects.toList());
    }
  }
}

@NonNls
void _fill(KdbxEntry entry, ExportedEntry exported) {
  final used = <String>{};

  // kdbx compares the names of fields without case.
  KdbxKey unusedKey(String name) {
    final text = name.replaceAll(_notInXml, '').trim();
    final base = text.isEmpty ? 'Field' : text;
    var key = base;
    for (var i = 2; !used.add(key.toLowerCase()); i++) {
      key = '$base $i';
    }
    return KdbxKey(key);
  }

  void set(KdbxKey key, String value, {bool protect = false}) {
    used.add(key.key.toLowerCase());
    if (value.isNotEmpty) {
      entry.setString(
        key,
        protect ? ProtectedValue.fromString(value) : _plain(value),
      );
    }
  }

  set(KdbxKeyCommon.TITLE, exported.title);
  set(KdbxKeyCommon.USER_NAME, exported.username);
  set(KdbxKeyCommon.PASSWORD, exported.password, protect: true);
  set(KdbxTotp.otp, exported.oneTimeCode ?? '', protect: true);
  for (final key in [KdbxTotp.legacy, KdbxTotp.seed, KdbxTotp.settings]) {
    // Anything in one of these is taken for a one-time code.
    used.add(key.key.toLowerCase());
  }
  set(
    KdbxKey('Notes'),
    exported.notes.replaceAll('\r\n', '\n'),
    protect: exported.areNotesSecret,
  );

  // Only a website can be opened, so apps never go into the main field.
  final website = exported.addresses
      .where((address) => !address.startsWith('androidapp://'))
      .firstOrNull;
  set(KdbxKeyCommon.URL, website ?? '');
  var index = 0;
  for (final address in exported.addresses) {
    if (address != website) {
      set(KdbxKey(index == 0 ? 'KP2A_URL' : 'KP2A_URL_$index'), address);
      index++;
    }
  }

  for (final (:name, :value) in exported.fields) {
    set(unusedKey(name), value, protect: true);
  }
  if (exported.tags.isNotEmpty) {
    entry.tags.set(exported.tags.join(';'));
  }
}

/// These cannot be written to XML, so the vault could not be opened again. A
/// [ProtectedValue] is encoded and can have them.
final _notInXml = RegExp(
  '[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]', // NON-NLS
);

@NonNls
PlainValue _plain(String value) => PlainValue(value.replaceAll(_notInXml, ''));

/// Folders with the same name in the same place are the same.
class _Groups {
  _Groups(this.file);

  final KdbxFile file;
  final _children = <(KdbxGroup, String), KdbxGroup>{};

  @NonNls
  KdbxGroup of(List<String> path) {
    var group = file.body.rootGroup;
    for (final name in path) {
      final parent = group;
      group = _children.putIfAbsent(
        (parent, name),
        () => file.createGroup(
          parent: parent,
          name: name.replaceAll(_notInXml, ''),
        ),
      );
    }
    return group;
  }
}
