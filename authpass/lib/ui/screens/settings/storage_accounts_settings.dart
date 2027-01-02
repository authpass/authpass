import 'dart:async';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_in_use.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/link_button.dart';
import 'package:authpass/ui/widgets/offline_copy.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// All accounts of storages which somebody uses on this device. Those which need
/// a sign-in come first.
class StorageAccountsSettings extends StatelessWidget {
  const StorageAccountsSettings({
    super.key,
    required this.onAccountSelected,
    required this.onCloudAccount,
  });

  /// Gets the [CloudStorageProvider.id].
  final ValueChanged<String> onAccountSelected;

  /// Leads to the page about AuthPass Cloud.
  final VoidCallback onCloudAccount;

  @override
  Widget build(BuildContext context) => StoragesInUseBuilder(
    builder: (context, accounts) {
      if (accounts == null) {
        return const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      final loc = AppLocalizations.of(context);
      final hasCloud =
          context.watch<AuthPassCloudBloc>().featureFlags.authpassCloud == true;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (accounts.isEmpty) ...[
            _NoAccounts(onAdd: () => _add(context, accounts)),
          ] else ...[
            for (final (title, shown) in [
              (
                loc.storageAccountsToSignIn,
                accounts.where((account) => account.signIn.isNeeded),
              ),
              (
                loc.storageAccountsSignedIn,
                accounts.where((account) => !account.signIn.isNeeded),
              ),
            ]) ...[
              if (shown.isNotEmpty) ...[
                StorageHeading(title),
                for (final account in shown) ...[
                  _AccountTile(
                    key: ValueKey(account.provider.id),
                    account: account,
                    onTap: () => onAccountSelected(account.provider.id),
                  ),
                ],
              ],
            ],
            if (_toAdd(context, accounts).isNotEmpty) ...[
              const Divider(),
              ListTile(
                leading: const Icon(AppIcons.add),
                title: Text(loc.storageAddAccount),
                subtitle: Text(
                  _hasOthers(context)
                      ? loc.storageAddAccountHint
                      : loc.openVaultWebDav,
                ),
                trailing: const Icon(AppIcons.chevronRight),
                onTap: () => _add(context, accounts),
              ),
            ],
          ],
          if (hasCloud) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: LinkButton(
                onPressed: onCloudAccount,
                child: Text(loc.storageAccountsCloud),
              ),
            ),
          ],
        ],
      );
    },
  );

  List<StoragePlace> _toAdd(
    BuildContext context,
    List<StorageInUse> accounts,
  ) => StoragePlace.toAdd(
    context,
    used: {
      for (final account in accounts) ...{
        account.provider.id,
      },
    },
  );

  /// Lets somebody choose what to add, and sign in there. Its list of files
  /// opens then, so that they can go on with a vault.
  Future<void> _add(BuildContext context, List<StorageInUse> accounts) async {
    final places = _toAdd(context, accounts);
    final place = places.length == 1
        ? places.single
        : await showGroupSheet<StoragePlace>(
            context,
            routeName: '/sheet/addStorageAccount',
            builder: (_) => _PlacesSheet(places: places),
          );
    if (place == null ||
        !context.mounted ||
        !await confirmLeavingEdit(context) ||
        !context.mounted) {
      return;
    }
    await openFromStorage(context, place);
  }
}

/// Whether there is more to add than a server.
bool _hasOthers(BuildContext context) => StorageInUse.kindsOf(
  context.read<CloudStorageBloc>(),
).any((kind) => kind is! WebDavProvider);

/// Shows the files at [place], and unlocks the one which somebody chooses.
Future<void> openFromStorage(BuildContext context, StoragePlace place) async {
  final storages = context.read<CloudStorageBloc>();
  final navigator = Navigator.of(context, rootNavigator: true);
  final chosen = await place.choose(
    navigator.context,
    CloudStorageOpenConfig(),
  );
  // Somebody can have signed in or out there.
  storages.signInChanged();
  if (chosen != null && navigator.mounted) {
    await navigator.push(CredentialsScreen.route(chosen.fileSource));
  }
}

/// Above a part of a page about storages.
class StorageHeading extends StatelessWidget {
  const StorageHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _NoAccounts extends StatelessWidget {
  const _NoAccounts({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 20,
            children: [
              for (final kind in StorageInUse.kindsOf(
                context.read<CloudStorageBloc>(),
              )) ...[
                kind.displayIcon.iconData.widget(color: color),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Text(
            _hasOthers(context)
                ? loc.storageAccountsNone
                : loc.storageAccountsNoneServer,
          ),
          const SizedBox(height: 20),
          SetupButton(label: loc.storageAddAccount, onPressed: onAdd),
        ],
      ),
    );
  }
}

class _AccountTile extends StatefulWidget {
  const _AccountTile({super.key, required this.account, required this.onTap});

