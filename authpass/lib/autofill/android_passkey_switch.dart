import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Leads to where Android turns AuthPass on or off for passkeys.
///
/// Android keeps AutoFill and passkeys apart, but has one choice for both, the
/// preferred service. Who chose AuthPass before it had passkeys only has
/// AutoFill, and the page of Android has no switch for the preferred service.
/// Choosing AuthPass once more turns on both.
class AndroidPasskeySwitch {
  const AndroidPasskeySwitch._();

  static Future<void> change(
    BuildContext context, {
    required bool enable,
  }) async {
    final service = AutofillService();
    if (!enable || !await _isPreferred(service)) {
      final opened = await AndroidPopupSession.openPasskeySettings();
      if (!opened && context.mounted) {
        final loc = AppLocalizations.of(context);
        _tell(context, loc.androidAutofillSettingsFailed);
      }
      return;
    }
    if (!context.mounted) {
      return;
    }
    final loc = AppLocalizations.of(context);
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: loc.androidPasskeysChooseTitle,
        content: loc.androidPasskeysChooseBody,
        positiveButtonText: loc.androidPasskeysChooseContinue,
      ),
    );
    if (!confirmed) {
      return;
    }
    try {
      // Android opens no list for an app which is the current service.
      await service.disableAutofillServices();
      await service.requestSetAutofillService();
    } on PlatformException {
      // Whether AutoFill is still on is all that matters.
    }
    if (!await _isPreferred(service)) {
      if (context.mounted) {
        _tell(context, loc.androidPasskeysNotChosen);
      }
    } else if (await AndroidPopupSession.passkeyStatus() == false &&
        context.mounted) {
      _tell(context, loc.androidPasskeysStillOff);
    }
  }

  static Future<bool> _isPreferred(AutofillService service) async {
    try {
      return await service.hasEnabledAutofillServices;
    } on PlatformException {
      return false;
    }
  }

  static void _tell(BuildContext context, String text) =>
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
}
