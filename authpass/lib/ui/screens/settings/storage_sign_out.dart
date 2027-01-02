import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/forget_vault.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_in_use.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/settings/storage_accounts_settings.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('authpass.storage_sign_out');

/// What happens to the vaults of an account after signing out.
enum _Vaults { keep, remove }

/// Which of [vaults] could have something on this device which nobody knows to
/// be in the storage, although nothing is unsaved.
Future<List<StoredVault>> _onlyHere(List<StoredVault> vaults) async => [
  for (final vault in vaults) ...[
    if (await vault.mayBeOnlyHere()) ...[
      vault,
    ],
  ],
];

/// Signs out of [provider], after asking what should happen to its vaults and
/// saving what isn't saved yet. Returns false if everything is as before. Shows
/// errors itself.
///
/// Nothing is deleted in the storage.
Future<bool> signOutOfStorage(
  BuildContext context,
  CloudStorageProvider provider,
) async {
  final storages = context.read<CloudStorageBloc>();
  final kdbxBloc = context.read<KdbxBloc>();
  final appDataBloc = context.read<AppDataBloc>();
  final navigator = Navigator.of(context, rootNavigator: true);
  // They can change while somebody decides.
  Future<List<StoredVault>> load() async => StoredVault.of(
    provider.id,
    storages: storages,
    appData: await appDataBloc.load(),
    opened: kdbxBloc.openedFiles,
  );

  final vaults = await load();
  var haveCopies = true;
  for (final vault in vaults) {
    haveCopies = haveCopies && await vault.source.copySavedAt() != null;
  }
  if (!context.mounted) {
    return false;
  }
  final choice = await showGroupSheet<_Vaults>(
    context,
    routeName: '/sheet/storageSignOut',
    builder: (_) => _VaultsSheet(
      storage: provider.nameOnScreen,
      vaults: vaults,
      haveCopies: haveCopies,
    ),
  );
  if (choice == null || !context.mounted) {
    return false;
  }
  final removes = choice == _Vaults.remove;

  /// Whose changes somebody doesn't need.
  final given = <String>{};
  if (removes && vaults.any((vault) => vault.isOpen)) {
    if (!await confirmLeavingEdit(context)) {
      return false;
    }
  }
  while (true) {
    final unsaved = [
      for (final vault in await load()) ...[
        if (vault.hasChangesToSave) ...[
          vault,
        ],
      ],
    ];
    if (!context.mounted) {
      return false;
    }
    if (unsaved.isEmpty) {
      break;
    }
    final without = await showGroupSheet<Set<String>>(
      context,
      routeName: '/sheet/storageSaveFirst',
      builder: (_) => _SaveFirstSheet(
        provider: provider,
        vaults: unsaved,
        removes: removes,
      ),
    );
    if (without == null || !context.mounted) {
      return false;
    }
    if (without.isNotEmpty) {
      given.addAll(without);
      break;
    }
    // Another device can have changed something meanwhile, which then isn't saved
    // together with the rest.
  }

  /// Which stay, whatever happens to the others.
  final kept = <String>{};
  if (removes) {
    // Only now, as saving also looks for the vault at a new address. Nobody can
    // find out after signing out.
    final onlyHere = await _onlyHere(await load());
    if (!context.mounted) {
      return false;
    }
    if (onlyHere.isNotEmpty) {
      final choice = await showGroupSheet<_Vaults>(
        context,
        routeName: '/sheet/storageOnlyHere',
        builder: (_) => _OnlyHereSheet(
          storage: provider.nameOnScreen,
          vaults: onlyHere,
        ),
      );
      if (choice == null || !context.mounted) {
        return false;
      }
      if (choice == _Vaults.keep) {
        kept.addAll(onlyHere.map((vault) => vault.source.uuid));
      }
    }
  }

  try {
    await storages.signOut(provider);
  } catch (e) {
    if (context.mounted) {
      final loc = AppLocalizations.of(context);
      await DialogUtils.showErrorDialog(
        context,
        loc.signOutFailedTitle,
        loc.signOutFailedBody(provider.nameOnScreen),
        error: e,
        routeAppend: 'signOutFailed',
      );
    }
    return false;
  }

  if (!removes) {
    for (final vault in await load()) {
      if (vault.isOpen) {
        // So that the list of logins says it, and offers to sign in.
        await kdbxBloc.addOfflineCopy(vault.source, OfflineReason.noAccess);
      }
    }
    return true;
  }
  final hadOpen = kdbxBloc.openedFilesKdbx.isNotEmpty;
  final failed = <StoredVault>[];
  for (final vault in await load()) {
    final uuid = vault.source.uuid;
    // Something can have changed while signing out, for example with AutoFill,
    // and nobody was asked about that.
    if (kept.contains(uuid) ||
        vault.hasChangesToSave && !given.contains(uuid)) {
      if (vault.isOpen) {
        await kdbxBloc.addOfflineCopy(vault.source, OfflineReason.noAccess);
      }
      continue;
    }
    try {
      // It can have been closed meanwhile, for example by the lock.
      if (vault.opened?.kdbxFile case final file?
          when kdbxBloc.openedFilesKdbx.contains(file)) {
        await kdbxBloc.close(file);
      }
      if (!await forgetVault(
        appDataBloc,
        kdbxBloc,
        uuid: uuid,
        source: vault.source,
      )) {
        failed.add(vault);
      }
    } catch (e) {
      // Without the message, which could have the path.
      _logger.severe('Unable to remove a vault (${e.runtimeType}).');
      failed.add(vault);
      if (vault.opened?.kdbxFile case final file?
          when kdbxBloc.openedFilesKdbx.contains(file)) {
        await kdbxBloc.addOfflineCopy(vault.source, OfflineReason.noAccess);
      }
    }
  }
  if (failed.isNotEmpty && navigator.mounted) {
    final loc = AppLocalizations.of(navigator.context);
    await DialogUtils.showSimpleAlertDialog(
      navigator.context,
      loc.storageNotRemovedTitle,
      loc.storageNotRemovedText(failed.length, vaultNames(loc, failed)),
      routeAppend: 'storageNotRemoved',
    );
  }
  if (hadOpen && kdbxBloc.openedFilesKdbx.isEmpty && navigator.mounted) {
    // There is nothing to show in the main screen.
    unawaited(
      navigator.pushAndRemoveUntil(LockedScreen.route(), (_) => false),
    );
  }
  return true;
}

