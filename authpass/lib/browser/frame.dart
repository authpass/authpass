import 'dart:convert';
import 'dart:typed_data';

// One Chrome native message per connection, with the same framing on the
// inherited socket. Reject surplus bytes instead of parsing another request.
class Frame {
  /// Enough for a passkey. The helper for Macs uses this too. The ones for
  /// Windows and Linux are written in C++ and have their own copy, `kMax`.
  static const limit = 16 * 1024;
  final _bytes = Uint8List(4 + limit);
  int _used = 0;

  Uint8List? add(List<int> chunk) {
    if (_used + chunk.length > _bytes.length) {
      throw const FormatException();
    }
    _bytes.setAll(_used, chunk);
    _used += chunk.length;
    if (_used < 4) {
      return null;
    }
    final size = ByteData.sublistView(_bytes).getUint32(0, Endian.host);
    if (size == 0 || size > limit || _used > 4 + size) {
      throw const FormatException();
    }
    return _used == 4 + size ? Uint8List.sublistView(_bytes, 0, _used) : null;
  }

  static Uint8List encode(Map<String, String> fields) {
    final body = utf8.encode(jsonEncode(fields));
    if (body.length > limit) {
      throw const FormatException();
    }
    final bytes = Uint8List(body.length + 4);
    ByteData.sublistView(bytes).setUint32(0, body.length, Endian.host);
    bytes.setAll(4, body);
    return bytes;
  }
}
