import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/utils/platform.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:provider/provider.dart';

final _logger = Logger('autofill_switch');

/// Whether the phone lets AuthPass fill in logins.
class AutofillSwitch {
  const AutofillSwitch._();

  /// Null if there is no such setting, or if the phone doesn't tell.
  static Future<bool?> isOn(KdbxBloc kdbxBloc) async {
    if (AuthPassPlatform.isIOS) {
      // The autofill_service plugin has no iOS implementation — its method
      // channel answers every call with a version string — so asking it here
      // would only throw. iOS keeps the answer in the credential identity
      // store instead.
      return await kdbxBloc.autofillIdentities.isEnabled();
    }
    if (!AuthPassPlatform.isAndroid) {
      return null;
    }
    return switch (await AutofillService().status()) {
      AutofillServiceStatus.enabled => true,
      AutofillServiceStatus.disabled => false,
      _ => null,
    };
  }

  /// Like [isOn], but also for a computer. There it is on if either the system
  /// or a browser can ask AuthPass. Builds again when a browser is connected.
  static Future<bool?> isOnHere(BuildContext context) async {
    final kdbxBloc = context.read<KdbxBloc>();
    final browser = BrowserSettings.connectedOf(context);
    bool? system;
    try {
      system = AuthPassPlatform.isMacOS
          ? await kdbxBloc.autofillIdentities.isEnabled()
          : await isOn(kdbxBloc);
    } catch (error, stackTrace) {
      _logger.warning('Unable to ask for AutoFill.', error, stackTrace);
    }
    return system == null && browser == null
        ? null
        : (system ?? false) || (browser ?? false);
  }

  /// Leads to where the phone turns it on, or to the page about it on a
  /// computer. On iOS before 18, and on Android, that is outside of AuthPass,
  /// so ask [isOn] again when the app comes back.
  static Future<void> turnOn(BuildContext context) async {
    if (!AuthPassPlatform.isIOS && !AuthPassPlatform.isAndroid) {
      await openAutofillPage(context);
    } else if (AuthPassPlatform.isIOS) {
      await context.read<KdbxBloc>().autofillIdentities.requestEnable();
    } else if (AndroidPopupSession.isLauncher) {
      await Navigator.of(
        context,
      ).push(PreferencesScreen.route(page: SettingsPage.autofill));
    } else {
      await AutofillService().requestSetAutofillService();
    }
    _changes.value++;
  }

  /// Tells after [turnOn] that the answer of [isOn] can be another one.
  static ValueListenable<int> get changes => _changes;
  static final _changes = ValueNotifier(0);
}
