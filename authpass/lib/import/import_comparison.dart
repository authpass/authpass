import 'dart:convert';

import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/import/import_into_vault.dart';
import 'package:authpass/import/password_export.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// What an import would change in a vault which has entries already.
///
/// Changes nothing until [apply]. An exported entry belongs to an entry of the
/// vault with the same address and username. Only what the file has is taken
/// over, so nothing is ever removed, and the previous version of an entry stays
/// in its history.
///
/// Has the content of the file, so it must be dropped when the vault is locked.
class ImportComparison {
  ImportComparison._(this._file, this.items, {required this.unchanged});

  factory ImportComparison.of(PasswordExport export, KdbxFile file) {
    // Only in memory, to show the new entries and to compare the others in the
    // form in which they would be stored.
    final preview = KdbxFormat().create(
      Credentials(ProtectedValue.fromString(CharConstants.empty)),
      CharConstants.empty,
    );
    final importer = VaultImporter(preview);
    final rows = [
      for (final exported in export.entries) ...[
        _Row(exported, importer.add(exported)),
      ],
    ];
    preview.dispose();
    final unchanged = _Matcher(file).match(rows);
    return ImportComparison._(
      file,
      [
        for (final row in rows) ...[
          if (!row.isUnchanged) ...[
            ImportItem._(row.exported, row.preview, row.change),
          ],
        ],
      ],
      unchanged: unchanged,
    );
  }

  final KdbxFile _file;

  /// Without the exported entries which are in the vault already.
  final List<ImportItem> items;

  /// How many exported entries are in the vault already.
  final int unchanged;

  /// For the list of differences.
  late final KdbxComparison differences = KdbxComparison(
    objects: [
      for (final item in items) ...[
        item.difference,
      ],
    ],
  );

  /// Whether the entries which would be changed are still as they were at the
  /// time of the comparison.
  bool isCurrent(Iterable<ImportItem> items) =>
      items.every((item) => item._change?.isCurrent ?? true);

  /// Does not save the vault. An entry with unsaved changes gets no version of
  /// them in its history, so save those before.
  void apply(Iterable<ImportItem> items) {
    final importer = VaultImporter(_file);
    for (final item in items) {
      if (item._change case final change?) {
        change.apply();
      } else {
        importer.add(item._exported);
      }
    }
  }
}

/// A new entry, or one which would be changed.
class ImportItem {
  ImportItem._(this._exported, KdbxEntry preview, this._change)
    : difference = _change?.difference ?? _added(preview);

  final ExportedEntry _exported;

  /// Null for a new entry.
  final _Change? _change;

  final ObjectDifference difference;

  /// Whether something in the vault would be replaced, and not only added.
  /// Nobody knows whether the file or the vault has the newer value.
  bool get replaces => _change?.replaces ?? false;

  static ObjectDifference _added(KdbxEntry entry) => ObjectDifference(
    kind: DifferenceKind.added,
    object: entry,
    label: entry.label,
    values: [
      for (final field in entry.stringEntries) ...[
        ValueDifference(
          ComparedValue.field,
          name: field.key.key,
          after: field.value,
        ),
      ],
      if (entry.tags.get() case final tags? when tags.isNotEmpty) ...[
        ValueDifference(ComparedValue.tags, after: PlainValue(tags)),
      ],
    ],
  );

  @NonNls
  @override
  String toString() => 'ImportItem{$difference}';
}

class _Row {
  _Row(this.exported, this.preview);

  final ExportedEntry exported;

  /// The entry as it would be in a new vault.
  final KdbxEntry preview;

  bool isUnchanged = false;

  /// Null if there is no entry for it in the vault.
  _Change? change;
}

/// Finds the entries of a vault which exported ones belong to.
class _Matcher {
  _Matcher(this.file) {
    final bin = recycleBinIn(file);
    for (final entry in file.body.rootGroup.getAllEntries()) {
      // What is in there was deleted, so an import brings it back.
      if (bin == null || !entry.isInGroup(bin)) {
        for (final key in _keysOf(entry)) {
          (_entries[key] ??= []).add(entry);
        }
      }
    }
  }

  final KdbxFile file;
  final _entries = <(String, String), List<KdbxEntry>>{};

  /// No entry is changed by two exported ones.
  final _taken = Set<KdbxEntry>.identity();

