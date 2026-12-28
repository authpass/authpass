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
/// The vault doesn't know everything. Moves can be missing, above all those by
/// other apps, and so are the former names of a group. So nothing which already
/// existed ever goes to the trash, not even if it seems to have been there.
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

  /// What didn't exist yet.
  final List<KdbxObject> trashed = [];

  /// These groups didn't exist yet either, but something older is in them and
  /// has to stay there.
  final List<KdbxObject> kept = [];

  /// What goes to the trash with each of [trashed].
  final Map<KdbxObject, List<KdbxObject>> _contents = {};

  final List<OlderValues> values = [];

  /// These changed since then, but the version from before is gone. They stay
  /// as they are.
  final List<KdbxEntry> unknown = [];

  /// These were moved since then, but nobody knows from where. The group is gone
  /// or came later itself.
  final List<KdbxObject> unplaced = [];

  /// These seem to have been in the trash, but stay out of it.
  final List<KdbxObject> outside = [];

  /// How many entries and groups were deleted for good since then.
  int deletedForGood = 0;

  /// The master password stays the current one.
  bool isMasterPasswordNewer = false;

  /// Whether what is replaced stays in the vault as an older version.
  bool get keepsVersions => file.body.meta.historyMaxItems.get() != 0;

  bool get isEmpty =>
      restored.isEmpty && moved.isEmpty && trashed.isEmpty && values.isEmpty;

  /// In the order in which nothing is in the way.
  final List<ObjectMove> _moves = [];

  /// Whether something comes out of the trash, but to the top of the vault
  /// because nobody knows where it was.
  bool _isPlaceGuessed = false;

  /// Whether everything the vault knows about was taken back. Only makes sense
  /// after [apply].
  bool get isComplete =>
      unknown.isEmpty &&
      unplaced.isEmpty &&
      outside.isEmpty &&
      deletedForGood == 0 &&
      !_isPlaceGuessed &&
      kept.isEmpty &&
      _moves.every((move) => move.object.parent == move.to) &&
      trashed.every((object) => object.isInRecycleBin());

  /// What goes to the trash with [object], which is one of [trashed]. Something
  /// older in it leaves first.
  List<KdbxObject> contentsOf(KdbxObject object) =>
      _contents[object] ?? const [];

  TreeChange apply() =>
      TreeChange.several(moves: _moves, trash: trashed, values: values);

  /// Whether this changes the same as [other], which was made earlier.
  bool isSameAs(VaultRollback other) {
    bool isSame<T>(List<T> a, List<T> b, bool Function(T a, T b) equals) =>
        a.length == b.length &&
        Iterable<int>.generate(a.length).every((i) => equals(a[i], b[i]));
    bool isSameMove(ObjectMove a, ObjectMove b) => a == b;
    return isSame(restored, other.restored, isSameMove) &&
        isSame(moved, other.moved, isSameMove) &&
        isSame(
          trashed,
          other.trashed,
          (a, b) =>
              a == b &&
              isSame(contentsOf(a), other.contentsOf(b), (a, b) => a == b),
        ) &&
        isSame(
          values,
          other.values,
          (a, b) =>
              a.entry == b.entry &&
              a.version.versionTime == b.version.versionTime &&
              isSame(a.parts, b.parts, (a, b) => a == b),
        );
  }

  bool _isNew(KdbxObject object) => _isSince(object.times.creationTime.get());

  bool _isSince(DateTime? other) => other != null && !other.isBefore(time);

  /// Tries everything on a copy of the tree first. So this says exactly what
  /// [apply] does, and nothing old follows a new group into the trash.
  void _find() {
    final root = file.body.rootGroup;
    final bin = file.recycleBin;
    final groups = root.getAllGroups().toList();
    final entries = [
      for (final group in groups) ...[...group.entries],
    ];
    final objects = [
      for (final object in <KdbxObject>[...groups, ...entries]) ...[
        if (object != root && object != bin) ...[object],
      ],
    ];
    final old = objects.where((object) => !_isNew(object)).toList();

    final tree = {
      for (final object in <KdbxObject>[...groups, ...entries]) ...{
        object: ?object.parent,
      },
    };
    final (:targets, :lost, :stays) = _formerPlaces(old, groups, tree);

    void move(KdbxObject object, KdbxGroup to) {
      _moves.add((object: object, to: to));
      tree[object] = to;
    }

    var waiting = [
      for (final MapEntry(key: object, value: to) in targets.entries) ...[
        if (to != object.parent) ...[(object: object, to: to)],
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
        lost.addAll(later.map((move) => move.object));
        break;
      }
      waiting = later;
    }
    for (final object in old) {
      if (lost.contains(object) && _isIn(object, bin, tree)) {
        move(object, root);
        lost.remove(object);
        _isPlaceGuessed = true;
      }
    }
    unplaced.addAll(objects.where(lost.contains));
    // Also those which leave the trash with the group around them.
    outside.addAll(
      stays.where((object) => !_isIn(object, bin, tree)),
    );

    final hasOld = <KdbxObject>{};
    for (final object in [...old, ?bin]) {
      for (
        KdbxGroup? group = tree[object];
        group != null && hasOld.add(group);
        group = tree[group]
      ) {}
    }
    final leaving = <KdbxObject>{};
    for (final object in objects) {
      if (_isNew(object) && !_isIn(object, bin, tree)) {
        if (hasOld.contains(object)) {
          kept.add(object);
        } else {
          leaving.add(object);
        }
      }
    }

    final moves = {
      for (final (:object, :to) in _moves) ...{object: to},
    };
    for (final object in objects) {
      if (moves[object] case final to?) {
        if (to != object.parent) {
          (object.isInRecycleBin() ? restored : moved).add((
            object: object,
            to: to,
          ));
        }
      } else if (leaving.contains(object)) {
        var top = object;
        while (leaving.contains(tree[top])) {
          top = tree[top]!;
        }
        if (top == object) {
          trashed.add(object);
        } else {
          (_contents[top] ??= []).add(object);
        }
      }
    }
    for (final entry in entries) {
      if (!_isNew(entry) && !_isIn(entry, bin, tree)) {
        _findValues(entry);
      }
    }

    final existing = {
      for (final object in [...groups, ...entries]) ...{object.uuid},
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

  /// Where each of [objects] was, if it was moved since then. The `lost` ones
  /// were somewhere else as well, but nobody knows where. Those which `stays`
  /// seem to have been in the trash, and are left where they are now.
  ({
    Map<KdbxObject, KdbxGroup> targets,
    Set<KdbxObject> lost,
    Set<KdbxObject> stays,
  })
  _formerPlaces(
    List<KdbxObject> objects,
    List<KdbxGroup> groups,
    Map<KdbxObject, KdbxGroup> tree,
  ) {
    final root = file.body.rootGroup;
    final bin = file.recycleBin;
    final byId = <KdbxUuid, KdbxGroup?>{};
    for (final group in groups) {
      // In a damaged vault, an id can lead to more than one group.
      byId[group.uuid] = byId.containsKey(group.uuid) ? null : group;
    }
    final targets = <KdbxObject, KdbxGroup>{};
    final lost = <KdbxObject>{};
    final stays = <KdbxObject>{};
    for (final object in objects) {
      final next = VaultHistory.movesOf(
        object,
      ).where((move) => _isSince(move.time)).firstOrNull;
      if (next == null) {
        continue;
      }
      final former = byId[next.from];
      if (former == null || _isNew(former)) {
        lost.add(object);
      } else {
        targets[object] = former;
      }
    }

    bool isInTrash(KdbxObject object) => _isIn(object, bin, tree, targets);
    for (var isDone = false; !isDone;) {
      isDone = true;
      // Those come out of the trash, and others can be in them.
      for (final object in lost.where(isInTrash).toList()) {
        lost.remove(object);
        targets[object] = root;
        _isPlaceGuessed = true;
        isDone = false;
      }
      for (final object in targets.keys.where(isInTrash).toList()) {
        targets.remove(object);
        stays.add(object);
        isDone = false;
      }
    }
    return (targets: targets, lost: lost, stays: stays);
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
