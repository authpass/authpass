import 'dart:async';

import 'package:authpass/autofill/autofill_switch.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/paper/paper_screen.dart';
import 'package:authpass/ui/screens/second_place_screen.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/utils/platform.dart';
import 'package:clock/clock.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The one next step for a vault which was created here, with the key which
/// fills up on the way.
class SetupCard extends StatefulWidget {
  const SetupCard({super.key, required this.progress, required this.task});

  final SetupProgress progress;
  final SetupTask task;

  /// The first of [vaults] which has something to suggest.
  static SetupCard? next(List<SetupProgress> vaults) {
    final now = clock.now();
    for (final progress in vaults) {
      if (progress.next(now) case final task?) {
        return SetupCard(
          key: ValueKey((progress.vault.fileSource.uuid, task)),
          progress: progress,
          task: task,
        );
      }
    }
    return null;
  }

  @override
  State<SetupCard> createState() => _SetupCardState();
}

class _SetupCardState extends State<SetupCard> with FutureTaskStateMixin {
  @override
  void initState() {
    super.initState();
    final name = widget.task.name;
    if (widget.progress.setup.seen.contains(name)) {
      return;
    }
    // Once, however often somebody comes back to the list.
    _count(OnboardingOutcome.seen);
    // Not while building.
    scheduleMicrotask(() {
      if (mounted) {
        _update((b) => b.seen.add(name));
      }
    });
  }

  Future<void> _update(void Function(VaultSetupBuilder b) updates) => context
      .read<AppDataBloc>()
      .updateSetup(widget.progress.vault.fileSource.uuid, updates);

  void _count(OnboardingOutcome outcome) {
    if (widget.progress.setup.isFirst) {
      context.read<Analytics>().trackOnboarding(widget.task.step, outcome);
    }
  }

  Future<void> _putOff() async {
    _count(OnboardingOutcome.later);
    final loc = AppLocalizations.of(context);
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(loc.setupPutOff)));
    await _update((b) {
      b
        ..putOff.add(widget.task.name)
        ..putOffAt = clock.now().toUtc();
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (title, text, action) = switch (widget.task) {
      SetupTask.login => (
        loc.setupLoginTitle,
        loc.setupLoginText,
        loc.setupLoginAction,
      ),
      SetupTask.autofill => (
        loc.setupAutofillTitle,
        loc.setupAutofillText,
        loc.setupAutofillAction,
      ),
      SetupTask.place => (
        onlyHereText(loc),
        loc.setupPlaceText,
        loc.setupPlaceAction,
      ),
      SetupTask.paper => (
        loc.setupPaperTitle,
        loc.setupPaperText,
        loc.setupPaperAction,
      ),
    };
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Material(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                children: [
                  _KeyParts(parts: widget.progress.keyParts),
                  // An empty vault has nothing else to show.
                  if (widget.task != SetupTask.login) ...[
                    PositionedDirectional(
                      top: 0,
                      end: 0,
                      child: IconButton(
                        color: Colors.white,
                        tooltip: loc.setupNotNow,
                        icon: const Icon(AppIcons.close, size: 20),
                        onPressed: asyncTaskCallback(
                          (progress) => _putOff(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 14),
              SetupButton(
                label: action,
                busy: task != null,
                onPressed: () => startSetupTask(
                  context,
                  widget.progress,
                  widget.task,
                  run: (saving) => asyncRunTask(
                    (progress) => saving,
                    label: loc.saving,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// For example "This vault is only on this phone".
String onlyHereText(AppLocalizations loc) {
  if (AuthPassPlatform.isWeb) {
    return loc.setupPlaceBrowser;
  }
  return AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS
      ? loc.setupPlacePhone
      : loc.setupPlaceComputer;
}

/// Leads to [task]. If that takes a moment, [run] shows it and its errors.
void startSetupTask(
  BuildContext context,
  SetupProgress progress,
  SetupTask task, {
  required void Function(Future<void> running) run,
}) {
  switch (task) {
    case SetupTask.login:
      Actions.maybeInvoke(context, NewEntryIntent());
    case SetupTask.autofill:
      run(AutofillSwitch.turnOn(context));
    case SetupTask.place:
      Navigator.of(
        context,
        rootNavigator: true,
      ).push(SecondPlaceScreen.route(progress));
    case SetupTask.paper:
      Navigator.of(
        context,
        rootNavigator: true,
      ).push(PaperScreen.route(progress));
  }
}

/// The key, and what its three parts stand for.
class _KeyParts extends StatelessWidget {
  const _KeyParts({required this.parts});

  final Set<KeyPart> parts;

  static const _maxTextScale = 1.6;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        for (final (text, part) in [
          (loc.setupPartPassword, KeyPart.top),
          (loc.setupPartLogin, KeyPart.middle),
          (loc.setupPartPlace, KeyPart.bottom),
        ]) ...[
          _Part(text: text, isDone: parts.contains(part)),
        ],
      ],
    );
    final large = MediaQuery.textScalerOf(context).scale(16) / 16;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AuthPassTheme.brandColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        // Leaves room for the button in the corner.
        padding: const EdgeInsetsDirectional.fromSTEB(18, 18, 40, 18),
        child: Row(
          children: [
            // Beside large text there is no room for a picture.
            if (large <= _maxTextScale) ...[
              KeyLogo(height: 72, parts: parts),
              const SizedBox(width: 20),
            ],
            Expanded(child: texts),
          ],
        ),
      ),
    );
  }
}

class _Part extends StatelessWidget {
  const _Part({required this.text, required this.isDone});

  final String text;
  final bool isDone;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: isDone,
    child: Row(
      children: [
        Icon(
          isDone ? AppIcons.check : AppIcons.time,
          size: 18,
          color: Colors.white,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: isDone ? Colors.white : AuthPassTheme.keyOnBrand[1],
              fontWeight: isDone ? FontWeight.w600 : null,
            ),
          ),
        ),
      ],
    ),
  );
}
