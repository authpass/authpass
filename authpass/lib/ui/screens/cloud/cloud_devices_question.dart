import 'dart:async';

import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/settings/cloud_devices_settings.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:collection/collection.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('cloud_devices_question');

/// Asks after the first sign-in with a code whether the devices which are
/// signed in already are known. Fills the whole page.
class CloudDevicesQuestion extends StatefulWidget {
  const CloudDevicesQuestion({
    super.key,
    required this.devices,
    required this.onDone,
  });

  final CloudDevices devices;

  /// Called once somebody answered. Going back is an answer, too, as they are
  /// signed in already.
  final VoidCallback onDone;

  /// Signing in goes on without the question if this takes longer.
  static const _timeout = Duration(seconds: 5);

  /// Returns the devices to ask about, or null if there is no need. Never
  /// throws.
  static Future<CloudDevices?> load(BuildContext context) async {
    final cloud = _provider(context);
    if (cloud == null) {
      return null;
    }
    try {
      final devices = CloudDevices(await cloud.listDevices().timeout(_timeout));
      return devices.isFirstWithCode ? devices : null;
    } catch (error) {
      // The settings still have them.
      _logger.info('Unable to list the devices. ${error.runtimeType}');
      return null;
    }
  }

  static AuthPassCloudProvider? _provider(BuildContext context) => context
      .read<CloudStorageBloc>()
      .availableCloudStorage
      .whereType<AuthPassCloudProvider>()
      .firstOrNull;

  @override
  State<CloudDevicesQuestion> createState() => _CloudDevicesQuestionState();
}

class _CloudDevicesQuestionState extends State<CloudDevicesQuestion> {
  bool _isBusy = false;
  Object? _error;
  bool _isDone = false;

  Future<void> _signOutOthers() async {
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      // Has its own time limit.
      await CloudDevicesQuestion._provider(context)!.signOutDevices([
        for (final device in widget.devices.all) ...[
          if (!device.isCurrent) ...[device.id],
        ],
      ]);
    } on CloudSignInRequiredException {
      // This one was signed out meanwhile. Whatever comes next finds out.
    } catch (error) {
      if (error is! StorageUnreachableException) {
        _logger.warning('Unable to sign out devices. ${error.runtimeType}');
      }
      if (mounted) {
        setState(() {
          _isBusy = false;
          _error = error;
        });
      }
      return;
    }
    if (mounted) {
      _answer();
    }
  }

  void _answer() {
    if (!_isDone) {
      _isDone = true;
      widget.onDone();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final devices = widget.devices;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isBusy) {
          _answer();
        }
      },
      child: SetupScaffold(
        title: loc.cloudDevicesAsk,
        lead: loc.cloudDevicesAskText,
        children: [
          for (final device in devices.others) ...[
            CloudDeviceTile(device: device, contentPadding: EdgeInsets.zero),
          ],
          if (devices.older.isNotEmpty) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(AppIcons.history),
              title: Text(loc.cloudDevicesOlder(devices.older.length)),
              subtitle: Text(loc.cloudDevicesOlderText),
            ),
          ],
          const SizedBox(height: 16),
          if (_error case final error?) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                error is StorageUnreachableException
                    ? loc.noConnectionTitle
                    : loc.cloudDevicesSignOutFailed,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            const SizedBox(height: 12),
          ],
          SetupButton(
            label: loc.cloudDevicesAskYes,
            onPressed: _isBusy ? null : _answer,
          ),
          const SizedBox(height: 8),
          SetupTextButton(
            label: loc.cloudDevicesSignOutOthers,
            onPressed: _isBusy ? null : _signOutOthers,
          ),
          SizedBox(
            height: 4,
            child: _isBusy
                ? LinearProgressIndicator(
                    semanticsLabel: loc.cloudDevicesSignOutOthers,
                  )
                : null,
          ),
          const SizedBox(height: 4),
          Text(
            loc.cloudDevicesSignOutOthersText,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
