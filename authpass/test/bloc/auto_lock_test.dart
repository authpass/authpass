import 'package:authpass/bloc/auto_lock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a stored time leads to its choice, anything else to 15 minutes', () {
    for (final option in IdleTimeout.values) {
      expect(IdleTimeout.fromMinutes(option.storedMinutes), option);
    }
    expect(IdleTimeout.fromMinutes(null), IdleTimeout.fifteenMinutes);
    expect(IdleTimeout.fromMinutes(7), IdleTimeout.fifteenMinutes);
  });

  /// Runs [body] with a watch whose last input was when the test started, or
  /// whenever `input` is called.
  void run(
    void Function(
      FakeAsync async,
      IdleWatch watch,
      void Function() input,
      int Function() locks,
    )
    body, {
    IdleTimeout timeout = IdleTimeout.fiveMinutes,
    bool broken = false,
  }) => fakeAsync((async) {
    var last = Duration.zero;
    var locks = 0;
    final watch = IdleWatch(
      idle: () async => broken ? throw Exception() : async.elapsed - last,
      onIdle: () => locks++,
      timeout: timeout,
    );
    body(async, watch, () => last = async.elapsed, () => locks);
    watch.stop();
    expect(async.pendingTimers, isEmpty);
  });

  test('locks once after the time without input', () {
    run((async, watch, input, locks) {
      watch.start();
      async.elapse(const Duration(minutes: 4, seconds: 59));
      expect(locks(), 0);
      async.elapse(const Duration(seconds: 1));
      expect(locks(), 1);
      async.elapse(const Duration(hours: 1));
      expect(locks(), 1);
    });
  });

  test('input in any app starts the time again', () {
    run((async, watch, input, locks) {
      watch.start();
      async.elapse(const Duration(minutes: 4));
      input();
      async.elapse(const Duration(minutes: 4, seconds: 59));
      expect(locks(), 0);
      async.elapse(const Duration(seconds: 1));
      expect(locks(), 1);
    });
  });

  test('a shorter time counts at once, and never means never', () {
    run((async, watch, input, locks) {
      watch.start();
      watch.timeout = IdleTimeout.never;
      async.elapse(const Duration(hours: 1));
      expect(locks(), 0);
      watch.timeout = IdleTimeout.oneMinute;
      async.flushMicrotasks();
      expect(locks(), 1);
    });
  });

  test('a stopped watch never locks', () {
    run((async, watch, input, locks) {
      watch.start();
      async.elapse(const Duration(minutes: 1));
      watch.stop();
      async.elapse(const Duration(hours: 1));
      expect(locks(), 0);
      // Whoever starts it again is there, whatever the system says.
      watch.start();
      async.elapse(const Duration(minutes: 4, seconds: 59));
      expect(locks(), 0);
      async.elapse(const Duration(seconds: 1));
      expect(locks(), 1);
    });
  });

  test('without an answer of the system it asks again later', () {
    run(broken: true, (async, watch, input, locks) {
      watch.start();
      async.elapse(const Duration(hours: 1));
      expect(locks(), 0);
    });
  });
}
