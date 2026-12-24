import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
// Match the Material library used by PreferencesScreen.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:provider/provider.dart';

final _logger = Logger('mac_autofill_settings');

/// Shows nothing where the macOS AutoFill extension cannot be used.
class MacAutofillSettings extends StatefulWidget {
  const MacAutofillSettings({super.key});

  @override
  State<MacAutofillSettings> createState() => _MacAutofillSettingsState();
}

class _MacAutofillSettingsState extends State<MacAutofillSettings> {
  late final KdbxBloc _bloc = context.read<KdbxBloc>();
  late final AppLifecycleListener _lifecycle;
  bool? _enabled;
  int? _reuse;

  @override
  void initState() {
    super.initState();
    // The user turns it on and off in System Settings.
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await _bloc.refreshAutofill();
    if (_bloc.macAutofill == null) {
      return;
    }
    final enabled = await _bloc.autofillIdentities.isEnabled();
    final reuse = await _bloc.autofillMirror.reuseSeconds();
    if (mounted) {
      setState(() {
        _enabled = enabled ?? false;
        _reuse = reuse;
      });
    }
  }

  Future<void> _openSystemSettings() async {
    if (_enabled == true) {
      await _bloc.autofillIdentities.openSettings();
    } else {
      await _bloc.autofillIdentities.requestEnable();
    }
    await _refresh();
  }

  Future<void> _chooseReuse(int current) async {
    final loc = AppLocalizations.of(context);
    final choice = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(loc.macAutofillReuseTitle),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                spacing: 12,
                children: [
                  Text(loc.macAutofillReuseHelp),
                  Text(loc.macAutofillSafariHelp),
                ],
              ),
            ),
          ),
          for (final seconds in MacAutofill.reuseChoices) ...[
            ListTile(
              selected: current == seconds,
              leading: Icon(
                current == seconds
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(_label(loc, seconds)),
              onTap: () => Navigator.pop(context, seconds),
            ),
          ],
        ],
      ),
    );
    if (choice == null || choice == current) {
      return;
    }
    try {
      await _bloc.autofillMirror.setReuseSeconds(choice);
    } on Exception catch (e, stackTrace) {
      _logger.warning('Unable to store the AutoFill time.', e, stackTrace);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(loc.timeoutUpdateFailed)));
      }
    }
    await _refresh();
  }

  static String _label(AppLocalizations loc, int seconds) => switch (seconds) {
    0 => loc.reuseDisabled,
    30 => loc.timeoutHalfMinute,
    _ => loc.timeoutMinutes(seconds ~/ 60),
  };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final enabled = _enabled;
    if (enabled == null) {
      return const SizedBox.shrink();
    }
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.password),
          title: Text(loc.macAutofillTitle),
          subtitle: Text(enabled ? loc.macAutofillOn : loc.macAutofillOff),
          trailing: const Icon(Icons.open_in_new),
          onTap: _openSystemSettings,
        ),
        if (_reuse case final reuse? when enabled) ...[
          ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: Text(loc.macAutofillReuseTitle),
            subtitle: Text(_label(loc, reuse)),
            onTap: () => _chooseReuse(reuse),
          ),
        ],
      ],
    );
  }
}
