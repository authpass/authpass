import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/screens/groups/tree_drag.dart';
import 'package:authpass/ui/widgets/long_press_menu.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/predefined_icons.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

/// Shows the vaults and groups to go to, where they are not always visible.
///
/// With [readOnly] it only leads to them, for whoever just needs one login.
Future<void> showPlaces(BuildContext context, {bool readOnly = false}) {
  context.read<Analytics>().events.trackDrawerOpen();
  final navigation = context.read<AppNavigation>();
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    routeSettings: const RouteSettings(name: '/places'),
    builder: (sheetContext) => ChangeNotifierProvider.value(
      value: navigation,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
        ),
        child: PlacesList(
          shrinkWrap: true,
          showVaults: true,
          readOnly: readOnly,
          onLeave: () => Navigator.of(sheetContext).pop(),
        ),
      ),
    ),
  );
}

/// All vaults and groups as one tree.
class PlacesList extends StatelessWidget {
  const PlacesList({
    super.key,
    this.shrinkWrap = false,
    this.showVaults = false,
    this.readOnly = false,
    this.onLeave,
  });

  final bool shrinkWrap;

  /// Whether a vault is part of the tree, even if it is the only one.
  final bool showVaults;

  /// Whether nothing can be changed here.
  final bool readOnly;

  /// Called before this leads somewhere else, to close what it is in.
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) {
    final files = context.watch<OpenedKdbxFiles>();
    final navigation = context.watch<AppNavigation>();
    final loc = AppLocalizations.of(context);
    return StreamBuilder<void>(
      stream: Rx.merge(
        files.values.map((file) => file.kdbxFile.dirtyObjectsChanged),
      ),
      builder: (context, _) {
        final vaults = files.values.toList();
        final kdbxFiles = vaults.map((file) => file.kdbxFile).toList();
        final withVaults = showVaults || vaults.length > 1;

        Widget entriesTile(IconData icon, String name, Place place) =>
            PlaceTile(
              icon: Icon(icon),
              name: name,
              count: place.entries(kdbxFiles).length,
              selected:
                  navigation.section == AppSection.entries &&
                  navigation.place == place,
              onTap: () => _go(navigation, place),
            );

        return ListView(
          shrinkWrap: shrinkWrap,
          primary: false,
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          children: [
            if (!showVaults || vaults.length > 1) ...[
              entriesTile(
                AppIcons.key,
                loc.placeAllEntries,
                const AllEntries(),
              ),
            ],
            // The sheet of a phone is short, and the list there starts with
            // the favorites.
            if (!showVaults ||
                const Favorites().entries(kdbxFiles).isNotEmpty) ...[
              entriesTile(
                AppIcons.favorite,
                loc.placeFavorites,
                const Favorites(),
              ),
            ],
            _heading(context, vaults, withVaults: withVaults),
            for (final vault in vaults) ...[
              if (withVaults) ...[
                _vaultTile(
                  context,
                  navigation,
                  vault,
                  single: vaults.length == 1,
                ),
              ],
              ..._groupTiles(
                context,
                navigation,
                vault,
                vault.kdbxFile.body.rootGroup,
                withVaults ? 1 : 0,
              ),
              if (!readOnly && !_showsTrash(navigation, vault)) ...[
                _historyTile(
                  context,
                  navigation,
                  vault.fileSource,
                  withVaults ? 1 : 0,
                ),
              ],
            ],
            if (!readOnly &&
                vaults.every(
                  (vault) => _groupsIn(navigation, vault).isEmpty,
                )) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Text(
                  loc.groupsHint,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (showVaults) ...[
              const Divider(height: 24),
              PlaceTile(
                icon: const Icon(AppIcons.openFile),
                name: loc.menuItemOpenAnotherFile,
                onTap: () => openAnotherVault(context, onLeave: onLeave),
              ),
            ],
          ],
        );
      },
    );
  }

  void _go(AppNavigation navigation, Place place) {
    onLeave?.call();
    navigation.go(place);
  }

  /// Closes the sheet first. The navigator below it stays usable.
  void _leave(BuildContext context, void Function(NavigatorState) open) {
    final navigator = Navigator.of(context, rootNavigator: true);
    onLeave?.call();
    open(navigator);
  }

  Widget _heading(
    BuildContext context,
    List<KdbxOpenedFile> vaults, {
    required bool withVaults,
  }) {
    final loc = AppLocalizations.of(context);
    final root = vaults.length == 1
        ? vaults.single.kdbxFile.body.rootGroup
        : null;
    PlacesHeading heading({bool isTarget = false}) => PlacesHeading(
      title: withVaults ? loc.placesVaultsAndGroups : loc.groupListAppBarTitle,
      isTarget: isTarget,
      actions: [
        // With several vaults, the menu of each of them has this.
        if (!readOnly && root != null) ...[
          IconButton(
            icon: const Icon(AppIcons.newFolder, size: 20),
            tooltip: loc.placesNewGroup,
            onPressed: () => _act(context, (actions) => actions.newGroup(root)),
          ),
        ],
      ],
    );
    return readOnly || root == null
        ? heading()
        : TreeDropTarget(
            group: root,
            builder: (context, isTarget) => heading(isTarget: isTarget),
          );
  }

  /// Closes the sheet first, if this is in one.
  void _act(BuildContext context, void Function(GroupActions) act) {
    final actions = GroupActions.of(context);
    onLeave?.call();
    act(actions);
  }

  Widget _vaultTile(
    BuildContext context,
    AppNavigation navigation,
    KdbxOpenedFile vault, {
    required bool single,
  }) {
    final loc = AppLocalizations.of(context);
    final root = vault.kdbxFile.body.rootGroup;
    // The only vault has the same entries as the whole app.
    final place = single ? const AllEntries() : GroupPlace(root);
    final name = vault.fileSource.displayName;
    final selected =
        navigation.section == AppSection.entries && navigation.place == place;
    PlaceTile tile({bool isTarget = false}) => PlaceTile(
      icon: VaultMark(vault: vault),
      name: name,
      count: place.entries([vault.kdbxFile]).length,
      selected: selected,
      isTarget: isTarget,
      onTap: () => _go(navigation, place),
      showsMenu: showVaults && selected,
      onMenu: readOnly
          ? null
          : (position) => GroupActions.of(
              context,
            ).showGroupMenu(root, position, onLeave: onLeave),
      trailing: readOnly
          ? null
          : IconButton(
              icon: const Icon(AppIcons.info, size: 20),
              tooltip: loc.placesVaultDetails(name),
              onPressed: () => _leave(
                context,
                (navigator) =>
                    openVaultDetails(navigator.context, vault.fileSource),
              ),
            ),
    );
    return readOnly
        ? tile()
        : TreeDropTarget(
            group: root,
            builder: (context, isTarget) => tile(isTarget: isTarget),
          );
  }

  /// An empty trash says nothing, unless somebody is in it.
  static Iterable<KdbxGroup> _shownIn(
    AppNavigation navigation,
    KdbxGroup parent,
  ) => sortedGroups(parent).where(
    (group) =>
        group != group.file.recycleBin ||
        group.entries.isNotEmpty ||
        group.groups.isNotEmpty ||
        navigation.place == GroupPlace(group),
  );

  static bool _showsTrash(AppNavigation navigation, KdbxOpenedFile vault) =>
      _shownIn(
        navigation,
        vault.kdbxFile.body.rootGroup,
      ).contains(vault.kdbxFile.recycleBin);

  Widget _historyTile(
    BuildContext context,
    AppNavigation navigation,
    FileSource vault,
    int level,
  ) {
    return PlaceTile(
      key: ValueKey((AppSection.history, vault)),
      icon: const Icon(AppIcons.history),
      name: AppLocalizations.of(context).historyTitle,
      level: level,
      selected:
          navigation.section == AppSection.history &&
          navigation.historyVault == vault,
      onTap: () {
        onLeave?.call();
        navigation.showHistory(vault);
      },
      // Has nothing to expand, but starts where the groups do.
      onExpand: () {},
    );
  }

  static Iterable<KdbxGroup> _groupsIn(
    AppNavigation navigation,
    KdbxOpenedFile vault,
  ) => _shownIn(
    navigation,
    vault.kdbxFile.body.rootGroup,
  ).where((group) => group != vault.kdbxFile.recycleBin);

  Iterable<Widget> _groupTiles(
    BuildContext context,
    AppNavigation navigation,
    KdbxOpenedFile vault,
    KdbxGroup parent,
    int level,
  ) sync* {
    for (final group in _shownIn(navigation, parent)) {
      // The trash is the last one.
      if (group == group.file.recycleBin &&
          group.parent == group.file.body.rootGroup &&
          !readOnly) {
        yield _historyTile(context, navigation, vault.fileSource, level);
      }
      yield KeyedSubtree(
        key: ValueKey(group.uuid.uuid),
        child: _groupTile(context, navigation, group, level),
      );
      if (navigation.isExpanded(group)) {
        yield* _groupTiles(context, navigation, vault, group, level + 1);
      }
    }
  }

  Widget _groupTile(
    BuildContext context,
    AppNavigation navigation,
    KdbxGroup group,
    int level,
  ) {
    final loc = AppLocalizations.of(context);
    final place = GroupPlace(group);
    final name = groupName(loc, group);
    final expanded = navigation.isExpanded(group);
    final hasGroups = group.groups.isNotEmpty;
    final selected =
        navigation.section == AppSection.entries && navigation.place == place;
    // The sheet has no text field for the name.
    final isRenaming = !showVaults && navigation.renaming == group;
    PlaceTile tile({bool isTarget = false}) => PlaceTile(
      icon: GroupIcon(group: group),
      name: name,
      nameField: isRenaming ? _RenameField(group: group) : null,
      level: level,
      count: group.getAllEntries().length,
      selected: selected,
      isTarget: isTarget,
      onTap: () => _go(navigation, place),
      showsMenu: showVaults && selected,
      onMenu: readOnly
          ? null
          : (position) => GroupActions.of(
              context,
            ).showGroupMenu(group, position, onLeave: onLeave),
      expanded: hasGroups ? expanded : null,
      expandTooltip: expanded
          ? loc.placesHideSubgroups(name)
          : loc.placesShowSubgroups(name),
      onExpand: () => navigation.toggleExpanded(group),
    );
    if (readOnly) {
      return tile();
    }
    final canEdit = GroupActions.canEdit(group);
    return Actions(
      actions: {
        RenameGroupIntent: OutsideTextFieldAction<RenameGroupIntent>(
          isPossible: () => canEdit,
          onInvoke: (_) =>
              _act(context, (actions) => actions.startRenaming(group)),
        ),
        TrashIntent: OutsideTextFieldAction<TrashIntent>(
          isPossible: () => canEdit,
          onInvoke: (_) => _act(context, (actions) => actions.trash([group])),
        ),
      },
      child: CallbackShortcuts(
        bindings: {
          if (hasGroups && !isRenaming) ...{
            SingleActivator(
              expanded == (Directionality.of(context) == TextDirection.ltr)
                  ? LogicalKeyboardKey.arrowLeft
                  : LogicalKeyboardKey.arrowRight,
            ): () =>
                navigation.toggleExpanded(group),
          },
        },
        child: TreeDraggable(
          objects: [
            // A mouse selects text in the field.
            if (!isRenaming && group != group.file.recycleBin) ...[group],
          ],
          onTap: () => _go(navigation, place),
          child: TreeDropTarget(
            group: group,
            onLinger: hasGroups && !expanded
                ? () => navigation.toggleExpanded(group)
                : null,
            builder: (context, isTarget) => tile(isTarget: isTarget),
          ),
        ),
      ),
    );
  }
}

