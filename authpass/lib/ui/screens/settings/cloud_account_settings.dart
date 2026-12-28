import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/cloud/cloud_vault.dart';
import 'package:authpass/ui/screens/mail/mail_actions.dart';
import 'package:authpass/ui/screens/mail/mail_overview.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/settings/cloud_address_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_devices_settings.dart';
import 'package:authpass/ui/widgets/cloud_address.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:collection/collection.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('cloud_account_settings');

/// The account at AuthPass Cloud: its address, vaults, attachments, mail and
/// devices, signing out and deleting it.
class CloudAccountSettings extends StatefulWidget {
  const CloudAccountSettings({
    super.key,
    required this.onVaultSelected,
    required this.onAttachments,
    required this.onDevices,
    required this.onAddress,
    this.onMail,
  });

  /// Leads to the page about a vault which is open.
  final ValueChanged<FileSource> onVaultSelected;

  /// Leads to the attachments in AuthPass Cloud.
  final VoidCallback onAttachments;

  /// Leads to the devices which are signed in.
  final VoidCallback onDevices;

  /// Leads to changing the address.
  final VoidCallback onAddress;

  /// Leads to the mail. Null if there is no way from here.
  final VoidCallback? onMail;

  @override
  State<CloudAccountSettings> createState() => _CloudAccountSettingsState();
}

