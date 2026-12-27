import 'package:authpass/bloc/app_data.dart';

/// When to ask for the master password of a vault which opens without typing
/// it. People keep a password when they type it now and then, with pauses which
/// get longer: 1, 3, 7 and 14 days after creating the vault, and then once a
/// month.
abstract final class Practise {
  static const _pauses = [1, 2, 4, 7];
  static const _lastPause = 30;

  /// How many days there are until the next time, once somebody typed the
  /// password [count] times.
  static int daysAfter(int count) =>
      count < _pauses.length ? _pauses[count] : _lastPause;

  /// A little less, or somebody who opens the vault at eight every day would be
  /// asked a day later each time.
  static Duration _pause(int days) => Duration(days: days, hours: -4);

  static DateTime nextAt(VaultSetup setup) =>
      setup.practiseAt ?? setup.createdAt.add(_pause(daysAfter(0)));

  static bool isDue(VaultSetup setup, DateTime now) {
    if (setup.practiseOff ?? false) {
      return false;
    }
    final next = nextAt(setup);
    return !now.isBefore(next) ||
        // The clock was wrong back then.
        next.difference(now) > const Duration(days: _lastPause + 1);
  }

  /// Somebody typed the password. Doing that before it is time moves the next
  /// time, but the pauses only get longer after a real one.
  static void typed(VaultSetupBuilder b, DateTime now) {
    final setup = b.build();
    final count = (setup.practised ?? 0) + (_isTime(setup, now) ? 1 : 0);
    b
      ..practised = count
      ..practiseAt = now.toUtc().add(_pause(daysAfter(count)));
  }

  static bool _isTime(VaultSetup setup, DateTime now) =>
      !now.isBefore(nextAt(setup));

  /// Asks again tomorrow.
  static void later(VaultSetupBuilder b, DateTime now) =>
      b.practiseAt = now.toUtc().add(_pause(1));

  /// There is a new password.
  static void startAgain(VaultSetupBuilder b, DateTime now) => b
    ..practised = 0
    ..practiseAt = now.toUtc().add(_pause(daysAfter(0)));
}
