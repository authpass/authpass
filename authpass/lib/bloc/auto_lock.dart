import 'dart:async';

enum IdleTimeout {
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5)),
  fifteenMinutes(Duration(minutes: 15)),
  thirtyMinutes(Duration(minutes: 30)),
  never(null);

  const IdleTimeout(this.duration);

  final Duration? duration;

  /// Stored independently of enum order. Unknown values retain the default.
  int get storedMinutes => duration?.inMinutes ?? -1;

  static IdleTimeout fromMinutes(int? minutes) => values.firstWhere(
    (option) => option.storedMinutes == minutes,
    orElse: () => fiveMinutes,
  );
}

enum LockReason { inactivity, system, sleep, manual }

/// Stopwatch protects against wall-clock rollback. Wall time counts time
/// suspended on platforms whose stopwatch stops in sleep. A forward clock
/// adjustment can lock early, so prefer a continuous native clock when available.
class PortableLockClock {
  PortableLockClock({Duration Function()? elapsed, DateTime Function()? wall})
    : _elapsed = elapsed ?? _stopwatch(),
      _wall = wall ?? DateTime.now;

  static Duration Function() _stopwatch() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  final Duration Function() _elapsed;
  final DateTime Function() _wall;
  Duration _offset = Duration.zero;
  DateTime? _origin;

  Duration now() {
    final elapsed = _elapsed() + _offset;
    final wall = _wall();
    final difference = wall.difference(_origin ??= wall.subtract(elapsed));
    if (difference > elapsed) {
      _offset += difference - elapsed;
      return difference;
    }
    // Rebase after rollback without accumulating clock rounding on each read.
    if (elapsed - difference > const Duration(seconds: 1)) {
      _origin = wall.subtract(elapsed);
    }
    return elapsed;
  }
}

/// One main app session. Supply elapsed time including suspension and sleep.
/// A timer is only a wake-up request. Check again before revealing the UI.
class InactivityLock {
  InactivityLock({
    required Duration Function() now,
    required void Function(LockReason) onLock,
    IdleTimeout timeout = IdleTimeout.fiveMinutes,
  }) : _now = now,
       _onLock = onLock,
       _timeout = timeout;

  final Duration Function() _now;
  final void Function(LockReason) _onLock;
  IdleTimeout _timeout;
  IdleTimeout get timeout => _timeout;
  bool _foreground = true;
  bool _open = false;
  Duration? _lastInput;
  Timer? _timer;

  /// Only the first open and last close change the session. A save, refresh
  /// or additional vault must not restart the timer behind a locked editor.
  void vaultsChanged({required bool open}) {
    if (_open == open) {
      return;
    }
    _open = open;
    _lastInput = open ? _now() : null;
    checkDeadline();
  }

  void setForeground(bool foreground) {
    _foreground = foreground;
    checkDeadline();
  }

  void setTimeout(IdleTimeout timeout) {
    // Applying a longer preference cannot revive an expired session.
    if (_expired(_now())) {
      _lock();
    }
    _timeout = timeout;
    checkDeadline();
  }

  /// Includes edits to the first password prompt and draft verification.
  /// Returns false if the host must discard the triggering input.
  bool interaction() {
    if (!_canAcceptInput()) {
      return false;
    }
    _lastInput = _now();
    // An earlier wake-up will recheck the new deadline. Avoid creating a
    // timer for every keystroke or pointer event.
    if (_timer == null) {
      checkDeadline();
    }
    return true;
  }

  /// Complete verification synchronously while the app is still eligible.
  /// [resume] must check the token and all current vaults.
  bool resumeDrafts(bool Function() resume) {
    if (!_open || !_canAcceptInput() || !resume()) {
      return false;
    }
    _lastInput = _now();
    checkDeadline();
    return true;
  }

  Duration? get _deadline {
    final start = _lastInput;
    final timeout = _timeout.duration;
    return start == null || timeout == null ? null : start + timeout;
  }

  bool _expired(Duration now) {
    final deadline = _deadline;
    return deadline != null && now >= deadline;
  }

  bool _canAcceptInput() {
    if (!_foreground) {
      return false;
    }
    if (_expired(_now())) {
      _lock();
      return false;
    }
    return true;
  }

  void checkDeadline() {
    _timer?.cancel();
    _timer = null;
    final deadline = _deadline;
    if (deadline == null) {
      return;
    }
    final remaining = deadline - _now();
    if (remaining <= Duration.zero) {
      _lock();
      return;
    }
    _timer = Timer(remaining, checkDeadline);
  }

  /// Independent of the idle preference, even during reauthentication.
  void systemLock() => _lock(LockReason.system);
  void sleep() => _lock(LockReason.sleep);
  void manualLock() => _lock(LockReason.manual);

  void _lock([LockReason reason = LockReason.inactivity]) {
    _timer?.cancel();
    _timer = null;
    _lastInput = null;
    _onLock(reason);
  }

  void dispose() {
    _timer?.cancel();
  }
}

enum VaultLockAction { resetPrompt, close, reauthenticate }

/// Tracks one verification attempt for all retained vaults. The host supplies
/// a fresh token on each lock and checks credentials against live vaults.
class VaultLockSession<T extends Object> {
  final _verified = Set<T>.identity();
  int? _token;

  int? get token => _token;

  VaultLockAction lock(
    int token, {
    required bool hasVault,
    required bool preserve,
    bool forFilePicker = false,
  }) {
    _verified.clear();
    if (!hasVault && _token == null) {
      return VaultLockAction.resetPrompt;
    }
    // A write can finish while locked. The editor still needs verification.
    if (_token != null || preserve || forFilePicker) {
      _token = token;
      return VaultLockAction.reauthenticate;
    }
    return VaultLockAction.close;
  }

  void verify(int token, T file) {
    if (token == _token) {
      _verified.add(file);
    }
  }

  bool isVerified(T file) => _verified.contains(file);

  void restart(int token) {
    if (token == _token) {
      _verified.clear();
    }
  }

  /// Recheck the live set after awaiting the platform's approval.
  bool resume(int token, Iterable<T> files) {
    if (token != _token || files.isEmpty || !files.every(isVerified)) {
      return false;
    }
    _verified.clear();
    _token = null;
    return true;
  }
}
