import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/paper/paper_sheet.dart';
import 'package:authpass/ui/screens/paper/print_sheet.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/platform.dart';
import 'package:clock/clock.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('paper_screen');

/// A sheet to write the master password on.
class PaperScreen extends StatefulWidget {
  const PaperScreen({
    super.key,
    required this.progress,
    this.print = printSheet,
  });

  static Route<void> route(SetupProgress progress) => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/paper'),
    builder: (_) => PaperScreen(progress: progress),
  );

  final SetupProgress progress;
  final PrintSheet print;

  @override
  State<PaperScreen> createState() => _PaperScreenState();
}

class _PaperScreenState extends State<PaperScreen> with FutureTaskStateMixin {
  final _printKey = GlobalKey();
  bool _wasPrinted = false;
  bool _hasFailed = false;

  Future<void> _print(PaperSheet sheet) => asyncRunTask((_) async {
    final analytics = context.read<Analytics>();
    final textDirection = Directionality.of(context);
    final button = _printKey.currentContext?.findRenderObject() as RenderBox?;
    final position = button == null
        ? null
        : button.localToGlobal(Offset.zero) & button.size;
    var wasPrinted = false;
    try {
      wasPrinted = await widget.print(
        await sheet.toPdf(textDirection),
        position,
      );
      if (!wasPrinted) {
        return;
      }
    } catch (error, stackTrace) {
      // Without details, which can have the path.
      _logger.warning(
        'Unable to print the sheet. ${error.runtimeType}',
        null,
        stackTrace,
      );
    }
    if (widget.progress.setup.isFirst) {
      analytics.trackOnboarding(
        OnboardingStep.paper,
        wasPrinted ? OnboardingOutcome.printed : OnboardingOutcome.failed,
      );
    }
    if (mounted) {
      setState(() {
        _wasPrinted = _wasPrinted || wasPrinted;
        _hasFailed = !wasPrinted;
      });
    }
  });

  Future<void> _finish() => asyncRunTask((_) async {
    await context.read<AppDataBloc>().updateSetup(
      widget.progress.vault.fileSource.uuid,
      (b) => b.paperAt = clock.now().toUtc(),
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isBusy = task != null;
    final sheet = PaperSheet.of(widget.progress, loc);
    void print() => unawaited(_print(sheet));
    return SetupScaffold(
      keyParts: widget.progress.keyParts,
      title: loc.paperTitle,
      lead: loc.paperLead,
      children: [
        const SizedBox(height: 4),
        PaperSheetView(sheet: sheet),
        if (_hasFailed) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              loc.paperFailed,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        KeyedSubtree(
          key: _printKey,
          child: _wasPrinted
              ? SetupButton(label: loc.paperFilledIn, onPressed: _finish)
              : SetupButton(
                  icon: AppIcons.print,
                  label: loc.paperPrint,
                  busy: isBusy,
                  onPressed: print,
                ),
        ),
        if (!_wasPrinted &&
            (AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS)) ...[
          const SizedBox(height: 10),
          Text(
            loc.paperPrintHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 8),
        if (_wasPrinted) ...[
          SetupTextButton(
            label: loc.paperPrintAgain,
            onPressed: isBusy ? null : print,
          ),
        ] else ...[
          SetupTextButton(
            label: loc.paperByHand,
            onPressed: isBusy ? null : _finish,
          ),
        ],
      ],
    );
  }
}

/// Gets the PDF, and where on the screen the button is. Returns false if
/// somebody changed their mind.
typedef PrintSheet = Future<bool> Function(Uint8List pdf, Rect? button);
