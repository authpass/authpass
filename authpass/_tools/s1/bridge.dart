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

Future<void> main(List<String> args) async {
  if (args.length != 2 || args.first != origin) {
    exit(64);
  }
  var result = 'invalid';
  try {
    if (await readPing().timeout(deadline)) {
      stderr.writeln('S1 bridge pid=$pid');
      result = pingRunner(int.parse(args.last)) == 2 ? 'pong' : 'unavailable';
    }
  } catch (_) {
    stderr.writeln('S1 bridge unavailable');
    result = 'unavailable';
  }
  stdout.add(frame(result));
  await stdout.flush();
  exit(0);
}
