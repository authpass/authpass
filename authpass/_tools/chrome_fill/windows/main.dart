import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../frame.dart';
import '../main.dart' show DemoConnection, startDemo;
import '../presence.dart';
import 'channel.dart';
import 'security.dart';

const _smoke = bool.fromEnvironment('WINDOWS_SMOKE');

int _epoch = 0;

Future<void> main() async {
  if (!Platform.isWindows || startMonitor() != 1) {
    exit(64);
  }
  for (var i = 0; i < 500 && _epoch == 0; i++) {
    await Future<void>.delayed(_tick);
    _epoch = sessionEpoch();
  }
  if (_epoch == 0) {
    exit(65);
  }
  demoChannel = WindowsChannel(const PairingStore(), simulated: _smoke);
  if (_smoke) {
    // Test the actual OS availability probe, never prompt the desktop.
    final state = await hello(0);
    stdout.writeln('Windows Hello availability: $state');
  }
  await startDemo(
    _bind,
    monitor: (demo) {
      Timer.periodic(_tick, (_) {
        final next = sessionEpoch();
        if (next != _epoch) {
          demo.lock();
          _epoch = next;
        }
      });
    },
  );
}

typedef _Handle = Pointer<Void>;
typedef _Check = Int32 Function(_Handle);
typedef _CheckDart = int Function(_Handle);

final _library = library;
final _listen = _library
    .lookupFunction<_Handle Function(Int32), _Handle Function(int)>(
      'listenPipe',
    );
final _accept = _library.lookupFunction<_Check, _CheckDart>('acceptPipe');
final _trusted = _library.lookupFunction<_Check, _CheckDart>('trustedClient');
final _read = _library
    .lookupFunction<
      Int32 Function(_Handle, Pointer<Uint8>),
      int Function(_Handle, Pointer<Uint8>)
    >('readPipe');
final _reply = _library
    .lookupFunction<
      Int32 Function(_Handle, Pointer<Uint8>, Int32),
      int Function(_Handle, Pointer<Uint8>, int)
    >('replyPipe');
final _close = _library
    .lookupFunction<Void Function(_Handle), void Function(_Handle)>(
      'closePipe',
    );

const _tick = Duration(milliseconds: 10);

Future<Stream<DemoConnection>> _bind() async {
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
        return _connection(pipe);
      })
      .takeWhile((_) => listener != nullptr)
      .where((connection) => connection != null)
      .cast<DemoConnection>();
}

DemoConnection _connection(_Handle pipe) {
  final buffer = malloc<Uint8>(Frame.limit + 4);
  // Cancelling must stop polling even when the host never writes again.
  // An async* loop waiting to yield the next frame would deadlock on cancel.
  final input = Stream.periodic(_tick, (_) => _read(pipe, buffer))
      .takeWhile((count) => count >= 0)
      .where((count) => count > 0)
      .map((count) => Uint8List.fromList(buffer.asTypedList(count)));

  return DemoConnection(
    input,
    () async => _trusted(pipe) == 1,
    () => _trusted(pipe) == 1,
    (bytes) async {
      if (sessionEpoch() != _epoch || bytes.length > Frame.limit + 4) {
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
