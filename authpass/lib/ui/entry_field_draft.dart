import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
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

  String get entryUuid => _entry.uuid.uuid;

  /// A deleted group can still hold its children outside the vault tree.
  bool get isAttached => _entry.isInGroup(_entry.file.body.rootGroup);

  StringValue? getString(KdbxKey key) =>
      _changes.containsKey(key) ? _changes[key] : _original[key];

  /// Fields in their original order: a value edit keeps its field in
  /// place, a deletion drops it, and only a field which is new (or renamed
  /// to a new name) appears among the staged changes at the end.
  Iterable<KdbxKey> get keys sync* {
    final stagedKeys = _changes.keys.toSet();
    for (final key in _original.keys) {
      if (!_changes.containsKey(key)) {
        yield key;
      } else if (_changes[key] != null) {
        // Keep the staged spelling, which differs in a case-only rename.
        yield stagedKeys.lookup(key) ?? key;
      }
    }
    for (final change in _changes.entries) {
      if (change.value != null && !_original.containsKey(change.key)) {
        yield change.key;
      }
    }
  }

  /// Store [value] as the committed value of [key] in [_original].
  ///
  /// The field keeps its position, as in `KdbxEntry.setString` and
  /// `KdbxEntry.renameKey`. A changed spelling needs a new map, because an
  /// assignment under an equal key would retain the old spelling.
  void _setOriginal(KdbxKey key, StringValue? value) {
    if (value == null) {
      _original.remove(key);
      return;
    }
    final existing = _original.keys.toSet().lookup(key);
    if (existing != null && existing.key != key.key) {
      final renamed = {
        for (final entry in _original.entries) ...{
          entry.key == key ? key : entry.key: entry.value,
        },
      };
      _original
        ..clear()
        ..addAll(renamed);
    }
    _original[key] = value;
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
    // A merge can change whether an empty value is protected.
    if (live.isNullOrEmpty() && original.isNullOrEmpty()) {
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
      final liveKey = liveKeys.lookup(key);
      _setOriginal(
        liveKey ?? key,
        liveKey == null ? null : _entry.getString(liveKey),
      );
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
      _setOriginal(change.key, change.value);
    }
    _changes.clear();
    return true;
  }
}
