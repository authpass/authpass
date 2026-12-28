import 'dart:io';

import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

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
  int registerHost(int operation) => native.registerHost(operation);

  @override
  int hostStatus() => native.hostStatus();

  @NonNls
  @override
  Future<void> openGuide() async {
    // The same Chrome that the helper accepts, see build_host.ps1.
    await Process.start(
      r'C:\Program Files\Google\Chrome\Application\chrome.exe',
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
