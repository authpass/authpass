import 'package:authpass/bloc/kdbx/earlier_moves.dart';
import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/utils/constants.dart';
import 'package:kdbx/kdbx.dart';

/// The name and the icon of a group.
typedef GroupLook = ({String name, KdbxIcon? icon, KdbxCustomIcon? customIcon});

extension GroupLookOf on KdbxGroup {
  GroupLook get look => (
    name: name.get() ?? CharConstants.empty,
    icon: icon.get(),
    customIcon: customIcon,
  );

  bool _looksLike(GroupLook other) =>
      name.get() == other.name &&
      icon.get() == other.icon &&
      customIcon?.uuid == other.customIcon?.uuid;

  /// Only writes what differs, so nothing else needs to be saved.
  void _setLook(GroupLook look) {
    if (name.get() != look.name) {
      name.set(look.name);
    }
    if (customIcon?.uuid != look.customIcon?.uuid) {
      customIcon = look.customIcon;
    }
    final newIcon = look.icon;
    if (newIcon != null && icon.get() != newIcon) {
      icon.set(newIcon);
    }
  }
}

extension InTree on KdbxObject {
  /// Whether this is still part of its vault. A merge can remove it, and so can
  /// deleting a group around it for good.
  bool get isInTree {
    if (isRemovedByMerge) {
      return false;
    }
    final root = file.body.rootGroup;
    return this == root || isInGroup(root);
  }
}

/// A change to where entries and groups are, to how a group looks, or back to
/// an older version of an entry, which can be undone.
///
/// Every change of the tree goes through this, so that it either happens
/// completely or not at all.
class TreeChange {
  TreeChange._();

  /// In the order in which it was done.
  final List<({KdbxObject object, KdbxGroup from, KdbxGroup to, bool wasTrash})>
  _moves = [];
  KdbxGroup? _created;
  ({KdbxGroup group, GroupLook before, GroupLook after})? _edit;

  /// Parts of entries which were taken from an older version.
  final List<
    ({KdbxEntry entry, EntryPart part, KdbxEntry before, KdbxEntry after})
  >
  _values = [];

  /// The older versions of each of these entries before anything changed.
  final List<({KdbxEntry entry, List<KdbxEntry> versions})> _versions = [];

  bool get isEmpty =>
      _moves.isEmpty && _created == null && _edit == null && _values.isEmpty;

  /// What this moved, without what is in it.
  List<KdbxObject> get moved => [
    for (final move in _moves) ...[move.object],
  ];

  /// Whether nothing of what this changed is still there, so that there is
  /// nothing to undo.
  bool get isObsolete =>
      !_moves.any((move) => move.object.isInTree) &&
      !_values.any((value) => value.entry.isInTree) &&
      _created?.isInTree != true &&
      _edit?.group.isInTree != true;

  /// The vaults which this changed.
  Set<KdbxFile> get files => {
    for (final move in _moves) ...{move.object.file},
    for (final value in _values) ...{value.entry.file},
    ?_created?.file,
    ?_edit?.group.file,
  };

  /// Whether [object] can go into [to]. Everything stays in its vault, and a
  /// group can't be in itself.
  static bool canMove(KdbxObject object, KdbxGroup to) =>
      object.file == to.file &&
      object.parent != null &&
      object.parent != to &&
      object.isInTree &&
      to.isInTree &&
      object != to &&
      !(object is KdbxGroup && to.isInGroup(object));

  /// Leaves out what is in another one of [objects], because it comes along.
  static List<KdbxObject> topmost(Iterable<KdbxObject> objects) {
    final all = objects.toSet();
    bool comesAlong(KdbxObject object) {
      for (var g = object.parent; g != null; g = g.parent) {
        if (all.contains(g)) {
          return true;
        }
      }
      return false;
    }

    return [
      // Groups first. One of them may be where an entry came from.
      ...all.whereType<KdbxGroup>().where((group) => !comesAlong(group)),
      ...all.whereType<KdbxEntry>().where((entry) => !comesAlong(entry)),
    ];
  }

