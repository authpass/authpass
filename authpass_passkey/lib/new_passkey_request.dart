import 'dart:convert';
import 'dart:typed_data';

import 'client_data.dart';
import 'passkey.dart';
import 'src/encoding.dart';

/// A request to create a passkey.
final class NewPasskeyRequest {
  /// A request the platform has taken apart, as on macOS. It has no challenge,
  /// because the platform builds the client data itself. Answer it with
  /// [Passkey.register] instead of [respond].
  ///
  /// Throws a [FormatException] without the input if it is malformed.
  factory NewPasskeyRequest({
    required String rpId,
    required Uint8List userHandle,
    required String username,
    required List<int> algorithms,
    required List<Uint8List> excluded,
  }) {
    if (rpId.isEmpty || userHandle.isEmpty || userHandle.length > 64) {
      throw _invalid;
    }
    return NewPasskeyRequest._(
      rpId: rpId,
      userHandle: userHandle,
      username: username,
      challenge: null,
      algorithms: algorithms,
      excluded: excluded,
      wantsProperties: false,
    );
  }

  /// Reads the JSON form of the WebAuthn specification
  /// (`PublicKeyCredentialCreationOptionsJSON`), as Android passes it on.
  ///
  /// Throws a [FormatException] without the input if it is malformed.
  factory NewPasskeyRequest.parse(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw _invalid;
    }
    if (json
        case {
          'rp': {'id': final String rpId},
          'user': {'id': final String userId, 'name': final String username},
          'challenge': final String challenge,
          'pubKeyCredParams': final List<Object?> parameters,
        }
        when rpId.isNotEmpty) {
      final userHandle = decodeBase64Url(userId);
      final excluded = json['excludeCredentials'] ?? const <Object?>[];
      final extensions = json['extensions'];
      if (userHandle.isEmpty ||
          userHandle.length > 64 ||
          excluded is! List<Object?>) {
        throw _invalid;
      }
      return NewPasskeyRequest._(
        rpId: rpId,
        userHandle: userHandle,
        username: username,
        challenge: decodeBase64Url(challenge),
        // The specification asks to ignore other and future types.
        algorithms: [
          for (final item in parameters) ...[
            if (item case {'type': 'public-key', 'alg': final int alg}) ...[
              alg,
            ],
          ],
        ],
        excluded: [
          for (final item in excluded) ...[
            // A dropped item could create a second passkey for an account.
            switch (item) {
              {'id': final String id} => decodeBase64Url(id),
              _ => throw _invalid,
            },
          ],
        ],
        wantsProperties:
            extensions is Map<String, Object?> &&
            extensions['credProps'] == true,
      );
    }
    throw _invalid;
  }

  NewPasskeyRequest._({
    required this.rpId,
    required this.userHandle,
    required this.username,
    required this._challenge,
    required this._algorithms,
    required this._excluded,
    required this._wantsProperties,
  });

  static const _invalid = FormatException('Invalid passkey request');

  final String rpId;
  final Uint8List userHandle;

  /// Chosen by the site. Use [cleanName] before showing or storing it.
  final String username;
  final Uint8List? _challenge;
  final List<int> _algorithms;
  final List<Uint8List> _excluded;
  final bool _wantsProperties;

  /// Controls, and characters that hide or reorder text.
  static final _unsafe = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u061c\u200b\u200e\u200f\u2028-\u202e\u2060'
    r'\u2066-\u2069\ufeff]',
  );

  /// [text] without characters that could mislead when it is shown.
  static String oneLine(String? text) =>
      (text ?? '').replaceAll(_unsafe, '').trim();

  /// Makes a name chosen by a site safe to show and to store.
  static String cleanName(String? text) {
    final value = oneLine(text);
    return value.length <= 100
        ? value
        : String.fromCharCodes(value.runes.take(100));
  }

  /// Whether the site lists [passkey] as already registered. Report it as
  /// `InvalidStateError`, but only after the user agreed to the request.
  bool excludes(Passkey passkey) =>
      _excluded.isNotEmpty && passkey.matches(rpId, allowed: _excluded);

  /// Whether [passkey] belongs to the account this request is for.
  bool isSameAccount(Passkey passkey) =>
      passkey.isSameAccount(rpId, userHandle);

  /// Throws a [PasskeyNotSupportedException] if the site does not accept the
  /// keys AuthPass creates.
  Passkey generate({required String username}) => Passkey.generate(
    relyingParty: rpId,
    username: username,
    userHandle: userHandle,
    algorithms: _algorithms,
  );

  /// Returns `RegistrationResponseJSON`. Store [passkey] before sending it.
  ///
  /// Pass the verified [origin] of a caller that is not a browser. A browser
  /// puts its own client data into the response, and the attestation format
  /// `none` does not sign it. The caller must have verified the user.
  Future<String> respond(Passkey passkey, {String? origin}) async {
    if (!isSameAccount(passkey)) {
      throw ArgumentError('The passkey belongs to another account');
    }
    final challenge = _challenge;
    if (challenge == null) {
      throw StateError('The platform answers this request');
    }
    final result = await passkey.register(userVerified: true);
    final id = encodeBase64Url(passkey.credentialId);
    return jsonEncode({
      'id': id,
      'rawId': id,
      'type': 'public-key',
      'authenticatorAttachment': 'platform',
      'clientExtensionResults': {
        if (_wantsProperties) ...{
          'credProps': {'rk': true},
        },
      },
      'response': {
        'clientDataJSON': encodeBase64Url(
          origin == null
              ? utf8.encode('{}')
              : ClientData(
                  type: ClientDataType.create,
                  challenge: challenge,
                  origin: origin,
                ).json,
        ),
        'attestationObject': encodeBase64Url(result.attestationObject),
        'authenticatorData': encodeBase64Url(result.authenticatorData),
        'publicKey': encodeBase64Url(await passkey.key.spkiPublicKey()),
        'publicKeyAlgorithm': passkey.key.algorithm.cose,
        'transports': const ['internal', 'hybrid'],
      },
    });
  }
}
