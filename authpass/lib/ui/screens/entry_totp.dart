import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/screens/entry_form.dart';
import 'package:material_ui/material_ui.dart';
import 'package:percent_indicator/circular_percent_indicator.dart';

class OtpFieldEntryEditor extends StatelessWidget {
  const OtpFieldEntryEditor({
    super.key,
    required this.otpCode,
    required this.elapsed,
    required this.period,
  });

  final String otpCode;
  final int elapsed;
  final int period;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return StreamBuilder(
      stream: Stream<void>.periodic(const Duration(seconds: 1)),
      builder: (context, snapshot) {
        return Semantics(
          label: loc.otpEntryLabel,
          child: InputDecorator(
            decoration: entryBoxDecoration(
              prefixIcon: CircularPercentIndicator(
                radius: 12,
                lineWidth: 3,
                percent: 1 - (elapsed / period.toDouble()),
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest,
                progressColor: Theme.of(context).colorScheme.primary,
              ),
            ),
            child: Text(
              otpCode,
              style: AuthPassTheme.monoStyle,
            ),
          ),
        );
      },
    );
  }
}
