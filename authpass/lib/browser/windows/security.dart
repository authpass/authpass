import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

final library = DynamicLibrary.open(
  p.join(p.dirname(Platform.resolvedExecutable), 'demo_pipe.dll'),
);

typedef _Query = Int32 Function();
typedef _Int = int Function();

final startMonitor = library.lookupFunction<_Query, _Int>('startMonitor');
final registerHost = library
    .lookupFunction<Int32 Function(Int32), int Function(int)>(
      'registerHost',
    ); // NON-NLS
final sessionEpoch = library.lookupFunction<_Query, _Int>('sessionEpoch');
final notifyLock = library.lookupFunction<Void Function(), void Function()>(
  'notifyLock',
);
final elapsed = library.lookupFunction<Uint64 Function(), _Int>('elapsed');
final activate = library.lookupFunction<Void Function(), void Function()>(
  'activate',
);
final cancelHello = library
    .lookupFunction<Void Function(Int32), void Function(int)>('cancelHello');

Future<int> hello(int token, [String? reason]) => Isolate.run(() {
  final request = library
      .lookupFunction<
        Int32 Function(Int32, Pointer<Utf16>),
        int Function(int, Pointer<Utf16>)
      >('hello');
  return using(
    (arena) =>
        request(token, reason?.toNativeUtf16(allocator: arena) ?? nullptr),
  );
});

class PairingStore {
  const PairingStore();

  static const _limit = 4096;

  String? read() => using((arena) {
    final buffer = arena<Uint8>(_limit);
    final count = library
        .lookupFunction<
          Int32 Function(Pointer<Uint8>),
          int Function(Pointer<Uint8>)
        >('restore')(buffer);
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
          >('remember')(buffer, bytes.length) ==
          1;
    } finally {
      view.fillRange(0, bytes.length, 0);
      bytes.fillRange(0, bytes.length, 0);
    }
  });

  bool clear({required bool failDelete}) =>
      library.lookupFunction<Int32 Function(Int32), int Function(int)>(
        'forget',
      )(
        failDelete ? 1 : 0,
      ) ==
      1;
}