  /// Returns how many rows are in the vault already.
  int match(List<_Row> rows) {
    final open = <_Row, Set<KdbxEntry>>{};
    for (final row in rows) {
      final candidates = {
        for (final key in _keysOf(row.preview)) ...{
          ...?_entries[key],
        },
      };
      // This also makes a repeated import do nothing.
      final same = candidates.where(
        (entry) => _Change.of(entry, row.preview).isEmpty,
      );
      if (same.isEmpty) {
        open[row] = candidates;
      } else {
        row.isUnchanged = true;
        _taken.add(
          same.firstWhereOrNull((entry) => !_taken.contains(entry)) ??
              same.first,
        );
      }
    }
    // The clearest matches first, so that no other row takes their entry.
    for (final belong in [_hasSamePassword, _hasSameTitle, (_, _) => true]) {
      for (final MapEntry(key: row, value: candidates) in open.entries) {
        if (row.change != null) {
          continue;
        }
        final matches = [
          for (final entry in candidates) ...[
            if (!_taken.contains(entry) && belong(entry, row.preview)) ...[
              entry,
            ],
          ],
        ];
        // With several, it would be a guess. A new entry does no harm.
        if (matches.length == 1) {
          _taken.add(matches.single);
          row.change = _Change.of(matches.single, row.preview);
        }
      }
    }
    return rows.length - open.length;
  }

  static bool _hasSamePassword(KdbxEntry a, KdbxEntry b) {
    final password = a.text(KdbxKeyCommon.PASSWORD);
    return password.isNotEmpty && password == b.text(KdbxKeyCommon.PASSWORD);
  }

  static bool _hasSameTitle(KdbxEntry a, KdbxEntry b) =>
      _fold(a.text(KdbxKeyCommon.TITLE)) == _fold(b.text(KdbxKeyCommon.TITLE));

  /// One for each address, or one for the title of an entry without any.
  static Set<(String, String)> _keysOf(KdbxEntry entry) {
    final username = _fold(entry.text(KdbxKeyCommon.USER_NAME));
    final addresses = {
      for (final address in entry.autofillUrls) ...{
        (addressKey(address), username),
      },
    };
    return addresses.isNotEmpty
        ? addresses
        : {
            (
              nonNls('title:${_fold(entry.text(KdbxKeyCommon.TITLE))}'),
              username,
            ),
          };
  }
}

/// What would be different in an [entry] of the vault.
class _Change {
  _Change._(this.entry)
    : _fieldsBefore = entry.texts,
      _tagsBefore = entry.tags.get();

  factory _Change.of(KdbxEntry entry, KdbxEntry exported) => _Change._(entry)
    .._comparePassword(exported)
    .._compareOneTimeCode(exported)
    .._compareNotes(exported)
    .._compareAddresses(exported)
    .._compareOtherFields(exported)
    .._compareTags(exported);

  final KdbxEntry entry;
  final _values = <ValueDifference>[];
  final _fields = <KdbxKey, StringValue?>{};
  String? _tags;
  bool replaces = false;

  final Map<KdbxKey, String> _fieldsBefore;
  final String? _tagsBefore;

  bool get isEmpty => _values.isEmpty;

  late final difference = ObjectDifference(
    kind: DifferenceKind.changed,
    object: entry,
    label: entry.label,
    values: _values,
  );

  bool get isCurrent =>
      !entry.isRemovedByMerge &&
      !entry.isInRecycleBin() &&
      entry.tags.get() == _tagsBefore &&
      const MapEquality<KdbxKey, String>().equals(entry.texts, _fieldsBefore);

  void apply() {
    for (final MapEntry(:key, :value) in _fields.entries) {
      if (!entry.hasValidText(key)) {
        // It can't be compared with the new value.
        entry.removeString(key);
      }
      entry.setString(key, value);
    }
    if (_tags case final tags?) {
      entry.tags.set(tags);
    }
  }

  void _set(KdbxKey key, StringValue value, {StringValue? before}) {
    _fields[key] = value;
    _values.add(
      ValueDifference(
        ComparedValue.field,
        name: key.key,
        before: before,
        after: value,
      ),
    );
  }

  /// Sets a field for which the file has another value.
  void _compareField(KdbxKey key, KdbxEntry exported) {
    final value = exported.getString(key);
    final after = exported.text(key);
    final before = entry.text(key);
    if (value == null || after.isEmpty || after == before) {
      return;
    }
    if (before.isNotEmpty) {
      replaces = true;
    }
    _set(key, value, before: before.isEmpty ? null : entry.getString(key));
  }

  void _comparePassword(KdbxEntry exported) =>
      _compareField(KdbxKeyCommon.PASSWORD, exported);

  void _compareOneTimeCode(KdbxEntry exported) {
    final value = exported.getString(KdbxTotp.otp);
    if (value == null) {
      return;
    }
    final current = KdbxTotp.preferredField(entry.getString);
    if (current == null) {
      _set(KdbxTotp.otp, value);
      return;
    }
    if (_isSameCode(current, exported)) {
      return;
    }
    replaces = true;
    _set(KdbxTotp.otp, value, before: entry.getString(current));
    // There must not be two different codes.
    for (final key in [KdbxTotp.legacy, KdbxTotp.seed, KdbxTotp.settings]) {
      if (entry.getString(key) != null) {
        _fields[key] = null;
      }
    }
  }

