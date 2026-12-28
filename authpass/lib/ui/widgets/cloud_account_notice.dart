import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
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

/// Tells above the logins that the account at AuthPass Cloud is going to be
/// deleted or to get another address, and how to stop that. Every device says so
/// until somebody answers there. It can also ask for another address if the
/// account can't be reached by the one it has.
class CloudAccountNotice extends StatefulWidget {
  const CloudAccountNotice._({
    super.key,
    this.deletion,
    this.change,
    required this.navigation,
  });

  /// What waits to happen to the account. Null if there is nothing to say.
  static CloudAccountNotice? waiting(
    AuthPassCloudBloc bloc,
    AppData appData,
    AppNavigation? navigation,
  ) {
    final account = bloc.tokenStatus == TokenStatus.confirmed
        ? bloc.account
        : null;
    final deletion = account?.deletion;
    if (deletion != null &&
        _isNew(deletion.requestedAt, appData.accountDeletionSeenAt)) {
      return CloudAccountNotice._(
        key: const ValueKey(SettingsPage.cloudDelete),
        deletion: deletion,
        navigation: navigation,
      );
    }
    final change = account?.addressChange;
    if (change != null &&
        _isNew(change.requestedAt, appData.accountChangeSeenAt)) {
      return CloudAccountNotice._(
        key: const ValueKey(SettingsPage.cloudAddress),
        change: change,
        navigation: navigation,
      );
    }
    return null;
  }

  /// Not just later than [seenAt], which can be about another account.
  static bool _isNew(DateTime requestedAt, DateTime? seenAt) =>
      seenAt == null || !requestedAt.isAtSameMomentAs(seenAt);

  /// Null if the account can be reached.
  static CloudAccountNotice? ownAddress(
    AuthPassCloudBloc bloc,
    AppData appData,
    AppNavigation? navigation,
  ) =>
      bloc.tokenStatus == TokenStatus.confirmed &&
          bloc.account?.addressChange == null &&
          bloc.account?.deletion == null &&
          bloc.hasOwnMailAddress &&
          appData.dismissedOwnMailAddress != true &&
          navigation != null
      ? CloudAccountNotice._(navigation: navigation)
      : null;

  /// Without this and [change] it is about the address which the account has.
  final AccountDeletion? deletion;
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

  /// Returns what to say about it, and null if nobody is signed in any more.
  Future<String?> _keep(AppLocalizations loc) async {
    final bloc = context.read<AuthPassCloudBloc>();
    final before = bloc.account;
    if (widget.deletion != null) {
      return await bloc.keepAccount().timeout(_timeout) == null
          ? null
          : loc.cloudDeleteKept;
    }
    return addressKeptText(
      loc,
      before,
      await bloc.keepAddress().timeout(_timeout),
    );
  }

  Future<void> _stop({required bool wasAskedHere}) async {
    setState(() => _isStopping = true);
    final loc = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigation = widget.navigation;
    final isDeletion = widget.deletion != null;
    SnackBar? message;
    try {
      final kept = await _keep(loc);
      if (kept != null) {
        message = SnackBar(
          content: Text(
            [
              kept,
              if (!wasAskedHere) ...[loc.cloudAccountLookAtDevices],
            ].join(CharConstants.space),
          ),
          action: navigation == null || wasAskedHere
              ? null
              : SnackBarAction(
                  label: loc.cloudDevicesTitle,
                  // This notice is gone by then.
                  onPressed: () => navigation
                    ..showSection(AppSection.settings)
                    ..showSettingsPage(SettingsPage.cloudDevices),
                ),
        );
      }
    } on CloudAccountGoneException {
      message = SnackBar(content: Text(loc.cloudDeleteKeepLate));
    } catch (error) {
      // Without details, which can have the answer of the server.
      _logger.warning('Unable to stop it. ${error.runtimeType}');
      message = SnackBar(
        content: Text(
          isDeletion ? loc.cloudDeleteKeepFailed : loc.cloudAddressKeepFailed,
        ),
      );
    }
    if (message != null) {
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(message);
    }
    if (mounted) {
      setState(() => _isStopping = false);
    }
  }

  void _setSeen() => unawaited(
    context.read<AppDataBloc>().update((builder, _) {
      if (widget.deletion case final deletion?) {
        builder.accountDeletionSeenAt = deletion.requestedAt.toUtc();
      } else if (widget.change case final change?) {
        builder.accountChangeSeenAt = change.requestedAt.toUtc();
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (widget.deletion case final deletion?) {
      return _waiting(
        loc,
        loc.cloudDeleteNotice(accountDay(context, deletion.closesAt)),
        system: deletion.system.name,
        wasAskedHere: deletion.isCurrentDevice,
      );
    }
    if (widget.change case final change?) {
      return _waiting(
        loc,
        loc.cloudAddressNotice(
          accountDay(context, change.changesAt),
          change.address,
        ),
        system: change.system.name,
        wasAskedHere: change.isCurrentDevice,
      );
    }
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

  Widget _waiting(
    AppLocalizations loc,
    String text, {
    required String system,
    required bool wasAskedHere,
  }) => Notice(
    icon: AppIcons.user,
    text: [
      text,
      wasAskedHere
          ? loc.cloudAccountAskedHere
          : loc.cloudAccountAskedOn(system),
      loc.cloudAccountWasIt,
    ].join(CharConstants.space),
    action: Wrap(
      spacing: 8,
      children: [
        TextButton(
          onPressed: _isStopping
              ? null
              : () => _stop(wasAskedHere: wasAskedHere),
          child: Text(loc.cloudAccountStop),
        ),
        TextButton(
          style: TextButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
          onPressed: _isStopping ? null : _setSeen,
          child: Text(loc.cloudAccountWasMe),
        ),
      ],
    ),
  );
}
