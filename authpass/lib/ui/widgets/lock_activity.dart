import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:flutter/widgets.dart';

/// Main-window commands and credential resets. Never sends input contents.
class LockActivity extends ChangeNotifier {
  LockActivity({
    this.recovery,
    required this.lock,
    required this.userEdit,
    required this.allowCommand,
    required bool Function() canAutofill,
  }) : _canAutofill = canAutofill;

  /// The Android host selects the launcher or detached provider at runtime.
  static bool enabled(Env env) =>
      env.featureAutoLock &&
      !AndroidPopupSession.isLauncher &&
      !AndroidPopupSession.isAutofill;

  final VoidCallback lock;
  final VaultRecovery? recovery;
  final VoidCallback userEdit;
  final bool Function() allowCommand;

  final bool Function() _canAutofill;
  Object _epoch = Object();
  Object get epoch => _epoch;

  /// Main-app availability only. A bridge must still authorize each fill,
  /// cancel on notification, and recheck identity before returning a result.
  /// Reading this never counts as an interaction.
  Object? get autofillSession => _canAutofill() ? _epoch : null;

  void invalidate() {
    _epoch = Object();
    notifyListeners();
  }
}
