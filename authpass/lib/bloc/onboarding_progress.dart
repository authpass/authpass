import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:provider/provider.dart';

/// Counts how far people get with their first vault, to find out which step
/// loses them. Later vaults are not counted.
///
/// Only names of steps and fixed outcomes leave the device, and nothing about
/// the password.
class OnboardingProgress {
  OnboardingProgress._(this._analytics, this._appDataBloc, this._isCounted);

  factory OnboardingProgress.of(BuildContext context) => OnboardingProgress._(
    context.read<Analytics>(),
    context.read<AppDataBloc>(),
    context.read<AppData>().isFirstRun,
  );

  final Analytics _analytics;
  final AppDataBloc _appDataBloc;
  final bool _isCounted;

  /// The step is on the screen. If the app ends there, the next start says so.
  void seen(OnboardingStep step) {
    if (!_isCounted) {
      return;
    }
    _analytics.trackOnboarding(step, OnboardingOutcome.seen);
    if (_analytics.enabled.value ?? false) {
      _remember(step);
    }
  }

  void outcome(OnboardingStep step, OnboardingOutcome outcome) {
    if (_isCounted) {
      _analytics.trackOnboarding(step, outcome);
    }
  }

  /// Nothing was left unfinished.
  void finished() {
    if (_isCounted) {
      _remember(null);
    }
  }

  void _remember(OnboardingStep? step) => unawaited(
    _appDataBloc.update((builder, data) => builder.onboardingStep = step?.name),
  );
}
