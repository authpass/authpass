import 'dart:math' as math;

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/mail_places.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/mail/new_address_dialog.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void _addEntry(BuildContext context) =>
    Actions.maybeInvoke(context, const NewEntryIntent());

/// The main navigation of a phone, below everything else.
class BottomNavigation extends StatelessWidget {
  const BottomNavigation({super.key});

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<AppNavigation>();
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final destinations = [
      (
        section: AppSection.entries,
        icon: const Icon(AppIcons.key) as Widget,
        label: loc.navEntries,
      ),
      if (hasMail(context)) ...[
        (
          section: AppSection.mail,
          icon: const CloudBadge(child: Icon(AppIcons.email)),
          label: loc.navMail,
        ),
      ],
      (
        section: AppSection.generator,
        icon: const Icon(AppIcons.generate),
        label: loc.navGenerator,
      ),
      (
        section: AppSection.settings,
        icon: const Icon(AppIcons.settings),
        label: loc.navSettings,
      ),
    ];
    final selected = destinations.indexWhere(
      (destination) => destination.section == navigation.section,
    );
    return NavigationBar(
      height: 72,
      backgroundColor: colors.surfaceContainer,
      indicatorColor: colors.primaryContainer,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      // The mail leaves together with its tab, but only after this.
      selectedIndex: math.max(selected, 0),
      onDestinationSelected: (index) {
        final section = destinations[index].section;
        if (section == AppSection.entries) {
          navigation.showEntries();
          return;
        }
        if (section == AppSection.settings && navigation.section == section) {
          navigation.showSettingsPage(null);
        }
        if (section == AppSection.mail && navigation.section == section) {
          navigation.showMail();
        }
        navigation.showSection(section);
      },
      destinations: [
        for (final destination in destinations) ...[
          NavigationDestination(
            icon: destination.icon,
            label: destination.label,
          ),
        ],
      ],
    );
  }
}

/// Keeps [child] out of the system's bars, except beside the content.
class _StartSafeArea extends StatelessWidget {
  const _StartSafeArea({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final leftToRight = Directionality.of(context) == TextDirection.ltr;
    return SafeArea(left: leftToRight, right: !leftToRight, child: child);
  }
}

/// The main navigation beside the list, where the groups have no room.
class NavigationSideRail extends StatelessWidget {
  const NavigationSideRail({super.key});