  final StorageInUse account;
  final VoidCallback onTap;

  @override
  State<_AccountTile> createState() => _AccountTileState();
}

class _AccountTileState extends State<_AccountTile> {
  bool _isBusy = false;

  Future<void> _signIn() async {
    setState(() => _isBusy = true);
    try {
      await signInToStorage(context, widget.account.provider);
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final account = widget.account;
    final reason = account.signIn.reason(loc);
    return ListTile(
      leading: _StorageIcon(account.provider),
      title: Text(account.provider.inList.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(account.summary(loc)),
          if (reason != null) ...[
            Text(
              reason,
              style: TextStyle(
                color: colors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      trailing: reason == null
          ? const Icon(AppIcons.chevronRight)
          : FilledButton.tonal(
              onPressed: _isBusy ? null : _signIn,
              child: Text(loc.saveSignInButton),
            ),
      onTap: widget.onTap,
    );
  }
}

/// They don't all have the same width.
class _StorageIcon extends StatelessWidget {
  const _StorageIcon(this.provider);

  final CloudStorageProvider provider;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 24,
    child: Center(
      child: provider.displayIcon.iconData.widget(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// Signs in again, and loads the vaults which are open with their copy.
Future<bool> signInToStorage(
  BuildContext context,
  CloudStorageProvider provider,
) async {
  final vaults = context.read<KdbxBloc>();
  if (!await CloudStorageAuthentication.signIn(context, provider)) {
    return false;
  }
  if (context.mounted &&
      vaults.offlineCopies.value.keys.any(
        (source) => identical(source.provider, provider),
      )) {
    await loadOfflineCopies(context, regained: provider);
  }
  return true;
}

extension StorageSignInText on StorageSignIn {
  /// Why somebody has to sign in. Null if they don't.
  String? reason(AppLocalizations loc) => switch (this) {
    StorageSignIn.signedIn => null,
    StorageSignIn.refused => loc.storageSignInRefused,
    StorageSignIn.signedOut => loc.storageSignedOut,
    StorageSignIn.unreadable => loc.storageSignInUnreadable,
  };
}

extension StorageInUseText on StorageInUse {
  /// Whose account it is and which vaults are there, as far as its name doesn't
  /// say that.
  String summary(AppLocalizations loc) {
    final who = _who;
    if (vaults.isEmpty) {
      return who ?? loc.storageAccountNoVaults;
    }
    final names = vaultNames(loc, vaults);
    return who == null
        ? loc.storageAccountFor(names)
        : loc.storageAccountOfFor(who, names);
  }

  String? get _who {
    if (provider is! CloudStorageOnServer) {
      return provider.inList.detail;
    }
    final user = account?.user ?? provider.displayName;
    final name = provider.nameOnScreen;
    // It can have the user name as well, to tell two of the same host apart.
    final isInName =
        name == user || name.endsWith(CharConstants.middleDot + user);
    return user.isEmpty || isInName ? null : user;
  }
}

/// The names of [vaults] within a sentence. Only counts what would be too much.
String vaultNames(AppLocalizations loc, List<StoredVault> vaults) {
  final names = [
    for (final vault in vaults) ...[
      vault.source.displayName,
    ],
  ];
  return switch (names) {
    [final only] => only,
    [final first, final second] => loc.storageVaultsTwo(first, second),
    [final first, final second, ...final more] => loc.storageVaultsMore(
      first,
      second,
      more.length,
    ),
    [] => throw ArgumentError.value(vaults),
  };
}

class _PlacesSheet extends StatelessWidget {
  const _PlacesSheet({required this.places});

  final List<StoragePlace> places;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GroupSheetTitle(loc.storageAddAccount),
          for (final place in places) ...[
            ListTile(
              key: place.key,
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: _StorageIcon(place.provider),
              title: Text(
                place.provider is WebDavProvider
                    ? loc.openVaultWebDav
                    : place.provider.displayName,
              ),
              subtitle: place.provider is WebDavProvider
                  ? Text(loc.openVaultWebDavHint)
                  : null,
              onTap: () => Navigator.of(context).pop(place),
            ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
