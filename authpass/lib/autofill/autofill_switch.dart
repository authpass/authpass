import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/utils/platform.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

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

  /// Leads to where the phone turns it on. On iOS before 18, and on Android,
  /// that is outside of AuthPass, so ask [isOn] again when the app comes back.
  static Future<void> turnOn(BuildContext context) async {
    if (AuthPassPlatform.isIOS) {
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