class _VaultsSheet extends StatefulWidget {
  const _VaultsSheet({
    required this.storage,
    required this.vaults,
    required this.haveCopies,
  });

  final String storage;
  final List<StoredVault> vaults;

  /// Whether all of them can be opened without signing in again.
  final bool haveCopies;

  @override
  State<_VaultsSheet> createState() => _VaultsSheetState();
}

class _VaultsSheetState extends State<_VaultsSheet> {
  _Vaults _choice = _Vaults.keep;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final vaults = widget.vaults;
    final open = [
      for (final vault in vaults) ...[
        if (vault.isOpen) ...[
          vault,
        ],
      ],
    ];
    return _Sheet(
      title: loc.storageSignOutTitle(widget.storage),
      text: vaults.isEmpty
          ? loc.storageSignOutNoVaults
          : loc.storageSignOutVaults(vaultNames(loc, vaults)),
      content: [
        if (vaults.isNotEmpty) ...[
          RadioGroup<_Vaults>(
            groupValue: _choice,
            onChanged: (choice) => setState(() => _choice = choice ?? _choice),
            child: Column(
              children: [
                _ChoiceCard(
                  value: _Vaults.keep,
                  isSelected: _choice == _Vaults.keep,
                  title: loc.storageSignOutKeep(vaults.length),
                  text: widget.haveCopies
                      ? loc.storageSignOutKeepText(vaults.length)
                      : loc.storageSignOutKeepNoCopy(vaults.length),
                ),
                const SizedBox(height: 12),
                _ChoiceCard(
                  value: _Vaults.remove,
                  isSelected: _choice == _Vaults.remove,
                  title: loc.storageSignOutRemove(vaults.length),
                  text: [
                    if (open.isNotEmpty) ...[
                      loc.storageSignOutCloses(
                        open.length,
                        vaultNames(loc, open),
                      ),
                    ],
                    loc.storageSignOutRemoveText(vaults.length),
                  ].join(CharConstants.space),
                ),
              ],
            ),
          ),
        ],
      ],
      actions: [
        SetupButton(
          label: _choice == _Vaults.remove
              ? loc.storageSignOutRemoveButton(vaults.length)
              : loc.mailSignOut,
          onPressed: () => Navigator.of(context).pop(_choice),
        ),
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.value,
    required this.isSelected,
    required this.title,
    required this.text,
  });

  final _Vaults value;
  final bool isSelected;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: RadioListTile<_Vaults>(
        value: value,
        title: Text(title),
        subtitle: Text(text),
        isThreeLine: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isSelected ? colors.primary : colors.outline,
            width: isSelected ? 2 : 1,
            // So that the text stays where it is.
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
        ),
      ),
    );
  }
}

/// Asks before removing [vaults] of which this device may have the only current
/// version. Returns null if somebody doesn't want to sign out any more.
class _OnlyHereSheet extends StatelessWidget {
  const _OnlyHereSheet({required this.storage, required this.vaults});

