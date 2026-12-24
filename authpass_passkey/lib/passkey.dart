import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' show SHA256Digest;

import 'passkey_key.dart';
import 'src/cbor.dart';
import 'src/encoding.dart';

/// The site accepts none of the algorithms AuthPass creates. Report it as
/// `NotSupportedError`.
final class PasskeyNotSupportedException implements Exception {
  const PasskeyNotSupportedException();

  @override
  String toString() => 'PasskeyNotSupportedException';
}

/// What a site receives when a passkey is created.
final class const PasskeyRegistration({
  required final Uint8List authenticatorData,
  required final Uint8List attestationObject,
});

/// What a site receives when a passkey signs in.
final class const PasskeyAssertion({
  required final Uint8List authenticatorData,
  required final Uint8List signature,
});

/// One passkey: the account it belongs to and the key that signs for it.
///
/// The caller decides whether a request is allowed: who is asking, whether the
/// user agreed and whether the user was verified. This class only refuses to
/// sign for another site.
final class Passkey {
  Passkey({
    required this.relyingParty,
    required this.username,
    required this.credentialId,
    required this.userHandle,
    required this.key,
    this.backupEligible = true,
    this.backedUp = true,
  }) {
    if (relyingParty.isEmpty) {
      throw const FormatException('Missing relying party');
    }
    if (credentialId.isEmpty || credentialId.length > 1023) {
      throw const FormatException('Invalid credential id length');
    }
    if (userHandle.isEmpty || userHandle.length > 64) {
      throw const FormatException('Invalid user handle length');
    }
  }

  /// Creates a passkey with a new key and credential id.
  ///
  /// [algorithms] are the COSE numbers the site accepts, in its order. Throws
  /// a [PasskeyNotSupportedException] if ES256 is not among them.
  factory Passkey.generate({
    required String relyingParty,
    required String username,
    required Uint8List userHandle,
    required Iterable<int> algorithms,
  }) {
    if (!algorithms.contains(PasskeyAlgorithm.es256.cose)) {
      throw const PasskeyNotSupportedException();
    }
    final random = Random.secure();
    return Passkey(
      relyingParty: relyingParty,
      username: username,
      credentialId: Uint8List.fromList([
        for (var i = 0; i < 32; i++) ...[
          random.nextInt(256),
        ],
      ]),
      userHandle: userHandle,
      key: PasskeyKey.generate(),
    );
  }

  /// The site's `rpId`.
  final String relyingParty;
  final String username;
  final Uint8List credentialId;
  final Uint8List userHandle;
  final PasskeyKey key;

  /// Fixed when the passkey was created. Sites reject a change.
  final bool backupEligible;
  final bool backedUp;

  /// Whether this passkey can answer a sign-in to [rpId]. An empty [allowed]
  /// list accepts every passkey of the site.
  bool matches(String rpId, {Iterable<List<int>> allowed = const []}) =>
      relyingParty == rpId &&
      (allowed.isEmpty || allowed.any((id) => equalBytes(id, credentialId)));

  /// Whether creating a passkey for [rpId] and [userHandle] would add a second
  /// one for the same account.
  bool isSameAccount(String rpId, List<int> userHandle) =>
      relyingParty == rpId && equalBytes(this.userHandle, userHandle);

  /// Answers a creation request. The attestation format is `none`.
  Future<PasskeyRegistration> register({required bool userVerified}) async {
    final authenticatorData = concatBytes([
      _authenticatorData(userVerified: userVerified, attested: true),
      _aaguid,
      [credentialId.length >> 8, credentialId.length & 0xff],
      credentialId,
      await key.cosePublicKey(),
    ]);
    return PasskeyRegistration(
      authenticatorData: authenticatorData,
      attestationObject: encodeCbor({
        'fmt': 'none',
        'attStmt': const <Object, Object>{},
        'authData': authenticatorData,
      }),
    );
  }

  /// Answers a sign-in to [rpId].
  ///
  /// Set [userVerified] only if the user was verified for this request.
  Future<PasskeyAssertion> authenticate({
    required String rpId,
    required Uint8List clientDataHash,
    required bool userVerified,
  }) async {
    if (rpId != relyingParty) {
      throw ArgumentError('The passkey belongs to another site');
    }
    if (clientDataHash.length != 32) {
      throw ArgumentError('Expected a SHA-256 hash');
    }
    final authenticatorData = _authenticatorData(
      userVerified: userVerified,
      attested: false,
    );
    return PasskeyAssertion(
      authenticatorData: authenticatorData,
      signature: await key.sign(
        concatBytes([authenticatorData, clientDataHash]),
      ),
    );
  }

  Uint8List _authenticatorData({
    required bool userVerified,
    required bool attested,
  }) {
    final flags =
        0x01 |
        (userVerified ? 0x04 : 0) |
        (backupEligible ? 0x08 : 0) |
        // Sites must reject "backed up" without "eligible".
        (backupEligible && backedUp ? 0x10 : 0) |
        (attested ? 0x40 : 0);
    return concatBytes([
      SHA256Digest().process(utf8.encode(relyingParty)),
      [flags],
      // The signature counter stays zero, so signing in never writes.
      const [0, 0, 0, 0],
    ]);
  }

  /// All zeros: AuthPass does not identify itself to sites.
  static final _aaguid = Uint8List(16);

  @override
  String toString() => 'Passkey(${key.algorithm.name})';
}
