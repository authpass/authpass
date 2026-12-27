import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/import/password_export.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Starts the address of an Android app.
@NonNls
const androidAppPrefix = 'androidapp://';

/// Adds everything in [export] to the [file], in groups named like the folders.
/// Does not save it.
void importIntoVault(PasswordExport export, KdbxFile file) =>
    export.entries.forEach(VaultImporter(file).add);

/// Adds single entries to a file, but does not save it.
class VaultImporter {
  VaultImporter(KdbxFile file) : _groups = _Groups(file);

  final _Groups _groups;

  /// Adds a new entry in a group named like the folder.
  KdbxEntry add(ExportedEntry exported) {
    final group = _groups.of(exported.folder);
    final entry = KdbxEntry.create(_groups.file, group);
    group.addEntry(entry);
    _fill(entry, exported);
    return entry;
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
      .where((address) => !address.startsWith(androidAppPrefix))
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
  late final _bin = recycleBinIn(file);
  final _children = <(KdbxGroup, String), KdbxGroup>{};

  @NonNls
  KdbxGroup of(List<String> path) {
    var group = file.body.rootGroup;
    for (final name in path) {
      final parent = group;
      group = _children.putIfAbsent(
        (parent, name),
        () {
          final stored = name.replaceAll(_notInXml, '');
          return parent.groups.firstWhereOrNull(
                (group) => group != _bin && group.name.get() == stored,
              ) ??
              file.createGroup(parent: parent, name: stored);
        },
      );
    }
    return group;
  }
}
