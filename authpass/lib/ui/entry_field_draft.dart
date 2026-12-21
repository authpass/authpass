import 'package:authpass/utils/constants.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';

/// String fields for one editor. A missing key reads through to the live
/// entry, while an explicit null hides a field until Save removes it.
/// Leaving the screen simply drops these edits, even if the vault was
/// saved or updated elsewhere while the editor was open.
class EntryFieldDraft {
  EntryFieldDraft(this._entry, {this.onChanged});

  final KdbxEntry _entry;
  final VoidCallback? onChanged;
  final _changes = <KdbxKey, StringValue?>{};

  String get entryUuid => _entry.uuid.uuid;

  StringValue? getString(KdbxKey key) =>
      _changes.containsKey(key) ? _changes[key] : _entry.getString(key);

  Iterable<KdbxKey> get keys sync* {
    for (final field in _entry.stringEntries) {
      if (!_changes.containsKey(field.key)) {
        yield field.key;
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

  /// Called after the form has collected the text editors' current values.
  void commit() {
    final oldKeys = _entry.stringEntries.map((e) => e.key).toSet();
    for (final change in _changes.entries) {
      final oldKey = oldKeys.lookup(change.key);
      if (oldKey != null &&
          oldKey.key != change.key.key &&
          change.value != null) {
        _entry.renameKey(oldKey, change.key);
      }
      _entry.setString(change.key, change.value);
    }
    _changes.clear();
  }
}
