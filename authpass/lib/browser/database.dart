import 'dart:convert';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';
import 'package:pointycastle/digests/sha256.dart';

/// Whether Chrome could use a paired database right now. One is [unlocated]
/// while its cloud storage can't say which file it is.
enum DatabaseState { ready, closed, unsaved, disabled, unlocated }

class Database {
  const Database(this.name, this.label, {this.location, this.named = true});

  static const personal = Database('personal', 'Personal'); // NON-NLS
  static const work = Database('work', 'Work'); // NON-NLS
  static const values = [personal, work];

  final String name;
  final String label;

  /// Fingerprint of where the file is stored and of its root group. Finds the
  /// same file again when AuthPass gives it a new ID. Null if it isn't known.
  final String? location;

  /// Whether [label] is the name of the database. Pairings made by AuthPass
  /// 1.10.0 or older have none until the database was unlocked once.
  final bool named;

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
