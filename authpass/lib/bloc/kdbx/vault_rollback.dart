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

  /// Whether everything is where this wanted it, and nothing was forgotten.
  /// Only makes sense after [apply].
  bool get isComplete =>
      unknown.isEmpty &&
      unplaced.isEmpty &&
      [...restored, ...moved].every((move) => move.object.parent == move.to);

  TreeChange apply() => TreeChange.several(
    // Entries can go into groups which come back as well.
    moves: [...restored, ...moved],
    trash: trashed,
    values: values,
  );

  bool _isSince(DateTime? other) => other != null && !other.isBefore(time);

  void _find() {
    final root = file.body.rootGroup;
    final bin = file.recycleBin;
    final groups = {
      for (final group in root.getAllGroups()) ...{group.uuid: group},
    };
    final entries = [
      for (final group in groups.values) ...[...group.entries],
    ];
    // Where things go. Something else can be in there.
    final targets = <KdbxObject, KdbxGroup>{};

    bool isNew(KdbxObject object) => _isSince(object.times.creationTime.get());

    bool endsInTrash(KdbxObject object) {
      var steps = groups.length + 1;
      for (
        KdbxObject? o = object;
        o != null && steps > 0;
        o = targets[o] ?? o.parent
      ) {
        if (o == bin) {
          return true;
        }
        steps--;
      }
      return false;
    }

    /// Where [object] was, if that is known and somewhere else.
    KdbxGroup? formerPlace(KdbxObject object) {
      if (isNew(object)) {
        return null;
      }
      final moves = VaultHistory.movesOf(object);
      final next = moves.indexWhere((move) => _isSince(move.time));
      if (next < 0) {
        return null;
      }
      final former = groups[moves[next].from];
      if (former == null || isNew(former)) {
        // It was somewhere else before, but not in the trash. A new group is no
        // place for it, because that goes to the trash itself.
        if (object.parent == bin) {
          return root;
        }
        unplaced.add(object);
        return null;
      }
      // It may have been in the trash for a moment only, after [time]. Nothing
      // goes there without a proof.
      final isUncertain = object is KdbxGroup
          ? former == bin || former.isInRecycleBin()
          : former == bin && next == 0;
      return isUncertain || former == object.parent ? null : former;
    }

    void place(KdbxObject object) {
      final target = targets[object];
      if (target == null) {
        return;
      }
      final isDeleted = object.isInRecycleBin();
      if (!endsInTrash(object)) {
        (isDeleted ? restored : moved).add((object: object, to: target));
      } else if (!isDeleted) {
        trashed.add(object);
      }
    }

    for (final object in <KdbxObject>[...groups.values, ...entries]) {
      if (object != root && object != bin) {
        if (formerPlace(object) case final former?) {
          targets[object] = former;
        }
      }
    }

    /// Whether [group] is new, and nothing older stays in it.
    bool isAllNew(KdbxGroup group) =>
        group != root &&
        group != bin &&
        isNew(group) &&
        group.entries.every(
          (entry) => isNew(entry) || targets.containsKey(entry),
        ) &&
        group.groups.every(
          (child) => targets.containsKey(child) || isAllNew(child),
        );

    final newGroups = {
      for (final group in groups.values) ...{
        if (isAllNew(group) && !endsInTrash(group)) ...{group},
      },
    };
    for (final group in groups.values) {
      if (!newGroups.contains(group)) {
        place(group);
      } else if (!newGroups.contains(group.parent)) {
        trashed.add(group);
      }
    }
    for (final entry in entries) {
      if (isNew(entry)) {
        // It goes along with a new group.
        if (!endsInTrash(entry) && !newGroups.contains(entry.parent)) {
          trashed.add(entry);
        }
        continue;
      }
      place(entry);
      if (!endsInTrash(entry)) {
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