  final String storage;
  final List<StoredVault> vaults;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final names = vaultNames(loc, vaults);
    return _Sheet(
      title: loc.storageOnlyHereTitle(vaults.length, names),
      text: loc.storageOnlyHereText(vaults.length, names, storage),
      actions: [
        SetupButton(
          label: loc.storageOnlyHereKeep(vaults.length),
          onPressed: () => Navigator.of(context).pop(_Vaults.keep),
        ),
        _DangerButton(
          label: loc.storageOnlyHereRemove,
          onPressed: () => Navigator.of(context).pop(_Vaults.remove),
        ),
      ],
    );
  }
}

/// Saves the vaults before signing out. If that doesn't work, somebody can also
/// go on without. Returns the ids of the vaults whose changes they don't need,
/// or null if they don't want to sign out any more.
class _SaveFirstSheet extends StatefulWidget {
  const _SaveFirstSheet({
    required this.provider,
    required this.vaults,
    required this.removes,
  });

  final CloudStorageProvider provider;
  final List<StoredVault> vaults;

  /// Whether the vaults get closed after signing out.
  final bool removes;

  @override
  State<_SaveFirstSheet> createState() => _SaveFirstSheetState();
}

class _SaveFirstSheetState extends State<_SaveFirstSheet> {
  bool _isBusy = false;

  /// Why saving didn't work.
  Object? _error;

  /// Those which still have changes. One can be saved before another one fails.
  late List<StoredVault> _unsaved = widget.vaults;

  bool get _needsSignIn =>
      _error is StorageAccessRequiredException &&
      _error is! StorageOtherAccountException;

  Future<void> _save() async {
    final kdbxBloc = context.read<KdbxBloc>();
    final needsSignIn = _needsSignIn;
    setState(() => _isBusy = true);
    try {
      if (needsSignIn &&
          !await CloudStorageAuthentication.signIn(context, widget.provider)) {
        return;
      }
      for (final vault in _unsaved) {
        final file = vault.opened!.kdbxFile;
        if (file.hasChangesToSave && kdbxBloc.openedFilesKdbx.contains(file)) {
          await kdbxBloc.saveFile(file);
        }
      }
    } catch (e) {
      // Without the message, which could have the path.
      _logger.warning('Unable to save before signing out (${e.runtimeType}).');
      if (mounted) {
        setState(() {
          _error = e;
          _unsaved = [
            for (final vault in _unsaved) ...[
              if (vault.hasChangesToSave) ...[
                vault,
              ],
            ],
          ];
        });
      }
      return;
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
    // Somebody can have closed this meanwhile, and stays signed in then.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop(<String>{});
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final storage = widget.provider.nameOnScreen;
    final error = _error;
    // Not behind the page for signing in.
    final isBusy = _isBusy && (ModalRoute.isCurrentOf(context) ?? true);
    if (error == null || _unsaved.isEmpty) {
      final names = vaultNames(loc, widget.vaults);
      return _Sheet(
        title: loc.storageSaveFirstTitle(names),
        text: loc.storageSaveFirstText(widget.vaults.length, names, storage),
        actions: [
          SetupButton(
            label: loc.storageSaveAndSignOut,
            busy: isBusy,
            onPressed: _save,
          ),
        ],
      );
    }
    final names = vaultNames(loc, _unsaved);
    return _Sheet(
      title: loc.storageNotSavedTitle(_unsaved.length, names),
      text: [
        switch (error) {
          StorageUnreachableException() => loc.storageNotSavedOffline(storage),
          StorageMovedException() => loc.offlineMoved(storage),
          _ when _needsSignIn => loc.storageNotSavedSignIn(storage),
          _ => loc.storageNotSavedOther(storage),
        },
        widget.removes
            ? loc.storageChangesLostClosed(names)
            : loc.storageChangesLostLater(_unsaved.length, names),
      ].join(CharConstants.newLine * 2),
      actions: [
        SetupButton(
          label: _needsSignIn ? loc.storageSignInAgain : loc.placeTryAgain,
          busy: isBusy,
          onPressed: _save,
        ),
        _DangerButton(
          label: loc.storageSignOutWithoutSaving,
          // Only those which the text names.
          onPressed: _isBusy
              ? null
              : () => Navigator.of(context).pop({
                  for (final vault in _unsaved) ...{
                    vault.source.uuid,
                  },
                }),
        ),
      ],
    );
  }
}

/// For a choice with which something gets lost.
class _DangerButton extends StatelessWidget {
  const _DangerButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      foregroundColor: Theme.of(context).colorScheme.error,
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}

/// A question with [actions] and a button to cancel below each other.
class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.title,
    required this.text,
    this.content = const [],
    required this.actions,
  });

  final String title;
  final String text;
  final List<Widget> content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 12),
        Text(text),
        const SizedBox(height: 16),
        if (content.isNotEmpty) ...[
          ...content,
          const SizedBox(height: 20),
        ],
        ...actions,
        SetupTextButton(
          label: AppLocalizations.of(context).cancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
}
