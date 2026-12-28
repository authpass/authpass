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

  /// How many entries and groups were deleted for good since then.
  int deletedForGood = 0;

  /// The master password stays the current one.
  bool isMasterPasswordNewer = false;

  bool get isEmpty =>
      restored.isEmpty && moved.isEmpty && trashed.isEmpty && values.isEmpty;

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
    // Where groups go, as other objects can be in there.
    final targets = <KdbxObject, KdbxGroup>{};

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

    bool isInTrash(KdbxGroup group) => group == bin || group.isInRecycleBin();

    /// Where [object] was, if that is known and somewhere else.
    KdbxGroup? formerPlace(KdbxObject object) {
      final move = VaultHistory.movesOf(
        object,
      ).where((move) => _isSince(move.time)).firstOrNull;
      if (move == null || _isSince(object.times.creationTime.get())) {
        return null;
      }
      final former = groups[move.from];
      if (object is KdbxGroup && former != null && isInTrash(former)) {
        // It may have been in there for a moment only. Too much depends on it.
        return null;
      }
      if (former != null) {
        return former == object.parent ? null : former;
      }
      // Its group is gone, but it wasn't in the trash.
      return object.parent == bin ? root : null;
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

    for (final group in groups.values) {
      if (group != root && group != bin) {
        if (formerPlace(group) case final former?) {
          targets[group] = former;
        }
      }
    }
    groups.values.forEach(place);

    for (final group in groups.values) {
      for (final entry in group.entries) {
        if (_isSince(entry.times.creationTime.get())) {
          if (!endsInTrash(entry)) {
            trashed.add(entry);
          }
          continue;
        }
        if (formerPlace(entry) case final former?) {
          targets[entry] = former;
        }
        place(entry);
        if (!endsInTrash(entry)) {
          _findValues(entry);
        }
      }
    }

    final existing = {
      ...groups.keys,
      for (final entry in root.getAllEntries()) ...{entry.uuid},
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
