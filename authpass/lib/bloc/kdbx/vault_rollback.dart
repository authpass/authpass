import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx/vault_history.dart';
import 'package:kdbx/kdbx.dart';

/// Older values for some parts of an entry.
typedef OlderValues = ({
  KdbxEntry entry,
  KdbxEntry version,
  List<EntryPart> parts,
});

typedef ObjectMove = ({KdbxObject object, KdbxGroup to});

/// What has to change to make a vault as it was right before a moment. Nothing
/// gets lost: what is newer goes to the trash, and the current values become
/// older versions.
///
/// The vault doesn't know everything. It may have forgotten some moves of an
/// entry, and only has the last one of a group and none of its former names.
class VaultRollback {
  VaultRollback._(this.file, this.time);

  factory VaultRollback.of(KdbxFile file, DateTime time) =>
      VaultRollback._(file, time).._find();

  final KdbxFile file;

  /// The vault goes back to right before this.
  final DateTime time;

  /// What comes out of the trash.
  final List<ObjectMove> restored = [];

  /// What goes from one group to another.
  final List<ObjectMove> moved = [];

  /// What didn't exist yet, or was in the trash.
  final List<KdbxObject> trashed = [];

  final List<OlderValues> values = [];

  /// These changed since then, but the version from before is gone. They stay
  /// as they are.
  final List<KdbxEntry> unknown = [];

  /// These were moved since then, but nobody knows from where. The group is gone
  /// or came later itself.
  final List<KdbxObject> unplaced = [];

  /// How many entries and groups were deleted for good since then.
  int deletedForGood = 0;

  /// The master password stays the current one.
  bool isMasterPasswordNewer = false;

  /// Whether what is replaced stays in the vault as an older version.
  bool get keepsVersions => file.body.meta.historyMaxItems.get() != 0;

  bool get isEmpty =>
      restored.isEmpty && moved.isEmpty && trashed.isEmpty && values.isEmpty;

  /// In the order in which nothing is in the way. Those into the trash as well.
  final List<ObjectMove> _moves = [];

  /// Whether something may have been in another place. If nobody knows where,
  /// it comes out of the trash to the top of the vault.
  bool _isPlaceGuessed = false;

  /// Whether the vault really is as it was. Only makes sense after [apply].
  bool get isComplete =>
      unknown.isEmpty &&
      unplaced.isEmpty &&
      deletedForGood == 0 &&
      !_isPlaceGuessed &&
      _moves.every((move) => move.object.parent == move.to) &&
      trashed.every((object) => object.isInRecycleBin());

  TreeChange apply() => TreeChange.several(
    moves: _moves,
    trash: [
      for (final object in trashed) ...[
        if (_isNew(object)) ...[object],
      ],
    ],
    values: values,
  );

  bool _isNew(KdbxObject object) => _isSince(object.times.creationTime.get());

  bool _isSince(DateTime? other) => other != null && !other.isBefore(time);

  /// Tries everything on a copy of the tree first. So this says exactly what
  /// [apply] does, and nothing old follows a new group into the trash.
  void _find() {
    final root = file.body.rootGroup;
    final bin = file.recycleBin;
    final groups = {
      for (final group in root.getAllGroups()) ...{group.uuid: group},
    };
    final entries = [
      for (final group in groups.values) ...[...group.entries],
    ];
    final objects = [
      for (final object in <KdbxObject>[...groups.values, ...entries]) ...[
        if (object != root && object != bin) ...[object],
      ],
    ];
    final old = objects.where((object) => !_isNew(object)).toList();

    final tree = {
      for (final object in <KdbxObject>[...groups.values, ...entries]) ...{
        object: ?object.parent,
      },
    };
    final (:targets, :lost, :unsure) = _formerPlaces(old, groups, tree);

    void move(KdbxObject object, KdbxGroup to) {
      _moves.add((object: object, to: to));
      tree[object] = to;
    }

    // What already is in the trash and belongs there can stay.
    var waiting = [
      for (final MapEntry(key: object, value: to) in targets.entries) ...[
        if (!object.isInRecycleBin() || !_isIn(object, bin, tree, targets)) ...[
          (object: object, to: to),
        ],
      ],
    ];
    // A group can be in the way of another one which goes the other way.
    while (waiting.isNotEmpty) {
      final later = <ObjectMove>[];
      for (final (:object, :to) in waiting) {
        if (_isIn(to, object, tree)) {
          later.add((object: object, to: to));
        } else {
          move(object, to);
        }
      }
      if (later.length == waiting.length) {
        for (final (:object, to: _) in later) {
          targets.remove(object);
          lost.add(object);
        }
        break;
      }
      waiting = later;
    }

    for (final object in old) {
      final belongsInTrash =
          !lost.contains(object) &&
          (targets.containsKey(object) || object.isInRecycleBin()) &&
          _isIn(object, bin, tree, targets);
      if (belongsInTrash && !_isIn(object, bin, tree)) {
        // The group around it left the trash.
        move(object, targets[object] ?? bin!);
      }
    }
    for (final object in old) {
      if (lost.contains(object) && _isIn(object, bin, tree)) {
        move(object, root);
        lost.remove(object);
        _isPlaceGuessed = true;
      }
    }

    // The group around them left the trash.
    lost.addAll(unsure.where((object) => !_isIn(object, bin, tree)));

    final hasOld = <KdbxObject>{};
    for (final object in [...old, ?bin]) {
      for (
        KdbxGroup? group = tree[object];
        group != null && hasOld.add(group);
        group = tree[group]
      ) {}
    }
    final leaving = {
      for (final object in objects) ...{
        if (_isNew(object) &&
            !hasOld.contains(object) &&
            !_isIn(object, bin, tree)) ...{
          object,
        },
      },
    };

    final moves = {
      for (final (:object, :to) in _moves) ...{object: to},
    };
    for (final object in objects) {
      if (moves[object] case final to?) {
        if (to == object.parent) {
          continue;
        }
        if (_isIn(object, bin, tree)) {
          trashed.add(object);
        } else {
          (object.isInRecycleBin() ? restored : moved).add((
            object: object,
            to: to,
          ));
        }
      } else if (leaving.contains(object) && !leaving.contains(tree[object])) {
        trashed.add(object);
      }
    }
    unplaced.addAll(objects.where(lost.contains));
    for (final entry in entries) {
      if (!_isNew(entry) && !_isIn(entry, bin, tree)) {
        _findValues(entry);
      }
    }

    final existing = {
      ...groups.keys,
      for (final entry in entries) ...{entry.uuid},
    };
    deletedForGood = file.ctx.deletionTimes.entries
        .where(
          (record) => _isSince(record.value) && !existing.contains(record.key),
        )
        .length;
    isMasterPasswordNewer = _isSince(file.body.meta.masterKeyChanged.get());
  }

