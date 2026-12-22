import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import '../frame.dart';
import '../main.dart' show DemoConnection, startDemo;
import '../presence.dart';
import 'smoke_channel.dart';

// Separate test target. Never enable simulated approval in an installed app.
Future<void> main() async {
  if (!Platform.isWindows || !const bool.fromEnvironment('WINDOWS_SMOKE')) {
    exit(64);
  }
  demoChannel = WindowsSmokeChannel();
  await startDemo(_bind);
}

typedef _Handle = Pointer<Void>;
typedef _Check = Int32 Function(_Handle);
typedef _CheckDart = int Function(_Handle);

final _library = DynamicLibrary.open(
  p.join(p.dirname(Platform.resolvedExecutable), 'demo_pipe.dll'),
);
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
    throw const SocketException('Demo pipe unavailable');
  }
  return Stream.periodic(_tick, (_) {
    final pipe = listener;
    final result = _accept(pipe);
    if (result == 0) {
      return null;
    }
    // Always retain a handle to the name while rotating the listener.
    listener = _listen(0);
    if (listener == nullptr) {
      exit(1);
    }
    if (result < 0) {
      _close(pipe);
      return null;
    }
    return _connection(pipe);
  }).where((connection) => connection != null).cast<DemoConnection>();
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
      if (bytes.length > Frame.limit + 4) {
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