  /// Moves [objects] into [to]. What is already there stays as it is.
  ///
  /// Throws a [KdbxDuplicateUuidException] if a damaged vault has to be
  /// repaired first, or a [KdbxObjectRemovedException] if another device
  /// deleted [to]. Nothing has changed then. The same goes for the others.
  static TreeChange move(Iterable<KdbxObject> objects, KdbxGroup to) =>
      _apply((change) {
        for (final object in topmost(objects)) {
          if (canMove(object, to)) {
            change._move(object, to);
          }
        }
      });

  /// Puts [objects] in the recycle bins of their vaults, with everything that
  /// is in them. Leaves out a group which contains the recycle bin.
  static TreeChange trash(Iterable<KdbxObject> objects) => _apply((change) {
    for (final object in topmost(objects)) {
      if (object.isInTree &&
          object.parent != null &&
          !object.isInRecycleBin() &&
          !containsTrash(object)) {
        change._move(object, object.file.getRecycleBinOrCreate());
      }
    }
  });

  /// Whether [object] is the recycle bin or a group around it. Other apps can
  /// move it into a group.
  static bool containsTrash(KdbxObject object) {
    final bin = object.file.recycleBin;
    return bin != null &&
        (object == bin || object is KdbxGroup && bin.isInGroup(object));
  }

  /// Takes [objects] out of the recycle bin, to where they were before.
  static TreeChange restore(Iterable<KdbxObject> objects) => _apply((change) {
    for (final object in topmost(objects)) {
      if (object.isInRecycleBin()) {
        change._move(object, formerGroup(object));
      }
    }
  });

  /// Puts what is in [group] into the group around it, and only [group] itself
  /// in the recycle bin.
  static TreeChange dissolve(KdbxGroup group) => _apply((change) {
    final parent = group.parent!;
    for (final object in [...group.groups, ...group.entries]) {
      change._move(object, parent);
    }
    change._move(group, group.file.getRecycleBinOrCreate());
  });

  /// Adds a group to [parent], and moves [objects] into it.
  static ({TreeChange change, KdbxGroup group}) create(
    KdbxGroup parent,
    GroupLook look, {
    Iterable<KdbxObject> objects = const [],
  }) {
    if (!parent.isInTree) {
      throw KdbxObjectRemovedException(parent);
    }
    late final KdbxGroup group;
    final change = _apply((change) {
      group = change._created = parent.file.createGroup(
        parent: parent,
        name: look.name,
      );
      group._setLook(look);
      for (final object in topmost(objects)) {
        if (canMove(object, group)) {
          change._move(object, group);
        }
      }
    });
    return (change: change, group: group);
  }

  /// Gives [group] another [look], and moves it into [parent].
  static TreeChange edit(
    KdbxGroup group, {
    required GroupLook look,
    KdbxGroup? parent,
  }) => _apply((change) {
    // Moving can fail, so it comes first.
    if (parent != null && canMove(group, parent)) {
      change._move(group, parent);
    }
    final before = group.look;
    group._setLook(look);
    if (!group._looksLike(before)) {
      change._edit = (group: group, before: before, after: group.look);
    }
  });

  /// Does all of this in one step.
  static TreeChange several({
    Iterable<({KdbxObject object, KdbxGroup to})> moves = const [],
    Iterable<KdbxObject> trash = const [],
    Iterable<({KdbxEntry entry, KdbxEntry version, List<EntryPart> parts})>
        values =
        const [],
  }) => _apply((change) {
    // The version which this keeps also says where the entry was.
    for (final (:entry, :version, :parts) in values) {
      change._useAgain(entry, version, parts);
    }
    // A group can be in the way of another one which goes the other way.
    var waiting = moves.toList();
    while (waiting.isNotEmpty) {
      final later = <({KdbxObject object, KdbxGroup to})>[];
      for (final move in waiting) {
        if (canMove(move.object, move.to)) {
          change._move(move.object, move.to);
        } else {
          later.add(move);
        }
      }
      if (later.length == waiting.length) {
        break;
      }
      waiting = later;
    }
    for (final object in trash) {
      if (object.isInTree && !containsTrash(object)) {
        final bin = object.file.getRecycleBinOrCreate();
        if (object.parent != bin) {
          change._move(object, bin);
        }
      }
    }
  });

