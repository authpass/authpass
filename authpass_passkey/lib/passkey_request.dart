import 'dart:convert';
import 'dart:typed_data';

import 'client_data.dart';
import 'passkey.dart';
import 'src/encoding.dart';

/// A sign-in request in the JSON form of the WebAuthn specification
/// (`PublicKeyCredentialRequestOptionsJSON`), as Android passes it on.
final class PasskeyRequest {
  /// Throws a [FormatException] without the input if it is malformed.
  factory PasskeyRequest.parse(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw const FormatException('Invalid passkey request');
    }
    if (json
        case {
          'rpId': final String rpId,
          'challenge': final String challenge,
        }
        when rpId.isNotEmpty) {
      final allowed = json['allowCredentials'] ?? const <Object?>[];
      if (allowed is! List<Object?>) {
        throw const FormatException('Invalid passkey request');
      }
      return PasskeyRequest._(rpId, decodeBase64Url(challenge), [
        for (final item in allowed) ...[
          // A dropped item could turn a short list into "any passkey".
          switch (item) {
            {'id': final String id} => decodeBase64Url(id),
            _ => throw const FormatException('Invalid passkey request'),
          },
        ],
      ]);
    }
    throw const FormatException('Invalid passkey request');
  }

  PasskeyRequest._(this.rpId, this._challenge, this._allowed);

  final String rpId;
  final Uint8List _challenge;
  final List<Uint8List> _allowed;

  bool accepts(Passkey passkey) => passkey.matches(rpId, allowed: _allowed);

  /// Signs with [passkey] and returns `AuthenticationResponseJSON`.
  ///
  /// Pass either the [clientDataHash] of a verified browser, or the verified
  /// [origin] of any other caller. The caller must have verified the user.
  Future<String> sign(
    Passkey passkey, {
    Uint8List? clientDataHash,
    String? origin,
  }) async {
    if ((clientDataHash == null) == (origin == null)) {
      throw ArgumentError('Expected either a client data hash or an origin');
    }
    if (!accepts(passkey)) {
      throw ArgumentError('The request does not accept this passkey');
    }
    final clientData = origin == null
        ? null
        : ClientData(
            type: ClientDataType.get,
            challenge: _challenge,
            origin: origin,
          );
    final result = await passkey.authenticate(
      rpId: rpId,
      clientDataHash: clientDataHash ?? clientData!.hash,
      userVerified: true,
    );
    final id = encodeBase64Url(passkey.credentialId);
    return jsonEncode({
      'id': id,
      'rawId': id,
      'type': 'public-key',
      'authenticatorAttachment': 'platform',
      'clientExtensionResults': const <String, Object?>{},
      'response': {
        // A browser puts its own client data here.
        'clientDataJSON': encodeBase64Url(
          clientData?.json ?? utf8.encode('{}'),
        ),
        'authenticatorData': encodeBase64Url(result.authenticatorData),
        'signature': encodeBase64Url(result.signature),
        'userHandle': encodeBase64Url(passkey.userHandle),
      },
    });
  }
}
