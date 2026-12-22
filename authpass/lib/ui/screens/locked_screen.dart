import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:logging/logging.dart';
import 'package:provider/provider.dart';

final _logger = Logger('locked_screen');

class AutoLockNotice extends StatelessWidget {
  const AutoLockNotice({
    super.key,
    required this.reason,
    required this.timeout,
    required this.retained,
    this.recoveryMessage,
  });

  final LockReason reason;
  final IdleTimeout timeout;
  final bool retained;
  final String? recoveryMessage;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final detail = switch (reason) {
      LockReason.inactivity => loc.autoLockedIdle(timeout.storedMinutes),
      LockReason.system => loc.autoLockedSystem,
      LockReason.sleep => loc.autoLockedSleep,
      LockReason.manual => null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (detail != null) ...[
          Text(
            loc.autoLockedTitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(detail, textAlign: TextAlign.center),
        ],
        if (retained) ...[
          Text(
            recoveryMessage ?? loc.autoLockedChanges,
            textAlign: TextAlign.center,
          ),
        ] else if (reason == LockReason.inactivity) ...[
          Text(loc.autoLockedPreferences, textAlign: TextAlign.center),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}

class LockedScreen extends StatelessWidget {
  const LockedScreen({super.key, this.notice});

  final AutoLockNotice? notice;

  static MaterialPageRoute<void> route() => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/lock'),
    builder: (context) => LockedScreen(),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final kdbxBloc = context.watch<KdbxBloc>();

    final quickUnlock = kdbxBloc.hasQuickUnlockOpen();
    if (!quickUnlock && notice == null) {
      _logger.fine('hasQuickUnlock: false');
      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        if (context.mounted) {
          SelectFileScreen.navigate(context);
        }
      });
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text(Env.AuthPass),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.max,
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    FaIcon(
                      FontAwesomeIcons.lock,
                      size: 128,
                      color: Theme.of(
                        context,
                      ).primaryColor.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 16),
                    if (notice case final message?) ...[message],
                    PrimaryButton(
                      onPressed: () {
                        SelectFileScreen.navigate(context);
                      },
                      child: Text(loc.unlock),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (quickUnlock) ...[
            Container(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).padding.bottom,
              ),
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () async {
                  await kdbxBloc.closeAllFiles(clearQuickUnlock: true);
                  if (context.mounted) {
                    await SelectFileScreen.navigate(context);
                  }
                },
                child: Text(loc.closePasswordFiles.toUpperCase()),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
