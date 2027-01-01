import 'dart:async';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/mail/mail_overview.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('mail_actions');

/// Runs [action], and tells if it does not work. What was tapped can be gone
/// by then. Returns whether it worked.
Future<bool> tryMailAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  final loc = AppLocalizations.of(context);
  final app = Navigator.of(context, rootNavigator: true).context;
  try {
    await action();
    return true;
  } catch (error, stackTrace) {
    _logger.warning('Something did not work with mail.', error, stackTrace);
    if (app.mounted) {
      await DialogUtils.showErrorDialog(
        app,
        loc.genericErrorDialogTitle,
        loc.genericErrorDialogBody(error),
        error: error,
      );
    }
    return false;
  }
}

Future<void> forwardMail(BuildContext context, EmailMessage message) async {
  final bloc = context.read<AuthPassCloudBloc>();
  final loc = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  if (await tryMailAction(context, () => bloc.forwardMail(message))) {
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(loc.mailForwarded)));
  }
}

Future<void> markMailUnread(BuildContext context, EmailMessage message) {
  final bloc = context.read<AuthPassCloudBloc>();
  final navigation = context.read<AppNavigation>();
  if (navigation.openMail?.id == message.id) {
    // Or else it would be read again.
    navigation.setOpenMail(null);
  }
  return tryMailAction(context, () => bloc.markMail(message, isRead: false));
}

/// Hides [message], and deletes it as soon as nobody can undo that any more.
Future<void> deleteMail(BuildContext context, EmailMessage message) async {
  final bloc = context.read<AuthPassCloudBloc>();
  final navigation = context.read<AppNavigation>();
  final loc = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final app = Navigator.of(context, rootNavigator: true).context;
  if (navigation.openMail?.id == message.id) {
    navigation.setOpenMail(null);
  }
  bloc.hideMail(message);
  var undone = false;
  // This also deletes what was waiting before.
  messenger.removeCurrentSnackBar();
  await messenger
      .showSnackBar(
        SnackBar(
          content: Text(loc.mailDeleted),
          duration: const Duration(seconds: 7),
          persist: false,
          action: SnackBarAction(
            label: loc.undoButtonLabel,
            onPressed: () {
              undone = true;
              bloc.restoreMail(message);
            },
          ),
        ),
      )
      .closed;
  if (!undone && app.mounted) {
    await tryMailAction(app, () => bloc.deleteMail(message));
  }
}

/// Signs out of AuthPass Cloud. Afterwards there is no mail.
Future<void> signOutOfCloud(BuildContext context) async {
  final bloc = context.read<AuthPassCloudBloc>();
  final loc = AppLocalizations.of(context);
  // Deletes what was waiting for that, which is not possible afterwards.
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  // Remembers the address, if nothing needed it so far.
  bloc.loadAccountEmail().ignore();
  // Null if they didn't load.
  final addresses = bloc.mailboxList.valueOrNull?.mailboxes
      ?.where((address) => !address.isDisabled)
      .length;
  final confirmed = await DialogUtils.showConfirmDialog(
    context: context,
    params: ConfirmDialogParams(
      title: loc.mailSignOutTitle,
      content: [
        loc.cloudSignOutVaults,
        // Whoever has none doesn't need to hear about them.
        ...switch (addresses) {
          null => [loc.cloudSignOutMailUnknown],
          0 => const [],
          _ => [loc.cloudSignOutMail(addresses)],
        },
      ].join(CharConstants.newLine * 2),
      positiveButtonText: loc.mailSignOut,
    ),
  );
  if (confirmed && context.mounted) {
    await tryMailAction(context, bloc.clearToken);
  }
}

/// Turns [address] on or off.
Future<void> setReceivesMail(
  BuildContext context,
  OwnAddress address, {
  required bool receives,
}) async {
  final bloc = context.read<AuthPassCloudBloc>();
  final loc = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  if (await tryMailAction(
    context,
    () => bloc.updateMailbox(address.mailbox, isDisabled: !receives),
  )) {
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            receives
                ? loc.mailAddressTurnedOn(address.name)
                : loc.mailAddressTurnedOff(address.name),
          ),
        ),
      );
  }
}

enum _DeleteAddress { delete, turnOff }

/// Asks before it deletes [address], together with its mail.
Future<void> deleteAddress(
  BuildContext context,
  OwnAddress address,
  MailOverview overview,
) async {
  final bloc = context.read<AuthPassCloudBloc>();
  final navigation = context.read<AppNavigation>();
  final loc = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final answer = await showDialog<_DeleteAddress>(
    context: context,
    routeSettings: const RouteSettings(name: '/dialog/mail/delete_address'),
    builder: (context) {
      final navigator = Navigator.of(context);
      return AlertDialog(
        title: Text(loc.mailDeleteAddressTitle(address.name)),
        scrollable: true,
        content: Text(
          [
            address.address,
            [
              if (overview.mail.hasMore) ...[
                loc.mailDeleteAddressAllMail,
              ] else ...[
                loc.mailDeleteAddressMail(overview.mailTo(address).length),
              ],
              if (address.isOff) ...[
                loc.mailDeleteAddressFinalOff,
              ] else ...[
                loc.mailDeleteAddressFinal,
              ],
            ].join(CharConstants.space),
          ].join(CharConstants.newLine * 2),
        ),
        actions: [
          TextButton(
            onPressed: navigator.pop,
            child: Text(loc.cancel),
          ),
          if (!address.isOff) ...[
            TextButton(
              onPressed: () => navigator.pop(_DeleteAddress.turnOff),
              child: Text(loc.mailTurnOffInstead),
            ),
          ],
          FilledButton(
            onPressed: () => navigator.pop(_DeleteAddress.delete),
            child: Text(loc.deleteAction),
          ),
        ],
      );
    },
  );
  if (answer == null || !context.mounted) {
    return;
  }
  if (answer == _DeleteAddress.turnOff) {
    await setReceivesMail(context, address, receives: false);
    return;
  }
  if (await tryMailAction(context, () => bloc.deleteMailbox(address.mailbox))) {
    if (navigation.section == AppSection.mail &&
        (navigation.mailAddress == address.address ||
            navigation.openMail?.mailboxEntryUuid == address.mailbox.id)) {
      navigation.showMail();
    }
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(loc.mailAddressDeleted)));
  }
}
