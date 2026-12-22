import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/recovery_store_native.dart'
    if (dart.library.js_interop) 'package:authpass/bloc/kdbx/recovery_store_web.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// App-private storage for encrypted KDBX only. Never pass a source path.
abstract interface class RecoveryStore {
  factory RecoveryStore() = PlatformRecoveryStore;

  Future<Uint8List?> read(String id);
  Future<void> put(String id, Uint8List bytes);
  Future<void> remove(String id);
}

@NonNls
String recoveryKey(String id) =>
    'recovery-v1-${base64Url.encode(utf8.encode(id))}';