  /// Makes [parts] of [entry] what they were in [version], which is one of its
  /// older ones. What they are now becomes an older version itself.
  static TreeChange useAgain(
    KdbxEntry entry,
    KdbxEntry version,
    Iterable<EntryPart> parts,
  ) {
    if (!entry.isInTree) {
      throw KdbxObjectRemovedException(entry);
    }
    return _apply((change) => change._useAgain(entry, version, parts));
  }

  void _useAgain(
    KdbxEntry entry,
    KdbxEntry version,
    Iterable<EntryPart> parts,
  ) {
    final different = [
      for (final part in parts) ...[
        if (!part.isSame(entry, version)) ...[part],
      ],
    ];
    if (different.isEmpty) {
      return;
    }
    final before = entry.copyAsVersion();
    _versions.add((entry: entry, versions: entry.history.toList()));
    for (final part in different) {
      _values.add((entry: entry, part: part, before: before, after: version));
      part.copy(version, entry);
    }
    entry.keepVersion(before);
  }

  /// Where [object] goes if it is taken out of the recycle bin. That is the
  /// top of the vault if its former group is gone or in there as well.
  static KdbxGroup formerGroup(KdbxObject object) {
    final file = object.file;
    final root = file.body.rootGroup;
    final bin = file.recycleBin;
    // Something in a deleted group was where that group was.
    var deleted = object;
    while (deleted.parent != null && deleted.parent != bin) {
      deleted = deleted.parent!;
    }
    final former = deleted.previousParentGroup.get();
    return root
            .getAllGroups()
            .where(
              (group) =>
                  group.uuid == former &&
                  group != bin &&
                  !group.isInRecycleBin(),
            )
            .firstOrNull ??
        root;
  }

  static TreeChange _apply(void Function(TreeChange change) apply) {
    final change = TreeChange._();
    try {
      apply(change);
    } catch (_) {
      change.undo();
      rethrow;
    }
    return change;
  }

  void _move(KdbxObject object, KdbxGroup to) {
    final from = object.parent!;
    final wasTrash = _isTrash(from);
    _moveInFile(object, to);
    _moves.add((object: object, from: from, to: to, wasTrash: wasTrash));
  }

  static void _moveInFile(KdbxObject object, KdbxGroup to) {
    EarlierMoves.keepLast(object);
    object.file.move(object, to);
  }

  /// Whether what is in [group] is deleted.
  static bool _isTrash(KdbxGroup group) =>
      group == group.file.recycleBin || group.isInRecycleBin();

  /// Whether everything is as it was before. What was changed again meanwhile,
  /// here or on another device, stays as it is now.
  bool undo() {
    var complete = true;
    if (_edit case (:final group, :final before, :final after)?) {
      if (group.isInTree && group._looksLike(after)) {
        group._setLook(before);
      } else {
        complete = false;
      }
    }
    final undone = <KdbxEntry>{};
    for (final (:entry, :part, :before, :after) in _values.reversed) {
      if (entry.isInTree && part.isSame(entry, after)) {
        part.copy(before, entry);
        undone.add(entry);
      } else {
        complete = false;
      }
    }
    for (final (:entry, :versions) in _versions) {
      if (undone.contains(entry)) {
        entry.restoreVersions(versions);
      }
    }
    for (final (:object, :from, :to, :wasTrash) in _moves.reversed) {
      // Another device can have put the former group in the trash. Nothing must
      // follow it there while this says that it is back.
      if (object.parent == to &&
          canMove(object, from) &&
          (wasTrash || !_isTrash(from))) {
        try {
          _moveInFile(object, from);
          continue;
        } on KdbxDuplicateUuidException {
          // Its twin came back meanwhile.
        }
      }
      complete = false;
    }
    if (_created case final group?) {
      if (group.isInTree && group.groups.isEmpty && group.entries.isEmpty) {
        group.file.deletePermanently(group);
      } else {
        complete = false;
      }
    }
    return complete;
  }
}
