import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/app_bar_menu.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/cloud/cloud_mailbox.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Closes all vaults. They can be opened again with Quick Unlock.
void lockVaults(BuildContext context) {
  context.read<Analytics>().events.trackActionPressed(action: 'lockFiles');
  context.read<KdbxBloc>().closeAllFiles(clearQuickUnlock: false);
  Navigator.of(
    context,
    rootNavigator: true,
  ).pushAndRemoveUntil(LockedScreen.route(), (_) => false);
}

void openVaultDetails(BuildContext context, FileSource vault) {
  context.read<Analytics>().events.trackActionPressed(action: 'manageFile');
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(ManageFileScreen.route(vault));
}

void openAnotherVault(BuildContext context) {
  context.read<Analytics>().events.trackActionPressed(action: 'openFile');
  Navigator.of(context, rootNavigator: true).push(SelectFileScreen.route());
}

/// What AuthPass Cloud offers, if it is available.
AppMenuAction? cloudAction(BuildContext context) {
  final bloc = context.watch<AuthPassCloudBloc>();
  if (bloc.featureFlags.authpassCloud != true) {
    return null;
  }
  final loc = AppLocalizations.of(context);
  final signedIn = bloc.tokenStatus == TokenStatus.confirmed;
  return AppMenuAction(
    icon: AppIcons.cloud,
    title: signedIn
        ? loc.menuItemAuthPassCloudMailboxes
        : loc.menuItemAuthPassCloudAuthenticate,
    onSelected: () => Navigator.of(context, rootNavigator: true).push(
      signedIn
          ? CloudMailboxTabScreen.route()
          : AuthPassCloudAuthScreen.route(),
    ),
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
