import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' show SHA256Digest;

import 'src/encoding.dart';

enum ClientDataType {
  create('webauthn.create'),
  get('webauthn.get');

  const ClientDataType(this.value);

  final String value;
}

/// The client data for callers that do not supply a hash of their own: native
/// Android apps and the Chrome extension.
///
/// The caller must have verified [origin] itself. Never take it from the
/// request.
final class ClientData {
  ClientData({
    required ClientDataType type,
    required List<int> challenge,
    required String origin,
  }) : json = utf8.encode(
         // Fixed order and escaping, as the WebAuthn specification requires.
         '{"type":${_quote(type.value)}'
         ',"challenge":${_quote(encodeBase64Url(challenge))}'
         ',"origin":${_quote(origin)}'
         ',"crossOrigin":false}',
       );

  /// UTF-8 encoded JSON. Send exactly these bytes, [hash] covers them.
  final Uint8List json;

  late final Uint8List hash = SHA256Digest().process(json);

  static String _quote(String text) {
    final result = StringBuffer('"');
    for (final rune in text.runes) {
      if (rune == 0x22 || rune == 0x5c) {
        result
          ..write(r'\')
          ..writeCharCode(rune);
      } else if (rune < 0x20) {
        result.write('\\u${rune.toRadixString(16).padLeft(4, '0')}');
      } else {
        result.writeCharCode(rune);
      }
    }
    result.write('"');
    return result.toString();
  }
}
