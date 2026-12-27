import 'dart:async';

import 'package:authpass/autofill/autofill_switch.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Builds with the [SetupProgress] of all open vaults which were created here,
/// and again whenever something changes.
class SetupProgressBuilder extends StatefulWidget {
  const SetupProgressBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, List<SetupProgress> vaults)
  builder;

  @override
  State<SetupProgressBuilder> createState() => _SetupProgressBuilderState();
}

class _SetupProgressBuilderState extends State<SetupProgressBuilder>
    with WidgetsBindingObserver {
  final _changes = <StreamSubscription<void>>[];

  /// Until the phone answered, nothing is known.
  bool _isReady = false;
  int _questions = 0;
  bool? _autofillOn;
  bool? _browser;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AutofillSwitch.changes.addListener(_askForAutofill);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final browser = BrowserSettings.connectedOf(context);
    if (_questions == 0 || browser != _browser) {
      _browser = browser;
      _askForAutofill();
    }
    _cancel();
    for (final vault in context.watch<OpenedKdbxFiles>().values) {
      _changes.add(
        vault.kdbxFile.dirtyObjectsChanged.listen((_) {
          if (mounted) {
            setState(() {});
          }
        }),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Somebody can have been in the settings of the phone.
      _askForAutofill();
    }
  }

  Future<void> _askForAutofill() async {
    final question = ++_questions;
    final isOn = await AutofillSwitch.isOnHere(context);
    // A later question can be answered first.
    if (mounted && question == _questions) {
      setState(() {
        _isReady = true;
        _autofillOn = isOn;
      });
    }
  }

  void _cancel() {
    for (final change in _changes) {
      change.cancel();
    }
    _changes.clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AutofillSwitch.changes.removeListener(_askForAutofill);
    _cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppData>();
    return widget.builder(context, [
      if (_isReady) ...[
        for (final vault in context.watch<OpenedKdbxFiles>().values) ...[
          ?SetupProgress.of(vault, data, autofillOn: _autofillOn),
        ],
      ],
    ]);
  }
}

/// Remembers what was done, and counts it for the first vault.
class SetupWatcher extends StatefulWidget {
  const SetupWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<SetupWatcher> createState() => _SetupWatcherState();
}

class _SetupWatcherState extends State<SetupWatcher> {
  /// What is being stored already.
  final _noted = <(String uuid, SetupTask task)>{};
  final _checked = <(String uuid, OnboardingCheck check)>{};

  @override
  Widget build(BuildContext context) => SetupProgressBuilder(
    builder: (context, vaults) {
      vaults.forEach(_note);
      return widget.child;
    },
  );

  void _note(SetupProgress progress) {
    final SetupProgress(:setup, :done, :vault) = progress;
    final uuid = vault.fileSource.uuid;
    final newlyDone = done
        .where((task) => !setup.done.contains(task.name))
        .where((task) => _noted.add((uuid, task)))
        .toList();
    final age = clock.now().difference(setup.createdAt).inDays;
    final check = OnboardingCheck.values.lastWhereOrNull(
      (check) => age >= check.days && (setup.checkedDays ?? 0) < check.days,
    );
    final isNewCheck = check != null && _checked.add((uuid, check));
    if (newlyDone.isEmpty && !isNewCheck) {
      return;
    }
    // Not while building.
    scheduleMicrotask(() {
      if (!mounted) {
        return;
      }
      if (setup.isFirst) {
        final analytics = context.read<Analytics>();
        for (final task in newlyDone) {
          analytics.trackOnboarding(task.step, OnboardingOutcome.done);
        }
        if (isNewCheck) {
          analytics.trackOnboardingCheck(check, [
            for (final task in done) ...[task.step],
            if ((setup.practised ?? 0) > 0) ...[
              OnboardingStep.practise,
            ],
          ]);
        }
      }
      unawaited(
        context.read<AppDataBloc>().updateSetup(uuid, (b) {
          b.done.addAll(newlyDone.map((task) => task.name));
          if (isNewCheck) {
            b.checkedDays = check.days;
          }
        }),
      );
    });
  }
}

extension SetupStatistics on Analytics {
  /// Counts what happens on the way of [progress], but only for the first
  /// vault.
  void countOnboarding(
    SetupProgress progress,
    OnboardingStep step,
    OnboardingOutcome outcome,
  ) {
    if (progress.setup.isFirst) {
      trackOnboarding(step, outcome);
    }
  }
}

extension SetupTaskStep on SetupTask {
  OnboardingStep get step => switch (this) {
    SetupTask.login => OnboardingStep.firstLogin,
    SetupTask.autofill => OnboardingStep.autofill,
    SetupTask.place => OnboardingStep.secondPlace,
    SetupTask.paper => OnboardingStep.paper,
  };
}

extension SetupKeyParts on SetupProgress {
  /// How much of the key is there.
  Set<KeyPart> get keyParts => {
    KeyPart.top,
    if (done.contains(SetupTask.login)) ...{
      KeyPart.middle,
    },
    if (done.contains(SetupTask.place)) ...{
      KeyPart.bottom,
    },
  };
}
