import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_in_use.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/settings/storage_accounts_settings.dart';
import 'package:authpass/ui/screens/settings/storage_sign_out.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// One account of a storage: its vaults, who it is, its address and signing out.
class StorageAccountSettings extends StatefulWidget {
  const StorageAccountSettings({
    super.key,
    required this.id,
    required this.onVaultSelected,
    required this.onGone,
  });

  /// The [CloudStorageProvider.id].
  final String id;

  /// Leads to the page about a vault which is open.
  final ValueChanged<FileSource> onVaultSelected;

  /// Somebody signed out and has no vault here, so there is nothing to show.
  final VoidCallback onGone;

  @override
  State<StorageAccountSettings> createState() => _StorageAccountSettingsState();
}

class _StorageAccountSettingsState extends State<StorageAccountSettings> {
  late final CloudStorageBloc _storages;
  late final AppDataBloc _appData;
  late final KdbxBloc _vaults;
  bool _isBusy = false;

  /// When the copies for reading offline were made, by the id of the vault. Null
  /// for those without one.
  final _copies = <String, DateTime?>{};

  /// When the [_copies] were loaded. A later one matters once somebody is signed
  /// out.
  StorageSignIn? _copiesFor;

  CloudStorageProvider get _provider => _storages.storageOfVault(widget.id);

  @override
  void initState() {
    super.initState();
    _storages = context.read<CloudStorageBloc>();
    _appData = context.read<AppDataBloc>();
    _vaults = context.read<KdbxBloc>();
    _storages.enteredAccount(widget.id);
  }

  @override
  void dispose() {
    unawaited(
      _storages.leftAccount(
        widget.id,
        used: () async => storagesInUse(await _appData.load(), _vaults),
      ),
    );
    super.dispose();
  }

  Future<void> _loadCopy(StoredVault vault) async {
    final uuid = vault.source.uuid;
    // Before anything else, as each build asks.
    _copies.putIfAbsent(uuid, () => null);
    final savedAt = await vault.source.copySavedAt();
    if (mounted && savedAt != _copies[uuid]) {
      setState(() => _copies[uuid] = savedAt);
    }
  }

