import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/open_vault_screen.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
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
      ],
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
          title: loc.setupCreate,
          subtitle: explain ? loc.setupCreateHint : null,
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
