import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import '../desktop_browser.dart';
import '../local_channel.dart';
import '../main.dart' show DemoConnection;
import '../pairing.dart';
import '../presence.dart';
import '../smoke.dart' show smoke;
import 'security.dart';
import 'system.dart';

final _system = LinuxSystem();

Future<void> initialize() async {
  // The machine of the automated test has no desktop that locks the screen.
  if (!smoke) {
    await _system.watchSession();
  }
  demoChannel = LocalChannel(
    'authpass/chrome-demo/linux', // NON-NLS
    KeyringPairingStore(),
    _system,
    simulated: smoke,
  );
  if (smoke) {
    // The runner starts with an empty configuration folder. Test the same
    // registration and removal as in the settings.
    final browser = DesktopBrowser.firefox.available
        ? DesktopBrowser.firefox
        : DesktopBrowser.chrome;
    for (final remove in [0, 0, 1, 1, 0]) {
      if (_system.registerHost(remove, browser) != 1 ||
          _system.hostStatus(browser) != (remove == 1 ? 3 : 1)) {
        exit(66);
      }
    }
    stdout.writeln(
      'Verified Linux registration, removal and repair', // NON-NLS
    );
    stdout.writeln('polkit: ${await _system.canVerify()}'); // NON-NLS
  }
}

void monitor(Demo demo) => _system.onLocked = demo.lock;

// Keeps the lock while AuthPass runs.
late final RandomAccessFile _lock;

/// Only programs of the same user can reach the socket. Each connection is
/// checked again, see [isHelper].
@NonNls
Future<Stream<DemoConnection>> bind(Demo demo) async {
  bool trusted(Socket socket) =>
      isHelper(socket, firefox: demo.browser == DesktopBrowser.firefox);
  final path = socketPath;
  if (path == null) {
    throw const FormatException();
  }
  _lock = File('$path.lock').openSync(mode: FileMode.append);
  _lock.lockSync(FileLock.exclusive);
  if (FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.unixDomainSock) {
    File(path).deleteSync();
  }
  final server = await ServerSocket.bind(
    InternetAddress(path, type: InternetAddressType.unix),
    0,
  );
  return server.map(
    (socket) => DemoConnection(
      socket.map(Uint8List.fromList),
      () async {
        final accepted = trusted(socket);
        if (smoke &&
            !accepted &&
            isHelper(socket, firefox: demo.browser != DesktopBrowser.firefox)) {
          stdout.writeln('rejected-other-helper');
        }
        return accepted;
      },
      () => trusted(socket),
      (bytes) async {
        if (!trusted(socket)) {
          throw const FormatException();
        }
        socket.add(bytes);
        await socket.flush();
      },
      socket.destroy,
    ),
  );
}
