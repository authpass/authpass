import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:material_ui/material_ui.dart';

/// For somebody who can't open the mailbox of their account at AuthPass Cloud.
class CloudNoEmailScreen extends StatelessWidget {
  const CloudNoEmailScreen({super.key});

  static Route<void> route() => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/cloudNoEmail'),
    builder: (context) => const CloudNoEmailScreen(),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SetupScaffold(
      title: loc.cloudNoEmailTitle,
      lead: loc.cloudNoEmailLead,
      children: [
        const SizedBox(height: 8),
        SetupHint(
          icon: AppIcons.paper,
          title: loc.cloudNoEmailPaperTitle,
          text: loc.cloudNoEmailPaper,
        ),
        const SizedBox(height: 16),
        SetupHint(
          icon: AppIcons.devices,
          title: loc.cloudNoEmailDeviceTitle,
          text: loc.cloudNoEmailDevice,
        ),
        const SizedBox(height: 16),
        SetupHint(
          icon: AppIcons.email,
          title: loc.cloudNoEmailProviderTitle,
          text: loc.cloudNoEmailProvider,
        ),
        const SizedBox(height: 24),
        SetupButton(
          label: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
