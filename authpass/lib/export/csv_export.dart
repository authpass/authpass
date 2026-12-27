import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/import/password_export.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:authpass_totp/otpauth.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The entries of a vault as a CSV file with the columns of Bitwarden. See
/// docs/export.md for the reasons.
///
/// Nothing in it is encrypted, so it must not be logged, and only be written
/// where the user wants to have it.
class CsvExport {
  const CsvExport._({
    required this.bytes,
    required this.count,
    required this.leftOut,
  });

  /// Everything in [file] which was not deleted.
  factory CsvExport.of(KdbxFile file) {
    final rows = <_Row>[];
    final leftOut = <String?>[];
    for (final entry in const AllEntries().entries([file])) {
      try {
        rows.add(_Row.of(entry));
      } on FormatException {
        // Without details, which can have the value.
        leftOut.add(_titleOf(entry));
      }
    }
    return CsvExport._(
      bytes: utf8.encode(_write(rows)),
      count: rows.length,
      leftOut: leftOut,
    );
  }

  final Uint8List bytes;

  /// How many entries are in the file.
  final int count;

  /// The titles of the entries with a value which is damaged, or which no CSV
  /// file can have. Null if there is no title.
  final List<String?> leftOut;

  static String? _titleOf(KdbxEntry entry) {
    try {
      return entry.getString(KdbxKeyCommon.TITLE)?.getText();
    } on FormatException {
      return null;
    }
  }

  @NonNls
  static String _write(List<_Row> rows) {
    // The names of the additional columns by what the import compares.
    final more = <String, String>{};
    for (final row in rows) {
      for (final MapEntry(:key, :value) in row.more.entries) {
        more.putIfAbsent(key, () => value.name);
      }
    }
    final text = StringBuffer();

    void writeLine(Iterable<String> values) => text
      ..writeAll(values, ',')
      ..write('\r\n');

    writeLine([
      ..._columns,
      ...more.values.map(_quote),
    ]);
    for (final row in rows) {
      writeLine(
        [
          for (final column in _columns) ...[
            row.values[column] ?? '',
          ],
          for (final column in more.keys) ...[
            row.more[column]?.value ?? '',
          ],
        ].map(_quote),
      );
    }
    return text.toString();
  }

  /// Without the quotes, spaces at the ends could get lost.
  @NonNls
  static String _quote(String value) => '"${value.replaceAll('"', '""')}"';
}

@NonNls
const _columns = [
  'folder',
  'favorite',
  'type',
  'name',
  'notes',
  'fields',
  'reprompt',
  'login_uri',
  'login_username',
  'login_password',
  'login_totp',
];

/// The names which mean something else to an import.
@NonNls
const _reserved = {..._columns, 'collections', 'archiveddate'};

/// One entry. Making it throws a [FormatException] if a value cannot be
/// exported the way it is.
class _Row {
  _Row._();

  @NonNls
  static _Row of(KdbxEntry entry) {
    final row = _Row._();
    final title = _text(entry.getString(KdbxKeyCommon.TITLE));
    final username = _text(entry.getString(KdbxKeyCommon.USER_NAME));
    final password = _text(entry.getString(KdbxKeyCommon.PASSWORD));
    final notes = _text(entry.getString(_notes));
    final code = _codeOf(entry, title);
    final addresses = row._addAddresses(entry);

    final used = {
      KdbxKeyCommon.TITLE,
      KdbxKeyCommon.USER_NAME,
      KdbxKeyCommon.PASSWORD,
      KdbxKeyCommon.URL,
      _notes,
      ...code.fields,
    };
    for (final MapEntry(:key, :value) in entry.stringEntries) {
      if (!used.contains(key) &&
          !_isAddress(key) &&
          !KdbxPasskey.isField(key)) {
        row._addField(key.key, _text(value));
      }
    }
    row._addField('Tags', _checked(entry.otherTags.join(', ')));

    final isNote =
        notes.isNotEmpty &&
        [username, password, addresses, code.text].every((it) => it.isEmpty);
    row.values.addAll({
      'folder': _folderOf(entry),
      'favorite': entry.isFavorite ? '1' : '',
      'type': isNote ? 'note' : 'login',
      'name': title,
      'notes': notes,
      'fields': row._fields.join('\n'),
      'reprompt': '0',
      'login_uri': addresses,
      'login_username': username,
      'login_password': password,
      'login_totp': code.text,
    });
    return row;
  }

