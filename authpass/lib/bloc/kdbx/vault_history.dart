import 'package:authpass/bloc/kdbx/earlier_moves.dart';
import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/vault_rollback.dart';
import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';

/// Something which happened in a vault, as far as the vault itself tells.
sealed class VaultEvent {
  const VaultEvent({required this.start, required this.time});

  /// The vault was different right before this.
  final DateTime start;

  /// Only later than [start] if this happened to several objects.
  final DateTime time;

  /// Finds the same event after the vault changed.
  Object get id;

  /// What this happened to, as far as it still exists.
  List<KdbxObject> get objects;
}

/// Something about an entry is different. A star says nothing about it.
class EntryChanged extends VaultEvent {
  EntryChanged({
    required this.entry,
    required this.before,
    required this.after,
    required this.parts,
    this.sameTime = 0,
  }) : super(start: after.versionTime, time: after.versionTime);

  final KdbxEntry entry;

  /// The version which this replaced.
  final KdbxEntry before;
  final KdbxEntry after;
  final List<EntryPart> parts;

  /// How many versions from the same second came before this one.
  final int sameTime;

  @override
  Object get id => (EntryChanged, entry.uuid, time, sameTime);

  @override
  List<KdbxObject> get objects => [entry];
}

/// New entries. An import adds many of them.
class EntriesAdded extends VaultEvent {
  EntriesAdded(this.objects, {required super.start, required super.time});

  @override
  final List<KdbxEntry> objects;

  @override
  Object get id => (EntriesAdded, objects.first.uuid, start);
}

/// Entries or groups have another place. A vault only knows the last move of
/// each, and those which AuthPass kept.
class ObjectsMoved extends VaultEvent {
  ObjectsMoved(
    this.objects, {
    required this.from,
    required this.to,
    required super.start,
    required super.time,
  });

  @override
  final List<KdbxObject> objects;

  /// Null if the group is gone, or if the vault doesn't say.
  final KdbxGroup? from;
  final KdbxGroup to;

  bool get isTrashed => to == to.file.recycleBin;

  bool get isRestored => from != null && from == to.file.recycleBin;

  @override
  Object get id => (ObjectsMoved, objects.first.uuid, start);
}

/// Entries or groups which are gone. The vault knows no more than when, and
/// everything in a group has the same time.
class DeletedForGood extends VaultEvent {
  const DeletedForGood(
    this.count, {
    required super.start,
    required super.time,
  });

  final int count;

  @override
  Object get id => (DeletedForGood, start);

  @override
  List<KdbxObject> get objects => const [];
}

class MasterPasswordChanged extends VaultEvent {
  const MasterPasswordChanged(DateTime time) : super(start: time, time: time);

  @override
  Object get id => (MasterPasswordChanged, time);

  @override
  List<KdbxObject> get objects => const [];
}

/// Reads from a vault what happened in it.
class VaultHistory {
  VaultHistory.of(this.file) : events = _eventsOf(file);

  final KdbxFile file;

  /// The last one first.
  final List<VaultEvent> events;

  /// How many versions of an entry the vault keeps. Null if there is no limit.
  int? get maxVersions => switch (file.body.meta.historyMaxItems.get()) {
    final max? when max >= 0 => max,
    _ => null,
  };

  final _rollbacks = <DateTime, VaultRollback>{};

  /// Finds what takes the vault back to right before [time], but only once.
  VaultRollback rollbackTo(DateTime time) =>
      _rollbacks[time] ??= VaultRollback.of(file, time);

  List<VaultEvent> about(KdbxEntry entry) => [
    for (final event in events) ...[
      if (event.objects.any(
        (object) =>
            object == entry || object is KdbxGroup && entry.isInGroup(object),
      )) ...[
        event,
      ],
    ],
  ];

  /// What belongs together is this close.
  static const _pause = Duration(seconds: 2);

