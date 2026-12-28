import 'dart:async';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/screens/mail/mail_actions.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:collection/collection.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('cloud_devices_settings');

/// The devices which are signed in to an account at AuthPass Cloud.
class CloudDevices {
  CloudDevices(this.all)
    : current = all.firstWhereOrNull((device) => device.isCurrent),
      others = [
        for (final device in all) ...[
          if (!device.isCurrent && !_isOlder(device)) ...[device],
        ],
      ],
      older = [
        for (final device in all) ...[
          if (!device.isCurrent && _isOlder(device)) ...[device],
        ],
      ];

  /// In the order of the server.
  final List<UserDevice> all;

  /// The one with this AuthPass.
  final UserDevice? current;
  final List<UserDevice> others;

  /// Sign-ins nobody used since the server notes the use.
  final List<UserDevice> older;

  /// On this day, the server started to note when a device is used.
  static final _useKnownSince = DateTime.utc(2026, 12, 29);

  static bool _isOlder(UserDevice device) =>
      device.lastUsedAt == null && device.signedInAt.isBefore(_useKnownSince);

  /// Whether this is the first device which signed in with a code. Then somebody
  /// should look at the [others], which have signed in with a link.
  bool get isFirstWithCode =>
      all.length > 1 &&
      (current?.withCode ?? false) &&
      all.every((device) => device.isCurrent || !device.withCode);

  /// One line about all of them.
  String summary(AppLocalizations loc) => switch ((others.length, older)) {
    (0, []) => loc.cloudDevicesOnlyThis,
    (0, _) => loc.cloudDevicesThisAndOlder,
    (final count, []) => loc.cloudDevicesOthers(count),
    (final count, _) => loc.cloudDevicesOthersAndOlder(count),
  };
}

String _name(AppLocalizations loc, UserDevice device) =>
    loc.cloudDeviceName(device.system.name);

String _date(BuildContext context, DateTime date) =>
    MaterialLocalizations.of(context).formatShortDate(date.toLocal());

String _used(BuildContext context, UserDevice device) {
  final loc = AppLocalizations.of(context);
  return switch (device.lastUsedAt) {
    null => loc.cloudDeviceSince(_date(context, device.signedInAt)),
    final usedAt => switch (daysAgo(usedAt)) {
      // The clocks of the server and this device can differ.
      <= 0 => loc.cloudDeviceUsedToday,
      1 => loc.cloudDeviceUsedYesterday,
      _ => loc.cloudDeviceUsedOn(_date(context, usedAt)),
    },
  };
}

IconData _icon(UserDeviceSystem system) => switch (system) {
  UserDeviceSystem.android || UserDeviceSystem.ios => AppIcons.phone,
  UserDeviceSystem.macos ||
  UserDeviceSystem.windows ||
  UserDeviceSystem.linux => AppIcons.computer,
  UserDeviceSystem.web => AppIcons.website,
  UserDeviceSystem.unknown => AppIcons.devices,
};

/// A device in a list. [onTap] signs it out.
class CloudDeviceTile extends StatelessWidget {
  const CloudDeviceTile({
    super.key,
    required this.device,
    this.contentPadding,
    this.onTap,
  });

  final UserDevice device;
  final EdgeInsetsGeometry? contentPadding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: contentPadding,
    leading: Icon(_icon(device.system)),
    title: Text(_name(AppLocalizations.of(context), device)),
    subtitle: Text(_used(context, device)),
    onTap: onTap,
  );
}

/// Shows the devices which are signed in to the account, and signs them out.
class CloudDevicesSettings extends StatefulWidget {
  const CloudDevicesSettings({super.key, required this.onSignedOut});

  /// Leads back to the account if nobody is signed in any more.
  final VoidCallback onSignedOut;

  @override
  State<CloudDevicesSettings> createState() => _CloudDevicesSettingsState();
}

class _CloudDevicesSettingsState extends State<CloudDevicesSettings> {
  CloudDevices? _devices;
  Object? _error;
  bool _isSigningOut = false;

  /// Counts up, so that only the last answer counts.
  int _loads = 0;

  /// See [AuthPassCloudBloc.signInMarker].
  Object? _signIn;

