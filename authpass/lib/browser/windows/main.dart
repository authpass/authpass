import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../desktop_browser.dart';
import '../frame.dart';
import '../main.dart' show DemoConnection;
import '../pairing.dart';
import '../presence.dart';
import '../smoke.dart' show smoke;
import 'channel.dart';
import 'security.dart';

int _epoch = 0;

// Keep the vault usable without browser controls on older Windows builds
// and when the packaged helper is missing or cannot load.
final storeReady = _prepareStore();

bool _prepareStore() {
  try {
    final prepare = library.lookupFunction<Int32 Function(), int Function()>(
      'prepareStore', // NON-NLS
    );
    return prepare() == 1;
  } on Object {
    return false;
  }
}

Future<void> initialize() async {
  if (!Platform.isWindows || startMonitor() != 1) {
    throw const FormatException();
  }
  for (var i = 0; i < 500 && _epoch == 0; i++) {
    await Future<void>.delayed(_tick);
    _epoch = sessionEpoch();
  }
  if (_epoch == 0) {
    throw const FormatException();
  }
  demoChannel = WindowsChannel(const RegistryPairingStore(), simulated: smoke);
  if (smoke) {
    // The disposable runner refuses to start with an existing registration.
    // Test the same registration and removal operations as Preferences.
    final firefox = DesktopBrowser.firefox.available;
    final register = firefox ? registerFirefoxHost : registerHost;
    final status = firefox ? firefoxHostStatus : hostStatus;
    for (final remove in [0, 0, 1, 1, 0]) {
      if (register(remove) != 1 || status() != (remove == 1 ? 3 : 1)) {
        exit(66);
      }
    }
    stdout.writeln(
      'Verified Windows registration, removal and repair', // NON-NLS
    ); // NON-NLS
    // Test the actual OS availability probe, never prompt the desktop.
    final state = await hello(0);
    stdout.writeln('Windows Hello availability: $state'); // NON-NLS
  }
}

void monitor(Demo demo) {
  Timer.periodic(_tick, (_) {
    final next = sessionEpoch();
    if (next != _epoch) {
      demo.lock();
      _epoch = next;
    }
  });
}

typedef _Handle = Pointer<Void>;
typedef _Check = Int32 Function(_Handle);
typedef _CheckDart = int Function(_Handle);

final _library = library;
final _listen = _library
    .lookupFunction<_Handle Function(Int32), _Handle Function(int)>(
      'listenPipe', // NON-NLS
    );
final _accept = _library.lookupFunction<_Check, _CheckDart>(
  'acceptPipe', // NON-NLS
);
final _trusted = _library.lookupFunction<_Check, _CheckDart>(
  'trustedClient', // NON-NLS
);
final _read = _library
    .lookupFunction<
      Int32 Function(_Handle, Pointer<Uint8>),
      int Function(_Handle, Pointer<Uint8>)
    >('readPipe'); // NON-NLS
final _reply = _library
    .lookupFunction<
      Int32 Function(_Handle, Pointer<Uint8>, Int32),
      int Function(_Handle, Pointer<Uint8>, int)
    >('replyPipe'); // NON-NLS
final _close = _library
    .lookupFunction<Void Function(_Handle), void Function(_Handle)>(
      'closePipe', // NON-NLS
    );

const _tick = Duration(milliseconds: 10);

Future<Stream<DemoConnection>> bind(Demo demo) async {
  var listener = _listen(1);
  if (listener == nullptr) {
    return const Stream.empty();
  }
  return Stream.periodic(_tick, (_) {
        final pipe = listener;
        final result = _accept(pipe);
        if (result == 0) {
          return null;
        }
        // Always retain a handle to the name while rotating the listener.
        listener = _listen(0);
        if (listener == nullptr || result < 0) {
          _close(pipe);
          return null;
        }
        return _connection(pipe, demo);
      })
      .takeWhile((_) => listener != nullptr)
      .where((connection) => connection != null)
      .cast<DemoConnection>();
}

DemoConnection _connection(_Handle pipe, Demo demo) {
  bool trusted() =>
      _trusted(pipe) == (demo.browser == DesktopBrowser.firefox ? 2 : 1);
  final buffer = malloc<Uint8>(Frame.limit + 4);
  // Cancelling must stop polling even when the host never writes again.
  // An async* loop waiting to yield the next frame would deadlock on cancel.
  final input = Stream.periodic(_tick, (_) => _read(pipe, buffer))
      .takeWhile((count) => count >= 0)
      .where((count) => count > 0)
      .map((count) => Uint8List.fromList(buffer.asTypedList(count)));

  return DemoConnection(
    input,
    () async => trusted(),
    trusted,
    (bytes) async {
      if (!trusted() ||
          sessionEpoch() != _epoch ||
          bytes.length > Frame.limit + 4) {
        throw const FormatException();
      }
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      if (_reply(pipe, buffer, bytes.length) != 1) {
        throw const SocketException('Disconnected');
      }
    },
    () {
      malloc.free(buffer);
      _close(pipe);
    },
  );
}
