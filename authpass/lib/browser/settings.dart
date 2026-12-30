import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/desktop_browser.dart';
import 'package:authpass/browser/stub.dart'
    if (dart.library.io) 'package:authpass/browser/panel.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/utils/platform.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Present only when the running app was built with a browser bridge.
class BrowserSettings extends InheritedWidget {
  const BrowserSettings({
    required this.open,
    required super.child,
    this.failed = false,
    this.connected = false,
    super.key,
  });

  /// Opens the AutoFill page. Null until the bridge is ready, and after it
  /// stopped.
  final VoidCallback? open;

  /// Whether the bridge couldn't start, or stopped.
  final bool failed;

  /// Whether Chrome was paired, even if it can't ask before it is unlocked.
  final bool connected;

  /// [connected], or null if Chrome can't be connected here.
  static bool? connectedOf(BuildContext context) {
    final settings = context
        .dependOnInheritedWidgetOfExactType<BrowserSettings>();
    return settings?.open == null ? null : settings!.connected;
  }

  /// Whether Chrome can be connected here.
  static bool available(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BrowserSettings>()?.open !=
      null;

  @override
  bool updateShouldNotify(BrowserSettings oldWidget) =>
      open != oldWidget.open ||
      failed != oldWidget.failed ||
      connected != oldWidget.connected;
}

/// Opens everything about AutoFill on a computer. It comes over all of the app
/// if there is a bridge, and is a page of its own without.
Future<void> openAutofillPage(BuildContext context) async {
  final bridge = context.getInheritedWidgetOfExactType<BrowserSettings>();
  if (bridge?.open case final open?) {
    open();
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/autofill'),
      builder: (_) => autofillPanel(chromeFailed: bridge?.failed ?? false),
    ),
  );
}

/// What Chrome needs, for when it can't be connected here.
String chromeUnavailable(AppLocalizations loc) => AuthPassPlatform.isLinux
    ? loc.chromeUnavailableLinux
    : loc.chromeUnavailable;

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
      leading: const Icon(AppIcons.autofill),
      title: Text(loc.autofillPageTitle),
      subtitle: Text(
        switch ((mac, chrome != null)) {
          (true, true) when DesktopBrowser.firefox.available =>
            loc.autofillPageMacBrowsers,
          (true, true) => loc.autofillPageMacChrome,
          (true, false) => loc.autofillPageMac,
          (false, false) when bridge!.failed => chromeUnavailable(loc),
          (false, _) when DesktopBrowser.firefox.available =>
            loc.autofillPageBrowsers,
          (false, _) => loc.autofillPageChrome,
        },
      ),
      trailing: const Icon(AppIcons.chevronRight),
      enabled: mac || chrome != null,
      onTap: () => openAutofillPage(context),
    );
  }
}
