import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:biometric_storage/biometric_storage.dart';
import 'package:path/path.dart' as p;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

import '../local_channel.dart';

/// Where this copy of AuthPass and its helper for Chrome are.
final directory = p.dirname(Platform.resolvedExecutable);

final helper = p.join(directory, 'authpass-bridge'); // NON-NLS
final _firefoxHelper = p.join(directory, 'authpass-firefox'); // NON-NLS

/// Tells copies of AuthPass apart. A moved or second copy must not inherit the
/// pairing of the first. The same as in host.cpp.
@NonNls
final installation = () {
  // FNV-1a. Only for finding each other, the programs are checked.
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.from(0x100000001b3);
  for (final byte in utf8.encode(directory)) {
    hash = ((hash ^ BigInt.from(byte)) * prime).toUnsigned(64);
  }
  return hash.toRadixString(16).padLeft(16, '0');
}();

/// In the folder that systemd makes for the session, which only the user can
/// read. Null without one.
@NonNls
final String? socketPath = () {
  final folder = Platform.environment['XDG_RUNTIME_DIR'];
  if (folder == null || !p.isAbsolute(folder)) {
    return null;
  }
  // Not writable or readable for anybody else.
  if (FileStat.statSync(folder).mode & 63 != 0) {
    return null;
  }
  final path = p.join(folder, 'authpass-chrome-$installation');
  // The size of sun_path.
  return utf8.encode(path).length < 108 ? path : null;
}();

/// Whether the program at the other end is the helper of this copy.
///
/// Reading the link fails for a program of another user, and for one that
/// ended. After an update it no longer matches until AuthPass is restarted.
@NonNls
bool isHelper(Socket socket, {required bool firefox}) {
  try {
    // SOL_SOCKET, SO_PEERCRED and sizeof(struct ucred).
    final credentials = socket.getRawOption(
      RawSocketOption(1, 17, Uint8List(12)),
    );
    final pid = ByteData.sublistView(credentials).getInt32(0, Endian.host);
    final expected = firefox ? _firefoxHelper : helper;
    return pid > 0 && Link('/proc/$pid/exe').targetSync() == expected;
  } on IOException {
    return false;
  }
}

/// In the keyring of the desktop.
class KeyringPairingStore implements PairingStore {
  /// A slow write must not bring back a pairing that was removed meanwhile.
  final _lock = Lock();

  /// Overwrites the pairing first. If deleting fails, reading it has to fail
  /// too, instead of finding the old one.
  @NonNls
  static const _revoked = 'revoked';

  Future<BiometricStorageFile> _file() => BiometricStorage().getStorage(
    'chromePairing-$installation', // NON-NLS
    options: StorageFileInitOptions(authenticationRequired: false),
  );

  @override
  Future<String?> read() =>
      _lock.synchronized(() async => (await _file()).read());

  @override
  Future<bool> write(String record) => _lock.synchronized(() async {
    try {
      final file = await _file();
      await file.write(record);
      return true;
    } on Exception {
      return false;
    }
  });

  @override
  Future<bool> clear({required bool failDelete}) => _lock.synchronized(
    () async {
      try {
        final file = await _file();
        if (await file.read() == null) {
          return true;
        }
        await file.write(_revoked);
        if (failDelete) {
          return false;
        }
        await file.delete();
        return true;
      } on Exception {
        return false;
      }
    },
  );
}
