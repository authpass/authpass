import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_authpass_cloud.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/screens/cloud/cloud_sign_in.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/uuid_util.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart' show FileInfo;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

final _logger = Logger('cloud_vaults_screen');

enum _Page { signIn, loading, failed, vaults }

typedef _Vault = ({FileSourceCloudStorage source, DateTime changedAt});

/// Opens a vault from AuthPass Cloud, after signing in if nobody is.
///
/// If there is only one, it opens right away. Going back from there leads to
/// this page, which has everything else.
class CloudVaultsScreen extends StatefulWidget {
  const CloudVaultsScreen({super.key, required this.provider});

  final AuthPassCloudProvider provider;

  static Route<void> route(AuthPassCloudProvider provider) =>
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/cloudVaults'),
        builder: (context) => CloudVaultsScreen(provider: provider),
      );

  @override
  State<CloudVaultsScreen> createState() => _CloudVaultsScreenState();
}

class _CloudVaultsScreenState extends State<CloudVaultsScreen> {
  late final _bloc = context.read<AuthPassCloudBloc>();
  late _Page _page;

  List<_Vault> _vaults = const [];

  /// Of the account. Null if the server doesn't tell.
  String? _email;
  bool _isOffline = false;

  /// Counts up, so that only the last answer counts, and none after signing
  /// out.
  int _loads = 0;
  bool _isSigningOut = false;

  @override
  void initState() {
    super.initState();
    if (_bloc.tokenStatus == TokenStatus.confirmed) {
      _page = _Page.loading;
      unawaited(_load());
    } else {
      _page = _Page.signIn;
    }
  }

  void _show(_Page page) => setState(() => _page = page);

  void _signedIn() {
    _show(_Page.loading);
    unawaited(_load());
  }

  /// With [openSingle], goes on with the only vault there is.
  Future<void> _load({bool openSingle = true}) async {
    final load = ++_loads;
    _vaults = const [];
    final List<FileInfo> vaults;
    final emailLoading = _loadEmail();
    try {
      vaults = await widget.provider.listVaults();
    } catch (error) {
      if (mounted && load == _loads) {
        await _failed(error, isFirst: openSingle);
      }
      return;
    }
    final email = await emailLoading;
    if (!mounted || load != _loads) {
      return;
    }
    setState(() {
      _page = _Page.vaults;
      _email = email;
      _vaults = [
        for (final vault in vaults) ...[
          (source: _sourceOf(vault), changedAt: vault.updatedAt),
        ],
      ];
    });
    if (!openSingle) {
      return;
    }
    context.read<Analytics>().trackCloudVaults(switch (_vaults.length) {
      0 => CloudVaultsFound.none,
      1 => CloudVaultsFound.one,
      _ => CloudVaultsFound.several,
    });
    if (_vaults.length == 1 && (ModalRoute.of(context)?.isCurrent ?? false)) {
      _open(_vaults.single);
    }
  }

  /// With the id from the last time, so that the copy on this device is
  /// replaced and not joined by another one.
  FileSourceCloudStorage _sourceOf(FileInfo vault) {
    FileSourceCloudStorage withId(String uuid) => FileSourceCloudStorage(
      provider: widget.provider,
      fileInfo: vault.toCloudStorageEntity().toSimpleFileInfo(),
      databaseName: _nameOf(vault.name),
      uuid: uuid,
    );
    final source = withId(
      UuidUtil.uuidFor('${widget.provider.id}/${vault.fileToken}'), // NON-NLS
    );
    return switch (context.read<AppData>().recentFileLike(source)) {
      final recent? => withId(recent.uuid),
      null => source,
    };
  }

  /// Without the ending, which is in the name of the file.
  static String _nameOf(String fileName) =>
      path.extension(fileName).toLowerCase() == AppConstants.kdbxExtension
      ? path.basenameWithoutExtension(fileName)
      : fileName;

  static const _emailTimeout = Duration(seconds: 5);

  /// Nothing else has to fail or wait for long because of it.
  Future<String?> _loadEmail() async {
    try {
      return await _bloc.loadAccountEmail().timeout(_emailTimeout);
    } catch (error) {
      // Without details, which can have the address.
      _logger.info('Unable to load the address. ${error.runtimeType}');
      return null;
    }
  }

  Future<void> _failed(Object error, {required bool isFirst}) async {
    if (error is CloudSignInRequiredException) {
      // The server doesn't accept it any more. Otherwise the page for signing
      // in would think that somebody is signed in.
      try {
        await _bloc.clearToken();
      } catch (error) {
        _logger.warning('Unable to forget the sign-in. ${error.runtimeType}');
      }
      if (mounted && _bloc.tokenStatus != TokenStatus.confirmed) {
        _show(_Page.signIn);
        return;
      }
    }
    if (!mounted) {
      return;
    }
    _isOffline = error is StorageUnreachableException;
    if (!_isOffline) {
      // Without details, which can have the answer of the server.
      _logger.warning('Unable to list the vaults. ${error.runtimeType}');
    }
    if (isFirst) {
      context.read<Analytics>().trackCloudVaults(CloudVaultsFound.failed);
    }
    _show(_Page.failed);
  }

  void _open(_Vault vault) => unawaited(
    Navigator.of(context).push(CredentialsScreen.route(vault.source)),
  );

  void _create() => unawaited(
    Navigator.of(context).push(
      CreateFile.route(
        target: CloudStorageSaveTarget(provider: widget.provider, parent: null),
      ),
    ),
  );

