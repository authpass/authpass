import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/group_list.dart';
import 'package:authpass/ui/widgets/duplicate_uuid_repair.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:kdbx/kdbx.dart';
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
    openError = e.toString();
    _logger.severe('Unable to open url.', e, stackTrace);
  }
  if (openError != null && context.mounted) {
    await DialogUtils.showErrorDialog(
      context,
      loc.unableToLaunchUrlTitle,
      loc.unableToLaunchUrlDescription(url, openError),
    );
  }
}

/// Moves [entry] into [toGroup], or into a group which the user picks.
Future<void> moveEntryToGroup(
  BuildContext context,
  KdbxEntry entry, {
  KdbxGroup? toGroup,
}) async {
  final loc = AppLocalizations.of(context);
  final file = entry.file;
  // Both outlive this screen, like the snack bar and its undo button.
  final messenger = ScaffoldMessenger.of(context);
  final newGroup =
      toGroup ??
      (await Navigator.of(context).push(
        GroupListFlat.route(
          {entry.parent!},
          groupListMode: GroupListMode.singleSelect,
          rootGroup: file.body.rootGroup,
        ),
      ))?.firstOrNull;
  if (newGroup == null ||
      !context.mounted ||
      // A merge can have deleted the entry meanwhile.
      !entry.isInGroup(file.body.rootGroup)) {
    return;
  }
  final oldGroup = entry.parent;
  try {
    file.move(entry, newGroup);
  } on KdbxDuplicateUuidException catch (e, trace) {
    // The target group already holds another entry with this uuid, so the
    // move was refused before it changed anything. Restoring an entry from
    // the recycle bin comes through here too, which is the likeliest way
    // into this for a vault which needs repairing.
    _logger.warning('Unable to move ${entry.uuid}', e, trace);
    offerDuplicateUuidRepairForFile(context, file);
    return;
  }
  messenger.showSnackBar(
    SnackBar(
      content: Text(loc.movedEntryToGroup(newGroup.name.get()!)),
      action: SnackBarAction(
        label: loc.undoButtonLabel,
        onPressed: () {
          try {
            file.move(entry, oldGroup!);
          } on KdbxDuplicateUuidException catch (e, trace) {
            _logger.warning('Unable to undo moving ${entry.uuid}', e, trace);
            offerDuplicateUuidRepairForFile(context, file);
          }
        },
      ),
    ),
  );
}
