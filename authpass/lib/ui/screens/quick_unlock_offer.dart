import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/bloc/onboarding_progress.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/platform.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// What quick unlock is on this device. Computers without Touch ID only keep
/// the password in their key store.
({String title, String hint}) quickUnlockTexts(AppLocalizations loc) {
  if (AuthPassPlatform.isLinux || AuthPassPlatform.isWindows) {
    return (title: loc.quickUnlockComputer, hint: loc.quickUnlockComputerHint);
  }
  return (
    title: AuthPassPlatform.isMacOS
        ? loc.quickUnlockTouchId
        : loc.quickUnlockBiometric,
    hint: loc.quickUnlockHint,
  );
}

/// Follows creating a vault, which is open by now. It lies on top of the vault,
/// so going back is the same as not wanting quick unlock.
class QuickUnlockOffer extends StatefulWidget {
  const QuickUnlockOffer({super.key, required this.fileSource, this.progress});

  static Route<void> route(
    FileSource fileSource, [
    OnboardingProgress? progress,
  ]) => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/quickUnlockOffer'),
    builder: (context) => QuickUnlockOffer(
      fileSource: fileSource,
      progress: progress,
    ),
  );

  final FileSource fileSource;

  /// Of creating the first vault.
  final OnboardingProgress? progress;

  @override
  State<QuickUnlockOffer> createState() => _QuickUnlockOfferState();
}

class _QuickUnlockOfferState extends State<QuickUnlockOffer> {
  bool _busy = false;
  bool _enabled = false;
  late final AppDataBloc _appDataBloc;

  @override
  void initState() {
    super.initState();
    _appDataBloc = context.read<KdbxBloc>().appDataBloc;
    widget.progress?.seen(OnboardingStep.quickUnlock);
  }

  @override
  void dispose() {
    widget.progress
      ?..outcome(
        OnboardingStep.quickUnlock,
        _enabled ? OnboardingOutcome.done : OnboardingOutcome.later,
      )
      ..finished();
    if (!_enabled) {
      unawaited(
        _appDataBloc.updateSetup(
          widget.fileSource.uuid,
          (b) => b.paperFirst = true,
        ),
      );
    }
    super.dispose();
  }

  Future<void> _enable() async {
    setState(() => _busy = true);
    final enabled = await context.read<KdbxBloc>().enableQuickUnlock(
      widget.fileSource,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _enabled = enabled;
    });
    if (enabled && ModalRoute.isCurrentOf(context) == true) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final (:title, :hint) = quickUnlockTexts(loc);
    return SetupScaffold(
      keyParts: const {KeyPart.top},
      title: loc.quickUnlockTitle,
      lead: hint,
      children: [
        const SizedBox(height: 8),
        SetupButton(
          icon: AuthPassPlatform.isLinux || AuthPassPlatform.isWindows
              ? AppIcons.key
              : AppIcons.biometric,
          label: title,
          busy: _busy,
          onPressed: _enable,
        ),
        const SizedBox(height: 8),
        SetupTextButton(
          label: loc.quickUnlockNotNow,
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
