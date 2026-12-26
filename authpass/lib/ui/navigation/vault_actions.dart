import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/app_bar_menu.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Asks before something closes the open entry, if it has an unsaved edit.
Future<bool> confirmLeavingEdit(BuildContext context) async =>
    AppNavigation.current?.hasUnsavedEdit?.call() != true ||
    await EntryDetailsScreen.confirmDiscard(context);

/// Closes all vaults. They can be opened again with Quick Unlock.
Future<void> lockVaults(BuildContext context) async {
  if (!await confirmLeavingEdit(context) || !context.mounted) {
    return;
  }
  context.read<Analytics>().events.trackActionPressed(action: 'lockFiles');
  unawaited(context.read<KdbxBloc>().closeAllFiles(clearQuickUnlock: false));
  unawaited(
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushAndRemoveUntil(LockedScreen.route(), (_) => false),
  );
}

/// Shows the page about [vault], in the settings if there are any.
void openVaultDetails(BuildContext context, FileSource vault) {
  context.read<Analytics>().events.trackActionPressed(action: 'manageFile');
  if (AppNavigation.current case final navigation?) {
    navigation.showVault(vault);
    return;
  }
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(ManageFileScreen.route(vault));
}

/// Opening a vault starts again with the list, and closes the open entry.
/// [onLeave] closes what [context] is in, once nothing keeps the user there.
Future<void> openAnotherVault(
  BuildContext context, {
  VoidCallback? onLeave,
}) async {
  if (!await confirmLeavingEdit(context) || !context.mounted) {
    return;
  }
  context.read<Analytics>().events.trackActionPressed(action: 'openFile');
  final navigator = Navigator.of(context, rootNavigator: true);
  onLeave?.call();
  await navigator.push(SelectFileScreen.route());
}

/// Whether AuthPass Cloud receives mail for somebody who is signed in.
bool hasMail(BuildContext context) {
  final bloc = context.watch<AuthPassCloudBloc>();
  return bloc.featureFlags.authpassCloud == true &&
      bloc.tokenStatus == TokenStatus.confirmed;
}

/// Signs in to AuthPass Cloud, if it is available and nobody is signed in.
AppMenuAction? cloudSignInAction(BuildContext context) {
  final available =
      context.watch<AuthPassCloudBloc>().featureFlags.authpassCloud == true;
  if (!available || hasMail(context)) {
    return null;
  }
  return AppMenuAction(
    icon: AppIcons.cloud,
    title: AppLocalizations.of(context).menuItemAuthPassCloudAuthenticate,
    onSelected: () => Navigator.of(
      context,
      rootNavigator: true,
    ).push(AuthPassCloudAuthScreen.route()),
  );
}

/// Marks [child] while there are unread messages in AuthPass Cloud.
class CloudBadge extends StatelessWidget {
  const CloudBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: context.watch<AuthPassCloudBloc>().cloudStatus,
    builder: (context, status) {
      final unread = status.data?.messagesUnread ?? 0;
      return Badge.count(
        count: unread,
        isLabelVisible: unread > 0,
        backgroundColor: Theme.of(context).colorScheme.primary,
        child: child,
      );
    },
  );
}