/// Changes the name of [group] in the tree. Leaving it keeps what was typed.
class _RenameField extends StatefulWidget {
  const _RenameField({required this.group});

  final KdbxGroup group;

  @override
  State<_RenameField> createState() => _RenameFieldState();
}

class _RenameFieldState extends State<_RenameField> {
  late final _name = TextEditingController(
    text: widget.group.name.get(),
  );
  final _focusNode = FocusNode();
  late final AppNavigation _navigation = context.read<AppNavigation>();
  bool _isDone = false;

  @override
  void initState() {
    super.initState();
    _navigation.renameFieldAppeared();
    _name.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _name.text.length,
    );
    // The menu which leads here gives the focus back first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode
          ..requestFocus()
          ..addListener(_focusChanged);
      }
    });
  }

  @override
  void dispose() {
    if (!_isDone) {
      // A smaller window has no tree.
      _navigation.renameFieldDisappeared(widget.group);
    }
    _focusNode.dispose();
    _name.dispose();
    super.dispose();
  }

  void _focusChanged() {
    // Another window in front doesn't end this.
    if (!_focusNode.hasFocus &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.inactive) {
      _finish(keep: true);
    }
  }

  void _finish({required bool keep}) {
    if (_isDone || !mounted) {
      return;
    }
    _isDone = true;
    if (_focusNode.hasFocus) {
      // The shortcuts need it to be somewhere in the app.
      _focusNode.unfocus(
        disposition: UnfocusDisposition.previouslyFocusedChild,
      );
    }
    final name = _name.text;
    _navigation.stopRenaming();
    if (keep) {
      GroupActions.of(context).rename(widget.group, name);
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          _finish(keep: false),
    },
    child: TextField(
      controller: _name,
      focusNode: _focusNode,
      style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 15),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: Theme.of(context).colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onEditingComplete: () => _finish(keep: true),
    ),
  );
}

