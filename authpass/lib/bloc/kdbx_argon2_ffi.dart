import 'dart:typed_data';

import 'package:argon2_ffi/argon2_ffi.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:logging/logging.dart';

final _logger = Logger('kdbx_argon2_ffi');

class FlutterArgon2 extends Argon2 {
  static const _native = Argon2Native();

  /// `ARGON2_MEMORY_ALLOCATION_ERROR`
  static const _memoryAllocationError = -22;

  @override
  Uint8List argon2(Argon2Arguments args) {
    throw StateError('Use [argon2Async]');
  }

  /// Throws a [NotEnoughMemoryException], or an [Argon2Exception] if there is no
  /// key for another reason.
  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async {
    final started = Stopwatch()..start();
    try {
      _logger.finest('Starting argon2');
      return await _native.argon2Async(args);
    } on Argon2Exception catch (e, stackTrace) {
      // It has no input. Saving for AutoFill or a passkey logs no error itself.
      _logger.warning('Argon2 failed.', e, stackTrace);
      if (e.code == _memoryAllocationError) {
        throw const NotEnoughMemoryException();
      }
      rethrow;
    } finally {
      _logger.fine('Finished argon2 in ${started.elapsedMilliseconds}ms');
    }
  }

  @override
  bool get isFfi => _native.isFfi;

  @override
  bool get isImplemented => _native.isImplemented;
}
