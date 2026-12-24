import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

final _library = DynamicLibrary.open(
  '@executable_path/../Frameworks/group.dylib', // NON-NLS
);

final pingRunner = _library
    .lookupFunction<Int32 Function(Int32), int Function(int)>(
      's1Ping', // NON-NLS
    );

final _checkPeer = _library
    .lookupFunction<
      Bool Function(Pointer<Uint8>, Bool),
      bool Function(Pointer<Uint8>, bool)
    >('s1CheckPeer'); // NON-NLS

bool trustedPeer(Socket client, {required bool runtime}) {
  // Darwin SOL_LOCAL, LOCAL_PEERTOKEN and sizeof(audit_token_t), see Peer.m.
  final token = client.getRawOption(RawSocketOption(0, 6, Uint8List(32)));
  if (token.length != 32) {
    return false;
  }
  final buffer = malloc<Uint8>(token.length);
  try {
    buffer.asTypedList(token.length).setAll(0, token);
    return _checkPeer(buffer, runtime);
  } finally {
    malloc.free(buffer);
  }
}

// One listener per test group. Keep the lock alive for the process lifetime.
late final RandomAccessFile _lock;

Future<ServerSocket> bindGroupSocket() async {
  final address = _groupSocket();
  final path = address.address;
  _lock = File('$path.lock').openSync(mode: FileMode.append); // NON-NLS
  _lock.lockSync(FileLock.exclusive);
  if (FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.unixDomainSock) {
    File(path).deleteSync();
  }
  return ServerSocket.bind(address, 0);
}

Future<bool> acceptLauncher(Socket client) async {
  if (!trustedPeer(client, runtime: false)) {
    return false;
  }
  client.add([0]);
  await client.flush();
  return true;
}

InternetAddress _groupSocket() {
  final lookup = _library
      .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
        's1Socket', // NON-NLS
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
