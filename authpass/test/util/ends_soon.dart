import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';

void _run<T>((SendPort, T Function()) message) {
  final (port, computation) = message;
  Isolate.exit(port, computation());
}

/// Sent instead of a result once the memory has grown by [_maxGrowth].
const _tooMuchMemory = 'endsSoon: too much memory';

/// A loop which collects something takes about a gigabyte per second.
const _maxGrowth = 500 * 1024 * 1024;

/// What the tests had before the first computation. Not all of the memory
/// comes back after one was stopped, so each one counts from here.
final _memoryAtStart = ProcessInfo.currentRss;

/// Fails if [computation] doesn't end. The timeout of a test can't interrupt a
/// loop which never pauses, and one which collects something takes all the
/// memory of the computer. So this also stops it early if the memory grows.
Future<T> endsSoon<T>(T Function() computation) async {
  final port = ReceivePort();
  final memoryAtStart = _memoryAtStart;
  final isolate = await Isolate.spawn(
    _run<T>,
    (port.sendPort, computation),
    onError: port.sendPort,
  );
  final watch = Timer.periodic(const Duration(milliseconds: 20), (_) {
    if (ProcessInfo.currentRss - memoryAtStart > _maxGrowth) {
      port.sendPort.send(_tooMuchMemory);
    }
  });
  try {
    final result = await port.first.timeout(const Duration(seconds: 5));
    if (result == _tooMuchMemory) {
      fail('This takes more and more memory.');
    }
    if (result is! T) {
      fail('Failed: $result');
    }
    return result;
  } on TimeoutException {
    fail('This never ends.');
  } finally {
    watch.cancel();
    isolate.kill(priority: Isolate.immediate);
    port.close();
  }
}
