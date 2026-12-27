import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx/practise.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/master_password_change.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:clock/clock.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Asks for the master password of a vault which opened without it, so that
/// nobody forgets it. The vault is open below this page. So nothing can go
/// wrong, and who did forget it can still choose another one.
class PractiseScreen extends StatefulWidget {
  const PractiseScreen({super.key, required this.progress});

  static Route<void> route(SetupProgress progress) => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/practise'),
    builder: (_) => PractiseScreen(progress: progress),
  );

  /// The first vault which opened without its password, and for which it is
  /// time to type it. Not if there is a question about an interrupted save,
  /// which comes first. Practising can wait for the next time.
  static SetupProgress? due(KdbxBloc kdbxBloc, AppData data) {
    if (kdbxBloc.hasUnfinishedSaves) {
      return null;
    }
    final now = clock.now();
    for (final vault in kdbxBloc.openedWithQuickUnlock) {
      final progress = SetupProgress.of(vault, data, autofillOn: null);
      if (progress != null &&
          Practise.isDue(progress.setup, now) &&
          !MasterPasswordRating.isWithoutPassword(vault.kdbxFile)) {
        return progress;
      }
    }
    return null;
  }

  final SetupProgress progress;

  @override
  State<PractiseScreen> createState() => _PractiseScreenState();
}

class _PractiseScreenState extends State<PractiseScreen> {
  final _password = TextEditingController();
  final _focusNode = FocusNode();
  late final Analytics _analytics;
  late final KdbxBloc _kdbxBloc;

  /// What is wrong with what was typed.
  String? _error;
  bool _hasFailed = false;

  /// Whether going away from here means more than "Not today".
  bool _isSettled = false;

  @override
  void initState() {
    super.initState();
    _analytics = context.read<Analytics>();
    _kdbxBloc = context.read<KdbxBloc>();
    _count(OnboardingOutcome.seen);
  }

  @override
  void dispose() {
    _password.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// Locking the vault doesn't come here, so AuthPass asks again after that.
  void _left() {
    if (!_isSettled) {
      _isSettled = true;
      _count(OnboardingOutcome.later);
      _update((b) => Practise.later(b, clock.now()));
    }
  }

  void _count(OnboardingOutcome outcome) => _analytics.countOnboarding(
    widget.progress,
    OnboardingStep.practise,
    outcome,
  );

  void _update(void Function(VaultSetupBuilder b) updates) => unawaited(
    _kdbxBloc.appDataBloc.updateSetup(
      widget.progress.vault.fileSource.uuid,
      updates,
    ),
  );

  /// Syncing can have replaced the file since. Null once it is closed.
  KdbxFile? get _file =>
      _kdbxBloc.fileForFileSource(widget.progress.vault.fileSource)?.kdbxFile;

  @NonNls
  static final _spaces = RegExp(r'\s+');

  void _check() {
    final loc = AppLocalizations.of(context);
    final file = _file;
    final typed = _password.text;
    if (file == null) {
      Navigator.of(context).pop();
      return;
    }
    if (typed.isEmpty) {
      _focusNode.requestFocus();
      return;
    }
    if (!MasterPasswordRating.matches(file, typed)) {
      // Five words can be right, but written in another way.
      final words = typed.trim().toLowerCase().replaceAll(
        _spaces,
        CharConstants.space,
      );
      setState(() {
        _error = MasterPasswordRating.matches(file, words)
            ? loc.passphraseInexact
            : widget.progress.setup.paperAt != null
            ? loc.practiseWrongPaper
            : loc.practiseWrong;
      });
      if (!_hasFailed) {
        _hasFailed = true;
        _count(OnboardingOutcome.failed);
      }
      _focusNode.requestFocus();
      return;
    }
    _isSettled = true;
    _count(
      _hasFailed ? OnboardingOutcome.doneWithHelp : OnboardingOutcome.done,
    );
    unawaited(MasterPasswordRating.rate(file, typed));
    final now = clock.now();
    final updated = widget.progress.setup.rebuild(
      (b) => Practise.typed(b, now),
    );
    _update((b) => Practise.typed(b, now));
    unawaited(
      closeWithMessage(
        context,
        switch (Practise.daysAfter(updated.practised ?? 0)) {
          7 => loc.practiseRightWeek,
          30 => loc.practiseRightMonth,
          final days => loc.practiseRight(days),
        },
      ),
    );
  }

  void _forgot() {
    _isSettled = true;
    _count(OnboardingOutcome.other);
    // Unless there is a new one by then.
    _update((b) => Practise.later(b, clock.now()));
    final navigator = Navigator.of(context);
    if (_file == null) {
      navigator.pop();
      return;
    }
    unawaited(
      navigator.pushReplacement(
        MasterPasswordChangeScreen.route(
          fileSource: widget.progress.vault.fileSource,
        ),
      ),
    );
  }

  void _stop() {
    _isSettled = true;
    _count(OnboardingOutcome.never);
    _update((b) => b.practiseOff = true);
    unawaited(
      closeWithMessage(context, AppLocalizations.of(context).practiseStopped),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _left();
        }
      },
      child: SetupScaffold(
        keyParts: widget.progress.keyParts,
        title: loc.practiseTitle,
        lead: loc.practiseLead,
        children: [
          const SizedBox(height: 20),
          // With several, it has to be clear which password it is.
          if (_kdbxBloc.openedFiles.length > 1) ...[
            Row(
              children: [
                VaultMark(vault: widget.progress.vault),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.progress.vault.fileSource.displayName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          PasswordInputField(
            labelText: loc.inputMasterPasswordText,
            controller: _password,
            focusNode: _focusNode,
            // The keyboard of a phone would hide the other choices.
            autofocus: !AuthPassPlatform.isAndroid && !AuthPassPlatform.isIOS,
            decoration: InputDecoration(
              errorText: _error,
              errorMaxLines: 5,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_error != null) {
                setState(() => _error = null);
              }
            },
            onEditingComplete: _check,
          ),
          const SizedBox(height: 16),
          SetupButton(label: loc.practiseCheck, onPressed: _check),
          const SizedBox(height: 8),
          SetupTextButton(
            label: loc.practiseLater,
            onPressed: () => Navigator.of(context).pop(),
          ),
          SetupTextButton(label: loc.practiseForgot, onPressed: _forgot),
          SetupTextButton(label: loc.practiseStop, onPressed: _stop),
        ],
      ),
    );
  }
}