/// The title of a list which opens the other places to go to.
class PlaceTitle extends StatelessWidget {
  const PlaceTitle({
    super.key,
    required this.title,
    required this.tooltip,
    required this.onTap,
  });

  final Widget title;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: title),
            const SizedBox(width: 4),
            Icon(
              AppIcons.expandMore,
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
        ),
      ),
    ),
  );
}

class PlacesHeading extends StatelessWidget {
  const PlacesHeading({
    super.key,
    required this.title,
    this.actions = const [],
    this.isTarget = false,
  });

  final String title;
  final List<Widget> actions;

  /// Whether something which is dragged would go here.
  final bool isTarget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsetsDirectional.only(start: 12),
      foregroundDecoration: isTarget ? _targetDecoration(theme) : null,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const SizedBox(height: 48),
          ...actions,
        ],
      ),
    );
  }
}

BoxDecoration _targetDecoration(ThemeData theme) => BoxDecoration(
  borderRadius: BorderRadius.circular(10),
  border: Border.all(color: theme.colorScheme.primary, width: 2),
);

/// The color which somebody gave to a vault.
class VaultMark extends StatelessWidget {
  const VaultMark({super.key, required this.vault});

  final KdbxOpenedFile vault;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 24,
    height: 24,
    child: Center(
      child: Container(
        width: 10,
        height: 24,
        decoration: BoxDecoration(
          color:
              vault.openedFile.color ?? Theme.of(context).colorScheme.primary,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    ),
  );
}

class GroupIcon extends StatelessWidget {
  const GroupIcon({super.key, required this.group});

