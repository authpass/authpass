import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/stub.dart'
    if (dart.library.io) 'package:authpass/browser/panel.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
// Match the enclosing PreferencesScreen's Material and theme.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Present only when the running app was built with a browser bridge.
class BrowserSettings extends InheritedWidget {
  const BrowserSettings({
    required this.open,
    required super.child,
    this.failed = false,
    super.key,
  });

  /// Opens the AutoFill page. Null until the bridge is ready, and after it
  /// stopped.
  final VoidCallback? open;

  /// Whether the bridge couldn't start, or stopped.
  final bool failed;

  /// Whether Chrome can be connected here.
  static bool available(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BrowserSettings>()?.open !=
      null;

  @override
  bool updateShouldNotify(BrowserSettings oldWidget) =>
      open != oldWidget.open || failed != oldWidget.failed;
}

/// Leads to everything about AutoFill on a computer.
class AutofillSettingsTile extends StatelessWidget {
  const AutofillSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final bridge = context
        .dependOnInheritedWidgetOfExactType<BrowserSettings>();
    // Set on a Mac that can fill in Safari and other apps.
    final mac = context.watch<KdbxBloc>().macAutofill != null;
    if (bridge == null && !mac) {
      return const SizedBox.shrink();
    }
    final loc = AppLocalizations.of(context);
    final chrome = bridge?.open;
    return ListTile(
      leading: const Icon(Icons.password),
      title: Text(loc.autofillPageTitle),
      subtitle: Text(
        switch ((mac, chrome != null)) {
          (true, true) => loc.autofillPageMacChrome,
          (true, false) => loc.autofillPageMac,
          (false, false) when bridge!.failed => loc.chromeUnavailable,
          (false, _) => loc.autofillPageChrome,
        },
      ),
      trailing: const Icon(Icons.chevron_right),
      enabled: mac || chrome != null,
      onTap:
          chrome ??
          () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/autofill'),
              builder: (_) =>
                  autofillPanel(chromeFailed: bridge?.failed ?? false),
            ),
          ),
    );
  }
}
