import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_in_use.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/screens/settings/appearance_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_account_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_address_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_attachments_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_delete_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_devices_settings.dart';
import 'package:authpass/ui/screens/settings/help_settings.dart';
import 'package:authpass/ui/screens/settings/search_settings.dart';
import 'package:authpass/ui/screens/settings/security_settings.dart';
import 'package:authpass/ui/screens/settings/setup_settings.dart';
import 'package:authpass/ui/screens/settings/storage_account_settings.dart';
import 'package:authpass/ui/screens/settings/storage_accounts_settings.dart';
import 'package:authpass/ui/screens/settings/vault_settings.dart';
import 'package:authpass/ui/screens/settings/windows_passkey_settings.dart';
import 'package:authpass/ui/widgets/android_autofill_settings.dart';
import 'package:authpass/ui/widgets/authpass_scrollbar.dart';
import 'package:authpass/ui/widgets/cloud_address.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/utils/back_step.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:collection/collection.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The settings: an overview which leads to a few pages. Both are side by side
/// where there is room.
class PreferencesScreen extends HookWidget {
  const PreferencesScreen({super.key, this.navigation, this.initialPage});

  /// Remembers the open page, if this is a section of the main navigation.
  final AppNavigation? navigation;

  /// What to show first otherwise. Back then doesn't lead to the overview.
  final SettingsPage? initialPage;

  static Route<void> route({SettingsPage? page}) => MaterialPageRoute(
    settings: const RouteSettings(name: '/preferences'),
    builder: (context) => PreferencesScreen(initialPage: page),
  );

  /// The page which Android asked for, while AuthPass may still be opening its
  /// vaults.
  static Route<void>? fromSystem;

  static const _overviewWidth = 280.0;

  /// From here a page has as much room beside the overview as on a phone.
  static const _besideOverview = 640.0;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final navigation = useListenable(this.navigation);
    final ownPage = useState(initialPage);
    final page = navigation == null ? ownPage.value : navigation.settingsPage;
    final ownBeforeAttachments = useRef(SettingsPage.vaults);
    final beforeAttachments =
        navigation?.beforeAttachments ?? ownBeforeAttachments.value;

    final ownVault = useState<FileSource?>(null);
    final chosenVault = navigation == null
        ? ownVault.value
        : navigation.settingsVault;
    final opened = context.watch<OpenedKdbxFiles>().values;
    final lastShown = useRef<({FileSource chosen, KdbxFile file})?>(null);
    // Saving it somewhere else gives it another source before anybody says so.
    final shownFile = lastShown.value?.chosen == chosenVault
        ? lastShown.value?.file
        : null;
    // Null if it was closed meanwhile.
    final openedVault = chosenVault == null
        ? null
        : opened.firstWhereOrNull(
                (vault) => identical(vault.kdbxFile, shownFile),
              ) ??
              opened.firstWhereOrNull(
                (vault) => vault.fileSource == chosenVault,
              );
    lastShown.value = chosenVault == null || openedVault == null
        ? null
        : (chosen: chosenVault, file: openedVault.kdbxFile);
    final vault = openedVault?.fileSource;

    void show(SettingsPage? page) {
      if (navigation == null) {
        if (page == SettingsPage.cloudAttachments) {
          ownBeforeAttachments.value = SettingsPage.backFromAttachments(
            ownPage.value,
          );
        }
        ownVault.value = null;
        ownPage.value = page;
      } else {
        navigation.showSettingsPage(page);
      }
    }

    final ownAccount = useState<String?>(null);
    void showAccount(String id) {
      if (navigation == null) {
        ownAccount.value = id;
        show(SettingsPage.storageAccount);
      } else {
        navigation.showStorageAccount(id);
      }
    }

    final account = navigation == null
        ? ownAccount.value
        : navigation.storageAccount;

    void showVault(FileSource vault) {
      context.read<Analytics>().events.trackActionPressed(
        action: 'manageFile',
      );
      if (navigation == null) {
        ownVault.value = vault;
      } else {
        navigation.showVault(vault);
      }
    }

