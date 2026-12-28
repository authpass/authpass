import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/open_vault_screen.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  static const routeName = '/onboarding'; // NON-NLS

  static MaterialPageRoute<void> route() => MaterialPageRoute(
    settings: const RouteSettings(name: routeName),
    builder: (context) => const OnboardingScreen(),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final events = context.read<Analytics>().events;
    return SetupScaffold(
      title: loc.setupHeadline,
      lead: loc.setupLead,
      children: [
        VaultChoices(
          onCreate: events.trackOnboardingNew,
          onOpen: events.trackOnboardingExisting,
        ),
        const _Statistics(),
      ],
    );
  }
}

/// Tells that steps are counted before the first one is, and can stop it.
/// Never asks somebody to share statistics who doesn't.
class _Statistics extends StatefulWidget {
  const _Statistics();

  @override
  State<_Statistics> createState() => _StatisticsState();
}

class _StatisticsState extends State<_Statistics> with FutureTaskStateMixin {
  /// Whether it was turned off right here, so that this can be undone.
  bool _turnedOff = false;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final analytics = context.read<Analytics>();
    return ValueListenableBuilder(
      valueListenable: analytics.enabled,
      builder: (context, enabled, _) {
        // Null in a build which has no statistics.
        if (enabled == null || (!enabled && !_turnedOff)) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                enabled ? loc.setupStatistics : loc.setupStatisticsIsOff,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              TextButton(
                // In line with the text if it doesn't fit beside it.
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: asyncTaskCallback(
                  (progress) async {
                    _turnedOff = enabled;
                    await analytics.setEnabled(!enabled);
                  },
                ),
                child: Text(
                  enabled ? loc.setupStatisticsOff : loc.setupStatisticsUndo,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Creating a vault or opening one, which is all that can be done without one.
class VaultChoices extends StatelessWidget {
  const VaultChoices({
    super.key,
    this.explain = true,
    this.onCreate,
    this.onOpen,
  });

  /// Whether to say who each choice is for.
  final bool explain;

  /// Called before leaving to the next page.
  final VoidCallback? onCreate;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SetupChoice(
          key: const ValueKey('createVault'),
          icon: const Icon(AppIcons.add, size: 26),
          title: explain ? loc.setupNew : loc.setupCreate,
          subtitle: explain ? loc.setupNewHint : null,
          onTap: () {
            onCreate?.call();
            Navigator.of(context).push(CreateFile.route());
          },
        ),
        SetupChoice(
          key: const ValueKey('openVault'),
          icon: const Icon(AppIcons.openFile, size: 26),
          title: loc.setupOpen,
          subtitle: explain ? loc.setupOpenHint : null,
          onTap: () {
            onOpen?.call();
            Navigator.of(context).push(OpenVaultScreen.route());
          },
        ),
      ],
    );
  }
}