  Future<void> _signOut() async {
    if (_isSigningOut) {
      return;
    }
    setState(() => _isSigningOut = true);
    _loads++;
    try {
      await _bloc.clearToken();
      if (mounted) {
        _show(_Page.signIn);
      }
    } catch (error) {
      _logger.severe('Unable to delete the sign-in. ${error.runtimeType}');
      if (mounted) {
        final loc = AppLocalizations.of(context);
        await DialogUtils.showErrorDialog(
          context,
          loc.signOutFailedTitle,
          loc.signOutFailedBody(widget.provider.displayName),
          routeAppend: 'signOutFailed',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSigningOut = false);
      }
    }
  }

  /// The list with a menu for sharing and deleting each vault.
  Future<void> _manage() async {
    final navigator = Navigator.of(context);
    // Somebody can sign out there, or sign in as somebody else.
    _loads++;
    final chosen = await navigator.push(
      CloudStorageSelector.route(widget.provider, CloudStorageOpenConfig()),
    );
    if (!mounted) {
      return;
    }
    if (_bloc.tokenStatus != TokenStatus.confirmed) {
      _show(_Page.signIn);
      return;
    }
    _show(_Page.loading);
    unawaited(_load(openSingle: false));
    if (chosen != null) {
      await navigator.push(CredentialsScreen.route(chosen.fileSource));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return switch (_page) {
      _Page.signIn => CloudSignIn(
        otherWay: SetupTextButton(
          label: loc.cloudVaultsShared,
          onPressed: _openShared,
        ),
        onSignedIn: _signedIn,
        onClose: () => Navigator.of(context).pop(),
      ),
      _Page.loading => SetupScaffold(
        title: loc.cloudVaultsLoading,
        children: const [
          SizedBox(height: 8),
          Center(child: CircularProgressIndicator()),
        ],
      ),
      _Page.failed => _failedPage(loc),
      _Page.vaults when _vaults.isEmpty => _nonePage(loc),
      _Page.vaults => _vaultsPage(loc),
    };
  }

  Widget _failedPage(AppLocalizations loc) => SetupScaffold(
    title: _isOffline ? loc.noConnectionTitle : loc.placeFailedTitle,
    lead: _isOffline
        ? loc.noConnectionText(widget.provider.displayName)
        : loc.cloudVaultsFailed,
    actions: [_menu(loc)],
    children: [
      const SizedBox(height: 8),
      SetupButton(
        label: loc.placeTryAgain,
        onPressed: () {
          _show(_Page.loading);
          unawaited(_load());
        },
      ),
    ],
  );

  Widget _nonePage(AppLocalizations loc) => SetupScaffold(
    title: loc.cloudVaultsNoneTitle,
    lead: switch (_email) {
      final email? => loc.cloudVaultsNone(email),
      null => loc.cloudVaultsNoneUnknown,
    },
    actions: [_menu(loc)],
    children: [
      const SizedBox(height: 8),
      SetupButton(
        label: loc.cloudVaultsOtherAddress,
        busy: _isSigningOut,
        onPressed: _signOut,
      ),
      // Filling in another app must not write.
      if (!AndroidPopupSession.isAutofill) ...[
        const SizedBox(height: 8),
        SetupTextButton(
          label: loc.cloudVaultsCreate,
          onPressed: _isSigningOut ? null : _create,
        ),
      ],
    ],
  );

  Widget _vaultsPage(AppLocalizations loc) => SetupScaffold(
    title: loc.cloudVaultsTitle(_vaults.length),
    lead: _email,
    actions: [_menu(loc)],
    children: [
      for (final vault in _vaults) ...[
        SetupChoice(
          icon: const Icon(AppIcons.file),
          title: vault.source.displayName,
          subtitle: _changed(loc, vault.changedAt),
          onTap: () => _open(vault),
        ),
      ],
    ],
  );

  void _openShared() => unawaited(
    ShareCodeInputDialog.show(context, provider: widget.provider),
  );

  /// What the open page doesn't have a button for.
  Widget _menu(AppLocalizations loc) => PopupMenuButton<VoidCallback>(
    icon: const Icon(AppIcons.more),
    enabled: !_isSigningOut,
    onSelected: (action) => action(),
    itemBuilder: (context) => [
      PopupMenuItem(
        value: _openShared,
        child: Text(loc.cloudVaultsShared),
      ),
      if (_vaults.isNotEmpty && !AndroidPopupSession.isAutofill) ...[
        PopupMenuItem(
          value: _create,
          child: Text(loc.cloudVaultsCreate),
        ),
        PopupMenuItem(
          value: _manage,
          child: Text(loc.cloudVaultsManage),
        ),
      ],
      if (_vaults.isNotEmpty || _page == _Page.failed) ...[
        PopupMenuItem(
          value: _signOut,
          child: Text(loc.cloudVaultsOtherAddress),
        ),
      ],
    ],
  );

  String _changed(AppLocalizations loc, DateTime date) =>
      switch (daysAgo(date)) {
        // The clocks of the server and this device can differ.
        <= 0 => loc.cloudVaultChangedToday(formatTime(context, date)),
        1 => loc.cloudVaultChangedYesterday,
        _ => loc.cloudVaultChangedOn(
          MaterialLocalizations.of(context).formatShortDate(date.toLocal()),
        ),
      };
}
