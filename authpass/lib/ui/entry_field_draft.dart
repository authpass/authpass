import 'dart:convert';

import 'package:authpass/utils/constants.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';

/// One editor's view of an entry. Keep the original StringValues for edited
/// fields so a reload cannot change the basis of an edit.
/// An explicit null in [_changes] stages a deletion.
class EntryFieldDraft {
  EntryFieldDraft(this._entry, {this.onChanged})
    : _original = Map.fromEntries(_entry.stringEntries);

  final KdbxEntry _entry;
  final Map<KdbxKey, StringValue?> _original;
  final VoidCallback? onChanged;
  final _changes = <KdbxKey, StringValue?>{};

  /// Stored only inside the encrypted recovery KDBX. Keep the edit baseline
  /// for conflict detection, case-only renames and explicit deletions.
  List<Object> snapshot(Map<KdbxKey, StringValue> controllers) {
    final changes = Map.of(_changes);
    for (final item in controllers.entries) {
      changes.remove(item.key);
      changes[item.key] = item.value;
    }
    return [_encode(_original), _encode(changes)];
  }

  static List<Object> _encode(Map<KdbxKey, StringValue?> fields) => [
    for (final field in fields.entries) ...[
      [
        field.key.key,
        switch (field.value) {
          null => null,
          ProtectedValue protected => [
            true,
            base64Encode(protected.binaryValue),
          ],
          final value => [false, value.getText()],
        },
      ],
    ],
  ];

  static Map<KdbxKey, StringValue?> _decode(Object? data) {
    final result = <KdbxKey, StringValue?>{};
    for (final item in data as List<dynamic>) {
      final row = item as List<dynamic>;
      result[KdbxKey(row.first as String)] = switch (row.last) {
        null => null,
        [true, final String bytes] => ProtectedValue.fromBinary(
          base64Decode(bytes),
        ),
        [false, final String? text] => PlainValue(text),
        _ => throw const FormatException(),
      };
    }
    return result;
  }

  void restore(List<dynamic> data) {
    final original = _decode(data.first);
    final changes = _decode(data.last);
    _original
      ..clear()
      ..addAll(original);
    _changes
      ..clear()
      ..addAll(changes);
  }

  String get entryUuid => _entry.uuid.uuid;

  /// A deleted group can still hold its children outside the vault tree.
  bool get isAttached => _entry.isInGroup(_entry.file.body.rootGroup);

  StringValue? getString(KdbxKey key) =>
      _changes.containsKey(key) ? _changes[key] : _original[key];

  Iterable<KdbxKey> get keys sync* {
    for (final key in _original.keys) {
      if (!_changes.containsKey(key)) {
        yield key;
      }
    }
    for (final change in _changes.entries) {
      if (change.value != null) {
        yield change.key;
      }
    }
  }

  void setString(KdbxKey key, StringValue? value) {
    _changes[key] = value;
    onChanged?.call();
  }

  void removeString(KdbxKey key) => setString(key, null);

  void renameKey(KdbxKey from, KdbxKey to) {
    // Even a default field with only an unsaved edit needs a destination.
    final value = getString(from) ?? PlainValue(CharConstants.empty);
    _changes[from] = null;
    // KdbxKey ignores case. Reinsert to retain the new spelling.
    _changes.remove(to);
    setString(to, value);
  }

  static bool _sameValue(StringValue? live, StringValue? original) {
    if (identical(live, original)) {
      return true;
    }
    // ProtectedValue equality decodes both values as UTF-8. A damaged
    // field must still participate in reload and conflict detection.
    if (live is ProtectedValue && original is ProtectedValue) {
      return listEquals(live.binaryValue, original.binaryValue);
    }
    return live == original;
  }

  Iterable<KdbxKey> _externalChanges(Set<KdbxKey> liveKeys) sync* {
    final originalKeys = _original.keys.toSet();
    for (final key in liveKeys.union(originalKeys)) {
      // Key equality ignores case. StringValue equality includes protection.
      final live = _entry.getString(key);
      final original = _original[key];
      if (liveKeys.lookup(key)?.key != originalKeys.lookup(key)?.key ||
          !_sameValue(live, original)) {
        yield key;
      }
    }
  }

  /// Follow changes in the vault except where this editor has a staged
  /// operation or text still held by a form field. Return the keys whose
  /// controllers, undo histories and OTP timers must be replaced.
  Set<KdbxKey> refresh({required bool Function(KdbxKey) hasPendingEdit}) {
    final liveKeys = _entry.stringEntries.map((e) => e.key).toSet();
    final refreshed = <KdbxKey>{};
    for (final key in _externalChanges(liveKeys)) {
      if (_changes.containsKey(key) || hasPendingEdit(key)) {
        continue;
      }
      _original.remove(key);
      final liveKey = liveKeys.lookup(key);
      if (liveKey != null) {
        _original[liveKey] = _entry.getString(liveKey);
      }
      refreshed.add(key);
    }
    return refreshed;
  }

  /// Check every affected key, including both ends of a rename, before
  /// applying anything. A conflict leaves the entire draft available.
  bool commit() {
    final oldKeys = _entry.stringEntries.map((e) => e.key).toSet();
    if (_externalChanges(oldKeys).any(_changes.containsKey)) {
      return false;
    }
    for (final change in _changes.entries) {
      final oldKey = oldKeys.lookup(change.key);
      if (oldKey != null &&
          oldKey.key != change.key.key &&
          change.value != null) {
        _entry.renameKey(oldKey, change.key);
      }
      // setString compares two protected values as text before writing.
      // Only remove an unreadable old value when explicitly replacing it.
      final previous = _entry.getString(change.key);
      if (previous is ProtectedValue && change.value is ProtectedValue) {
        try {
          previous.getText();
        } on FormatException {
          _entry.removeString(change.key);
        }
      }
      _entry.setString(change.key, change.value);
      _original.remove(change.key);
      if (change.value != null) {
        _original[change.key] = change.value;
      }
    }
    _changes.clear();
    return true;
  }
}