  static List<VaultEvent> _eventsOf(KdbxFile file) {
    final root = file.body.rootGroup;
    final bin = file.recycleBin;
    final groups = {
      for (final group in root.getAllGroups()) ...{group.uuid: group},
    };
    final entries = [
      for (final group in groups.values) ...[...group.entries],
    ];
    final events = <VaultEvent>[];

    for (final entry in entries) {
      final versions = entry.versions;
      // Sorting keeps this order for those with the same time.
      for (var i = versions.length - 1; i > 0; i--) {
        final parts = EntryPart.different(versions[i - 1], versions[i]);
        if (parts.isNotEmpty) {
          events.add(
            EntryChanged(
              entry: entry,
              before: versions[i - 1],
              after: versions[i],
              parts: parts,
              sameTime: versions
                  .take(i)
                  .where(
                    (version) => version.versionTime == versions[i].versionTime,
                  )
                  .length,
            ),
          );
        }
      }
    }

    final added = [
      for (final entry in entries) ...[
        if (entry.times.creationTime.get() case final time?) ...[
          (time: time, item: entry),
        ],
      ],
    ];
    for (final together in _together(added, (_) => null)) {
      events.add(
        EntriesAdded(
          [
            for (final (:item, time: _) in together) ...[item],
          ],
          start: together.first.time,
          time: together.last.time,
        ),
      );
    }

    final moved =
        <
          ({
            DateTime time,
            ({KdbxObject object, KdbxUuid? from, KdbxGroup to}) item,
          })
        >[];
    for (final object in <KdbxObject>[...entries, ...groups.values]) {
      if (object == root || object == bin) {
        continue;
      }
      var to = object.parent;
      for (final (:time, :from) in movesOf(object).reversed) {
        if (to != null) {
          moved.add((time: time, item: (object: object, from: from, to: to)));
        }
        to = groups[from];
      }
    }
    for (final together in _together(
      moved,
      (move) => (move.from, move.to),
    )) {
      final first = together.first.item;
      events.add(
        ObjectsMoved(
          [
            for (final (:item, time: _) in together) ...[item.object],
          ],
          from: groups[first.from],
          to: first.to,
          start: together.first.time,
          time: together.last.time,
        ),
      );
    }

    final existing = {
      ...groups.keys,
      for (final entry in entries) ...{entry.uuid},
    };
    final deleted = [
      for (final MapEntry(key: uuid, value: time)
          in file.ctx.deletionTimes.entries) ...[
        // Another device can have brought it back.
        if (!existing.contains(uuid)) ...[(time: time, item: uuid)],
      ],
    ];
    for (final together in _together(deleted, (_) => null)) {
      events.add(
        DeletedForGood(
          together.length,
          start: together.first.time,
          time: together.last.time,
        ),
      );
    }

    // The first one is no change.
    final created = root.times.creationTime.get();
    if (file.body.meta.masterKeyChanged.get() case final time?
        when created != null && time.difference(created) > _pause) {
      events.add(MasterPasswordChanged(time));
    }

    mergeSort(events, compare: (a, b) => b.time.compareTo(a.time));
    return events;
  }

  /// The moves of [object] which are still known, the last one at the end.
  static List<EarlierMove> movesOf(KdbxObject object) {
    final moves = <DateTime, EarlierMove>{};
    void add(DateTime time, KdbxUuid? from) {
      if (_isMove(object, time)) {
        // Notes are less precise than what wasn't saved yet.
        moves[EarlierMoves.inSeconds(time)] = (time: time, from: from);
      }
    }

    for (final (:time, :from) in EarlierMoves.of(object)) {
      add(time, from);
    }
    for (final version in [
      if (object is KdbxEntry) ...[...object.history],
      object,
    ]) {
      if (version.times.locationChanged.get() case final time?) {
        add(time, version.previousParentGroup.get());
      }
    }
    return moves.values.sortedBy((move) => move.time);
  }

  /// Whether [time] is later than when [object] was created.
  static bool _isMove(KdbxObject object, DateTime time) =>
      switch (object.times.creationTime.get()) {
        final created? => time.difference(created) > _pause,
        null => true,
      };

  /// What happened without a pause, and has the same [key].
  static List<List<({DateTime time, T item})>> _together<T>(
    List<({DateTime time, T item})> items,
    Object? Function(T item) key,
  ) {
    final groups = <List<({DateTime time, T item})>>[];
    final last = <Object?, List<({DateTime time, T item})>>{};
    for (final item in items.sortedBy((item) => item.time)) {
      final itemKey = key(item.item);
      final group = last[itemKey];
      if (group != null && item.time.difference(group.last.time) <= _pause) {
        group.add(item);
      } else {
        groups.add(last[itemKey] = [item]);
      }
    }
    return groups;
  }
}