  final KdbxGroup group;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    if (group.file.recycleBin == group) {
      return const Icon(AppIcons.delete);
    }
    return group.customIcon?.let(
          (icon) => Image.memory(
            icon.data,
            width: 24,
            height: 24,
            fit: BoxFit.contain,
          ),
        ) ??
        group.icon.get()?.let(
          (icon) =>
              PredefinedIcons.iconFor(icon).widget(color: color, size: 24),
        ) ??
        const Icon(AppIcons.folder);
  }
}

/// A row of the main navigation or of the tree in it.
class PlaceTile extends StatefulWidget {
  const PlaceTile({
    super.key,
    required this.icon,
    required this.name,
    this.count,
    this.level = 0,
    this.selected = false,
    required this.onTap,
    this.onMenu,
    this.showsMenu = false,
    this.isAction = false,
    this.expanded,
    this.expandTooltip,
    this.onExpand,
    this.trailing,
    this.detail,
    this.nameField,
    this.isTarget = false,
  });

  final Widget icon;
  final String name;

  /// A second line, in small letters.
  final String? detail;

  /// Takes the place of the name while somebody changes it.
  final Widget? nameField;

  /// Whether something which is dragged would go here.
  final bool isTarget;
  final int? count;
  final int level;
  final bool selected;

  /// Null if this can't be chosen.
  final VoidCallback? onTap;

