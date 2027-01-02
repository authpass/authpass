import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

final _logger = Logger('entry_actions');

/// Copies the text which is selected in a text field of the entry in [context].
///
/// The shortcut for copying a password is the one which copies text everywhere
/// else, so a selection comes first. Returns false if there is none. The search
/// field does not count, because the app selects its text by itself.
bool copySelectedText(BuildContext context) {
  final field = FocusManager.instance.primaryFocus?.context
      ?.findAncestorStateOfType<EditableTextState>();
  if (field == null || field.widget.obscureText) {
    return false;
  }
  var isInEntry = false;
  field.context.visitAncestorElements((element) {
    isInEntry = element == context;
    return !isInEntry;
  });
  if (!isInEntry) {
    return false;
  }
  final TextEditingValue(:selection, :text) = field.textEditingValue;
  if (!selection.isValid || selection.isCollapsed) {
    return false;
  }
  unawaited(
    _copyAndSay(
      context,
      selection.textInside(text),
      isSecret: SecretTextField.contains(field),
    ),
  );
  return true;
}

Future<void> _copyAndSay(
  BuildContext context,
  String text, {
  required bool isSecret,
}) async {
  await copyText(text, isSecret: isSecret);
  if (context.mounted) {
    context.showSnackBar(AppLocalizations.of(context).copiedToClipboard);
  }
}

Future<void> openEntryUrl(BuildContext context, String url) async {
  context.events.trackEntryAction(EntryActionType.openUrl);
  final loc = AppLocalizations.of(context);
  String? openError;
  Object? cause;
  try {
    var parsed = Uri.parse(url);
    if (!parsed.hasScheme) {
      parsed = Uri.parse('http://$url'); // NON-NLS
    }
    if (await DialogUtils.openUrl(parsed.toString())) {
      if (context.mounted) {
        context.showSnackBar(loc.launchedUrl(url));
      }
    } else {
      openError = loc.unableToLaunchUrlNoHandler;
    }
  } catch (e, stackTrace) {
    cause = e;
    openError = e.toString();
    _logger.severe('Unable to open url.', e, stackTrace);
  }
  if (openError != null && context.mounted) {
    await DialogUtils.showErrorDialog(
      context,
      loc.unableToLaunchUrlTitle,
      loc.unableToLaunchUrlDescription(url, openError),
      error: cause,
    );
  }
}
