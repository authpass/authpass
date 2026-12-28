import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:pointycastle/export.dart' hide Signature;

import 'src/cbor.dart';
import 'src/der.dart';
import 'src/encoding.dart';

/// Signature algorithms, identified by their COSE number.
enum PasskeyAlgorithm {
  es256(-7),
  ed25519(-8),
  rs256(-257);

  const PasskeyAlgorithm(this.cose);

  final int cose;
}

/// A private key that signs for one passkey.
///
/// Reads the PKCS#8 keys KeePass applications store. New keys are always
/// ES256. Neither errors nor [toString] reveal key material.
sealed class PasskeyKey {
  PasskeyKey._();

  /// Throws a [FormatException] for damaged or unsupported keys.
  factory PasskeyKey.fromPem(String pem) {
    final text = pem.replaceAll(RegExp(r'\s'), '');
    // The markers must not share their dashes, or nothing lies between them.
    if (text.length < _pemBegin.length + _pemEnd.length ||
        !text.startsWith(_pemBegin) ||
        !text.endsWith(_pemEnd)) {
      throw const FormatException('Not a PKCS#8 private key');
    }
    final Uint8List der;
    try {
      der = base64.decode(
        text.substring(_pemBegin.length, text.length - _pemEnd.length),
      );
    } on FormatException {
      throw const FormatException('Invalid private key encoding');
    }
    final info = DerReader(der).readSequence();
    if (info.readInteger() > BigInt.one) {
      throw const FormatException('Unsupported private key version');
    }
    final algorithm = info.readSequence();
    final algorithmId = algorithm.read(DerTag.objectId);
    if (equalBytes(algorithmId, _oidEcPublicKey)) {
      if (!equalBytes(algorithm.read(DerTag.objectId), _oidP256)) {
        throw const FormatException('Unsupported elliptic curve');
      }
      return _Es256Key._parse(info.read(DerTag.octetString));
    }
    if (equalBytes(algorithmId, _oidRsa)) {
      return _Rs256Key._parse(info.read(DerTag.octetString));
    }
    if (equalBytes(algorithmId, _oidEd25519)) {
      return _Ed25519Key._parse(info.read(DerTag.octetString));
    }
    throw const FormatException('Unsupported private key algorithm');
  }

  /// Creates a new ES256 key. Only tests pass their own [random].
  factory PasskeyKey.generate({Random? random}) {
    final source = random ?? Random.secure();
    while (true) {
      final secret = bytesToBigInt([
        for (var i = 0; i < 32; i++) ...[
          source.nextInt(256),
        ],
      ]);
      if (secret > BigInt.zero && secret < _p256.n) {
        return _Es256Key(secret);
      }
    }
  }

  static const _pemBegin = '-----BEGINPRIVATEKEY-----';
  static const _pemEnd = '-----ENDPRIVATEKEY-----';

  PasskeyAlgorithm get algorithm;

  /// The key in PKCS#8 PEM. This is the secret, never log it.
  String toPem() {
    final body = base64.encode(_toPkcs8());
    return [
      '-----BEGIN PRIVATE KEY-----',
      for (var i = 0; i < body.length; i += 64) ...[
        body.substring(i, min(i + 64, body.length)),
      ],
      '-----END PRIVATE KEY-----',
      '',
    ].join('\n');
  }

  /// The public key as a CBOR encoded COSE key.
  Future<Uint8List> cosePublicKey();

  /// The public key as DER encoded SubjectPublicKeyInfo.
  Future<Uint8List> spkiPublicKey();

  /// Signs [message] in the format WebAuthn expects for [algorithm].
  Future<Uint8List> sign(Uint8List message);

  Uint8List _toPkcs8();

  @override
  String toString() => 'PasskeyKey(${algorithm.name})';
}

final _p256 = ECCurve_prime256v1();

final class _Es256Key(final BigInt _secret) extends PasskeyKey {
  this : super._();

  factory _Es256Key._parse(Uint8List der) {
    final key = DerReader(der).readSequence();
    if (key.readInteger() != BigInt.one) {
      throw const FormatException('Unsupported EC key version');
    }
    final secret = bytesToBigInt(key.read(DerTag.octetString));
    if (secret <= BigInt.zero || secret >= _p256.n) {
      throw const FormatException('Invalid EC private key');
    }
    return _Es256Key(secret);
  }

  // The stored public part is ignored, a wrong one would break every sign-in.
  late final Uint8List _point = (_p256.G * _secret)!.getEncoded(false);

  @override
  PasskeyAlgorithm get algorithm => PasskeyAlgorithm.es256;

  @override
  Future<Uint8List> cosePublicKey() async => encodeCbor({
    1: 2,
    3: algorithm.cose,
    -1: 1,
    -2: Uint8List.sublistView(_point, 1, 33),
    -3: Uint8List.sublistView(_point, 33, 65),
  });

  @override
  Future<Uint8List> spkiPublicKey() async => encodeDerSequence([
    _ecAlgorithm,
    encodeDer(DerTag.bitString, [0, ..._point]),
  ]);