  /// Opens the menu at a position, for a long press, a right click or the
  /// button which the mouse makes visible.
  final ValueChanged<Offset>? onMenu;

  /// Whether the button of the menu is there without a mouse.
  final bool showsMenu;

  /// Whether this does something, instead of leading somewhere.
  final bool isAction;

  /// Whether what is in a group is visible. Null if there is nothing.
  final bool? expanded;
  final String? expandTooltip;
  final VoidCallback? onExpand;
  final Widget? trailing;

  /// Deeper groups don't move further to the side, so their name has room.
  static const _maxLevel = 6;

  @override
  State<PlaceTile> createState() => _PlaceTileState();
}

class _PlaceTileState extends State<PlaceTile> {
  bool _isHovered = false;
  bool _hasFocus = false;

  @override
  Widget build(BuildContext context) {
    final PlaceTile(
      :icon,
      :name,
      :detail,
      :nameField,
      :level,
      :selected,
      :onMenu,
      :expanded,
      :onExpand,
      :trailing,
    ) = widget;
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    final colors = theme.colorScheme;
    final color = selected
        ? colors.onPrimaryContainer
        : widget.isAction
        ? colors.primary
        : widget.onTap == null
        ? colors.onSurfaceVariant
        : colors.onSurface;
    final pointsHere = onMenu != null && (_isHovered || _hasFocus);
    // The mouse needs its button where the number is.
    final count = pointsHere ? null : widget.count;
    final row = Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: nameField == null ? widget.onTap : null,
          onHover: (isHovered) => setState(() => _isHovered = isHovered),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                SizedBox(width: 16.0 * level.clamp(0, PlaceTile._maxLevel)),
                if (expanded != null) ...[
                  NotDraggable(
                    child: SizedBox.square(
                      dimension: 48,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          expanded
                              ? AppIcons.expandMore
                              : AppIcons.chevronRight,
                          size: 20,
                          color: color,
                        ),
                        tooltip: widget.expandTooltip,
                        onPressed: onExpand,
                      ),
                    ),
                  ),
                ] else ...[
                  // Aligns the groups with those which have an arrow.
                  SizedBox(width: onExpand == null ? 12 : 48),
                ],
                IconTheme.merge(
                  data: IconThemeData(
                    size: 24,
                    color: selected ? color : colors.onSurfaceVariant,
                  ),
                  child: icon,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child:
                      nameField ??
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontSize: 15,
                              color: color,
                              fontWeight: selected || widget.isAction
                                  ? FontWeight.w600
                                  : null,
                            ),
                          ),
                          if (detail != null) ...[
                            Text(
                              detail,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: selected
                                    ? color
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                ),
                if (count != null) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      count.toString(),
                      semanticsLabel: loc.placeEntryCount(count),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: selected ? color : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
                if (onMenu != null &&
                    nameField == null &&
                    (widget.showsMenu || pointsHere)) ...[
                  NotDraggable(
                    child: Builder(
                      builder: (context) => IconButton(
                        icon: Icon(AppIcons.more, size: 20, color: color),
                        tooltip: loc.groupMenu(name),
                        onPressed: () => onMenu(menuPositionOf(context)),
                      ),
                    ),
                  ),
                ],
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (hasFocus) => setState(() => _hasFocus = hasFocus),
      child: LongPressMenu(
        onMenu: nameField == null ? onMenu : null,
        child: widget.isTarget
            ? DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: _targetDecoration(theme),
                child: row,
              )
            : row,
      ),
    );
  }
}
