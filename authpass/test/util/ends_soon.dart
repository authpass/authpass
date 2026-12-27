import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';

void _run<T>((SendPort, T Function()) message) {
  final (port, computation) = message;
  Isolate.exit(port, computation());
}

/// Fails if [computation] doesn't end. The timeout of a test can't interrupt a
/// loop which never pauses, and one which collects something takes all the
/// memory of the computer.
Future<T> endsSoon<T>(T Function() computation) async {
  final port = ReceivePort();
  final isolate = await Isolate.spawn(
    _run<T>,
    (port.sendPort, computation),
    onError: port.sendPort,
  );
  try {
    final result = await port.first.timeout(const Duration(seconds: 5));
    if (result is! T) {
      fail('Failed: $result');
    }
    return result;
  } on TimeoutException {
    fail('This never ends.');
  } finally {
    isolate.kill(priority: Isolate.immediate);
    port.close();
  }
}
