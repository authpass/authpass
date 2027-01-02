import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_account_records.dart';
import 'package:authpass/cloud_storage/storage_in_use.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.storage_place');

/// The ids of the storages and accounts which a vault needs, in the list of
/// recent vaults or open.
Set<String> storagesInUse(AppData appData, KdbxBloc vaults) => {
  ...appData.cloudStorageIds,
  for (final vault in vaults.openedFiles.entries) ...{
    if (vault.key case FileSourceCloudStorage(:final provider)) ...{
      provider.id,
    },
  },
};

/// One row of a list in which somebody chooses a storage: an account which is
/// already there, or adding one.
@immutable
class StoragePlace {
  const StoragePlace._(
    this.provider, {
    this.adds = false,
    this.hasOthers = false,
  });

  /// An account which is already there.
  const StoragePlace.account(CloudStorageProvider account) : this._(account);

  /// The account, or the kind of storage if this [adds] one.
  final CloudStorageProvider provider;

  /// Whether somebody signs in to an account which isn't in the list yet.
  final bool adds;

  /// Whether there are already accounts of the same kind.
  final bool hasOthers;

  /// All rows, in the order of the storages. The screen has to call
  /// [CloudStorageBloc.loadAccounts] when it opens.
  static List<StoragePlace> of(BuildContext context) {
    final storages = context.watch<CloudStorageBloc>();
    final used = storagesInUse(
      context.watch<AppData>(),
      context.read<KdbxBloc>(),
    );
    return [
      for (final kind in storages.availableCloudStorage) ...[
        ..._ofKind(storages, kind, used),
      ],
    ];
  }

  /// What somebody can add, without AuthPass Cloud. [used] has the ids of the
  /// accounts which are there. A storage with only one account isn't offered
  /// again.
  static List<StoragePlace> toAdd(
    BuildContext context, {
    required Set<String> used,
  }) {
    final storages = context.read<CloudStorageBloc>();
    final inUse = storagesInUse(
      context.read<AppData>(),
      context.read<KdbxBloc>(),
    );
    return [
      for (final kind in StorageInUse.kindsOf(storages)) ...[
        if (storages.canAdd(kind, used: inUse)) ...[
          ..._ofKind(storages, kind, inUse).where((place) => place.adds),
        ] else if (!used.contains(kind.id)) ...[
          StoragePlace._(kind),
        ],
      ],
    ];
  }

  static List<StoragePlace> _ofKind(
    CloudStorageBloc storages,
    CloudStorageProvider kind,
    Set<String> used,
  ) {
    final accounts = storages.accountsOf(kind, used: used);
    return [
      for (final account in accounts) ...[
        StoragePlace._(account, hasOthers: accounts.length > 1),
      ],
      if (storages.canAdd(kind, used: used)) ...[
        StoragePlace._(kind, adds: true, hasOthers: accounts.isNotEmpty),
      ],
    ];
  }

  @NonNls
  Key get key => ValueKey(adds && hasOthers ? 'add:$_id' : _id);

  String get _id => provider.id;

  /// Whether this is an account of which AuthPass knows who it is.
  bool get isKnownAccount => switch (provider) {
    CloudStorageWithAccounts(:final accountName) =>
      !adds && accountName != null,
    _ => false,
  };

  /// Whether [name] says more than the kind of storage.
  bool get hasOwnName => isKnownAccount || (adds && hasOthers);

  /// What to call it. Without any account, it is just the kind of storage.
  String name(AppLocalizations loc) => switch (this) {
    StoragePlace(
      provider: CloudStorageOnServer(),
      adds: true,
      hasOthers: true,
    ) =>
      loc.storageAddWebDav,
    StoragePlace(adds: true, hasOthers: true) => loc.storageAddAnother(
      provider.displayName,
    ),
    StoragePlace(adds: true) => provider.displayName,
    _ => provider.inList.title,
  };

  /// Whose account it is, or of which storage, if [name] doesn't say that.
  String? get detail => adds ? null : provider.inList.detail;

  /// Lets somebody sign in if that is needed, and choose a file or folder. Shows
  /// errors itself.
  Future<T?> choose<T extends CloudStorageSelectorResult>(
    BuildContext context,
    CloudStorageSelectorConfig<T> config,
  ) async {
    final navigator = Navigator.of(context);
    if (!adds) {
      return await navigator.push(CloudStorageSelector.route(provider, config));
    }
    final page = ModalRoute.of(context);
    final storages = context.read<CloudStorageBloc>();
    final used = storagesInUse(
      context.read<AppData>(),
      context.read<KdbxBloc>(),
    );
    final NewStorageAccount adding;
    try {
      adding = await storages.startAdding(provider, used: used);
    } catch (e) {
      // Without the message, which could have a part of a record.
      _logger.warning('Unable to add an account (${e.runtimeType}).');
      if (context.mounted) {
        await showNotAdded(context, e);
      }
      return null;
    }
    // Somebody can tap twice, or go back.
    if (!context.mounted || !(page?.isCurrent ?? true)) {
      return null;
    }
    final accounts = storages.accountsOf(provider, used: used);
    if (!hasOthers && accounts.isNotEmpty) {
      // The accounts were still loading, so this row was not about adding one.
      // With several of them, the list now has a row for each to choose from.
      return accounts.length > 1
          ? null
          : await navigator.push(
              CloudStorageSelector.route(accounts.single, config),
            );
    }
    return await navigator.push(
      CloudStorageSelector.routeToAdd(adding, config),
    );
  }

  /// Tells that a new account couldn't be stored.
  static Future<void> showNotAdded(BuildContext context, Object error) {
    final loc = AppLocalizations.of(context);
    if (error is TooManyAccountsException) {
      return DialogUtils.showSimpleAlertDialog(
        context,
        loc.storageNotAddedTitle,
        loc.storageTooManyAccounts,
        routeAppend: 'storageTooManyAccounts',
      );
    }
    return DialogUtils.showErrorDialog(
      context,
      loc.storageNotAddedTitle,
      loc.storageNotAddedText,
      error: error,
      routeAppend: 'storageNotAdded',
    );
  }
}