  @override
  Future<Uint8List> sign(Uint8List message) async {
    // Deterministic nonces (RFC 6979), so a weak random source cannot leak
    // the key.
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter(ECPrivateKey(_secret, _p256)));
    final signature = signer.generateSignature(message) as ECSignature;
    return encodeDerSequence([
      encodeDerInteger(signature.r),
      encodeDerInteger(signature.s),
    ]);
  }

  @override
  Uint8List _toPkcs8() => encodeDerSequence([
    encodeDerInteger(BigInt.zero),
    _ecAlgorithm,
    encodeDer(
      DerTag.octetString,
      encodeDerSequence([
        encodeDerInteger(BigInt.one),
        encodeDer(DerTag.octetString, bigIntToBytes(_secret, 32)),
        encodeDer(
          DerTag.context1,
          encodeDer(DerTag.bitString, [0, ..._point]),
        ),
      ]),
    ),
  ]);

  static final _ecAlgorithm = encodeDerSequence([
    encodeDer(DerTag.objectId, _oidEcPublicKey),
    encodeDer(DerTag.objectId, _oidP256),
  ]);
}

final class _Rs256Key(
  final RSAPrivateKey _key,
  final BigInt _exponent,
  final Uint8List _der,
) extends PasskeyKey {
  this : super._();

  factory _Rs256Key._parse(Uint8List der) {
    final numbers = DerReader(der).readSequence();
    if (numbers.readInteger() != BigInt.zero) {
      throw const FormatException('Unsupported RSA key version');
    }
    final modulus = numbers.readInteger();
    final publicExponent = numbers.readInteger();
    final privateExponent = numbers.readInteger();
    final p = numbers.readInteger();
    final q = numbers.readInteger();
    if (modulus.bitLength < 2048 || p * q != modulus) {
      throw const FormatException('Invalid RSA private key');
    }
    final RSAPrivateKey key;
    try {
      key = RSAPrivateKey(modulus, privateExponent, p, q);
    } on Object {
      // Pointy Castle has no type of its own for numbers that do not fit.
      throw const FormatException('Invalid RSA private key');
    }
    return _Rs256Key(key, publicExponent, der);
  }

  @override
  PasskeyAlgorithm get algorithm => PasskeyAlgorithm.rs256;

  @override
  Future<Uint8List> cosePublicKey() async => encodeCbor({
    1: 3,
    3: algorithm.cose,
    -1: bigIntToBytes(_key.modulus!),
    -2: bigIntToBytes(_exponent),
  });

  @override
  Future<Uint8List> spkiPublicKey() async => encodeDerSequence([
    _rsaAlgorithm,
    encodeDer(DerTag.bitString, [
      0,
      ...encodeDerSequence([
        encodeDerInteger(_key.modulus!),
        encodeDerInteger(_exponent),
      ]),
    ]),
  ]);

  @override
  Future<Uint8List> sign(Uint8List message) async {
    // The hex string is the DER object id of SHA-256.
    final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(_key));
    return signer.generateSignature(message).bytes;
  }

  @override
  Uint8List _toPkcs8() => encodeDerSequence([
    encodeDerInteger(BigInt.zero),
    _rsaAlgorithm,
    encodeDer(DerTag.octetString, _der),
  ]);

  static final _rsaAlgorithm = encodeDerSequence([
    encodeDer(DerTag.objectId, _oidRsa),
    encodeDer(DerTag.nullValue, const []),
  ]);
}

final class _Ed25519Key(final Uint8List _seed) extends PasskeyKey {
  this : super._();

  factory _Ed25519Key._parse(Uint8List der) {
    final seed = DerReader(der).read(DerTag.octetString);
    if (seed.length != 32) {
      throw const FormatException('Invalid Ed25519 private key');
    }
    return _Ed25519Key(seed);
  }

  static final _ed25519 = DartEd25519();

  @override
  PasskeyAlgorithm get algorithm => PasskeyAlgorithm.ed25519;

  Future<Uint8List> _publicKey() async {
    final pair = await _ed25519.newKeyPairFromSeed(_seed);
    return Uint8List.fromList((await pair.extractPublicKey()).bytes);
  }

  @override
  Future<Uint8List> cosePublicKey() async => encodeCbor({
    1: 1,
    3: algorithm.cose,
    -1: 6,
    -2: await _publicKey(),
  });

  @override
  Future<Uint8List> spkiPublicKey() async => encodeDerSequence([
    _edAlgorithm,
    encodeDer(DerTag.bitString, [0, ...await _publicKey()]),
  ]);

  @override
  Future<Uint8List> sign(Uint8List message) async {
    final pair = await _ed25519.newKeyPairFromSeed(_seed);
    final signature = await _ed25519.sign(message, keyPair: pair);
    return Uint8List.fromList(signature.bytes);
  }

  @override
  Uint8List _toPkcs8() => encodeDerSequence([
    encodeDerInteger(BigInt.zero),
    _edAlgorithm,
    encodeDer(
      DerTag.octetString,
      encodeDer(DerTag.octetString, _seed),
    ),
  ]);

  static final _edAlgorithm = encodeDerSequence([
    encodeDer(DerTag.objectId, _oidEd25519),
  ]);
}

const _oidEcPublicKey = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01];
const _oidP256 = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07];
const _oidRsa = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01];
const _oidEd25519 = [0x2b, 0x65, 0x70];
