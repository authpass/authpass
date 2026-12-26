import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:window_manager/window_manager.dart';

import '../local_channel.dart';
import 'registration.dart';
import 'security.dart';

class LinuxSystem implements DesktopSystem {
  /// The same Chrome that the helper accepts, see build_host.sh.
  @NonNls
  static const _chrome = '/opt/google/chrome/chrome';

  /// See app.authpass.policy.
  @NonNls
  static const _action = 'app.authpass.chrome';

  void Function()? onLocked;

  /// Locks the access when the user locks the screen or the computer sleeps.
  /// Fails if there is no way to notice, because access would stay open then.
  @NonNls
  Future<void> watchSession() async {
    final system = DBusClient.system();
    if (!await system.nameHasOwner('org.freedesktop.login1')) {
      throw const FormatException();
    }
    DBusSignalStream(
      system,
      interface: 'org.freedesktop.login1.Manager',
      name: 'PrepareForSleep',
    ).listen((_) => onLocked?.call());
    DBusSignalStream(
      system,
      interface: 'org.freedesktop.login1.Session',
      name: 'Lock',
    ).listen((_) => onLocked?.call());
    final session = DBusClient.session();
    for (final name in [
      'org.freedesktop.ScreenSaver',
      'org.gnome.ScreenSaver',
      'org.cinnamon.ScreenSaver',
    ]) {
      DBusSignalStream(session, interface: name, name: 'ActiveChanged').listen((
        signal,
      ) {
        if (signal.values.firstOrNull == const DBusBoolean(true)) {
          onLocked?.call();
        }
      });
    }
  }

  @override
  void notifyLock() => onLocked?.call();

  final _registration = HostRegistration(directory, Platform.environment);

  @override
  int hostStatus() => _registration.status();

  @override
  int registerHost(int operation) => _registration.update(operation);

  @NonNls
  @override
  Future<void> openGuide() async {
    await Process.start(_chrome, [
      'https://authpass.app/docs/chrome-autofill/',
    ], mode: ProcessStartMode.detached);
  }

  @NonNls
  @override
  Future<int> canVerify() async {
    try {
      final result = await Process.run('pkaction', ['--action-id', _action]);
      return result.exitCode == 0 ? 1 : 0;
    } on ProcessException {
      return 0;
    }
  }

  int _cancelled = 0;
  Process? _pending;

  /// The desktop shows the dialog. It says what the policy says, because polkit
  /// lets only the administrator change the text. AuthPass shows the website.
  @NonNls
  @override
  Future<int> verify(int token, String reason) async {
    if (_pending != null || _cancelled >= token) {
      return -1;
    }
    try {
      // The start time makes sure that this is still about this process.
      final stat = File('/proc/self/stat').readAsStringSync();
      final started = stat.substring(stat.lastIndexOf(')') + 2).split(' ')[19];
      final uid = RegExp(
        r'^Uid:\s+(\d+)',
        multiLine: true,
      ).firstMatch(File('/proc/self/status').readAsStringSync())![1];
      final process = await Process.start('pkcheck', [
        '--action-id',
        _action,
        '--process',
        '$pid,$started,$uid',
        '--allow-user-interaction',
      ]);
      _pending = process;
      if (_cancelled >= token) {
        process.kill();
      }
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      final code = await process.exitCode;
      return code == 0 && _cancelled < token ? 1 : -1;
    } on IOException {
      return -1;
    } finally {
      _pending = null;
    }
  }

  @override
  void cancelVerification(int token) {
    _cancelled = token;
    _pending?.kill();
  }

  @NonNls
  @override
  int elapsed() {
    final uptime = File('/proc/uptime').readAsStringSync().split(' ').first;
    return (double.parse(uptime) * 1000).floor();
  }

  // The desktop decides whether AuthPass may come to the front. Some only mark
  // it as waiting.
  @override
  void activate() {
    WindowManager.instance.show();
    WindowManager.instance.focus();
  }

  @override
  void noteFront() {}

  // There is no way to choose the next window. Without AuthPass, it is the one
  // before.
  @override
  void dismiss() => WindowManager.instance.minimize();
}
