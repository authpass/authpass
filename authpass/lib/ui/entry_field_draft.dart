import 'package:authpass/utils/constants.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';

/// One editor's view of an entry. Keep the original StringValues so a reload
/// cannot change the basis of an edit or expose protected text in a copy.
/// An explicit null in [_changes] stages a deletion.
class EntryFieldDraft {
  EntryFieldDraft(this._entry, {this.onChanged})
    : _original = Map.fromEntries(_entry.stringEntries);

  final KdbxEntry _entry;
  final Map<KdbxKey, StringValue?> _original;
  final VoidCallback? onChanged;
  final _changes = <KdbxKey, StringValue?>{};

  String get entryUuid => _entry.uuid.uuid;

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

  /// Check every affected key, including both ends of a rename, before
  /// applying anything. A conflict leaves the entire draft available.
  bool commit() {
    final oldKeys = _entry.stringEntries.map((e) => e.key).toSet();
    final originalKeys = _original.keys.toSet();
    for (final key in _changes.keys) {
      // Key equality ignores case. StringValue equality includes protection.
      if (oldKeys.lookup(key)?.key != originalKeys.lookup(key)?.key ||
          _entry.getString(key) != _original[key]) {
        return false;
      }
    }
    for (final change in _changes.entries) {
      final oldKey = oldKeys.lookup(change.key);
      if (oldKey != null &&
          oldKey.key != change.key.key &&
          change.value != null) {
        _entry.renameKey(oldKey, change.key);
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
