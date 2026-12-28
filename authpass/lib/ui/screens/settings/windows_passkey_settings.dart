import 'package:authpass/autofill/windows_passkeys.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Leads to [WindowsPasskeySettings], if this Windows and this build can
/// provide passkeys.
class WindowsPasskeysTile extends StatelessWidget {
  const WindowsPasskeysTile({super.key});

  @override
  Widget build(BuildContext context) {
    final passkeys = context.watch<WindowsPasskeys?>();
    if (passkeys == null || !passkeys.isAvailable) {
      return const SizedBox.shrink();
    }
    final loc = AppLocalizations.of(context);
    return ListTile(
      leading: const Icon(AppIcons.passkey),
      title: Text(loc.passkeys),
      subtitle: Text(_status(loc, passkeys.state)),
      trailing: const Icon(AppIcons.chevronRight),
      onTap: () => Navigator.of(context).push(WindowsPasskeySettings.route()),
    );
  }
}

String _status(AppLocalizations loc, WindowsPasskeyState state) =>
    switch (state) {
      WindowsPasskeyState.off => loc.windowsPasskeysOff,
      WindowsPasskeyState.waiting => loc.windowsPasskeysWaiting,
      WindowsPasskeyState.on => loc.windowsPasskeysOn,
      WindowsPasskeyState.unknown => loc.windowsPasskeysUnknown,
    };

/// Whether Windows asks AuthPass for passkeys, and what that means.
class WindowsPasskeySettings extends StatelessWidget {
  const WindowsPasskeySettings({super.key});

  static Route<void> route() => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/windowsPasskeys'),
    builder: (_) => const WindowsPasskeySettings(),
  );

  Future<void> _turnOn(BuildContext context, WindowsPasskeys passkeys) async {
    final messenger = ScaffoldMessenger.of(context);
    final loc = AppLocalizations.of(context);
    if (!await passkeys.turnOn()) {
      messenger.showSnackBar(
        SnackBar(content: Text(loc.windowsPasskeysRefused)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final passkeys = context.watch<WindowsPasskeys?>()!;
    final state = passkeys.state;
    final registered =
        state == WindowsPasskeyState.on || state == WindowsPasskeyState.waiting;
    return Scaffold(
      appBar: AppBar(title: Text(loc.passkeys)),
      body: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(loc.windowsPasskeysAbout),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(
                    state == WindowsPasskeyState.on
                        ? AppIcons.checkCircle
                        : AppIcons.info,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_status(loc, state))),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!registered) ...[
                    FilledButton(
                      onPressed: () => _turnOn(context, passkeys),
                      child: Text(loc.macAutofillTurnOn),
                    ),
                  ] else ...[
                    if (state == WindowsPasskeyState.waiting) ...[
                      FilledButton(
                        onPressed: passkeys.openSettings,
                        child: Text(loc.windowsPasskeysSettings),
                      ),
                    ] else ...[
                      OutlinedButton(
                        onPressed: passkeys.openSettings,
                        child: Text(loc.windowsPasskeysSettings),
                      ),
                    ],
                    TextButton(
                      onPressed: passkeys.turnOff,
                      child: Text(loc.setupStatisticsOff),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 24),
              Text(
                loc.windowsPasskeysList,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
