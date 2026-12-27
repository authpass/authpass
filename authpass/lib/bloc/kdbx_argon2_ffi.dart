import 'dart:typed_data';

import 'package:argon2_ffi/argon2_ffi.dart';
import 'package:logging/logging.dart';

final _logger = Logger('kdbx_argon2_ffi');

class FlutterArgon2 extends Argon2 {
  static const _native = Argon2Native();

  @override
  Uint8List argon2(Argon2Arguments args) {
    throw StateError('Use [argon2Async]');
  }

  /// Throws an [Argon2Exception] if there is no key, for example without enough
  /// memory.
  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async {
    final started = Stopwatch()..start();
    try {
      _logger.finest('Starting argon2');
      return await _native.argon2Async(args);
    } finally {
      _logger.fine('Finished argon2 in ${started.elapsedMilliseconds}ms');
    }
  }

  @override
  bool get isFfi => _native.isFfi;

  @override
  bool get isImplemented => _native.isImplemented;
}
