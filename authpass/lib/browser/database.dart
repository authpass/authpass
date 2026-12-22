import 'dart:convert';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';
import 'package:pointycastle/digests/sha256.dart';

class Database {
  const Database(this.name, this.label);

  static const personal = Database('personal', 'Personal'); // NON-NLS
  static const work = Database('work', 'Work'); // NON-NLS
  static const values = [personal, work];

  final String name;
  final String label;

  @override
  bool operator ==(Object other) => other is Database && name == other.name;

  @override
  int get hashCode => name.hashCode;

  String get filename => '$name.kdbx'; // NON-NLS
  String get samplePassword => 'sample-$name'; // NON-NLS
  Credentials get credentials =>
      Credentials.composite(ProtectedValue.fromString(samplePassword), null);
}

String fingerprint(Uint8List bytes) =>
    base64Encode(SHA256Digest().process(bytes));
