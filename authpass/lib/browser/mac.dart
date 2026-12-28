import 'dart:async';

import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import 'look.dart';

final _logger = Logger('browser.mac');

/// What macOS and its AutoFill extension are set to.
class MacAutofillStatus extends ChangeNotifier {
  MacAutofillStatus(this._bloc);

  final KdbxBloc _bloc;
  bool _disposed = false;

  /// Whether AuthPass is turned on in System Settings. Null where the
  /// extension can't be used, and until that is known.
  bool? get enabled => _enabled;
  bool? _enabled;

  int get reuse => _reuse;
  int _reuse = MacAutofill.defaultReuseSeconds;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// The user turns it on and off in System Settings.
  Future<void> refresh() async {
    await _bloc.refreshAutofill();
    if (_bloc.macAutofill == null) {
      return;
    }
    final enabled = await _bloc.autofillIdentities.isEnabled();
    final reuse = await _bloc.autofillMirror.reuseSeconds();
    if (_disposed) {
      return;
    }
    _enabled = enabled ?? false;
    _reuse = reuse;
    notifyListeners();
  }

  Future<void> openSystemSettings() async {
    if (_enabled == true) {
      await _bloc.autofillIdentities.openSettings();
    } else {
      await _bloc.autofillIdentities.requestEnable();
    }
    await refresh();
  }

  /// Returns whether it could be stored.
  Future<bool> setReuse(int seconds) async {
    var stored = true;
    try {
      await _bloc.autofillMirror.setReuseSeconds(seconds);
    } on Exception catch (e, stackTrace) {
      _logger.warning('Unable to store the AutoFill time.', e, stackTrace);
      stored = false;
    }
    await refresh();
    return stored;
  }
}

/// AutoFill in Safari and other apps, which macOS asks AuthPass for.
class MacSettings extends StatelessWidget {
  const MacSettings(this.status, {super.key});

  final MacAutofillStatus status;

  static String _label(AppLocalizations loc, int seconds) => switch (seconds) {
    0 => loc.reuseDisabled,
    30 => loc.timeoutHalfMinute,
    _ => loc.timeoutMinutes(seconds ~/ 60),
  };

  Future<void> _choose(BuildContext context, int seconds) async {
    final messenger = ScaffoldMessenger.of(context);
    final loc = AppLocalizations.of(context);
    if (!await status.setReuse(seconds)) {
      messenger.showSnackBar(SnackBar(content: Text(loc.timeoutUpdateFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final enabled = status.enabled ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        StateHeader(
          AppIcons.computer,
          loc.autofillPlaceSafari,
          details: enabled ? loc.macAutofillOn : loc.macAutofillOff,
          action: OutlinedButton.icon(
            onPressed: () => unawaited(status.openSystemSettings()),
            icon: const Icon(AppIcons.open),
            label: Text(
              enabled ? loc.macAutofillSystemSettings : loc.macAutofillTurnOn,
            ),
          ),
        ),
        if (enabled) ...[
          SettingsCard(
            children: [
              Padding(
                padding: cardPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Text(
                      loc.macAutofillReuseTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    Semantics(
                      label: loc.macAutofillReuseTitle,
                      child: DropdownButton<int>(
                        // Fits large text.
                        isExpanded: true,
                        itemHeight: null,
                        value: status.reuse,
                        items: [
                          for (final seconds in MacAutofill.reuseChoices) ...[
                            DropdownMenuItem(
                              value: seconds,
                              child: Text(_label(loc, seconds)),
                            ),
                          ],
                        ],
                        onChanged: (seconds) {
                          if (seconds != null && seconds != status.reuse) {
                            unawaited(_choose(context, seconds));
                          }
                        },
                      ),
                    ),
                    Hint(loc.macAutofillReuseHelp),
                    Hint(loc.macAutofillSafariHelp),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
