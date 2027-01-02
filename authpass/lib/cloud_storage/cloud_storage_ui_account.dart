import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_in_use.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/settings/storage_accounts_settings.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('authpass.cloud_storage_ui_account');

enum _Choice { use, add }

/// Whether somebody who had to sign in to the account of [provider] did that.
/// Asks them if nobody can tell. If it is another one, they can add it, and the
/// vaults stay with the account they have.
Future<bool> isSameAccount(
  BuildContext context,
  CloudStorageProvider provider,
  AccountPromptData prompt,
) async {
  final storages = context.read<CloudStorageBloc>();
  final appData = context.read<AppDataBloc>();
  final vaults = context.read<KdbxBloc>();
  final data = await appData.load();
  final stored = StoredVault.of(
    provider.id,
    storages: storages,
    appData: data,
    opened: vaults.openedFiles,
  );
  final match = await storages.matchSignIn(
    provider,
    prompt,
    files: [
      for (final vault in stored) ...[
        vault.source.fileInfo,
      ],
    ],
  );
  if (match == AccountMatch.same) {
    return true;
  }
  if (!context.mounted) {
    return false;
  }
  final found = prompt.signedIn.account;
  // Only these are missing, if it isn't about another name.
  final known = prompt.known;
  final missing = known != null && known.name != found.name
      ? stored
      : [
          for (final vault in stored) ...[
            if (!await prompt.signedIn.hasFile(vault.source.fileInfo)) ...[
              vault,
            ],
          ],
        ];
  if (!context.mounted) {
    return false;
  }
  final isThere = storages.isThere(found, besides: provider);
  final kind = storages.providerById(provider.type);
  final choice = await showDialog<_Choice>(
    context: context,
    routeSettings: const RouteSettings(name: '/dialog/storageOtherAccount'),
    builder: (_) => _OtherAccountDialog(
      match: match,
      found: found,
      known: known,
      vaults: missing,
      isThere: isThere,
      canAdd:
          !isThere &&
          kind != null &&
          storages.canAdd(kind, used: storagesInUse(data, vaults)),
    ),
  );
  if (choice == _Choice.add && context.mounted) {
    await _add(context, provider, prompt.signedIn);
  }
  return choice == _Choice.use;
}

Future<void> _add(
  BuildContext context,
  CloudStorageProvider provider,
  SignedInAccount signedIn,
) async {
  final loc = AppLocalizations.of(context);
  final storages = context.read<CloudStorageBloc>();
  final vaults = context.read<KdbxBloc>();
  final appData = context.read<AppData>();
  try {
    final (provider: added, :isStored) = await storages.addSignedIn(
      signedIn,
      instead: provider,
      used: storagesInUse(appData, vaults),
      files: StoredVault.filesIn(
        storages,
        appData: appData,
        opened: vaults.openedFiles,
      ),
    );
    storages.signInChanged();
    if (!context.mounted) {
      return;
    }
    if (!isStored) {
      await CloudStorageAuthentication.showNotStored(context, added);
      return;
    }
    await DialogUtils.showSimpleAlertDialog(
      context,
      null,
      loc.storageOtherAccountAdded(signedIn.account.name),
      routeAppend: 'storageAccountAdded',
    );
  } catch (e) {
    // Without the message, which could have a part of a record.
    _logger.severe('Unable to add an account (${e.runtimeType}).');
    if (context.mounted) {
      await StoragePlace.showNotAdded(context, e);
    }
  }
}

class _OtherAccountDialog extends StatelessWidget {
  const _OtherAccountDialog({
    required this.match,
    required this.found,
    required this.known,
    required this.vaults,
    required this.isThere,
    required this.canAdd,
  });

  final AccountMatch match;
  final StorageAccount found;
  final StorageAccount? known;
  final List<StoredVault> vaults;

  /// Whether [found] is one of the other accounts.
  final bool isThere;
  final bool canAdd;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    final isUnsure = match == AccountMatch.unknown;
    final texts = [
      // Google can give the same address to somebody else.
      if (known case final known? when known.name != found.name) ...[
        loc.storageOtherAccount(found.name, known.name),
      ] else if (isUnsure) ...[
        loc.storageUnsureAccount(
          found.name,
          vaultNames(loc, vaults),
          vaults.length,
        ),
      ] else if (vaults.isNotEmpty) ...[
        loc.storageOtherAccountVaults(found.name, vaultNames(loc, vaults)),
      ],
      if (isThere) ...[
        loc.storageOtherAccountThere(found.name),
      ] else if (canAdd) ...[
        loc.storageOtherAccountAdd(found.name),
      ],
    ];
    return AlertDialog(
      title: Text(
        isUnsure ? loc.storageUnsureAccountTitle : loc.storageOtherAccountTitle,
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          for (final text in texts) ...[
            Text(text),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(matLoc.cancelButtonLabel),
        ),
        if (canAdd) ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(_Choice.add),
            child: Text(loc.storageOtherAccountAddButton),
          ),
        ],
        if (isUnsure) ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(_Choice.use),
            child: Text(loc.storageUnsureAccountUse),
          ),
        ],
      ],
    );
  }
}
