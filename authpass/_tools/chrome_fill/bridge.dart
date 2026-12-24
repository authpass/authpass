import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/browser/frame.dart';
import 'package:ffi/ffi.dart';

final _library = DynamicLibrary.open(
  '@executable_path/../Frameworks/group.dylib',
);
final _read = _library
    .lookupFunction<
      Int32 Function(Int32, Pointer<Uint8>, Int32, Int32),
      int Function(int, Pointer<Uint8>, int, int)
    >('demoRead');
final _write = _library
    .lookupFunction<
      Int32 Function(Int32, Pointer<Uint8>, Int32),
      int Function(int, Pointer<Uint8>, int)
    >('demoWrite');

Uint8List readFrame(int fd, Pointer<Uint8> buffer, Duration timeout) {
  final timer = Stopwatch()..start();
  final frame = Frame();
  while (true) {
    final remaining = (timeout - timer.elapsed).inMilliseconds;
    final count = _read(fd, buffer, Frame.limit + 5, remaining);
    if (count <= 0) {
      throw const FormatException();
    }
    final bytes = frame.add(buffer.asTypedList(count));
    if (bytes != null) {
      return bytes;
    }
  }
}

// Chrome owns stdin/stdout. Only the launcher can establish the Runner's
// authenticated socket before exec. Never reopen it or retry a lost request.
void main(List<String> args) {
  const origin = String.fromEnvironment('DEMO_EXTENSION_ORIGIN');
  if (origin.isEmpty || args.length != 2 || args.first != origin) {
    exit(64);
  }
  final fd = int.tryParse(args.last);
  if (fd == null || fd < 3) {
    exit(1);
  }
  final buffer = malloc<Uint8>(Frame.limit + 5);
  try {
    final request = readFrame(0, buffer, const Duration(seconds: 3));
    buffer.asTypedList(request.length).setAll(0, request);
    if (_write(fd, buffer, request.length) != request.length) {
      exitCode = 1;
      return;
    }
    // Slightly longer than AuthPass and the extension wait for a choice.
    final reply = readFrame(fd, buffer, const Duration(seconds: 305));
    buffer.asTypedList(reply.length).setAll(0, reply);
    if (_write(1, buffer, reply.length) != reply.length) {
      exitCode = 1;
    }
  } on FormatException {
    // Close the socket on disconnect, timeout or malformed framing.
    exitCode = 1;
  } finally {
    malloc.free(buffer);
  }
}
