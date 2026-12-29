import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:window_manager/window_manager.dart';

import '../desktop_browser.dart';
import '../local_channel.dart';
import 'registration.dart';
import 'security.dart';
import 'session.dart';

class LinuxSystem implements DesktopSystem {
  LinuxSystem({
    this.pkaction = _pkaction,
    this.pkcheck = _pkcheck,
    this.subject = _self,
  });

  final String pkaction;
  final String pkcheck;

  /// Which process polkit decides about.
  final String Function() subject;

  /// See app.authpass.policy.
  @NonNls
  static const _action = 'app.authpass.chrome';

  // Whole paths, because a folder of the user often comes first in PATH.
  @NonNls
  static const _pkaction = '/usr/bin/pkaction';
  @NonNls
  static const _pkcheck = '/usr/bin/pkcheck';

  void Function()? onLocked;

  /// Locks the access when the user locks the screen or the computer sleeps.
  /// Fails if there is no way to notice, because access would stay open then.
  Future<void> watchSession() => SessionWatch(
    system: DBusClient.system(),
    session: DBusClient.session(),
    uid: int.parse(_uid),
    onLocked: () => onLocked?.call(),
  ).start();

  @NonNls
  static String get _uid => RegExp(
    r'^Uid:\s+(\d+)',
    multiLine: true,
  ).firstMatch(File('/proc/self/status').readAsStringSync())![1]!;

  @override
  void notifyLock() => onLocked?.call();

  HostRegistration _registration(DesktopBrowser browser) =>
      HostRegistration(directory, Platform.environment, browser);

  @override
  int hostStatus([DesktopBrowser browser = DesktopBrowser.chrome]) =>
      _registration(browser).status();

  @override
  int registerHost(
    int operation, [
    DesktopBrowser browser = DesktopBrowser.chrome,
  ]) => _registration(browser).update(operation);

  @NonNls
  @override
  Future<void> openGuide(DesktopBrowser browser) async {
    await Process.start(browser.linuxExecutable, [
      'https://authpass.app/docs/chrome-autofill/',
    ], mode: ProcessStartMode.detached);
  }

  @NonNls
  @override
  Future<int> canVerify() async {
    try {
      final result = await Process.run(pkaction, ['--action-id', _action]);
      return result.exitCode == 0 && !await _approvesWithoutAsking() ? 1 : 0;
    } on IOException {
      return 0;
    }
  }

  /// The administrator can set up polkit like that. Then its approval doesn't
  /// say who is there.
  Future<bool> _approvesWithoutAsking() async {
    final result = await Process.run(pkcheck, _request());
    return result.exitCode == 0;
  }

  @NonNls
  List<String> _request() => ['--action-id', _action, '--process', subject()];

  /// The start time makes sure that this is still about this process.
  @NonNls
  static String _self() {
    final stat = File('/proc/self/stat').readAsStringSync();
    final started = stat.substring(stat.lastIndexOf(')') + 2).split(' ')[19];
    return '$pid,$started,$_uid';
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
    Process? process;
    try {
      // The setup can change while AuthPass runs.
      if (await _approvesWithoutAsking() ||
          _pending != null ||
          _cancelled >= token) {
        return -1;
      }
      process = await Process.start(pkcheck, [
        ..._request(),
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
      // After a cancellation, the next request may have started already.
      if (identical(_pending, process)) {
        _pending = null;
      }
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
