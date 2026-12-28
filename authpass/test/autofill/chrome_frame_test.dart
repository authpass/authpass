import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/browser/frame.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Chrome native message framing', () {
    final message = Frame.encode({'step': 'both'});

    test('accepts a split anywhere in the header or body', () {
      for (var split = 1; split < message.length; split++) {
        final frame = Frame();
        expect(frame.add(message.sublist(0, split)), isNull);
        expect(frame.add(message.sublist(split)), orderedEquals(message));
      }
    });

    test('rejects invalid lengths as soon as the header arrives', () {
      for (final size in [0, Frame.limit + 1, 0xffffffff]) {
        final header = ByteData(4)..setUint32(0, size, Endian.host);
        expect(
          () => Frame().add(header.buffer.asUint8List()),
          throwsFormatException,
        );
      }
    });

    test('rejects two messages in the same read', () {
      expect(
        () => Frame().add([...message, ...message]),
        throwsFormatException,
      );
    });
  });

  test('the helper for Macs has the same limit', () {
    final header = File('_tools/chrome_fill/Channel.h').readAsStringSync();
    expect(header, contains('kFrameLimit = ${Frame.limit},'));
  });
}