    final mainNavigation = navigation ?? AppNavigation.current;
    void leaveForMainScreen() {
      if (navigation == null) {
        // It is below. Pop would only undo the last step in here.
        Navigator.of(context).removeRoute(ModalRoute.of(context)!);
      }
    }

    final showMail = mainNavigation == null
        ? null
        : () {
            leaveForMainScreen();
            mainNavigation.showMail();
          };
    final showEntry = mainNavigation == null
        ? null
        : (KdbxEntry entry) {
            leaveForMainScreen();
            mainNavigation.showEntry(entry);
          };

    final vaultScreen = vault == null
        ? null
        : ManageFileScreen(
            key: ObjectKey(openedVault!.kdbxFile),
            fileSource: vault,
            navigation: navigation,
            onLeave: navigation == null
                ? () => ownVault.value = null
                : navigation.leaveVault,
          );

    // It changes once AuthPass knows whose account it is.
    final storages = context.watch<CloudStorageBloc>();
    String title(SettingsPage page) =>
        page == SettingsPage.storageAccount && account != null
        ? storages.storageOfVault(account).nameOnScreen
        : _title(loc, page);
    Widget content(SettingsPage page) => _page(
      page,
      account: account,
      showVault: showVault,
      showMail: showMail,
      showEntry: showEntry,
      showAccount: showAccount,
      show: show,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= _besideOverview;
        // The page which another one belongs to. Back leads there.
        final parent = switch (page) {
          SettingsPage.cloudAttachments => beforeAttachments,
          SettingsPage.storageAccount => SettingsPage.storageAccounts,
          SettingsPage.cloudDevices ||
          SettingsPage.cloudAddress ||
          SettingsPage.cloudDelete => SettingsPage.cloudAccount,
          _ => null,
        };
        final toParent = parent != null && vault == null;
        final toOverview =
            !wide &&
            page != null &&
            page != initialPage &&
            vault == null &&
            !toParent;
        void showParent() => show(parent);
        final Widget child;
        if (wide) {
          final shown = page ?? SettingsPage.security;
          final leftToRight = Directionality.of(context) == TextDirection.ltr;
          child = Scaffold(
            // One around both, or else each of them would show a message.
            body: Row(
              children: [
                SizedBox(
                  width: _overviewWidth,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeRight: leftToRight,
                    removeLeft: !leftToRight,
                    child: _Pane(
                      title: loc.preferenceTitle,
                      child: _Overview(
                        selected: parent ?? shown,
                        onSelected: show,
                        showSetup: navigation != null,
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeLeft: leftToRight,
                    removeRight: !leftToRight,
                    child:
                        vaultScreen ??
                        _Pane(
                          // Every page starts at the top.
                          key: ValueKey(shown),
                          title: title(shown),
                          canLeave: false,
                          onBack: toParent ? showParent : null,
                          child: content(shown),
                        ),
                  ),
                ),
              ],
            ),
          );
        } else if (vaultScreen != null) {
          child = vaultScreen;
        } else if (page == null) {
          child = _Pane(
            title: loc.preferenceTitle,
            child: _Overview(
              onSelected: show,
              showSetup: navigation != null,
            ),
          );
        } else {
          child = _Pane(
            key: ValueKey(page),
            title: title(page),
            onBack: toParent
                ? showParent
                : toOverview
                ? () => show(null)
                : null,
            child: content(page),
          );
        }
        return BackStep(
          enabled: toOverview || toParent,
          onBack: toParent ? showParent : () => show(null),
          child: child,
        );
      },
    );
  }

  static String _title(AppLocalizations loc, SettingsPage page) =>
      switch (page) {
        SettingsPage.cloudAccount => AppConstants.authPassCloud,
        SettingsPage.setup => loc.setupPageTitle,
        SettingsPage.security => loc.settingsSecurity,
        SettingsPage.autofill => loc.autofillPageTitle,
        SettingsPage.appearance => loc.settingsAppearance,
        SettingsPage.search => loc.settingsSearch,
        SettingsPage.vaults => loc.placesVaults,
        SettingsPage.storageAccounts ||
        SettingsPage.storageAccount => loc.storageAccountsTitle,
        SettingsPage.cloudAttachments => loc.cloudAttachmentsPageTitle,
        SettingsPage.cloudDevices => loc.cloudDevicesTitle,
        SettingsPage.cloudAddress => loc.cloudAddressTitle,
        SettingsPage.cloudDelete => loc.cloudAccountDelete,
        SettingsPage.help => loc.settingsHelp,
      };

  static Widget _page(
    SettingsPage page, {
    required String? account,
    required ValueChanged<FileSource> showVault,
    required VoidCallback? showMail,
    required ValueChanged<KdbxEntry>? showEntry,
    required ValueChanged<String> showAccount,
    required ValueChanged<SettingsPage> show,
  }) => switch (page) {
    SettingsPage.cloudAccount => CloudAccountSettings(
      onVaultSelected: showVault,
      onAttachments: () => show(SettingsPage.cloudAttachments),
      onDevices: () => show(SettingsPage.cloudDevices),
      onAddress: () => show(SettingsPage.cloudAddress),
      onDelete: () => show(SettingsPage.cloudDelete),
      onMail: showMail,
    ),
    SettingsPage.setup => const SetupSettings(),
    SettingsPage.security => const SecuritySettings(),
    SettingsPage.autofill => const AndroidAutofillSettings(),
    SettingsPage.appearance => const AppearanceSettings(),
    SettingsPage.search => const SearchSettings(),
    SettingsPage.vaults => VaultSettings(
      onVaultSelected: showVault,
      onCloudAttachments: () => show(SettingsPage.cloudAttachments),
    ),
    SettingsPage.storageAccount when account != null => StorageAccountSettings(
      key: ValueKey(account),
      id: account,
      onVaultSelected: showVault,
      onGone: () => show(SettingsPage.storageAccounts),
    ),
    SettingsPage.storageAccounts ||
    SettingsPage.storageAccount => StorageAccountsSettings(
      onAccountSelected: showAccount,
      onCloudAccount: () => show(SettingsPage.cloudAccount),
    ),
    SettingsPage.cloudAttachments => CloudAttachmentsSettings(
      onEntrySelected: showEntry,
    ),
    SettingsPage.cloudDevices => CloudDevicesSettings(
      onSignedOut: () => show(SettingsPage.cloudAccount),
    ),
    SettingsPage.cloudAddress => CloudAddressSettings(
      onDone: () => show(SettingsPage.cloudAccount),
    ),
    SettingsPage.cloudDelete => CloudDeleteSettings(
      onDone: () => show(SettingsPage.cloudAccount),
    ),
    SettingsPage.help => const HelpSettings(),
  };
}

