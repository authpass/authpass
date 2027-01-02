import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:provider/provider.dart';

final _logger = Logger('authpass.storage_in_use');

/// What AuthPass knows about the sign-in to a storage without asking it. Whether
/// the storage still accepts it only shows when a vault needs it.
enum StorageSignIn {
  signedIn,

  /// The storage didn't accept it the last time, since AuthPass was started.
  refused,
  signedOut,

  /// The encrypted storage of the system doesn't work, for example because the
  /// keyring is locked.
  unreadable;

  /// Whether the user has to sign in before something can be saved.
  bool get isNeeded => this != signedIn;

  static Future<StorageSignIn> of(CloudStorageProvider provider) async {
    final bool isThere;
    try {
      isThere = await provider.loadSavedAuth();
    } catch (e) {
      // Without the message, which could have a part of the sign-in.
      _logger.warning('Unable to load a sign-in (${e.runtimeType}).');
      return unreadable;
    }
    return provider.isSignInRefused
        ? refused
        : isThere
        ? signedIn
        : signedOut;
  }
}

/// A vault in the list of recent vaults, or an open one.
@immutable
class StoredVault {
  const StoredVault({required this.source, this.recent, this.opened});

  final FileSourceCloudStorage source;
  final OpenedFile? recent;

  /// Null if it isn't open.
  final KdbxOpenedFile? opened;

  bool get isOpen => opened != null;

  bool get hasChangesToSave => opened?.kdbxFile.hasChangesToSave ?? false;

  /// Whether this device can have a version which the storage doesn't have,
  /// although nothing is unsaved: its server has another address, and nobody
  /// compared the two yet. Also if nobody can tell, for example because the
  /// sign-in can't be read. Only knows that while somebody is signed in.
  Future<bool> mayBeOnlyHere() async {
    if (!isOpen && await source.copySavedAt() == null) {
      return false;
    }
    try {
      return source.hasNewPlace || await source.findNewPlace() != null;
    } catch (e) {
      // Without the message, which could have the address.
      _logger.info('Unable to look for a vault (${e.runtimeType}).');
      return true;
    }
  }

  /// Where the vaults of each account are, see [of].
  static StoredFiles filesIn(
    CloudStorageBloc storages, {
    required AppData appData,
    required OpenedKdbxFiles opened,
  }) =>
      (id) => [
        for (final vault in of(
          id,
          storages: storages,
          appData: appData,
          opened: opened,
        )) ...[
          vault.source.fileInfo,
        ],
      ];

  /// The vaults of the account with [id], the open ones first.
  static List<StoredVault> of(
    String id, {
    required CloudStorageBloc storages,
    required AppData appData,
    required OpenedKdbxFiles opened,
  }) {
    final open = [
      for (final vault in opened.values) ...[
        if (vault.fileSource case final FileSourceCloudStorage source
            when source.provider.id == id) ...[
          StoredVault(
            source: source,
            recent: appData.recentFileByUuid(source.uuid),
            opened: vault,
          ),
        ],
      ],
    ];
    final openIds = {
      for (final vault in open) ...{
        vault.source.uuid,
      },
    };
    return [
      ...open,
      for (final file in appData.recentFiles) ...[
        if (file.cloudStorageId == id && !openIds.contains(file.uuid)) ...[
          if (file.toFileSource(storages)
              case final FileSourceCloudStorage source) ...[
            StoredVault(source: source, recent: file),
          ],
        ],
      ],
    ];
  }
}

/// An account of a storage which somebody uses on this device: they are signed
/// in, or have a vault there.
@immutable
class StorageInUse {
  const StorageInUse({
    required this.provider,
    required this.signIn,
    required this.vaults,
    this.account,
  });

  final CloudStorageProvider provider;
  final StorageSignIn signIn;
  final List<StoredVault> vaults;

  /// Who it belongs to. Null if that isn't known.
  final StorageAccount? account;

  /// What is listed in the settings. AuthPass Cloud has a page of its own.
  static Iterable<CloudStorageProvider> kindsOf(CloudStorageBloc storages) =>
      storages.availableCloudStorage.where(
        (kind) => kind is! AuthPassCloudProvider,
      );
}

/// Loads the accounts of all storages but AuthPass Cloud, without asking any of
/// them. Loads again whenever something can have changed.
class StoragesInUseBuilder extends StatefulWidget {
  const StoragesInUseBuilder({super.key, required this.builder});

  /// Gets null until the accounts are loaded.
  final Widget Function(BuildContext context, List<StorageInUse>? accounts)
  builder;

  @override
  State<StoragesInUseBuilder> createState() => _StoragesInUseBuilderState();
}

class _StoragesInUseBuilderState extends State<StoragesInUseBuilder> {
  late CloudStorageBloc _storages;
  late AppData _appData;
  late KdbxBloc _vaults;

  /// By the id of the account. Null until they are loaded once.
  Map<String, StorageSignIn>? _signIns;
  int _loads = 0;

  @override
  void initState() {
    super.initState();
    _vaults = context.read<KdbxBloc>();
    _vaults.offlineCopies.addListener(_load);
    unawaited(_loadAccounts(context.read<CloudStorageBloc>()));
  }

  @override
  void dispose() {
    _vaults.offlineCopies.removeListener(_load);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _storages = context.watch<CloudStorageBloc>();
    _appData = context.watch<AppData>();
    context.watch<OpenedKdbxFiles>();
    unawaited(_load());
  }

  Future<void> _loadAccounts(CloudStorageBloc storages) async {
    await storages.loadAccounts();
    if (mounted) {
      await _load();
    }
  }

  List<CloudStorageProvider> _accounts() {
    final used = storagesInUse(_appData, _vaults);
    return [
      for (final kind in StorageInUse.kindsOf(_storages)) ...[
        ..._storages.accountsOf(kind, used: used),
      ],
    ];
  }

  Future<void> _load() async {
    final load = ++_loads;
    final signIns = {
      for (final provider in _accounts()) ...{
        provider.id: await StorageSignIn.of(provider),
      },
    };
    if (mounted && load == _loads) {
      setState(() => _signIns = signIns);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    switch (_signIns) {
      null => null,
      final signIns => [
        for (final provider in _accounts()) ...[
          if (signIns[provider.id] case final signIn?) ...[
            ?_inUse(provider, signIn),
          ],
        ],
      ],
    },
  );

  StorageInUse? _inUse(CloudStorageProvider provider, StorageSignIn signIn) {
    final vaults = StoredVault.of(
      provider.id,
      storages: _storages,
      appData: _appData,
      opened: _vaults.openedFiles,
    );
    final isThere = switch (signIn) {
      StorageSignIn.signedIn || StorageSignIn.refused => true,
      // A storage with one account is always offered, whether somebody uses it
      // or not.
      StorageSignIn.signedOut || StorageSignIn.unreadable =>
        provider is CloudStorageWithAccounts || vaults.isNotEmpty,
    };
    return isThere
        ? StorageInUse(
            provider: provider,
            signIn: signIn,
            vaults: vaults,
            account: provider is CloudStorageWithAccounts
                ? _storages.accountById(provider.id)
                : null,
          )
        : null;
  }
}