  /// Other apps write the same token differently.
  bool _isSameCode(KdbxKey field, KdbxEntry exported) {
    try {
      final a = KdbxTotp.readField(entry.getString, field);
      final b = KdbxTotp.readField(exported.getString, KdbxTotp.otp);
      return const ListEquality<int>().equals(a.secret, b.secret) &&
          a.algorithm == b.algorithm &&
          a.digits == b.digits &&
          a.period == b.period;
    } on FormatException {
      return entry.text(field) == exported.text(KdbxTotp.otp);
    }
  }

  /// Adds notes below the ones which are there.
  void _compareNotes(KdbxEntry exported) {
    final value = exported.getString(_notes);
    final added = exported.text(_notes);
    final before = entry.getString(_notes);
    final current = entry.text(_notes);
    if (value == null ||
        added.trim().isEmpty ||
        _lines(current).contains(_lines(added).trim())) {
      return;
    }
    if (current.trim().isEmpty) {
      _set(_notes, value);
      return;
    }
    final text = nonNls('$current\n\n$added');
    _set(
      _notes,
      before is ProtectedValue || value is ProtectedValue
          ? ProtectedValue.fromString(text)
          : PlainValue(text),
      before: before,
    );
  }

  static String _lines(String text) => text.replaceAll('\r\n', '\n'); // NON-NLS

  void _compareAddresses(KdbxEntry exported) {
    final known = entry.autofillUrls.map(addressKey).toSet();
    for (final address in exported.autofillUrls) {
      if (!known.add(addressKey(address))) {
        continue;
      }
      // Only a website can be opened, so apps never go into the main field.
      final isMain =
          !address.startsWith(androidAppPrefix) &&
          entry.text(KdbxKeyCommon.URL).trim().isEmpty &&
          !_fields.containsKey(KdbxKeyCommon.URL);
      _set(
        isMain ? KdbxKeyCommon.URL : _unusedAddressKey(),
        PlainValue(address),
      );
    }
  }

  @NonNls
  KdbxKey _unusedAddressKey() {
    var key = KdbxKey('KP2A_URL');
    for (
      var i = 1;
      entry.text(key).isNotEmpty || _fields.containsKey(key);
      i++
    ) {
      key = KdbxKey('KP2A_URL_$i');
    }
    return key;
  }

  void _compareOtherFields(KdbxEntry exported) {
    for (final field in exported.stringEntries) {
      final key = field.key;
      if (!_handled.contains(key) && !_isAddress(key)) {
        _compareField(key, exported);
      }
    }
  }

  void _compareTags(KdbxEntry exported) {
    final names = entry.tagNames;
    final known = names.map(_fold).toSet();
    final added = [
      for (final name in exported.tagNames) ...[
        if (known.add(_fold(name))) ...[
          name,
        ],
      ],
    ];
    if (added.isEmpty) {
      return;
    }
    final tags = [...names, ...added].join(tagSeparator);
    _tags = tags;
    _values.add(
      ValueDifference(
        ComparedValue.tags,
        before: names.isEmpty ? null : PlainValue(names.join(tagSeparator)),
        after: PlainValue(tags),
      ),
    );
  }

  static final _notes = KdbxKey('Notes'); // NON-NLS

  /// The title and username of the vault are kept.
  static final _handled = {
    KdbxKeyCommon.TITLE,
    KdbxKeyCommon.USER_NAME,
    KdbxKeyCommon.PASSWORD,
    KdbxKeyCommon.URL,
    KdbxTotp.otp,
    _notes,
  };

  @NonNls
  static bool _isAddress(KdbxKey key) =>
      key.key.toUpperCase().startsWith('KP2A_URL');
}

/// The same for all pages of a website. An address which is none is compared as
/// it is.
@NonNls
String addressKey(String address) {
  final text = address.trim().toLowerCase();
  if (text.startsWith(androidAppPrefix)) {
    return text;
  }
  final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (uri == null || uri.host.isEmpty) {
    return text;
  }
  final host = uri.host.startsWith('www.') ? uri.host.substring(4) : uri.host;
  return uri.hasPort ? '$host:${uri.port}' : host;
}

String _fold(String text) => text.trim().toLowerCase();

extension on KdbxEntry {
  /// A protected value is not necessarily valid text, and the error would have
  /// a part of it.
  String text(KdbxKey key) => switch (getString(key)) {
    final ProtectedValue value => utf8.decode(
      value.binaryValue,
      allowMalformed: true,
    ),
    final value => value?.getText() ?? CharConstants.empty,
  };

  bool hasValidText(KdbxKey key) {
    try {
      getString(key)?.getText();
      return true;
    } on FormatException {
      return false;
    }
  }

  Map<KdbxKey, String> get texts => {
    for (final field in stringEntries) ...{
      field.key: text(field.key),
    },
  };
}