/// The overview or a page, with its title above.
class _Pane extends StatelessWidget {
  const _Pane({
    super.key,
    required this.title,
    this.canLeave = true,
    this.onBack,
    required this.child,
  });

  final String title;

  /// Whether this has a button which leaves the settings, if there is
  /// something to go back to.
  final bool canLeave;

  /// Goes back within the settings instead.
  final VoidCallback? onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: canLeave,
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: Text(title),
    ),
    body: AuthPassScrollbar(
      builder: (context, scrollController) => SingleChildScrollView(
        controller: scrollController,
        padding: const EdgeInsets.only(bottom: 16),
        child: Align(
          // Below the title, however wide the window is.
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: Breakpoints.maxTextWidth,
            ),
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// Leads to all pages of the settings.
class _Overview extends StatelessWidget {
  const _Overview({
    this.selected,
    required this.onSelected,
    required this.showSetup,
  });

  /// The page which is open beside this.
  final SettingsPage? selected;
  final ValueChanged<SettingsPage> onSelected;

  /// Whether to lead to what is left to do. That needs the list of entries.
  final bool showSetup;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final vaults = context
        .watch<OpenedKdbxFiles>()
        .values
        .map((vault) => vault.fileSource.displayName)
        .join(nonNls(', '));

    Widget tile(
      SettingsPage page, {
      required Widget icon,
      required Widget subtitle,
      VoidCallback? onTap,
    }) => ListTile(
      leading: icon,
      title: Text(PreferencesScreen._title(loc, page)),
      subtitle: subtitle,
      trailing: selected == null ? const Icon(AppIcons.chevronRight) : null,
      selected: page == selected,
      onTap: onTap ?? () => onSelected(page),
    );

    final cloud = context.watch<AuthPassCloudBloc>();
    final isSignedIn = cloud.tokenStatus == TokenStatus.confirmed;
    Future<void> signIn(BuildContext context) async {
      final signedIn = await Navigator.of(
        context,
        rootNavigator: true,
      ).push(AuthPassCloudAuthScreen.route());
      if (signedIn == true && context.mounted) {
        onSelected(SettingsPage.cloudAccount);
      }
    }

    return ListTileTheme.merge(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      selectedColor: colors.onPrimaryContainer,
      selectedTileColor: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          children: [
            if (cloud.featureFlags.authpassCloud == true) ...[
              CloudAddressBuilder(
                builder: (context, address) => tile(
                  SettingsPage.cloudAccount,
                  icon: const Icon(AppIcons.cloud),
                  subtitle: Text(
                    !isSignedIn
                        ? loc.cloudAccountSignIn
                        : address ?? loc.cloudAccountSignedIn,
                  ),
                  onTap: isSignedIn ? null : () => signIn(context),
                ),
              ),
            ],
            if (showSetup) ...[
              SetupProgressBuilder(
                builder: (context, vaults) {
                  final left = vaults
                      .map((vault) => vault.tasks.length - vault.done.length)
                      .sum;
                  final kdbxBloc = context.read<KdbxBloc>();
                  if (left == 0 &&
                      selected != SettingsPage.setup &&
                      // The switch for practising stays there.
                      !vaults.any(
                        (vault) => kdbxBloc.openedWithQuickUnlock.contains(
                          vault.vault,
                        ),
                      )) {
                    return const SizedBox.shrink();
                  }
                  return tile(
                    SettingsPage.setup,
                    icon: const Icon(AppIcons.checkCircle),
                    subtitle: Text(loc.setupPageSummary(left)),
                  );
                },
              ),
            ],
            tile(
              SettingsPage.security,
              icon: const Icon(AppIcons.security),
              subtitle: Text(loc.settingsSecuritySummary),
            ),
            // A computer has more to set up, on a page of its own.
            if (AuthPassPlatform.isAndroid ||
                AndroidPopupSession.isLauncher) ...[
              tile(
                SettingsPage.autofill,
                icon: const Icon(AppIcons.autofill),
                subtitle: Text(loc.settingsAutofillSummary),
              ),
            ] else ...[
              const AutofillSettingsTile(),
              const WindowsPasskeysTile(),
            ],
            tile(
              SettingsPage.appearance,
              icon: const Icon(AppIcons.appearance),
              subtitle: Text(loc.settingsAppearanceSummary),
            ),
            tile(
              SettingsPage.search,
              icon: const Icon(AppIcons.search),
              subtitle: Text(loc.settingsSearchSummary),
            ),
            tile(
              SettingsPage.vaults,
              icon: const Icon(AppIcons.file),
              subtitle: Text(
                vaults.isEmpty ? loc.settingsVaultsNoneOpen : vaults,
              ),
            ),
            if (StorageInUse.kindsOf(
              context.read<CloudStorageBloc>(),
            ).isNotEmpty) ...[
              StoragesInUseBuilder(
                builder: (context, accounts) {
                  final toSignIn = accounts
                      ?.where((account) => account.signIn.isNeeded)
                      .length;
                  return tile(
                    SettingsPage.storageAccounts,
                    icon: const Icon(AppIcons.localFile),
                    subtitle: Text(
                      toSignIn == null
                          ? CharConstants.empty
                          : toSignIn > 0
                          ? loc.storageAccountsNeedSignIn(toSignIn)
                          : loc.storageAccountsCount(accounts!.length),
                    ),
                  );
                },
              ),
            ],
            tile(
              SettingsPage.help,
              icon: const Icon(AppIcons.help),
              subtitle: const AppVersion(),
            ),
          ],
        ),
      ),
    );
  }
}
