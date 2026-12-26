import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/group_list.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/predefined_icons.dart';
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
            PlacesHeading(
              title: withVaults ? loc.placesVaults : loc.groupListAppBarTitle,
              actions: [
                if (!readOnly) ...[
                  // With several vaults, the menu of each of them has this.
                  if (vaults.length == 1) ...[
                    IconButton(
                      icon: const Icon(AppIcons.newFolder, size: 20),
                      tooltip: loc.placesNewGroup,
                      onPressed: () => createGroup(
                        context,
                        vaults.single.kdbxFile.body.rootGroup,
                      ),
                    ),
                  ],
                  IconButton(
                    icon: const Icon(AppIcons.edit, size: 20),
                    tooltip: loc.manageGroups,
                    onPressed: () => _leave(
                      context,
                      (navigator) => navigator.push(
                        GroupListFlat.route(
                          {},
                          groupListMode: GroupListMode.manage,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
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
                vault.kdbxFile.body.rootGroup,
                withVaults ? 1 : 0,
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

  Widget _vaultTile(
    BuildContext context,
    AppNavigation navigation,
    KdbxOpenedFile vault, {
    required bool single,
  }) {
    final loc = AppLocalizations.of(context);
    // The only vault has the same entries as the whole app.
    final place = single
        ? const AllEntries()
        : GroupPlace(vault.kdbxFile.body.rootGroup);
    final name = vault.fileSource.displayName;
    return PlaceTile(
      icon: VaultMark(vault: vault),
      name: name,
      count: place.entries([vault.kdbxFile]).length,
      selected:
          navigation.section == AppSection.entries && navigation.place == place,
      onTap: () => _go(navigation, place),
      onMenu: readOnly
          ? null
          : () => showGroupActions(
              context,
              vault.kdbxFile.body.rootGroup,
              onDeleted: onLeave,
            ),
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
  }

  Iterable<Widget> _groupTiles(
    BuildContext context,
    AppNavigation navigation,
    KdbxGroup parent,
    int level,
  ) sync* {
    final loc = AppLocalizations.of(context);
    for (final group in sortedGroups(parent)) {
      final place = GroupPlace(group);
      final name = groupName(loc, group);
      final expanded = navigation.isExpanded(group);
      yield PlaceTile(
        key: ValueKey(group.uuid.uuid),
        icon: GroupIcon(group: group),
        name: name,
        level: level,
        count: group.getAllEntries().length,
        selected:
            navigation.section == AppSection.entries &&
            navigation.place == place,
        onTap: () => _go(navigation, place),
        onMenu: readOnly
            ? null
            : () => showGroupActions(context, group, onDeleted: onLeave),
        expanded: group.groups.isEmpty ? null : expanded,
        expandTooltip: expanded
            ? loc.placesHideSubgroups(name)
            : loc.placesShowSubgroups(name),
        onExpand: () => navigation.toggleExpanded(group),
      );
      if (expanded) {
        yield* _groupTiles(context, navigation, group, level + 1);
      }
    }
  }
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
  });

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 12, top: 8),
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
class PlaceTile extends StatelessWidget {
  const PlaceTile({
    super.key,
    required this.icon,
    required this.name,
    this.count,
    this.level = 0,
    this.selected = false,
    required this.onTap,
    this.onMenu,
    this.expanded,
    this.expandTooltip,
    this.onExpand,
    this.trailing,
  });

  final Widget icon;
  final String name;
  final int? count;
  final int level;
  final bool selected;
  final VoidCallback onTap;

  /// For a long press or a right click.
  final VoidCallback? onMenu;

  /// Whether what is in a group is visible. Null if there is nothing.
  final bool? expanded;
  final String? expandTooltip;
  final VoidCallback? onExpand;
  final Widget? trailing;

  /// Deeper groups don't move further to the side, so their name has room.
  static const _maxLevel = 6;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    final colors = theme.colorScheme;
    final color = selected ? colors.onPrimaryContainer : colors.onSurface;
    final count = this.count;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onMenu,
          onSecondaryTap: onMenu,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                SizedBox(width: 16.0 * level.clamp(0, _maxLevel)),
                if (expanded case final expanded?) ...[
                  SizedBox.square(
                    dimension: 48,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        expanded ? AppIcons.expandMore : AppIcons.chevronRight,
                        size: 20,
                        color: color,
                      ),
                      tooltip: expandTooltip,
                      onPressed: onExpand,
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
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      color: color,
                      fontWeight: selected ? FontWeight.w600 : null,
                    ),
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
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
