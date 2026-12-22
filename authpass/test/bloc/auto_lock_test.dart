import 'package:authpass/bloc/auto_lock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('portable clock counts suspension and keeps advancing on rollback', () {
    var wall = DateTime.utc(2026);
    var running = Duration.zero;
    final clock = PortableLockClock(elapsed: () => running, wall: () => wall);
    expect(clock.now(), Duration.zero);
    wall = wall.add(const Duration(minutes: 5));
    expect(clock.now(), const Duration(minutes: 5));
    wall = wall.subtract(const Duration(hours: 1));
    running += const Duration(minutes: 1);
    expect(clock.now(), const Duration(minutes: 6));
    wall = wall.add(const Duration(minutes: 3));
    expect(clock.now(), const Duration(minutes: 9));
  });

  group('Main app inactivity', () {
    test('Never only disables inactivity and preserves other reasons', () {
      final reasons = <LockReason>[];
      final idle = InactivityLock(
        now: () => Duration.zero,
        onLock: reasons.add,
        timeout: IdleTimeout.never,
      );
      idle.vaultsChanged(open: true);
      idle.sleep();
      idle.systemLock();
      idle.manualLock();
      expect(reasons, [LockReason.sleep, LockReason.system, LockReason.manual]);
    });

    test('offers the shared timeouts and defaults to five minutes', () {
      expect(
        IdleTimeout.values.map((option) => option.duration?.inMinutes),
        [1, 5, 15, 30, null],
      );
      fakeAsync((time) {
        var locks = 0;
        final idle = InactivityLock(
          now: () => time.elapsed,
          onLock: (_) => locks++,
        );
        idle.vaultsChanged(open: true);
        time.elapse(const Duration(minutes: 4));
        expect(idle.interaction(), isTrue);
        time.elapse(const Duration(minutes: 4, seconds: 59));
        expect(locks, 0);
        time.elapse(const Duration(seconds: 1));
        expect(locks, 1);
        time.elapse(const Duration(hours: 1));
        expect(locks, 1);
      });
    });

    test('focus changes, resize and save notifications never renew access', () {
      fakeAsync((time) {
        var locks = 0;
        final idle = InactivityLock(
          now: () => time.elapsed,
          onLock: (_) => locks++,
        );
        idle.vaultsChanged(open: true);
        time.elapse(const Duration(minutes: 3));
        idle.setForeground(false);
        expect(idle.interaction(), isFalse);
        time.elapse(const Duration(minutes: 1));
        idle.setForeground(true);
        idle.vaultsChanged(open: true);
        expect(locks, 0);
        time.elapse(const Duration(minutes: 1));
        expect(locks, 1);
      });
    });

    test('resume and the first late input beat a delayed timer', () {
      fakeAsync((time) {
        var elapsed = Duration.zero;
        var locks = 0;
        final idle = InactivityLock(
          now: () => elapsed,
          onLock: (_) => locks++,
          timeout: IdleTimeout.oneMinute,
        );
        idle.vaultsChanged(open: true);
        idle.setForeground(false);
        elapsed = const Duration(hours: 1);
        idle.setForeground(true);
        expect(locks, 1);
        idle.vaultsChanged(open: false);
        idle.vaultsChanged(open: true);
        elapsed += const Duration(minutes: 1);
        expect(idle.interaction(), isFalse);
        expect(locks, 2);
        expect(time.nonPeriodicTimerCount, 0);
      });
    });

    test('Never still resets credentials on every system lock', () {
      fakeAsync((time) {
        var locks = 0;
        final idle = InactivityLock(
          now: () => time.elapsed,
          onLock: (_) => locks++,
          timeout: IdleTimeout.never,
        );
        idle.vaultsChanged(open: true);
        time.elapse(const Duration(days: 1));
        expect(locks, 0);
        idle.systemLock();
        idle.interaction();
        idle.systemLock();
        expect(locks, 2);
        expect(time.nonPeriodicTimerCount, 0);
      });
    });

    test('first prompt and interrupted verification expire independently', () {
      fakeAsync((time) {
        var locks = 0;
        final idle = InactivityLock(
          now: () => time.elapsed,
          onLock: (_) => locks++,
        );
        time.elapse(const Duration(minutes: 5));
        expect(locks, 0);
        idle.interaction();
        time.elapse(const Duration(minutes: 5));
        expect(locks, 1);
        idle.vaultsChanged(open: true);
        idle.systemLock();
        idle.vaultsChanged(open: true);
        time.elapse(const Duration(minutes: 5));
        expect(locks, 2);
        idle.interaction();
        time.elapse(const Duration(minutes: 5));
        expect(locks, 3);
        expect(idle.resumeDrafts(() => true), isTrue);
        time.elapse(const Duration(minutes: 5));
        expect(locks, 4);
      });
    });

    test('a late approval or a longer timeout cannot bypass expiry', () {
      fakeAsync((time) {
        var locks = 0;
        var elapsed = Duration.zero;
        final idle = InactivityLock(
          now: () => elapsed,
          onLock: (_) => locks++,
        );
        idle.vaultsChanged(open: true);
        idle.systemLock();
        idle.interaction();
        idle.setForeground(false);
        expect(idle.resumeDrafts(() => fail('hidden')), isFalse);
        idle.setForeground(true);
        elapsed += const Duration(minutes: 5);
        expect(idle.resumeDrafts(() => fail('expired')), isFalse);
        expect(locks, 2);
        idle.interaction();
        elapsed += const Duration(minutes: 5);
        idle.setTimeout(IdleTimeout.never);
        expect(locks, 3);
        expect(time.nonPeriodicTimerCount, 0);
      });
    });

    test('shortening uses the last input, closing and disposal disarm', () {
      fakeAsync((time) {
        var locks = 0;
        final idle = InactivityLock(
          now: () => time.elapsed,
          onLock: (_) => locks++,
        );
        idle.vaultsChanged(open: true);
        time.elapse(const Duration(minutes: 2));
        idle.setTimeout(IdleTimeout.oneMinute);
        expect(locks, 1);
        idle.vaultsChanged(open: false);
        idle.vaultsChanged(open: true);
        idle.vaultsChanged(open: false);
        expect(time.nonPeriodicTimerCount, 0);
        idle.interaction();
        idle.dispose();
        time.elapse(const Duration(hours: 1));
        expect(locks, 1);
      });
    });
  });

  group('Vault lock', () {
    test('a second timeout invalidates pending platform approval', () {
      fakeAsync((time) {
        final session = VaultLockSession<Object>();
        final vault = Object();
        var token = 0;
        final idle = InactivityLock(
          now: () => time.elapsed,
          onLock: (_) {
            session.lock(++token, hasVault: true, preserve: true);
          },
        );
        idle.vaultsChanged(open: true);
        idle.systemLock();
        idle.interaction();
        session.verify(1, vault);
        time.elapse(const Duration(minutes: 5));
        expect(session.token, 2);
        expect(idle.resumeDrafts(() => session.resume(1, [vault])), isFalse);
        expect(session.isVerified(vault), isFalse);
        session.verify(2, vault);
        session.restart(1);
        expect(idle.resumeDrafts(() => session.resume(2, [vault])), isTrue);
        expect(session.token, isNull);
        time.elapse(const Duration(minutes: 5));
        expect(session.token, 3);
      });
    });

    test('reset the first prompt, close clean vaults, retain a picker', () {
      final session = VaultLockSession<Object>();
      expect(
        session.lock(1, hasVault: false, preserve: false),
        VaultLockAction.resetPrompt,
      );
      expect(
        session.lock(2, hasVault: true, preserve: false),
        VaultLockAction.close,
      );
      expect(
        session.lock(3, hasVault: true, preserve: false, forFilePicker: true),
        VaultLockAction.reauthenticate,
      );
    });

    test('a completed save and a second lock cannot release an editor', () {
      final session = VaultLockSession<Object>();
      final first = Object();
      final second = Object();
      final files = [first, second];
      expect(
        session.lock(1, hasVault: true, preserve: true),
        VaultLockAction.reauthenticate,
      );
      session.verify(1, first);
      expect(session.resume(1, files), isFalse);
      session.verify(1, second);
      expect(
        session.lock(2, hasVault: true, preserve: false),
        VaultLockAction.reauthenticate,
      );
      session.verify(1, first);
      expect(session.resume(1, files), isFalse);
      session.verify(2, second);
      expect(session.resume(2, files), isFalse);
      session.verify(2, first);
      expect(session.resume(2, [...files, Object()]), isFalse);
      expect(session.resume(2, files), isTrue);
      expect(session.resume(2, files), isFalse);
      expect(
        session.lock(3, hasVault: true, preserve: false),
        VaultLockAction.close,
      );
    });
  });
}