  static final _notes = KdbxKey(nonNls('Notes'));

  /// By the names in [_columns].
  final values = <String, String>{};

  /// What needs a column of its own, by its name in lower case.
  final more = <String, ({String name, String value})>{};

  /// One `name: value` for each.
  final _fields = <String>[];

  static bool _isAddress(KdbxKey key) =>
      key.key.toUpperCase().startsWith(nonNls('KP2A_URL'));

  /// The addresses joined with commas. Whatever would be taken apart in the
  /// wrong place becomes a field.
  @NonNls
  String _addAddresses(KdbxEntry entry) {
    final joined = <String>[];
    for (final address in entry.autofillUrls) {
      final text = _checked(address.trim());
      final next = [...joined, text];
      final split = PasswordExport.splitAddresses(next.join(','));
      if (split.length == next.length &&
          next.indexed.every((it) => split[it.$1] == it.$2)) {
        joined.add(text);
      } else {
        _addField('KP2A_URL', text);
      }
    }
    return joined.join(',');
  }

  @NonNls
  void _addField(String name, String value) {
    if (value.isEmpty) {
      return;
    }
    _checked(name);
    if (!_lineBreak.hasMatch(value) &&
        !_lineBreak.hasMatch(name) &&
        !name.contains(': ')) {
      _fields.add('$name: $value');
      return;
    }
    final base = name.trim().isEmpty ? 'Field' : name.trim();
    var column = base;
    for (
      var i = 2;
      _reserved.contains(column.toLowerCase()) ||
          more.containsKey(column.toLowerCase());
      i++
    ) {
      column = '$base $i';
    }
    more[column.toLowerCase()] = (name: column, value: value);
  }

  static final _lineBreak = RegExp(r'[\r\n]'); // NON-NLS

  /// Names cannot say whether they have a slash or are two groups.
  @NonNls
  static String _folderOf(KdbxEntry entry) {
    final names = <String>[];
    for (
      var group = entry.parent;
      // The outermost one is the vault itself.
      group != null && group.parent != null;
      group = group.parent
    ) {
      names.add(_checked(group.name.get() ?? ''));
    }
    return names.reversed.join('/');
  }

  /// The code, and the fields which it is made of. If AuthPass cannot generate
  /// it, it stays in its fields.
  @NonNls
  static ({String text, Set<KdbxKey> fields}) _codeOf(
    KdbxEntry entry,
    String title,
  ) {
    final key = KdbxTotp.preferredField(entry.getString);
    if (key == null) {
      return (text: '', fields: const {});
    }
    final value = _text(entry.getString(key));
    final OtpAuth token;
    try {
      token = KdbxTotp.readField(entry.getString, key);
    } on FormatException {
      return (text: '', fields: const {});
    }
    if (value.startsWith('otpauth:')) {
      return (text: value, fields: {key});
    }
    return (
      text: OtpAuth(
        secret: token.secret,
        label: title,
        algorithm: token.algorithm,
        digits: token.digits,
        period: token.period,
      ).toUri().toString(),
      fields: {
        key,
        // KeeOTP has its settings in the value, and does not read others.
        if (!value.contains('key=')) ...{
          KdbxTotp.settings,
        },
      },
    );
  }

  static String _text(StringValue? value) =>
      _checked(value?.getText() ?? nonNls(''));

  /// Programs stop reading at a zero, or refuse the file. Half of a pair in
  /// UTF-16 would become another character.
  @NonNls
  static String _checked(String text) {
    if (text.contains('\u0000') ||
        text.runes.any((rune) => rune >= 0xD800 && rune <= 0xDFFF)) {
      throw const FormatException('Not possible in a CSV file');
    }
    return text;
  }
}
