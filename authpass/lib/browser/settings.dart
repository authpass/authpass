import 'package:authpass/l10n-generated/app_localizations.dart';
// Match the enclosing PreferencesScreen's Material and theme.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Present only when the running app was built with a browser bridge.
class BrowserSettings extends InheritedWidget {
  const BrowserSettings({required this.open, required super.child, super.key});

  final VoidCallback? open;

  @override
  bool updateShouldNotify(BrowserSettings oldWidget) => open != oldWidget.open;
}

class ChromeSettingsTile extends StatelessWidget {
  const ChromeSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context
        .dependOnInheritedWidgetOfExactType<BrowserSettings>();
    if (settings == null) {
      return const SizedBox.shrink();
    }
    final loc = AppLocalizations.of(context);
    return ListTile(
      leading: const Icon(Icons.web),
      title: Text(loc.chromeAutofill),
      subtitle: Text(
        settings.open == null ? loc.chromeUnavailable : loc.chromeManage,
      ),
      trailing: const Icon(Icons.chevron_right),
      enabled: settings.open != null,
      onTap: settings.open,
    );
  }
}
