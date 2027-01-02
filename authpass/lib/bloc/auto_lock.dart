import 'dart:async';

import 'package:clock/clock.dart';

/// After how long without any input AuthPass locks by itself.
enum IdleTimeout {
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5)),
  fifteenMinutes(Duration(minutes: 15)),
  thirtyMinutes(Duration(minutes: 30)),
  never(null);

  const IdleTimeout(this.duration);

  final Duration? duration;

  /// What the app data has, independent of the order here. -1 is [never].
  int get storedMinutes => duration?.inMinutes ?? -1;

  static IdleTimeout fromMinutes(int? minutes) => values.firstWhere(
    (option) => option.storedMinutes == minutes,
    orElse: () => fifteenMinutes,
  );
}

/// Calls [onIdle] once nobody used the computer for the [timeout]. It counts
/// what the system says about input in all apps, as somebody who works in the
/// browser still needs the vaults.
class IdleWatch {
  IdleWatch({
    required this.idle,
    required this.onIdle,
    required IdleTimeout timeout,
  }) : _timeout = timeout;

  /// How long ago the last input was, in any app.
  final Future<Duration> Function() idle;
  final void Function() onIdle;

  IdleTimeout _timeout;
  IdleTimeout get timeout => _timeout;
  set timeout(IdleTimeout value) {
    if (value != _timeout) {
      _timeout = value;
      unawaited(_check());
    }
  }

  /// Since [start]. Somebody was there then, even if the system didn't count
  /// that as input, for example from another computer.
  final _started = clock.stopwatch();

  bool _running = false;
  Timer? _timer;
  int _checks = 0;

  void start() {
    if (!_running) {
      _running = true;
      _started
        ..reset()
        ..start();
      unawaited(_check());
    }
  }

  void stop() {
    _running = false;
    _checks++;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _check() async {
    final check = ++_checks;
    _timer?.cancel();
    _timer = null;
    if (!_running || _timeout.duration == null) {
      return;
    }
    Duration passed;
    try {
      passed = await idle();
    } on Exception {
      // Without an answer, the whole time has to pass again.
      passed = Duration.zero;
    }
    final limit = _timeout.duration;
    if (!_running || check != _checks || limit == null) {
      return;
    }
    if (passed > _started.elapsed) {
      passed = _started.elapsed;
    }
    if (passed >= limit) {
      stop();
      onIdle();
      return;
    }
    _timer = Timer(limit - passed, () => unawaited(_check()));
  }
}
