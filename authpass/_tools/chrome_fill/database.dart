import 'dart:convert';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';
import 'package:pointycastle/digests/sha256.dart';

enum Database {
  personal('Personal'),
  work('Work');

  const Database(this.label);
  final String label;

  String get filename => '$name.kdbx';
  String get samplePassword => 'sample-$name';
  Credentials get credentials =>
      Credentials.composite(ProtectedValue.fromString(samplePassword), null);
}

String fingerprint(Uint8List bytes) =>
    base64Encode(SHA256Digest().process(bytes));