  static const width = 88.0;

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<AppNavigation>();
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final section = navigation.section;
    final place = navigation.place;
    final inEntries = section == AppSection.entries;
    return Material(
      color: colors.surfaceContainer,
      child: _StartSafeArea(
        child: SizedBox(
          width: width,
          child: CustomScrollView(
            primary: false,
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    FloatingActionButton(
                      heroTag: null,
                      elevation: 0,
                      highlightElevation: 0,
                      hoverElevation: 0,
                      focusElevation: 0,
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                      tooltip: loc.newEntryAction,
                      onPressed: () => _addEntry(context),
                      child: const Icon(AppIcons.add),
                    ),
                    const SizedBox(height: 12),
                    _RailButton(
                      icon: AppIcons.key,
                      label: loc.navEntries,
                      selected: inEntries && place is AllEntries,
                      onTap: () => navigation.go(const AllEntries()),
                    ),
                    _RailButton(
                      icon: AppIcons.favorite,
                      label: loc.placeFavorites,
                      selected: inEntries && place is Favorites,
                      onTap: () => navigation.go(const Favorites()),
                    ),
                    _RailButton(
                      icon: AppIcons.folder,
                      label: loc.groupListAppBarTitle,
                      selected: inEntries && place is GroupPlace,
                      onTap: () => showPlaces(context),
                    ),
                    if (hasMail(context)) ...[
                      _RailButton(
                        icon: AppIcons.email,
                        label: loc.navMail,
                        selected: section == AppSection.mail,
                        badge: true,
                        onTap: () => navigation.showSection(AppSection.mail),
                      ),
                    ],
                    const Spacer(),
                    _RailButton(
                      icon: AppIcons.generate,
                      label: loc.navGenerator,
                      selected: section == AppSection.generator,
                      onTap: () => navigation.showSection(AppSection.generator),
                    ),
                    _RailButton(
                      icon: AppIcons.settings,
                      label: loc.navSettings,
                      selected: section == AppSection.settings,
                      onTap: () => navigation.showSection(AppSection.settings),
                    ),
                    _RailButton(
                      icon: AppIcons.lock,
                      label: loc.lockAction,
                      selected: false,
                      onTap: () => lockVaults(context),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.icon,
    required this.label,
    required this.selected,
    this.badge = false,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = selected ? colors.onPrimaryContainer : colors.onSurface;
    final icon = Icon(this.icon, color: color);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: selected ? colors.primaryContainer : null,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SizedBox(
                  width: 56,
                  height: 32,
                  child: Center(child: badge ? CloudBadge(child: icon) : icon),
                ),
              ),
              const SizedBox(height: 4),
              // The bar can't get wider, so a long word gets smaller.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: selected ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The main navigation of a wide window, with all vaults and groups.
class NavigationSidePanel extends StatelessWidget {
  const NavigationSidePanel({super.key});

  static const width = 272.0;

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<AppNavigation>();
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final cloudSignIn = cloudSignInAction(context);
    final inMail = navigation.section == AppSection.mail && hasMail(context);
    return Material(
      color: colors.surfaceContainer,
      child: _StartSafeArea(
        child: SizedBox(
          width: width,
          child: _ScrollIfLow(
            minHeight:
                240 +
                MediaQuery.textScalerOf(context).scale(160) +
                // One more row, which leads back to the entries.
                (inMail ? 48 + MediaQuery.textScalerOf(context).scale(32) : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _PanelHeader(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(AppIcons.add),
                    label: Text(
                      inMail ? loc.mailNewAddress : loc.newEntryAction,
                    ),
                    onPressed: () =>
                        inMail ? showNewAddress(context) : _addEntry(context),
                  ),
                ),
                Expanded(
                  child: inMail ? const MailPlacesList() : const PlacesList(),
                ),
                const Divider(height: 1, indent: 12, endIndent: 12),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      // Their groups are not above this meanwhile.
                      if (inMail) ...[
                        PlaceTile(
                          icon: const Icon(AppIcons.key),
                          name: loc.navEntries,
                          onTap: navigation.showEntries,
                        ),
                      ],
                      if (hasMail(context)) ...[
                        PlaceTile(
                          icon: const CloudBadge(child: Icon(AppIcons.email)),
                          name: loc.navMail,
                          selected: navigation.section == AppSection.mail,
                          onTap: () => navigation.showSection(AppSection.mail),
                        ),
                      ],
                      if (cloudSignIn != null) ...[
                        PlaceTile(
                          icon: Icon(cloudSignIn.icon),
                          name: cloudSignIn.title,
                          onTap: cloudSignIn.onSelected,
                        ),
                      ],
                      PlaceTile(
                        icon: const Icon(AppIcons.generate),
                        name: loc.navGenerator,
                        selected: navigation.section == AppSection.generator,
                        onTap: () =>
                            navigation.showSection(AppSection.generator),
                      ),
                      PlaceTile(
                        icon: const Icon(AppIcons.settings),
                        name: loc.navSettings,
                        selected: navigation.section == AppSection.settings,
                        onTap: () =>
                            navigation.showSection(AppSection.settings),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Gives [child] all of the height, but at least [minHeight]. It scrolls if
/// there is less, for example with very large text.
class _ScrollIfLow extends StatelessWidget {
  const _ScrollIfLow({required this.minHeight, required this.child});

  final double minHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      primary: false,
      child: SizedBox(
        height: math.max(minHeight, constraints.maxHeight),
        child: child,
      ),
    ),
  );
}

/// Says which vault is open, and leads to its details and to others.
class _PanelHeader extends StatelessWidget {
  const _PanelHeader();

  @override
  Widget build(BuildContext context) {
    final vaults = context.watch<OpenedKdbxFiles>().values.toList();
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final single = vaults.length == 1 ? vaults.single : null;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 8, 12),
      child: Row(
        children: [
          Expanded(
            child: PopupMenuButton<VoidCallback>(
              tooltip: loc.placesVaults,
              position: PopupMenuPosition.under,
              borderRadius: BorderRadius.circular(10),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                for (final vault in vaults) ...[
                  PopupMenuItem(
                    value: () => openVaultDetails(context, vault.fileSource),
                    child: ListTile(
                      leading: VaultMark(vault: vault),
                      title: Text(
                        loc.placesVaultDetails(vault.fileSource.displayName),
                      ),
                    ),
                  ),
                ],
                PopupMenuItem(
                  value: () => openAnotherVault(context),
                  child: ListTile(
                    leading: const Icon(AppIcons.openFile),
                    title: Text(loc.menuItemOpenAnotherFile),
                  ),
                ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 8,
                ),
                child: Row(
                  children: [
                    if (single != null) ...[
                      VaultMark(vault: single),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        single?.fileSource.displayName ?? loc.placesVaults,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(AppIcons.expandMore, size: 20),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(AppIcons.lock),
            tooltip: loc.lockFiles,
            onPressed: () => lockVaults(context),
          ),
        ],
      ),
    );
  }
}
