import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// The native prompt and open file adapter also run outside widget builds.
AppLocalizations get browserStrings => lookupAppLocalizations(
  basicLocaleListResolution(
    WidgetsBinding.instance.platformDispatcher.locales,
    AppLocalizations.supportedLocales,
  ),
);

// Only the Windows smoke build supplies a simulated channel.
MethodChannel demoChannel = const MethodChannel('authpass/chrome-demo');

enum Frequency {
  every,
  recent,
  never;

  String label(AppLocalizations loc) => switch (this) {
    every => loc.chromeEvery,
    recent => loc.chromeRecent,
    never => loc.chromeNever,
  };
}

String get neverWarning => browserStrings.chromeNeverWarning;

// One instance per pairing. Only a successful system check starts a new
// window. Reading a cached approval never extends it.
class MacPresence extends ChangeNotifier {
  MacPresence(this.configured, {Frequency? restored})
    : _frequency = restored ?? Frequency.recent;

  final bool configured;
  Frequency _frequency;
  Frequency get frequency => _frequency;
  int? _lastCheck;
  Object? _operation;
  bool get checking => _operation != null;
  bool _revoked = false;
  bool failed = false;

  /// Whether the last check was for adding a database.
  bool adding = false;

  Future<bool> pair(Frequency selected, String databases) async {
    if (_revoked || checking || !configured) {
      return false;
    }
    final loc = browserStrings;
    if (!await _check(loc.chromePairReason(databases, selected.label(loc)))) {
      return false;
    }
    _frequency = selected;
    return !_revoked;
  }

  /// The [reason] names the request that waits, if there is one.
  Future<bool> unlock([String? reason]) async {
    if (_revoked || checking || !configured) {
      return false;
    }
    return _check(reason ?? browserStrings.chromeUnlockReason);
  }

  /// Asks every time, whatever [frequency] says about filling logins. For
  /// passkeys, and for everything that AuthPass saves.
  Future<bool> always(String reason) async {
    if (_revoked || checking || !configured) {
      return false;
    }
    return _check(reason);
  }

  /// Approves one more database, which [database] names.
  Future<bool> add(String database) async {
    if (_revoked || checking || !configured) {
      return false;
    }
    return _check(browserStrings.chromeAddReason(database), adding: true);
  }

  Future<bool> change(Frequency next) async {
    if (_revoked || checking || !configured) {
      return false;
    }
    if (next.index > frequency.index) {
      final loc = browserStrings;
      final reason = next == Frequency.never
          ? loc.chromeTurnOffReason(neverWarning)
          : loc.chromeReduceReason(next.label(loc));
      if (!await _check(reason)) {
        return false;
      }
    }
    if (_revoked) {
      return false;
    }
    _frequency = next;
    failed = false;
    notifyListeners();
    return true;
  }

  Future<bool> fill(String origin, {bool code = false}) async {
    if (_revoked || checking || !configured) {
      return false;
    }
    if (frequency == Frequency.never) {
      return true;
    }
    return _check(
      code
          ? browserStrings.chromeFillCodeReason(origin)
          : browserStrings.chromeFillReason(origin),
      reuse: frequency == Frequency.recent,
    );
  }

  Future<int> _elapsed() async {
    final milliseconds = await demoChannel.invokeMethod<int>(
      'elapsed', // NON-NLS
    );
    if (milliseconds == null || milliseconds < 0) {
      throw const FormatException();
    }
    return milliseconds;
  }

  Future<bool> _check(
    String reason, {
    bool reuse = false,
    bool adding = false,
  }) async {
    final operation = Object();
    _operation = operation;
    this.adding = adding;
    failed = false;
    notifyListeners();
    try {
      final previous = _lastCheck;
      if (reuse && previous != null) {
        final age = await _elapsed() - previous;
        if (_operation != operation) {
          return false;
        }
        if (age >= 0 && age < const Duration(minutes: 15).inMilliseconds) {
          return true;
        }
      }
      final approved = await demoChannel
          .invokeMethod<bool>('authenticate', reason) // NON-NLS
          .timeout(const Duration(seconds: 60));
      if (_operation != operation) {
        return false;
      }
      if (approved != true) {
        failed = true;
        return false;
      }
      final now = await _elapsed();
      if (_operation != operation) {
        return false;
      }
      _lastCheck = now;
      return true;
    } on Exception {
      if (_operation == operation) {
        failed = true;
        cancel();
      }
      return false;
    } finally {
      if (_operation == operation) {
        _operation = null;
        notifyListeners();
      }
    }
  }

  /// Somebody opened a vault in AuthPass with its password or the system,
  /// which shows just as well who is there as a check.
  Future<void> opened() async {
    final operation = _opened = Object();
    try {
      final now = await _elapsed();
      if (!_revoked && _opened == operation) {
        _lastCheck = now;
      }
    } on Exception {
      // The next fill asks.
    }
  }

  Object? _opened;

  void cancel() {
    if (checking) {
      _operation = null;
      unawaited(
        demoChannel.invokeMethod<void>('cancelAuthentication'), // NON-NLS
      );
      notifyListeners();
    }
  }

  void revoke() {
    _revoked = true;
    lock();
  }

  void lock() {
    _lastCheck = null;
    _opened = null;
    cancel();
  }
}
