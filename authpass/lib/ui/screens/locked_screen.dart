import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('locked_screen');

class LockedScreen extends StatelessWidget {
  const LockedScreen({super.key, this.idleMinutes});

  /// Set if AuthPass locked by itself after this time without input.
  final int? idleMinutes;

  static MaterialPageRoute<void> route() => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/lock'),
    builder: (context) => const LockedScreen(),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final kdbxBloc = context.watch<KdbxBloc>();

    // Otherwise nobody would learn why it locked.
    if (!kdbxBloc.hasQuickUnlockOpen() && idleMinutes == null) {
      _logger.fine('hasQuickUnlock: false');
      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        SelectFileScreen.navigate(context);
      });
    }
    return Scaffold(
      backgroundColor: colors.lockedSurface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: KeyLogo(
                      height: 100,
                      colors: [
                        colors.keyTop,
                        colors.keyMiddle,
                        colors.keyBottom,
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),
                  Semantics(
                    header: true,
                    child: Text(
                      loc.lockedTitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (idleMinutes case final minutes?) ...[
                    const SizedBox(height: 8),
                    Text(
                      loc.autoLockedIdle(minutes),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 24),
                  SetupButton(
                    icon: AppIcons.lock,
                    label: loc.unlockVaultAction,
                    onPressed: () {
                      SelectFileScreen.navigate(context);
                    },
                  ),
                  const SizedBox(height: 8),
                  // It forgets the passwords for quick unlock.
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: () async {
                      await kdbxBloc.closeAllFiles(clearQuickUnlock: true);
                      if (context.mounted) {
                        await SelectFileScreen.navigate(context);
                      }
                    },
                    child: Text(loc.closePasswordFiles),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
