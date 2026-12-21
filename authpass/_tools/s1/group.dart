import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

InternetAddress groupSocket() {
  final library = DynamicLibrary.open(
    '@executable_path/../Frameworks/group.dylib',
  );
  final lookup = library
      .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
        's1Socket',
      );
  final path = lookup();
  if (path == nullptr) {
    throw StateError('App Group unavailable');
  }
  try {
    final value = path.toDartString();
    if (utf8.encode(value).length >= 104) {
      throw StateError('Socket path exceeds Darwin sun_path');
    }
    return InternetAddress(value, type: InternetAddressType.unix);
  } finally {
    malloc.free(path);
  }
}
