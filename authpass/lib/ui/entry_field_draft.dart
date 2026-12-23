import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';

/// One editor's view of an entry. Keep the original StringValues for edited
/// fields so a reload cannot change the basis of an edit.
/// An explicit null in [_changes] stages a deletion.
class EntryFieldDraft {
  EntryFieldDraft(this._entry, {this.onChanged})
    : _original = Map.fromEntries(_entry.stringEntries),
      _order = _entry.stringEntries.map((e) => e.key).toList();

  final KdbxEntry _entry;
  final Map<KdbxKey, StringValue?> _original;

  /// Display and storage order of all fields. [_original] and [_changes]
  /// hold the values; this list alone decides where a field sits, so a
  /// manual reorder only has to move keys here.
  final List<KdbxKey> _order;
  final VoidCallback? onChanged;
  final _changes = <KdbxKey, StringValue?>{};

  String get entryUuid => _entry.uuid.uuid;

  /// A deleted group can still hold its children outside the vault tree.
  bool get isAttached => _entry.isInGroup(_entry.file.body.rootGroup);

  StringValue? getString(KdbxKey key) =>
      _changes.containsKey(key) ? _changes[key] : _original[key];

  /// Fields in [_order]: a value edit keeps its field in place, a
  /// deletion drops it, and a new field appends at the end.
  Iterable<KdbxKey> get keys sync* {
    final stagedKeys = _changes.keys.toSet();
    for (final key in _order) {
      if (_isPresent(key)) {
        // Keep the staged spelling, which differs in a case-only rename.
        yield stagedKeys.lookup(key) ?? key;
      }
    }
  }

  /// Whether [key] currently shows a field: not deleted, and either
  /// committed or staged with a value (its value itself may be null).
  bool _isPresent(KdbxKey key) => _changes.containsKey(key)
      ? _changes[key] != null
      : _original.containsKey(key);

  /// Move [key] one step in [direction] (-1 or 1) among the fields for
  /// which [canMove] holds, leaving the others (the common fields) at
  /// their positions. Returns whether the field actually moved.
  bool moveKey(
    KdbxKey key,
    int direction, {
    required bool Function(KdbxKey) canMove,
  }) {
    final movable = _order.where(canMove).toList();
    final index = movable.indexOf(key);
    final target = index + direction;
    if (index < 0 || target < 0 || target >= movable.length) {
      return false;
    }
    final other = movable[target];
    final keyPosition = _order.indexOf(key);
    final otherPosition = _order.indexOf(other);
    _order[keyPosition] = other;
    _order[otherPosition] = key;
    onChanged?.call();
    return true;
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
    if (value != null && !_order.contains(key)) {
      _order.add(key);
    }
    onChanged?.call();
  }

  void removeString(KdbxKey key) => setString(key, null);

  void renameKey(KdbxKey from, KdbxKey to) {
    // Even a default field with only an unsaved edit needs a destination.
    final value = getString(from) ?? PlainValue(CharConstants.empty);
    _changes[from] = null;
    // KdbxKey ignores case. Reinsert to retain the new spelling.
    _changes.remove(to);
    // The renamed field keeps the old field's position.
    final position = _order.indexOf(from);
    if (position >= 0) {
      _order[position] = to;
    }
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
      if (liveKey == null) {
        _order.remove(key);
      } else {
        final position = _order.indexOf(liveKey);
        if (position < 0) {
          _order.add(liveKey);
        } else {
          // Keep the position, update a changed spelling in place.
          _order[position] = liveKey;
        }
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
      _setOriginal(change.key, change.value);
    }
    _applyOrderToEntry(keys.toList());
    _changes.clear();
    return true;
  }

  /// Write [_order] into the entry, whose string sequence is what the
  /// KDBX file stores. Without a manual move or a rename this matches the
  /// entry already and does nothing.
  void _applyOrderToEntry(List<KdbxKey> ordered) {
    final current = _entry.stringEntries.map((e) => e.key).toList();
    final full = [
      ...ordered,
      ...current.where((key) => !ordered.contains(key)),
    ];
    var isCurrentOrder = full.length == current.length;
    for (var i = 0; isCurrentOrder && i < full.length; i++) {
      isCurrentOrder = full[i].key == current[i].key;
    }
    if (isCurrentOrder) {
      return;
    }
    final values = Map<KdbxKey, StringValue?>.fromEntries(_entry.stringEntries);
    for (final key in current) {
      _entry.removeString(key);
    }
    for (final key in full) {
      _entry.setString(key, values[key]);
    }
    // The stored order is now the draft's order.
    _order
      ..clear()
      ..addAll(full);
    _original
      ..clear()
      ..addAll(Map.fromEntries(_entry.stringEntries));
  }
}
