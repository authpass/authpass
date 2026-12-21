import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'group.dart';

const origin = 'chrome-extension://hemoldkfafeobimnghkipdlfgbkpnpcj/';
const deadline = Duration(seconds: 2);

// One Chrome port per probe. Accept only the exact JSON string "ping".
List<int> frame(String value) {
  final payload = utf8.encode(jsonEncode(value));
  final size = ByteData(4)..setUint32(0, payload.length, Endian.host);
  return [...size.buffer.asUint8List(), ...payload];
}

Future<bool> readPing() async {
  final expected = frame('ping');
  var offset = 0;
  await for (final chunk in stdin) {
    for (final byte in chunk) {
      if (byte != expected[offset++]) {
        return false;
      }
      if (offset == expected.length) {
        return true;
      }
    }
  }
  return false;
}

Future<String> ping() async {
  final address = groupSocket();
  stderr.writeln('S1 bridge pid=$pid connect ${address.address}');
  final socket = await Socket.connect(address, 0, timeout: deadline);
  try {
    socket.add([1]);
    await socket.flush();
    final reply = await socket.first.timeout(deadline);
    return reply.length == 1 && reply.single == 2 ? 'pong' : 'invalid';
  } finally {
    socket.destroy();
  }
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first != origin) {
    exit(64);
  }
  var result = 'invalid';
  try {
    if (await readPing().timeout(deadline)) {
      result = await ping().timeout(deadline);
    }
  } catch (error) {
    stderr.writeln('S1 bridge: $error');
    result = 'unavailable';
  }
  stdout.add(frame(result));
  await stdout.flush();
  exit(0);
}
