import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:crypto/crypto.dart';

/// Stands for Argon2 where a test needs settings which take long in Dart. The
/// result depends on everything which that of Argon2 depends on.
class FastArgon2 extends Argon2 {
  @override
  Uint8List argon2(Argon2Arguments args) => Uint8List.fromList(
    sha256.convert([
      ...args.key,
      ...args.salt,
      ...[
        args.memory,
        args.iterations,
        args.parallelism,
        args.version,
      ].join(',').codeUnits,
    ]).bytes,
  );

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async => argon2(args);

  @override
  bool get isFfi => false;

  @override
  bool get isImplemented => true;
}
