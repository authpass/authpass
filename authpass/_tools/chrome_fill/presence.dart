import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// Only the separate Windows test entry point supplies a simulated channel.
MethodChannel demoChannel = const MethodChannel('authpass/chrome-demo');

enum Frequency {
  every('Before every fill'),
  recent('After 15 minutes'),
  never('Never');

  const Frequency(this.label);
  final String label;
}

const neverWarning =
    'Any program running as you could then read passwords from the databases this browser may fill from.';

// One instance per pairing. Only a successful system check starts a new
// window. Reading a cached approval never extends it.
class MacPresence extends ChangeNotifier {
  MacPresence(this.configured, {Frequency? restored})
    : _frequency =
          restored ?? (configured ? Frequency.recent : Frequency.never);

  final bool configured;
  Frequency _frequency;
  Frequency get frequency => _frequency;
  int? _lastCheck;
  Object? _operation;
  bool get checking => _operation != null;
  bool _revoked = false;
  bool failed = false;

  Future<bool> pair(Frequency selected, String databases) async {
    if (_revoked || checking) {
      return false;
    }
    if (configured) {
      if (!await _check(
        'pair Chrome with $databases (sample data). '
        'Ask before filling: ${selected.label}.',
      )) {
        return false;
      }
    } else if (selected != Frequency.never ||
        await demoChannel.invokeMethod<bool>('configured') != false) {
      return false;
    }
    _frequency = selected;
    return !_revoked;
  }

  Future<bool> unlock() async {
    if (_revoked || checking) {
      return false;
    }
    if (configured) {
      return _check('unlock the paired sample databases for Chrome');
    }
    return await demoChannel.invokeMethod<bool>('configured') == false;
  }

  Future<bool> change(Frequency next) async {
    if (_revoked || checking || !configured) {
      return false;
    }
    if (next.index > frequency.index) {
      final reason = next == Frequency.never
          ? 'turn off authentication for Chrome fills. $neverWarning'
          : 'reduce authentication for Chrome to “${next.label}”';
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

  Future<bool> fill(String origin) async {
    if (_revoked || checking) {
      return false;
    }
    if (frequency == Frequency.never) {
      return true;
    }
    return _check(
      'fill a sample login on $origin',
      reuse: frequency == Frequency.recent,
    );
  }

  Future<int> _elapsed() async {
    final milliseconds = await demoChannel.invokeMethod<int>('elapsed');
    if (milliseconds == null || milliseconds < 0) {
      throw const FormatException();
    }
    return milliseconds;
  }

  Future<bool> _check(String reason, {bool reuse = false}) async {
    final operation = Object();
    _operation = operation;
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
          .invokeMethod<bool>('authenticate', reason)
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

  void cancel() {
    if (checking) {
      _operation = null;
      unawaited(demoChannel.invokeMethod<void>('cancelAuthentication'));
      notifyListeners();
    }
  }

  void revoke() {
    _revoked = true;
    lock();
  }

  void lock() {
    _lastCheck = null;
    cancel();
  }
}
