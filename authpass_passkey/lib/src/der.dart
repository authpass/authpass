import 'dart:typed_data';

import 'encoding.dart';

/// The DER tags that occur in private keys and signatures.
abstract final class DerTag {
  static const integer = 0x02;
  static const bitString = 0x03;
  static const octetString = 0x04;
  static const nullValue = 0x05;
  static const objectId = 0x06;
  static const sequence = 0x30;
  static const context1 = 0xa1;
}

Uint8List encodeDer(int tag, List<int> content) {
  final length = content.length;
  return concatBytes([
    [tag],
    if (length < 0x80) ...[
      [length],
    ] else ...[
      [0x80 | bigIntToBytes(BigInt.from(length)).length],
      bigIntToBytes(BigInt.from(length)),
    ],
    content,
  ]);
}

Uint8List encodeDerSequence(Iterable<List<int>> parts) =>
    encodeDer(DerTag.sequence, concatBytes(parts));

/// Encodes a positive integer, with a zero byte if the sign bit would be set.
Uint8List encodeDerInteger(BigInt value) => encodeDer(
  DerTag.integer,
  bigIntToBytes(value, value.bitLength ~/ 8 + 1),
);

/// Reads consecutive DER values. Errors never contain the input.
class DerReader {
  DerReader(this._bytes);

  final Uint8List _bytes;
  int _offset = 0;

  bool get isDone => _offset == _bytes.length;

  Uint8List read(int tag) {
    if (_next() != tag) {
      throw const FormatException('Unexpected DER tag');
    }
    var length = _next();
    if (length >= 0x80) {
      final count = length & 0x7f;
      if (count == 0 || count > 3) {
        throw const FormatException('Unsupported DER length');
      }
      length = 0;
      for (var i = 0; i < count; i++) {
        length = (length << 8) | _next();
      }
    }
    final end = _offset + length;
    if (end > _bytes.length) {
      throw const FormatException('Truncated DER value');
    }
    final content = Uint8List.sublistView(_bytes, _offset, end);
    _offset = end;
    return content;
  }

  DerReader readSequence() => DerReader(read(DerTag.sequence));

  BigInt readInteger() {
    final content = read(DerTag.integer);
    if (content.isEmpty || content.first >= 0x80) {
      throw const FormatException('Invalid DER integer');
    }
    return bytesToBigInt(content);
  }

  int _next() {
    if (isDone) {
      throw const FormatException('Truncated DER value');
    }
    return _bytes[_offset++];
  }
}
