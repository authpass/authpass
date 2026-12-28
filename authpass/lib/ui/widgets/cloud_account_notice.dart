import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/settings/cloud_address_settings.dart';
import 'package:authpass/ui/widgets/notice.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('cloud_account_notice');

/// Tells above the logins that the address of the account at AuthPass Cloud is
/// going to change, and how to stop that. Every device says so until somebody
/// answers there. Otherwise it asks for another address if the account can't be
/// reached by the one it has.
class CloudAccountNotice extends StatefulWidget {
  const CloudAccountNotice._({
    required this.change,
    required this.navigation,
  });

  /// Null if there is nothing to say.
  static CloudAccountNotice? of(
    AuthPassCloudBloc bloc,
    AppData appData,
    AppNavigation? navigation,
  ) {
    if (bloc.tokenStatus != TokenStatus.confirmed) {
      return null;
    }
    final change = bloc.account?.addressChange;
    if (change != null) {
      final seenAt = appData.accountChangeSeenAt;
      if (seenAt == null || change.requestedAt.isAfter(seenAt)) {
        return CloudAccountNotice._(change: change, navigation: navigation);
      }
      return null;
    }
    return bloc.hasOwnMailAddress &&
            appData.dismissedOwnMailAddress != true &&
            navigation != null
        ? CloudAccountNotice._(change: null, navigation: navigation)
        : null;
  }

  /// Null if it is about the address which the account has.
  final EmailChange? change;

  /// Leads to the settings. Null if there is no way from here.
  final AppNavigation? navigation;

  @override
  State<CloudAccountNotice> createState() => _CloudAccountNoticeState();
}

class _CloudAccountNoticeState extends State<CloudAccountNotice> {
  static const _timeout = Duration(seconds: 30);

  bool _isStopping = false;

  Future<void> _show(SettingsPage page) async {
    final navigation = widget.navigation;
    if (navigation == null || !await confirmLeavingEdit(context)) {
      return;
    }
    navigation
      ..showSection(AppSection.settings)
      ..showSettingsPage(page);
  }

  Future<void> _stop() async {
    setState(() => _isStopping = true);
    final loc = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigation = widget.navigation;
    SnackBar message;
    try {
      final account = await context
          .read<AuthPassCloudBloc>()
          .keepAddress()
          .timeout(_timeout);
      message = SnackBar(
        content: Text(
          [
            loc.cloudAddressKept(account?.email ?? AppConstants.authPassCloud),
            loc.cloudAccountLookAtDevices,
          ].join(CharConstants.space),
        ),
        action: navigation == null
            ? null
            : SnackBarAction(
                label: loc.cloudDevicesTitle,
                // This notice is gone by then.
                onPressed: () => navigation
                  ..showSection(AppSection.settings)
                  ..showSettingsPage(SettingsPage.cloudDevices),
              ),
      );
    } catch (error) {
      // Without details, which can have the answer of the server.
      _logger.warning('Unable to keep the address. ${error.runtimeType}');
      message = SnackBar(content: Text(loc.cloudAddressKeepFailed));
    }
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(message);
    if (mounted) {
      setState(() => _isStopping = false);
    }
  }

  void _setSeen(DateTime requestedAt) => unawaited(
    context.read<AppDataBloc>().update(
      (builder, _) => builder.accountChangeSeenAt = requestedAt.toUtc(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final change = widget.change;
    if (change == null) {
      return Notice(
        icon: AppIcons.email,
        text: loc.cloudAddressOwnNow,
        dismissText: loc.dismissAutofillSuggestionBannerButton,
        onDismiss: () => context.read<AppDataBloc>().update(
          (builder, _) => builder.dismissedOwnMailAddress = true,
        ),
        action: TextButton(
          onPressed: () => _show(SettingsPage.cloudAddress),
          child: Text(loc.cloudAddressTitle),
        ),
      );
    }
    return Notice(
      icon: AppIcons.user,
      text: [
        loc.cloudAddressNotice(
          accountDay(context, change.changesAt),
          change.address,
        ),
        change.isCurrentDevice
            ? loc.cloudAccountAskedHere
            : loc.cloudAccountAskedOn(change.system.name),
        loc.cloudAccountWasIt,
      ].join(CharConstants.space),
      action: Wrap(
        spacing: 8,
        children: [
          TextButton(
            onPressed: _isStopping ? null : _stop,
            child: Text(loc.cloudAccountStop),
          ),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: Colors.transparent,
              foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
            onPressed: _isStopping ? null : () => _setSeen(change.requestedAt),
            child: Text(loc.cloudAccountWasMe),
          ),
        ],
      ),
    );
  }
}