  /// One [task] at a time.
  Future<void> _run(Future<void> Function() task) async {
    if (_isBusy) {
      return;
    }
    setState(() => _isBusy = true);
    try {
      await task();
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _open(StoredVault vault) async {
    if (vault.opened case final opened?) {
      widget.onVaultSelected(opened.fileSource);
      return;
    }
    if (!await confirmLeavingEdit(context) || !mounted) {
      return;
    }
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(CredentialsScreen.route(vault.source));
  }

  Future<void> _openAnother() async {
    if (await confirmLeavingEdit(context) && mounted) {
      await openFromStorage(context, StoragePlace.account(_provider));
    }
  }

  Future<void> _changeAddress() =>
      CloudStorageAuthentication.changeAddress(context, _provider);

  Future<void> _signOut() async {
    if (await signOutOfStorage(context, _provider) && mounted) {
      final isGone = StoredVault.of(
        widget.id,
        storages: _storages,
        appData: await _appData.load(),
        opened: _vaults.openedFiles,
      ).isEmpty;
      if (isGone && mounted) {
        widget.onGone();
      }
    }
  }

  @override
  Widget build(BuildContext context) => StoragesInUseBuilder(
    builder: (context, accounts) {
      if (accounts == null) {
        return const SizedBox.shrink();
      }
      final account =
          accounts.firstWhereOrNull(
            (account) => account.provider.id == widget.id,
          ) ??
          // Its last vault can have been removed elsewhere.
          StorageInUse(
            provider: _provider,
            signIn: StorageSignIn.signedOut,
            vaults: const [],
          );
      if (_copiesFor != account.signIn) {
        _copiesFor = account.signIn;
        for (final vault in account.vaults) {
          unawaited(_loadCopy(vault));
        }
      }
      final loc = AppLocalizations.of(context);
      final address = account.account?.address;
      final user = account.account?.user;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (account.signIn.isNeeded) ...[
            _signInNotice(loc, account),
          ],
          StorageHeading(loc.storageVaultsHere),
          for (final vault in account.vaults) ...[
            _vaultTile(loc, vault, needsSignIn: account.signIn.isNeeded),
          ],
          ListTile(
            leading: const Icon(AppIcons.openFile),
            title: Text(loc.menuItemOpenAnotherFile),
            trailing: const Icon(AppIcons.chevronRight),
            onTap: _isBusy ? null : () => _run(_openAnother),
          ),
          StorageHeading(loc.storageAccountHeading),
          if (user != null && user.isNotEmpty) ...[
            ListTile(
              leading: const Icon(AppIcons.user),
              title: Text(loc.webDavAuthUser),
              subtitle: Text(user),
            ),
          ],
          if (account.account case final who?
              when account.provider is! CloudStorageOnServer) ...[
            ListTile(
              leading: const Icon(AppIcons.user),
              title: Text(account.provider.displayName),
              subtitle: Text(who.name),
            ),
          ],
          if (address != null) ...[
            ListTile(
              leading: const Icon(AppIcons.link),
              title: Text(loc.storageAddress),
              subtitle: Text(address),
              trailing: _storages.canChangeAddress(account.provider)
                  ? TextButton(
                      onPressed: _isBusy ? null : () => _run(_changeAddress),
                      child: Text(loc.storageAddressChange),
                    )
                  : null,
            ),
          ],
          if (account.signIn != StorageSignIn.signedOut) ...[
            ListTile(
              leading: const Icon(AppIcons.signOut),
              title: Text(loc.mailSignOut),
              subtitle: account.vaults.isEmpty
                  ? null
                  : Text(
                      loc.storageSignOutKeeps(
                        account.vaults.length,
                        account.vaults.first.source.displayName,
                      ),
                    ),
              onTap: _isBusy ? null : () => _run(_signOut),
            ),
          ],
        ],
      );
    },
  );

  Widget _vaultTile(
    AppLocalizations loc,
    StoredVault vault, {
    required bool needsSignIn,
  }) {
    final uuid = vault.source.uuid;
    if (!_copies.containsKey(uuid)) {
      unawaited(_loadCopy(vault));
    }
    final copy = _copies[uuid];
    final lastOpened = vault.recent?.lastOpenedAt;
    return ListTile(
      key: ValueKey(uuid),
      leading: const Icon(AppIcons.file),
      title: Text(vault.source.displayName),
      subtitle: vault.isOpen
          ? Text(loc.storageVaultOpen)
          : needsSignIn && copy != null
          ? Text(loc.storageVaultCopy(momentInSentence(context, copy)))
          : lastOpened != null
          ? Text(
              loc.storageVaultLastOpened(momentInSentence(context, lastOpened)),
            )
          : null,
      trailing: const Icon(AppIcons.chevronRight),
      onTap: _isBusy ? null : () => _run(() => _open(vault)),
    );
  }

  Widget _signInNotice(AppLocalizations loc, StorageInUse account) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final storage = account.provider.nameOnScreen;
    final vaults = account.vaults;
    // An open one doesn't need its copy.
    final hasCopies = vaults.every(
      (vault) => vault.isOpen || _copies[vault.source.uuid] != null,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Material(
        color: colors.warningContainer,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.error, size: 20, color: colors.warning),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      switch (account.signIn) {
                        StorageSignIn.refused => loc.storageRefusedTitle(
                          storage,
                        ),
                        StorageSignIn.unreadable => loc.storageUnreadableTitle,
                        _ => loc.storageSignedOutTitle(storage),
                      },
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      vaults.isEmpty
                          ? loc.storageSignInToUse
                          : hasCopies
                          ? loc.storageSignInToSave(
                              vaults.length,
                              vaultNames(loc, vaults),
                            )
                          : loc.storageSignInToOpen,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _isBusy
                          ? null
                          : () => _run(
                              () => signInToStorage(context, account.provider),
                            ),
                      child: Text(loc.storageSignInAgain),
                    ),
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
