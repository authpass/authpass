import 'dart:convert';
import 'dart:typed_data';

/// Base64url without padding, as WebAuthn and the KeePass fields use it.
String encodeBase64Url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// Accepts missing padding. Errors never carry the input, it may be secret.
Uint8List decodeBase64Url(String text) {
  try {
    return base64Url.decode(base64Url.normalize(text));
  } on FormatException {
    throw const FormatException('Invalid base64url');
  }
}

Uint8List concatBytes(Iterable<List<int>> parts) {
  final builder = BytesBuilder(copy: false);
  parts.forEach(builder.add);
  return builder.toBytes();
}

bool equalBytes(List<int> a, List<int> b) {
  if (a.length != b.length) {
    return false;
  }
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}

BigInt bytesToBigInt(List<int> bytes) => bytes.fold(
  BigInt.zero,
  (value, byte) => (value << 8) | BigInt.from(byte),
);

/// Big endian. Pads to [length], or uses as few bytes as possible.
Uint8List bigIntToBytes(BigInt value, [int? length]) {
  final size = length ?? (value.bitLength + 7) ~/ 8;
  if (value.isNegative || value.bitLength > size * 8) {
    throw ArgumentError('Integer does not fit');
  }
  final result = Uint8List(size);
  var rest = value;
  for (var i = size - 1; i >= 0; i--) {
    result[i] = (rest & BigInt.from(0xff)).toInt();
    rest >>= 8;
  }
  return result;
}
