import 'dart:io';

import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import '../desktop_browser.dart';
import '../local_channel.dart';
import 'security.dart' as native;

class WindowsChannel extends LocalChannel {
  WindowsChannel(PairingStore store, {required super.simulated})
    : super(
        'authpass/chrome-demo/windows', // NON-NLS
        store,
        const _Windows(),
      );
}

class _Windows implements DesktopSystem {
  const _Windows();

  @override
  int registerHost(int operation, DesktopBrowser browser) =>
      browser == DesktopBrowser.firefox
      ? native.registerFirefoxHost(operation)
      : native.registerHost(operation);

  @override
  int hostStatus(DesktopBrowser browser) => browser == DesktopBrowser.firefox
      ? native.firefoxHostStatus()
      : native.hostStatus();

  @NonNls
  @override
  Future<void> openGuide(DesktopBrowser browser) async {
    await Process.start(
      browser.windowsExecutable,
      ['https://authpass.app/docs/chrome-autofill/'],
      mode: ProcessStartMode.detached,
    );
  }

  @override
  Future<int> canVerify() => native.hello(0);

  @override
  Future<int> verify(int token, String reason) => native.hello(token, reason);

  @override
  void cancelVerification(int token) => native.cancelHello(token);

  @override
  int elapsed() => native.elapsed();

  @override
  void notifyLock() => native.notifyLock();

  @override
  void activate() => native.activate();

  @override
  void noteFront() => native.noteFront();

  @override
  void dismiss() => native.dismiss();
}