  AuthPassCloudProvider get _cloud => context
      .read<CloudStorageBloc>()
      .availableCloudStorage
      .whereType<AuthPassCloudProvider>()
      .first;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bloc = context.watch<AuthPassCloudBloc>();
    if (bloc.tokenStatus != TokenStatus.confirmed) {
      _loads++;
      _devices = null;
      _leave();
    } else if (_loads == 0 || bloc.signInMarker != _signIn) {
      _devices = null;
      unawaited(_load());
    }
    _signIn = bloc.signInMarker;
  }

  void _leave() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      widget.onSignedOut();
    }
  });

  Future<void> _load() async {
    final load = ++_loads;
    _error = null;
    try {
      final devices = await _cloud.listDevices();
      if (mounted && load == _loads) {
        setState(() => _devices = CloudDevices(devices));
      }
    } catch (error) {
      if (!mounted || load != _loads) {
        return;
      }
      if (error is CloudSignInRequiredException) {
        // The page there finds out as well, and says so.
        _leave();
        return;
      }
      // Without details, which can have the answer of the server.
      _logger.info('Unable to list the devices. ${error.runtimeType}');
      setState(() => _error = error);
    }
  }

  void _loadAgain() {
    setState(() => _devices = null);
    unawaited(_load());
  }

  /// What is known about [device], for the question about signing it out.
  String _about(UserDevice device) {
    final loc = AppLocalizations.of(context);
    return [
      _name(loc, device),
      if (device.appVersion case final version?) ...[
        '${AppConstants.authPass} $version', // NON-NLS
      ],
      loc.cloudDeviceSince(_date(context, device.signedInAt)),
      if (device.lastUsedAt != null) ...[_used(context, device)],
    ].join(CharConstants.newLine);
  }

  /// Asks before it signs out the [chosen] devices, or all others. If
  /// [canBeLost], it also asks for that.
  Future<void> _signOut({
    List<UserDevice>? chosen,
    required String title,
    required String about,
    bool canBeLost = false,
  }) async {
    final loc = AppLocalizations.of(context);
    final answer = await showDialog<({bool isLost})>(
      context: context,
      routeSettings: const RouteSettings(name: '/dialog/cloudDeviceSignOut'),
      builder: (context) => _SignOutDialog(
        title: title,
        text: [
          about,
          loc.cloudDeviceSignOutText,
        ].join(CharConstants.newLine * 2),
        canBeLost: canBeLost,
      ),
    );
    if (answer == null || !mounted) {
      return;
    }
    final isLost = answer.isLost;
    setState(() => _isSigningOut = true);
    final messenger = ScaffoldMessenger.of(context);
    String? message;
    try {
      final cloud = _cloud;
      // Another one can have signed in since the list was loaded.
      final all = chosen == null ? await cloud.listDevices() : _devices!.all;
      final devices =
          chosen ??
          [
            for (final device in all) ...[
              if (!device.isCurrent) ...[device],
            ],
          ];
      final ids = {
        for (final device in devices) ...[device.id],
      };
      await cloud.signOutDevices(ids, isLost: isLost);
      message = isLost
          ? loc.cloudDeviceLostDone
          : loc.cloudDevicesSignedOut(devices.length);
      // Loading the list again can fail.
      _devices = CloudDevices([
        for (final device in all) ...[
          if (!ids.contains(device.id)) ...[device],
        ],
      ]);
    } on CloudSignInRequiredException {
      _leave();
    } on StorageUnreachableException {
      message = loc.noConnectionTitle;
    } catch (error) {
      _logger.warning('Unable to sign out a device. ${error.runtimeType}');
      message = loc.cloudDevicesSignOutFailed;
    }
    if (!mounted) {
      return;
    }
    if (message != null) {
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    setState(() => _isSigningOut = false);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final devices = _devices;
    if (devices == null) {
      final error = _error;
      return error == null
          ? const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            )
          : ListTile(
              leading: const Icon(AppIcons.refresh),
              title: Text(
                error is StorageUnreachableException
                    ? loc.noConnectionTitle
                    : loc.cloudDevicesFailed,
              ),
              subtitle: Text(loc.placeTryAgain),
              onTap: _loadAgain,
            );
    }
    final current = devices.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(loc.cloudDevicesAbout),
        ),
        if (current != null) ...[
          ListTile(
            leading: Icon(_icon(current.system)),
            title: Text(loc.cloudDeviceThis(_name(loc, current))),
            subtitle: Text(
              loc.cloudDeviceSince(_date(context, current.signedInAt)),
            ),
            onTap: _isSigningOut ? null : () => signOutOfCloud(context),
          ),
        ],
        for (final device in devices.others) ...[
          CloudDeviceTile(
            device: device,
            onTap: _isSigningOut
                ? null
                : () => _signOut(
                    chosen: [device],
                    title: loc.cloudDeviceSignOutTitle,
                    about: _about(device),
                    // The server only takes that from a device with a code. A
                    // browser has no Quick Unlock.
                    canBeLost:
                        (current?.withCode ?? false) &&
                        device.system != UserDeviceSystem.web,
                  ),
          ),
        ],
        if (devices.older case final older when older.isNotEmpty) ...[
          ListTile(
            leading: const Icon(AppIcons.history),
            title: Text(loc.cloudDevicesOlder(older.length)),
            subtitle: Text(loc.cloudDevicesOlderText),
            onTap: _isSigningOut
                ? null
                : () => _signOut(
                    chosen: older,
                    title: loc.cloudDevicesOlderSignOutTitle,
                    about: loc.cloudDevicesOlderSignOutText,
                  ),
          ),
        ],
        if (devices.others.isNotEmpty || devices.older.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.all(16),
            child: OutlinedButton(
              onPressed: _isSigningOut
                  ? null
                  : () => _signOut(
                      title: loc.cloudDevicesSignOutOthersTitle,
                      about: loc.cloudDevicesSignOutOthersText,
                    ),
              child: Text(loc.cloudDevicesSignOutOthers),
            ),
          ),
        ],
      ],
    );
  }
}

/// Closes with null if somebody doesn't want to sign out the device.
class _SignOutDialog extends StatefulWidget {
  const _SignOutDialog({
    required this.title,
    required this.text,
    required this.canBeLost,
  });

  final String title;
  final String text;

  /// Whether to offer that the device forgets Quick Unlock.
  final bool canBeLost;

  @override
  State<_SignOutDialog> createState() => _SignOutDialogState();
}

class _SignOutDialogState extends State<_SignOutDialog> {
  bool _isLost = false;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.text),
          if (widget.canBeLost) ...[
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _isLost,
              onChanged: (value) => setState(() => _isLost = value ?? false),
              title: Text(loc.cloudDeviceLost),
              subtitle: Text(loc.cloudDeviceLostText),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop((isLost: _isLost)),
          child: Text(loc.mailSignOut),
        ),
      ],
    );
  }
}
