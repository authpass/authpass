import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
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

  /// The account at AuthPass Cloud, if it is known.
  String? _account;
  bool _isLoadingAccount = false;

  @override
  void initState() {
    super.initState();
    // Other clouds need more than a name to get into them, so there the sheet
    // has room to write.
    if (widget.progress.isInAuthPassCloud) {
      _isLoadingAccount = true;
      unawaited(_loadAccount());
    }
  }

  /// The buttons wait for this, as they move once the account is there. But
  /// not for long, because it can also be written by hand.
  Future<void> _loadAccount() async {
    final account = await widget.progress.vault.fileSource
        .loadStorageAccount()
        .timeout(const Duration(seconds: 3), onTimeout: () => null);
    if (mounted) {
      setState(() {
        _account = account;
        _isLoadingAccount = false;
      });
    }
  }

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
    final isBusy = task != null || _isLoadingAccount;
    final sheet = PaperSheet.of(
      widget.progress,
      loc,
      account: _account,
      isLoadingAccount: _isLoadingAccount,
    );
    return SetupScaffold(
      keyParts: widget.progress.keyParts,
      title: loc.paperTitle,
      lead: _wasPrinted ? loc.paperPrintedLead : loc.paperLead,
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
        // Most people don't have a printer at hand, so a pen comes first.
        SetupButton(
          label: _wasPrinted ? loc.paperFilledIn : loc.paperByHand,
          busy: _isLoadingAccount,
          onPressed: isBusy ? null : _finish,
        ),
        const SizedBox(height: 8),
        KeyedSubtree(
          key: _printKey,
          child: SetupTextButton(
            label: _wasPrinted ? loc.paperPrintAgain : loc.paperPrint,
            onPressed: isBusy ? null : () => unawaited(_print(sheet)),
          ),
        ),
        if (!_wasPrinted &&
            (AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS)) ...[
          Text(
            loc.paperPrintHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

/// Gets the PDF, and where on the screen the button is. Returns false if
/// somebody changed their mind.
typedef PrintSheet = Future<bool> Function(Uint8List pdf, Rect? button);
