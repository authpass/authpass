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
      _order = _entry.stringEntries.map((e) => e.key).toList(),
      _baselineOrder = _entry.stringEntries.map((e) => e.key).toList();

  final KdbxEntry _entry;
  final Map<KdbxKey, StringValue?> _original;

  /// Display and storage order of all fields. [_original] and [_changes]
  /// hold the values; this list alone decides where a field sits, so a
  /// manual reorder only has to move keys here.
  final List<KdbxKey> _order;

  /// The entry's field order as last seen in the vault (at creation, at
  /// the last refresh which adopted it, or after the last commit). A
  /// difference between the vault and this is an external reorder, and
  /// between [_order] and this a local one; both together conflict.
  List<KdbxKey> _baselineOrder;
  final VoidCallback? onChanged;
  final _changes = <KdbxKey, StringValue?>{};

  String get entryUuid => _entry.uuid.uuid;

  KdbxFile get file => _entry.file;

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

  /// [order] reduced to the keys also in [other]: whether two orders
  /// disagree about the fields they share, ignoring added and removed
  /// fields, whose positions a move never decides.
  static List<KdbxKey> _sharedOrder(List<KdbxKey> order, List<KdbxKey> other) {
    final shared = other.toSet();
    return order.where(shared.contains).toList();
  }

  bool _reorderedAgainst(List<KdbxKey> order, List<KdbxKey> baseline) =>
      // Without regard to a changed spelling, which moves nothing.
      !listEquals(
        _sharedOrder(order, baseline),
        _sharedOrder(baseline, order),
      );

  /// Whether the fields were moved in this editor since the baseline.
  bool get _hasLocalReorder => _reorderedAgainst(keys.toList(), _baselineOrder);

  /// Whether another editor or a sync reordered the entry's fields
  /// since the baseline, where [liveOrder] is the entry's current one.
  bool _hasExternalReorder(List<KdbxKey> liveOrder) =>
      _reorderedAgainst(liveOrder, _baselineOrder);

  /// Adds the keys which only [other] has to [order], each of them behind the
  /// key it follows there.
  static List<KdbxKey> _withMissing(
    Iterable<KdbxKey> order,
    Iterable<KdbxKey> other,
  ) {
    final result = order.toList();
    var position = 0;
    for (final key in other) {
      final index = result.indexOf(key);
      if (index < 0) {
        result.insert(position, key);
        position++;
      } else {
        position = index + 1;
      }
    }
    return result;
  }

  /// Move [key] one step in [direction] (-1 or 1) among the fields for
  /// which [canMove] holds, leaving the others (the common fields) at
  /// their positions. Deleted fields are never move targets, although
  /// they stay in [_order] until the deletion is committed. Returns
  /// whether the field actually moved.
  bool moveKey(
    KdbxKey key,
    int direction, {
    required bool Function(KdbxKey) canMove,
  }) {
    final movable = _order.where((k) => _isPresent(k) && canMove(k)).toList();
    final index = movable.indexOf(key);
    final target = index + direction;
    if (index < 0 || target < 0 || target >= movable.length) {
      return false;
    }
    return moveTo(key, movable[target], canMove: canMove);
  }

  /// Gives [key] the place of [target] among the fields for which [canMove]
  /// holds. The fields between the two close the gap. Everything else works
  /// as in [moveKey].
  bool moveTo(
    KdbxKey key,
    KdbxKey target, {
    required bool Function(KdbxKey) canMove,
  }) {
    final movable = _order.where((k) => _isPresent(k) && canMove(k)).toList();
    final from = movable.indexOf(key);
    final to = movable.indexOf(target);
    if (from < 0 || to < 0 || from == to) {
      return false;
    }
    final places = movable.map(_order.indexOf).toList();
    movable.insert(to, movable.removeAt(from));
    for (final (i, place) in places.indexed) {
      _order[place] = movable[i];
    }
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
    // A destination name left in [_order] by a staged deletion would
    // duplicate the key once the renamed field takes its slot, so drop
    // that slot first (a case-only rename keeps its own slot).
    var position = _order.indexOf(from);
    final destination = _order.indexOf(to);
    if (destination >= 0 && destination != position) {
      _order.removeAt(destination);
      position = _order.indexOf(from);
    }
    // The renamed field keeps the old field's position.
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
    final liveOrder = _entry.stringEntries.map((e) => e.key).toList();
    // An external reorder is adopted unless this editor reordered too:
    // then the baseline stays, so commit can still report the conflict.
    final hasLocalReorder = _hasLocalReorder;
    final hasConflict = hasLocalReorder && _hasExternalReorder(liveOrder);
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
        if (position >= 0) {
          // Keep the position, update a changed spelling in place.
          _order[position] = liveKey;
        }
      }
      refreshed.add(key);
    }
    // Without a move in this editor, the vault decides about the order. A
    // field which is new on one side keeps its neighbor from there.
    final known = liveOrder.where(
      (key) => _isPresent(key) || _order.contains(key),
    );
    final order = hasLocalReorder
        ? _withMissing(_order, known)
        : _withMissing(known, _order);
    _order
      ..clear()
      ..addAll(order);
    if (!hasConflict) {
      _baselineOrder = liveOrder;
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
    // A reorder on both sides is a conflict like a value edit on both
    // sides. Without a local reorder the vault's order stays, so saving an
    // unrelated edit never restores a stale order.
    final liveOrder = _entry.stringEntries.map((e) => e.key).toList();
    final hasLocalReorder = _hasLocalReorder;
    if (hasLocalReorder &&
        _hasExternalReorder(liveOrder) &&
        _reorderedAgainst(keys.toList(), liveOrder)) {
      return false;
    }
    final order = hasLocalReorder
        ? _withMissing(_order, liveOrder)
        : _withMissing(liveOrder, _order);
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
    // The string sequence of the entry is what the KDBX file stores. Without
    // a move, a rename or a new field this changes nothing.
    _entry.reorderStrings(order);
    _baselineOrder = _entry.stringEntries.map((e) => e.key).toList();
    _order
      ..clear()
      ..addAll(_baselineOrder);
    _original
      ..clear()
      ..addAll(Map.fromEntries(_entry.stringEntries));
    _changes.clear();
    return true;
  }
}
