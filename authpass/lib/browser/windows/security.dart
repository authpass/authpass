import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import '../local_channel.dart';

final library = DynamicLibrary.open(
  p.join(p.dirname(Platform.resolvedExecutable), 'demo_pipe.dll'), // NON-NLS
);

typedef _Query = Int32 Function();
typedef _Int = int Function();

final startMonitor = library.lookupFunction<_Query, _Int>(
  'startMonitor', // NON-NLS
);
final hostStatus = library.lookupFunction<_Query, _Int>(
  'hostStatus', // NON-NLS
);
final registerHost = library
    .lookupFunction<Int32 Function(Int32), int Function(int)>(
      'registerHost', // NON-NLS
    ); // NON-NLS
final firefoxHostStatus = library.lookupFunction<_Query, _Int>(
  'firefoxHostStatus', // NON-NLS
);
final registerFirefoxHost = library
    .lookupFunction<Int32 Function(Int32), int Function(int)>(
      'registerFirefoxHost', // NON-NLS
    );
final sessionEpoch = library.lookupFunction<_Query, _Int>(
  'sessionEpoch', // NON-NLS
);
final notifyLock = library.lookupFunction<Void Function(), void Function()>(
  'notifyLock', // NON-NLS
);
final elapsed = library.lookupFunction<Uint64 Function(), _Int>(
  'elapsed', // NON-NLS
);
final activate = library.lookupFunction<Void Function(), void Function()>(
  'activate', // NON-NLS
);
final noteFront = library.lookupFunction<Void Function(), void Function()>(
  'noteFront', // NON-NLS
);
final dismiss = library.lookupFunction<Void Function(), void Function()>(
  'dismiss', // NON-NLS
);
final cancelHello = library
    .lookupFunction<Void Function(Int32), void Function(int)>(
      'cancelHello', // NON-NLS
    );

Future<int> hello(int token, [String? reason]) => Isolate.run(() {
  final request = library
      .lookupFunction<
        Int32 Function(Int32, Pointer<Utf16>),
        int Function(int, Pointer<Utf16>)
      >('hello'); // NON-NLS
  return using(
    (arena) =>
        request(token, reason?.toNativeUtf16(allocator: arena) ?? nullptr),
  );
});

/// In the registry, encrypted for the Windows user.
class RegistryPairingStore implements PairingStore {
  const RegistryPairingStore();

  static const _limit = 4096;

  @override
  String? read() => using((arena) {
    final buffer = arena<Uint8>(_limit);
    final count = library
        .lookupFunction<
          Int32 Function(Pointer<Uint8>),
          int Function(Pointer<Uint8>)
        >('restore')(buffer); // NON-NLS
    if (count == 0) {
      return null;
    }
    if (count < 0 || count > _limit) {
      throw const FormatException();
    }
    final bytes = buffer.asTypedList(count);
    try {
      return utf8.decode(bytes);
    } finally {
      bytes.fillRange(0, count, 0);
    }
  });

  @override
  bool write(String record) => using((arena) {
    final bytes = utf8.encode(record);
    if (bytes.length > _limit) {
      return false;
    }
    final buffer = arena<Uint8>(bytes.length);
    final view = buffer.asTypedList(bytes.length)..setAll(0, bytes);
    try {
      return library.lookupFunction<
            Int32 Function(Pointer<Uint8>, Uint32),
            int Function(Pointer<Uint8>, int)
          >('remember')(buffer, bytes.length) == // NON-NLS
          1;
    } finally {
      view.fillRange(0, bytes.length, 0);
      bytes.fillRange(0, bytes.length, 0);
    }
  });

  @override
  bool clear({required bool failDelete}) =>
      library.lookupFunction<Int32 Function(Int32), int Function(int)>(
        'forget', // NON-NLS
      )(
        failDelete ? 1 : 0,
      ) ==
      1;
}
