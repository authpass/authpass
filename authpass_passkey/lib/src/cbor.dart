import 'dart:convert';
import 'dart:typed_data';

import 'encoding.dart';

/// Encodes the few CBOR types WebAuthn needs: integers, byte strings, text and
/// maps. Map entries are written in iteration order, so callers list them in
/// the canonical CTAP2 order.
Uint8List encodeCbor(Object value) => switch (value) {
  final int number when number >= 0 => _head(0, number),
  final int number => _head(1, -1 - number),
  final Uint8List bytes => concatBytes([_head(2, bytes.length), bytes]),
  final String text => _text(utf8.encode(text)),
  final Map<Object, Object> map => concatBytes([
    _head(5, map.length),
    for (final entry in map.entries) ...[
      encodeCbor(entry.key),
      encodeCbor(entry.value),
    ],
  ]),
  _ => throw ArgumentError('Unsupported CBOR type'),
};

Uint8List _text(Uint8List bytes) =>
    concatBytes([_head(3, bytes.length), bytes]);

Uint8List _head(int major, int value) {
  final type = major << 5;
  return switch (value) {
    < 24 => Uint8List.fromList([type | value]),
    < 0x100 => Uint8List.fromList([type | 24, value]),
    < 0x10000 => Uint8List.fromList([type | 25, value >> 8, value & 0xff]),
    _ => throw ArgumentError('CBOR value is too large'),
  };
}
