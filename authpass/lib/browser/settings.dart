import 'package:authpass/l10n-generated/app_localizations.dart';
// Match the enclosing PreferencesScreen's Material and theme.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Present only when the running app was built with a browser bridge.
class BrowserSettings extends InheritedWidget {
  const BrowserSettings({required this.open, required super.child, super.key});

  /// Opens the AutoFill page. Null if the bridge can't be used.
  final VoidCallback? open;

  /// Whether Chrome can be connected here.
  static bool available(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BrowserSettings>()?.open !=
      null;

  @override
  bool updateShouldNotify(BrowserSettings oldWidget) => open != oldWidget.open;
}

class AutofillSettingsTile extends StatelessWidget {
  const AutofillSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context
        .dependOnInheritedWidgetOfExactType<BrowserSettings>();
    if (settings == null) {
      return const SizedBox.shrink();
    }
    final loc = AppLocalizations.of(context);
    return ListTile(
      leading: const Icon(Icons.password),
      title: Text(loc.autofillPageTitle),
      subtitle: Text(
        settings.open == null ? loc.chromeUnavailable : loc.autofillPageChrome,
      ),
      trailing: const Icon(Icons.chevron_right),
      enabled: settings.open != null,
      onTap: settings.open,
    );
  }
}
