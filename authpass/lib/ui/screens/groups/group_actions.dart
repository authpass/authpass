import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx/vault_rollback.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/groups/group_fill.dart';
import 'package:authpass/ui/screens/groups/group_form.dart';
import 'package:authpass/ui/screens/groups/group_picker.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/widgets/duplicate_uuid_repair.dart';
import 'package:authpass/ui/widgets/icon_selector.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/ui/widgets/shortcut/shortcuts.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('group_actions');

/// Everything somebody can do with groups, and with where entries are.
///
/// Each change happens at once and says so in a message with an undo button.
/// Only what can't be undone asks before.
class GroupActions {
  GroupActions._(this._context, this._navigation);

  /// Works on after whatever [context] belongs to is gone, for example a
  /// sheet which closes first.
  factory GroupActions.of(BuildContext context) => GroupActions._(
    Navigator.of(context, rootNavigator: true).context,
    AppNavigation.current,
  );

  final BuildContext _context;
  final AppNavigation? _navigation;

  AppLocalizations get _loc => AppLocalizations.of(_context);

  KdbxBloc get _bloc => _context.read<KdbxBloc>();

  Analytics get _analytics => _context.read<Analytics>();

  bool get _isOnlyVault => _bloc.openedFiles.length == 1;

  // Words

  static String _contents(AppLocalizations loc, int entries, int groups) =>
      groups == 0
      ? loc.contentsEntries(entries)
      : entries == 0
      ? loc.contentsGroups(groups)
      : loc.contentsBoth(
          loc.contentsEntries(entries),
          loc.contentsGroups(groups),
        );

  /// What is in [group], also in the groups in it. Null if it is empty.
  static String? contentsOf(AppLocalizations loc, KdbxGroup group) {
    final entries = group.getAllEntries().length;
    // It counts itself.
    final groups = group.getAllGroups().length - 1;
    return entries + groups == 0 ? null : _contents(loc, entries, groups);
  }

  /// How many [objects] there are, without what is in them.
  static String countOf(AppLocalizations loc, List<KdbxObject> objects) {
    final groups = objects.whereType<KdbxGroup>().length;
    return _contents(loc, objects.length - groups, groups);
  }

  String _nameOf(KdbxObject object) => nameOf(_loc, object);

  static String nameOf(AppLocalizations loc, KdbxObject object) =>
      switch (object) {
        KdbxGroup() => groupName(loc, object),
        KdbxEntry() =>
          object.label?.nullIfBlank() ?? loc.unnamedEntryPlaceholder,
        _ => CharConstants.empty,
      };

  /// [objects] within a sentence: the only one by its name, or how many. A
  /// new entry has no name until it is saved.
  String describe(List<KdbxObject> objects) {
    final only = objects.singleOrNull;
    if (only != null &&
        (only is! KdbxEntry || only.label?.nullIfBlank() != null)) {
      return _loc.quotedTitle(_nameOf(objects.single));
    }
    return countOf(_loc, objects);
  }

  /// The name of a group, or of the vault for its root group.
  String placeName(KdbxGroup group) =>
      GroupPlace(group).name(_loc, _bloc.openedFiles);

  // Messages