  /// Whether [object] is [group] or in it, in a [tree] of parents. Those in
  /// [first] count more.
  static bool _isIn(
    KdbxObject object,
    KdbxObject? group,
    Map<KdbxObject, KdbxGroup> tree, [
    Map<KdbxObject, KdbxGroup> first = const {},
  ]) {
    // Groups which were in each other at different times lead in a circle.
    final seen = <KdbxObject>{};
    for (
      KdbxObject? o = object;
      o != null && seen.add(o);
      o = first[o] ?? tree[o]
    ) {
      if (o == group) {
        return true;
      }
    }
    return false;
  }

  /// Where each of [objects] was, if it is known and somewhere else. The `lost`
  /// ones were somewhere else as well, but nobody knows where. The `unsure` ones
  /// are in the trash and may have been there before.
  ({
    Map<KdbxObject, KdbxGroup> targets,
    Set<KdbxObject> lost,
    Set<KdbxObject> unsure,
  })
  _formerPlaces(
    List<KdbxObject> objects,
    Map<KdbxUuid, KdbxGroup> groups,
    Map<KdbxObject, KdbxGroup> tree,
  ) {
    final bin = file.recycleBin;
    final targets = <KdbxObject, KdbxGroup>{};
    final lost = <KdbxObject>{};
    final unsure = <KdbxObject>{};
    for (final object in objects) {
      final moves = VaultHistory.movesOf(object);
      final next = moves.indexWhere((move) => _isSince(move.time));
      if (next < 0) {
        continue;
      }
      final former = groups[moves[next].from];
      if (former == null || _isNew(former)) {
        lost.add(object);
      } else if (former == bin &&
          (object is! KdbxEntry || next == 0 || object.mayMissMoves)) {
        // It may have been in the trash for a moment only, after [time].
        // Nothing goes there without a proof, or comes out.
        (object.isInRecycleBin() ? unsure : lost).add(object);
      } else {
        targets[object] = former;
      }
    }
    // A vault knows less about groups than about entries. One goes into a group
    // in the trash only if that comes back.
    bool isUncertain(KdbxObject object) =>
        object is KdbxGroup && _isIn(targets[object]!, bin, tree, targets);
    for (
      var uncertain = targets.keys.where(isUncertain).toList();
      uncertain.isNotEmpty;
      uncertain = targets.keys.where(isUncertain).toList()
    ) {
      for (final object in uncertain) {
        targets.remove(object);
        (object.isInRecycleBin() ? unsure : lost).add(object);
      }
    }
    _isPlaceGuessed = targets.keys.whereType<KdbxEntry>().any(
      (entry) => entry.mayMissMoves,
    );
    targets.removeWhere((object, to) => to == object.parent);
    return (targets: targets, lost: lost, unsure: unsure);
  }

  void _findValues(KdbxEntry entry) {
    if (!_isSince(entry.versionTime)) {
      return;
    }
    final version = entry.versions
        .where((version) => version.versionTime.isBefore(time))
        .lastOrNull;
    if (version == null) {
      unknown.add(entry);
      return;
    }
    final parts = EntryPart.different(version, entry);
    if (parts.isNotEmpty) {
      values.add((entry: entry, version: version, parts: parts));
    }
  }
}