class _CloudAccountSettingsState extends State<CloudAccountSettings>
    with WidgetsBindingObserver {
  late AuthPassCloudBloc _bloc;
  Stream<CloudStatus?>? _status;
  bool _isSignedIn = false;

  /// Whether the server doesn't accept the sign-in any more.
  bool _hasEnded = false;

  /// Whether somebody opened the page for deleting the account.
  bool _wasDeleting = false;

  /// Null until they are loaded once.
  List<CloudVault>? _vaults;
  Object? _error;

  /// Null until they are loaded once. Without them there is still their page.
  CloudDevices? _devices;

  /// Counts up, so that only the last answer counts, and none after signing
  /// out.
  int _loads = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Perhaps back from deleting the account in the browser.
    if (state == AppLifecycleState.resumed && _isSignedIn) {
      _loadAgain();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bloc = context.watch<AuthPassCloudBloc>();
    final isSignedIn = _bloc.tokenStatus == TokenStatus.confirmed;
    if (isSignedIn == _isSignedIn) {
      return;
    }
    _isSignedIn = isSignedIn;
    _loads++;
    _vaults = null;
    _devices = null;
    _error = null;
    _status = isSignedIn ? _bloc.cloudStatus : null;
    if (isSignedIn) {
      _hasEnded = false;
      unawaited(_load());
      // They can be from hours ago.
      unawaited(_bloc.refreshAccount());
      // Whoever shows it hears about it.
      _bloc.reloadAccount().ignore();
    }
  }

  Future<void> _load() async {
    final load = ++_loads;
    final provider = context
        .read<CloudStorageBloc>()
        .availableCloudStorage
        .whereType<AuthPassCloudProvider>()
        .firstOrNull;
    if (provider == null) {
      return;
    }
    unawaited(_loadDevices(provider, load));
    try {
      final files = await provider.listVaults();
      if (mounted && load == _loads) {
        final appData = context.read<AppData>();
        setState(() {
          _error = null;
          _vaults = [
            for (final file in files) ...[
              CloudVault(provider, file, appData),
            ],
          ];
        });
      }
    } catch (error) {
      // Without details, which can have the answer of the server.
      _logger.info('Unable to list the vaults. ${error.runtimeType}');
      if (!mounted || load != _loads) {
        return;
      }
      setState(() => _error = error);
      if (error is CloudSignInRequiredException) {
        await _forgetSignIn();
      }
    }
  }

  Future<void> _loadDevices(AuthPassCloudProvider provider, int load) async {
    try {
      final devices = CloudDevices(await provider.listDevices());
      if (mounted && load == _loads) {
        setState(() => _devices = devices);
      }
    } catch (error) {
      _logger.info('Unable to list the devices. ${error.runtimeType}');
    }
  }

  /// The server doesn't accept it any more.
  Future<void> _forgetSignIn() async {
    setState(() => _hasEnded = true);
    try {
      if (_wasDeleting) {
        await _bloc.forgetLastEmail();
      }
      await _bloc.clearToken();
    } catch (error) {
      _logger.warning('Unable to forget the sign-in. ${error.runtimeType}');
    }
  }

  void _loadAgain() {
    setState(() => _error = null);
    unawaited(_load());
    unawaited(_bloc.refreshAccount());
    // Whoever shows it hears about it.
    _bloc.reloadAccount().ignore();
  }

  Future<void> _open(CloudVault vault) async {
    final open = context.read<OpenedKdbxFiles>().values.firstWhereOrNull(
      (opened) => opened.fileSource == vault.source,
    );
    if (open != null) {
      widget.onVaultSelected(open.fileSource);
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

  Future<void> _delete() async {
    _wasDeleting = true;
    await DialogUtils.openUri(
      Uri.parse(
        _bloc.featureFlags.authpassCloudUri!,
      ).resolve('user/delete'), // NON-NLS
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (!_isSignedIn) {
      return _signedOut(loc);
    }
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        CloudAddressBuilder(
          builder: (context, address) => ListTile(
            leading: const Icon(AppIcons.user),
            title: Text(address ?? AppConstants.authPassCloud),
            subtitle: Text(loc.cloudAccountSignedIn),
          ),
        ),
        const Divider(),
        ..._vaultTiles(loc),
        ListTile(
          leading: const Icon(AppIcons.attachment),
          title: Text(loc.cloudAccountAttachments),
          onTap: widget.onAttachments,
        ),
        MailBuilder(
          builder: (context, overview) => StreamBuilder(
            stream: _status,
            builder: (context, status) {
              final addresses = overview.addresses;
              final unread = status.data?.messagesUnread ?? 0;
              return ListTile(
                leading: const Icon(AppIcons.email),
                title: Text(
                  addresses == null
                      ? loc.navMail
                      : loc.cloudAccountAddresses(addresses.length),
                ),
                subtitle: unread == 0
                    ? null
                    : Text(loc.cloudAccountNewMail(unread)),
                onTap: widget.onMail,
              );
            },
          ),
        ),
        ListTile(
          leading: const Icon(AppIcons.devices),
          title: Text(loc.cloudDevicesTitle),
          subtitle: switch (_devices) {
            final devices? => Text(devices.summary(loc)),
            null => null,
          },
          onTap: widget.onDevices,
        ),
        ListTile(
          leading: const Icon(AppIcons.edit),
          title: Text(loc.cloudAddressTitle),
          subtitle: switch (_bloc.account?.addressChange) {
            final change? => Text(
              loc.cloudAddressWaits(accountDay(context, change.changesAt)),
            ),
            null => null,
          },
          onTap: widget.onAddress,
        ),
        const Divider(),
        ListTile(
          leading: const Icon(AppIcons.signOut),
          title: Text(loc.mailSignOut),
          onTap: () => signOutOfCloud(context),
        ),
        ListTile(
          leading: Icon(AppIcons.delete, color: colors.error),
          title: Text(loc.cloudAccountDelete),
          titleTextStyle: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: colors.error),
          subtitle: Text(loc.cloudAccountDeleteHow),
          onTap: _delete,
        ),
      ],
    );
  }

  List<Widget> _vaultTiles(AppLocalizations loc) {
    final vaults = _vaults;
    final error = _error;
    if (vaults == null && error == null) {
      return [
        ListTile(
          leading: const SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          title: Text(loc.cloudVaultsLoading),
        ),
      ];
    }
    return [
      if (error != null) ...[
        ListTile(
          leading: const Icon(AppIcons.refresh),
          title: Text(
            error is StorageUnreachableException
                ? loc.noConnectionTitle
                : loc.cloudAccountVaultsFailed,
          ),
          subtitle: Text(loc.placeTryAgain),
          onTap: _loadAgain,
        ),
      ],
      if (error == null && vaults!.isEmpty) ...[
        ListTile(
          leading: const Icon(AppIcons.file),
          title: Text(loc.cloudAccountNoVault),
        ),
      ],
      for (final vault in vaults ?? const <CloudVault>[]) ...[
        ListTile(
          leading: const Icon(AppIcons.file),
          title: Text(vault.source.displayName),
          subtitle: Text(vault.changed(context)),
          onTap: () => _open(vault),
        ),
      ],
    ];
  }

  Widget _signedOut(AppLocalizations loc) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_hasEnded ? loc.cloudAccountEnded : loc.cloudAccountAbout),
        const SizedBox(height: 20),
        SetupButton(
          label: loc.cloudAccountSignIn,
          onPressed: () => Navigator.of(
            context,
            rootNavigator: true,
          ).push(AuthPassCloudAuthScreen.route()),
        ),
      ],
    ),
  );
}