  void _say(String message, {VoidCallback? undo}) {
    // Somebody who hears the app or steps through it needs longer to get to
    // the button.
    final stays = undo != null && MediaQuery.accessibleNavigationOf(_context);
    final messenger = ScaffoldMessenger.of(_context)..removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        // With an action it would always stay until somebody closes it.
        persist: stays,
        showCloseIcon: stays,
        duration: Duration(seconds: undo == null ? 4 : 8),
        action: undo == null
            ? null
            : SnackBarAction(
                label: _loc.undoButtonLabel,
                // Afterwards, the button closes the message which is shown.
                onPressed: () => scheduleMicrotask(undo),
              ),
      ),
    );
  }

  /// Whether [change] can still be undone.
  bool _isOpen(TreeChange change) =>
      change.files.every(_bloc.openedFilesKdbx.contains);

  /// The [message] about the change says what this undid, if that isn't visible
  /// any more.
  void _undo(TreeChange change, {String? message}) {
    _navigation?.removeChange(change);
    if (!_context.mounted || !_isOpen(change)) {
      return;
    }
    final isComplete = change.undo();
    _bloc.followNewEntries(change.moved);
    _say(
      !isComplete
          ? _loc.changeUndoneIncomplete
          : message == null
          ? _loc.changeUndone
          : _loc.changeUndoneWhat(message),
    );
  }

  /// Undoes the last change which still can be.
  void undoLast() {
    var last = _navigation?.lastChange;
    while (last != null && (!_isOpen(last.change) || last.change.isObsolete)) {
      _navigation?.removeChange(last.change);
      last = _navigation?.lastChange;
    }
    if (last case (:final change, :final message)?) {
      _undo(change, message: message);
    }
  }

  bool get canUndo => _navigation?.lastChange != null;

  /// Does [apply] for something in [file]. Null if that wasn't possible, which
  /// the user knows then.
  T? _try<T>(KdbxFile file, T Function() apply) {
    try {
      return apply();
    } on KdbxDuplicateUuidException catch (e, trace) {
      // Nothing changed. A damaged vault has to be repaired first.
      _logger.warning('Unable to move ${e.uuid}', e, trace);
      offerDuplicateUuidRepairForFile(_context, file);
    } on KdbxObjectRemovedException catch (e, trace) {
      _logger.warning('The target is gone.', e, trace);
      _say(_loc.changeImpossible);
    }
    return null;
  }

  void _done(TreeChange change, String message) {
    _navigation?.addChange(change, message);
    _say(message, undo: () => _undo(change));
  }

  /// A selection has served its purpose once something happened to it.
  void _finishSelection(Iterable<KdbxObject> objects) {
    final navigation = _navigation;
    if (navigation != null && objects.any(navigation.selection.contains)) {
      navigation.stopSelecting();
    }
  }

  // Moving

  /// Moves [objects] into [to], which deletes them if that is the trash.
  void move(List<KdbxObject> objects, KdbxGroup to) {
    if (objects.isEmpty) {
      return;
    }
    if (to == to.file.recycleBin) {
      trash(objects);
      return;
    }
    if (!to.isInTree || !objects.any((object) => object.isInTree)) {
      _say(_loc.changeImpossible);
      return;
    }
    final change = _try(to.file, () => TreeChange.move(objects, to));
    if (change == null || change.isEmpty) {
      return;
    }
    _navigation?.addRecentTarget(to);
    _finishSelection(objects);
    _done(change, _loc.changeMoved(describe(change.moved), placeName(to)));
  }

  /// Moves [objects] to where the user wants them.
  Future<void> pickAndMove(List<KdbxObject> objects) async {
    final topmost = TreeChange.topmost(objects);
    if (topmost.isEmpty) {
      return;
    }
    final file = topmost.first.file;
    if (topmost.any((object) => object.file != file)) {
      _say(_loc.selectionSeveralVaults);
      return;
    }
    final picked = await showGroupPicker(
      _context,
      file: file,
      title: _loc.pickTitle(describe(topmost)),
      objects: topmost,
      recent: _navigation?.recentTargets ?? const [],
    );
    if (!_context.mounted) {
      return;
    }
    switch (picked) {
      case null:
        break;
      case PickedGroup(:final group):
        move(topmost, group);
      case PickedNewGroup(:final name):
        await newGroup(file.body.rootGroup, objects: topmost, name: name);
    }
  }

  // Deleting

  /// Puts [objects] in the trash, with everything that is in them.
  void trash(List<KdbxObject> objects) {
    if (objects.isEmpty) {
      return;
    }
    final parents = {
      for (final group in objects.whereType<KdbxGroup>()) ...{
        group: ?group.parent,
      },
    };
    final change = _try(objects.first.file, () => TreeChange.trash(objects));
    if (change == null) {
      return;
    }
    if (change.isEmpty) {
      if (objects.any(TreeChange.containsTrash)) {
        _say(_loc.changeContainsTrash);
      }
      return;
    }
    final moved = change.moved;
    for (final group in moved.whereType<KdbxGroup>()) {
      _navigation?.leaveGroup(
        group,
        parents[group]!,
        isOnlyVault: _isOnlyVault,
      );
      _analytics.events.trackGroupDelete(GroupDeleteResult.deleted);
    }
    _finishSelection(objects);
    final only = moved.singleOrNull;
    final contents = only is KdbxGroup ? contentsOf(_loc, only) : null;
    _done(
      change,
      _loc.changeTrashed(
        moved.length,
        contents == null
            ? describe(moved)
            : _loc.quotedWith(_nameOf(only!), contents),
      ),
    );
  }

  /// Takes [objects] out of the trash.
  void restore(List<KdbxObject> objects) {
    if (objects.isEmpty) {
      return;
    }
    final change = _try(objects.first.file, () => TreeChange.restore(objects));
    if (change == null || change.isEmpty) {
      return;
    }
    _finishSelection(objects);
    final moved = change.moved;
    _done(
      change,
      moved.length == 1
          ? _loc.changeRestored(
              describe(moved),
              placeName(moved.single.parent!),
            )
          : _loc.changeRestoredSeveral(describe(moved)),
    );
  }

  /// Removes [group], and puts what was in it into the group around it.
  void dissolve(KdbxGroup group) {
    final parent = group.parent;
    if (parent == null || !group.isInTree) {
      return;
    }
    final change = _try(group.file, () => TreeChange.dissolve(group));
    if (change == null) {
      return;
    }
    _bloc.followNewEntries(change.moved);
    _navigation?.leaveGroup(group, parent, isOnlyVault: _isOnlyVault);
    _finishSelection([group]);
    _analytics.events.trackGroupDelete(GroupDeleteResult.deleted);
    _done(change, _loc.changeDissolved(_nameOf(group), placeName(parent)));
  }

  /// Deletes [objects] from the trash, if the user agrees.
  Future<void> deleteForGood(List<KdbxObject> objects) async {
    final topmost = TreeChange.topmost(objects);
    if (topmost.isEmpty) {
      return;
    }
    final only = topmost.singleOrNull;
    final contents = switch (only) {
      null => _everythingIn(topmost),
      KdbxGroup() => contentsOf(_loc, only),
      _ => null,
    };
    await _deleteForGood(
      topmost,
      title: only == null
          ? _loc.deleteForGoodTitleSeveral
          : _loc.deleteForGoodTitle(_nameOf(only)),
      contents: contents,
      message: _loc.deletedForGood,
    );
  }

  /// How many [objects] there are, together with what is in them.
  String _everythingIn(List<KdbxObject> objects) {
    var entries = 0;
    var groups = 0;
    for (final object in objects) {
      if (object is KdbxGroup) {
        entries += object.getAllEntries().length;
        groups += object.getAllGroups().length;
      } else {
        entries++;
      }
    }
    return _contents(_loc, entries, groups);
  }

  Future<void> emptyTrash(KdbxFile file) async {
    final bin = file.recycleBin;
    if (bin == null) {
      return;
    }
    await _deleteForGood(
      [...bin.groups, ...bin.entries],
      title: _loc.trashEmptyTitle,
      contents: contentsOf(_loc, bin),
      message: _loc.trashIsEmpty,
    );
  }

  Future<void> _deleteForGood(
    List<KdbxObject> objects, {
    required String title,
    required String? contents,
    required String message,
  }) async {
    final events = _analytics.events;
    final agreed = await DialogUtils.showConfirmDialog(
      context: _context,
      params: ConfirmDialogParams(
        title: title,
        content: contents == null
            ? _loc.deleteForGoodBody
            : _loc.deleteForGoodBodyWith(contents),
        positiveButtonText: _loc.deleteForGood,
        isDestructive: true,
      ),
    );
    if (!agreed) {
      if (objects.any((object) => object is KdbxGroup)) {
        events.trackPermanentlyDeleteGroupCancel();
      } else {
        events.trackPermanentlyDeleteEntryCancel();
      }
      return;
    }
    if (!_context.mounted) {
      return;
    }
    var deleted = false;
    for (final object in objects) {
      final parent = object.parent;
      // Meanwhile another device can have restored or deleted it.
      if (parent == null ||
          !_bloc.openedFilesKdbx.contains(object.file) ||
          !object.isInTree ||
          !object.isInRecycleBin()) {
        continue;
      }
      object.file.deletePermanently(object);
      deleted = true;
      if (object is KdbxGroup) {
        _navigation?.leaveGroup(object, parent, isOnlyVault: _isOnlyVault);
        events.trackPermanentlyDeleteGroup();
      } else {
        events.trackPermanentlyDeleteEntry();
      }
    }
    _finishSelection(objects);
    _say(deleted ? message : _loc.changeImpossible);
  }

  // Older versions

  /// Makes [part] of [entry] what it was in [version]. The [name] is that of
  /// a field.
  void useAgain(
    KdbxEntry entry,
    KdbxEntry version,
    EntryPart part, {
    required String name,
  }) {
    if (!entry.isInTree) {
      _say(_loc.changeImpossible);
      return;
    }
    final change = _try(
      entry.file,
      () => TreeChange.useAgain(entry, version, [part]),
    );
    if (change == null || change.isEmpty) {
      return;
    }
    _done(change, switch (part) {
      FieldPart(key: KdbxKeyCommon.PASSWORD) => _loc.earlierPasswordBack,
      CodePart() => _loc.earlierCodeBack,
      PasskeyPart() => _loc.earlierPasskeyBack,
      AttachmentPart() => _loc.earlierAttachmentBack(name),
      _ => _loc.earlierValueBack(name),
    });
  }

  /// Makes the whole vault as it was right before [time]. The user agreed to
  /// that already. [when] says the same in a sentence.
  void goBack(KdbxFile file, DateTime time, {required String when}) {
    if (!_context.mounted || !_bloc.openedFilesKdbx.contains(file)) {
      return;
    }
    // Another device can have changed something since the user agreed.
    final rollback = VaultRollback.of(file, time);
    final parents = {
      for (final group in rollback.trashed.whereType<KdbxGroup>()) ...{
        group: ?group.parent,
      },
    };
    final change = _try(file, rollback.apply);
    if (change == null || change.isEmpty) {
      return;
    }
    for (final MapEntry(key: group, value: parent) in parents.entries) {
      _navigation?.leaveGroup(group, parent, isOnlyVault: _isOnlyVault);
    }
    _finishSelection(change.moved);
    _done(
      change,
      rollback.isComplete
          ? _loc.rollbackDone(when)
          : _loc.rollbackDonePartly(when),
    );
  }

  // A single group

  /// Adds a group to [parent] once it has a name, and moves [objects] into it.
  /// Without any, the user chooses which entries belong in it.
  Future<void> newGroup(
    KdbxGroup parent, {
    List<KdbxObject> objects = const [],
    String name = CharConstants.empty,
  }) async {
    final file = parent.file;
    final canFill = objects.isEmpty && entriesFor(file).isNotEmpty;
    final result = await showGroupForm(
      _context,
      title: _loc.placesNewGroup,
      look: (name: name, icon: KdbxIcon.Folder, customIcon: null),
      parent: parent,
      contents: objects,
      submitLabel: objects.isNotEmpty
          ? _loc.groupCreateAndMove
          : canFill
          ? _loc.groupNext
          : _loc.groupCreate,
    );
    if (result is! GroupFormSaved || !_context.mounted) {
      return;
    }
    var contents = objects;
    if (canFill) {
      contents =
          await showGroupFill(
            _context,
            file: file,
            name: result.look.name,
            isNew: true,
          ) ??
          const [];
      if (!_context.mounted) {
        return;
      }
    }
    final created = _try(
      file,
      () => TreeChange.create(result.parent, result.look, objects: contents),
    );
    if (created == null) {
      return;
    }
    final (:change, :group) = created;
    _analytics.events.trackGroupCreate();
    if (objects.isEmpty) {
      _navigation?.go(GroupPlace(group));
    } else {
      _navigation?.addRecentTarget(group);
      _finishSelection(objects);
    }
    final moved = change.moved;
    _done(
      change,
      moved.isEmpty
          ? _loc.changeCreated(_nameOf(group))
          : _loc.changeMovedToNew(describe(moved), _nameOf(group)),
    );
  }

  Future<void> edit(KdbxGroup group) async {
    final formerParent = group.parent;
    if (formerParent == null || !group.isInTree) {
      // It went away while its menu was open.
      _say(_loc.changeImpossible);
      return;
    }
    final result = await showGroupForm(
      _context,
      title: _loc.groupEditTitle,
      look: group.look,
      parent: formerParent,
      group: group,
      submitLabel: _loc.saveButtonLabel,
    );
    if (!_context.mounted) {
      return;
    }
    switch (result) {
      case null:
        break;
      case GroupFormTrash():
        trash([group]);
      case GroupFormSaved(:final look, :final parent):
        _edit(group, look, parent: parent, message: _loc.changeSaved);
    }
  }

  /// Gives [group] another name, unless [name] is empty.
  void rename(KdbxGroup group, String name) {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) {
      _edit(
        group,
        (
          name: trimmed,
          icon: group.look.icon,
          customIcon: group.look.customIcon,
        ),
        message: _loc.changeRenamed,
      );
    }
  }

  Future<void> _changeIcon(KdbxGroup group) async {
    final icon = await IconSelectorDialog.show(
      _context,
      initialSelection: group.look.selectedIcon,
      kdbxFile: group.file,
    );
    if (icon != null && _context.mounted) {
      _edit(group, group.look.withIcon(icon), message: _loc.changeSaved);
    }
  }

  void _edit(
    KdbxGroup group,
    GroupLook look, {
    KdbxGroup? parent,
    required String Function(String name) message,
  }) {
    if (!group.isInTree) {
      _say(_loc.changeImpossible);
      return;
    }
    final change = _try(
      group.file,
      () => TreeChange.edit(group, look: look, parent: parent),
    );
    if (change != null && !change.isEmpty) {
      _done(change, message(_nameOf(group)));
    }
  }

  /// Lets the user choose which entries belong in [group].
  Future<void> fill(KdbxGroup group) async {
    final chosen = await showGroupFill(
      _context,
      file: group.file,
      name: _nameOf(group),
      group: group,
    );
    if (chosen != null && _context.mounted) {
      move(chosen, group);
    }
  }

  /// The entries which could go into [group], or into a new one.
  static List<KdbxEntry> entriesFor(KdbxFile file, [KdbxGroup? group]) =>
      GroupPlace(
        file.body.rootGroup,
      ).entries([file]).where((entry) => entry.parent != group).toList();

  /// Lets the user type another name, in the tree if that is always there.
  void startRenaming(KdbxGroup group) {
    if (_navigation case final navigation?
        when MainLayout.of(_context) == MainLayout.panel) {
      navigation.startRenaming(group);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Its row is not visible, so there is no text field in it.
        if (_context.mounted &&
            navigation.renaming == group &&
            !navigation.hasRenameField) {
          navigation.stopRenaming();
          unawaited(edit(group));
        }
      });
    } else {
      unawaited(edit(group));
    }
  }

  /// Whether [group] has a name and a place which can be changed.
  static bool canEdit(KdbxGroup group) =>
      group.parent != null &&
      group != group.file.recycleBin &&
      !group.isInRecycleBin();

  // Menus

  bool _isShown(KdbxGroup group) =>
      _navigation?.section == AppSection.entries &&
      (_navigation?.place == GroupPlace(group) ||
          (group.parent == null &&
              _isOnlyVault &&
              _navigation?.place == const AllEntries()));

  /// What the menu of [group] offers. [onLeave] closes what the menu is in.
  List<MenuAction> actionsFor(KdbxGroup group, {VoidCallback? onLeave}) {
    final loc = _loc;
    final contents = contentsOf(loc, group);
    final bin = group.file.recycleBin;
    final navigation = _navigation;

    MenuAction action(
      IconData icon,
      String title,
      VoidCallback onSelected, {
      String? detail,
      String? keys,
      bool isDestructive = false,
      bool startsSection = false,
    }) => MenuAction(
      icon: icon,
      title: title,
      detail: detail,
      keys: keys,
      isDestructive: isDestructive,
      startsSection: startsSection,
      onSelected: () {
        onLeave?.call();
        onSelected();
      },
    );

    final select = [
      if (navigation != null &&
          contents != null &&
          _isShown(group) &&
          !navigation.isSelecting) ...[
        action(
          AppIcons.check,
          group.parent == null ? loc.selectEntriesAction : loc.selectAction,
          () => navigation.select(const []),
        ),
      ],
    ];
    if (group.parent == null) {
      final source = _bloc.fileSourceForKdbxFile(group.file);
      return [
        action(AppIcons.newFolder, loc.placesNewGroup, () => newGroup(group)),
        ...select,
        if (source != null) ...[
          action(
            AppIcons.info,
            loc.vaultAbout,
            () => openVaultDetails(_context, source),
            startsSection: true,
          ),
        ],
      ];
    }
    if (group == bin) {
      return [
        ...select,
        if (contents != null) ...[
          action(
            AppIcons.deleteForever,
            loc.trashEmptyAction,
            () => emptyTrash(group.file),
            isDestructive: true,
          ),
        ],
      ];
    }
    if (group.isInRecycleBin()) {
      return [
        action(
          AppIcons.restore,
          loc.restoreFromRecycleBinAction,
          () => restore([group]),
          detail: loc.restoreTo(placeName(TreeChange.formerGroup(group))),
        ),
        ...select,
        action(
          AppIcons.deleteForever,
          loc.deleteForGood,
          () => deleteForGood([group]),
          isDestructive: true,
          startsSection: true,
        ),
      ];
    }
    final renamesInTree = MainLayout.of(_context) == MainLayout.panel;
    final canTrash = !TreeChange.containsTrash(group);
    return [
      action(
        AppIcons.edit,
        renamesInTree ? loc.groupRename : loc.groupNameAndIcon,
        () => startRenaming(group),
        keys: AuthPassShortcut.keysFor<RenameGroupIntent>(_context),
      ),
      if (renamesInTree) ...[
        action(
          AppIcons.image,
          loc.groupChangeIcon,
          () => _changeIcon(group),
        ),
      ],
      action(AppIcons.newFolder, loc.groupNewInside, () => newGroup(group)),
      action(AppIcons.moveTo, loc.moveToAction, () => pickAndMove([group])),
      if (entriesFor(group.file, group).isNotEmpty) ...[
        action(AppIcons.add, loc.groupAddEntries, () => fill(group)),
      ],
      ...select,
      if (canTrash) ...[
        action(
          AppIcons.delete,
          loc.trashAction,
          () => trash([group]),
          detail: contents == null ? null : loc.trashWith(contents),
          keys: AuthPassShortcut.keysFor<TrashIntent>(_context),
          isDestructive: true,
          startsSection: true,
        ),
      ],
      if (contents != null) ...[
        action(
          AppIcons.moveUp,
          loc.groupRemoveOnly,
          () => dissolve(group),
          detail: loc.groupRemoveOnlyWhere(placeName(group.parent!)),
          startsSection: !canTrash,
        ),
      ],
    ];
  }

  Future<void> showGroupMenu(
    KdbxGroup group,
    Offset position, {
    VoidCallback? onLeave,
  }) async {
    final actions = actionsFor(group, onLeave: onLeave);
    if (actions.isNotEmpty) {
      await showActionMenu(
        _context,
        title: placeName(group),
        actions: actions,
        position: position,
      );
    }
  }

  /// What can be done with [entry] besides copying and editing.
  List<MenuAction> actionsForEntry(
    KdbxEntry entry, {
    bool canSelect = true,
  }) {
    final loc = _loc;
    final navigation = _navigation;
    return [
      if (entry.isInRecycleBin()) ...[
        MenuAction(
          icon: AppIcons.restore,
          title: loc.restoreFromRecycleBinAction,
          detail: loc.restoreTo(placeName(TreeChange.formerGroup(entry))),
          onSelected: () => restore([entry]),
        ),
      ],
      MenuAction(
        icon: AppIcons.moveTo,
        title: loc.moveToAction,
        onSelected: () => pickAndMove([entry]),
      ),
      if (canSelect && navigation != null) ...[
        MenuAction(
          icon: AppIcons.check,
          title: loc.selectAction,
          onSelected: () => navigation.select([entry]),
        ),
      ],
      if (entry.isInRecycleBin()) ...[
        MenuAction(
          icon: AppIcons.deleteForever,
          title: loc.deleteForGood,
          isDestructive: true,
          startsSection: true,
          onSelected: () => deleteForGood([entry]),
        ),
      ] else ...[
        MenuAction(
          icon: AppIcons.delete,
          title: loc.trashAction,
          keys: AuthPassShortcut.keysFor<TrashIntent>(_context),
          isDestructive: true,
          startsSection: true,
          onSelected: () => trash([entry]),
        ),
      ],
    ];
  }

  Future<void> showEntryMenu(
    KdbxEntry entry,
    Offset position, {
    List<MenuAction> before = const [],
  }) => showActionMenu(
    _context,
    title: _nameOf(entry),
    actions: [...before, ...actionsForEntry(entry)],
    position: position,
  );
}

/// Where a menu opens for the button of [context].
Offset menuPositionOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(box.size.bottomLeft(Offset.zero));
}
