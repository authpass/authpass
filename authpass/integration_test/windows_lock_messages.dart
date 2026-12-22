import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

// Send Win32 notifications only to this test process. Never suspend or lock
// the desktop, which may be shared with another test.
class WindowsLockMessages {
  static final _user = DynamicLibrary.open('user32.dll');
  static final _find = _user
      .lookupFunction<
        IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>),
        int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)
      >('FindWindowExW');
  static final _owner = _user
      .lookupFunction<
        Uint32 Function(IntPtr, Pointer<Uint32>),
        int Function(int, Pointer<Uint32>)
      >('GetWindowThreadProcessId');
  static final _post = _user
      .lookupFunction<
        Int32 Function(IntPtr, Uint32, UintPtr, IntPtr),
        int Function(int, int, int, int)
      >('PostMessageW');
  static final _visible = _user
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'IsWindowVisible',
      );
  static final _enabled = _user
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'IsWindowEnabled',
      );

  late final _window = using((arena) {
    final name = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16(allocator: arena);
    final owner = arena<Uint32>();
    var window = 0;
    while ((window = _find(0, window, name, nullptr)) != 0) {
      if (_owner(window, owner) != 0 && owner.value == pid) {
        return window;
      }
    }
    throw StateError('No Flutter window for the test process');
  });

  late final _session = using((arena) {
    final getSession = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Uint32, Pointer<Uint32>),
          int Function(int, Pointer<Uint32>)
        >('ProcessIdToSessionId');
    final session = arena<Uint32>();
    if (getSession(pid, session) == 0) {
      throw StateError('Cannot identify the test session');
    }
    return session.value;
  });

  bool get covered => using((arena) {
    final name = 'AuthPass privacy cover'.toNativeUtf16(allocator: arena);
    final cover = _find(_window, 0, nullptr, name);
    return cover != 0 && _visible(cover) != 0;
  });

  bool get inputEnabled => using((arena) {
    final name = 'FLUTTERVIEW'.toNativeUtf16(allocator: arena);
    final view = _find(_window, 0, name, nullptr);
    if (view == 0) {
      throw StateError('No Flutter view in the test window');
    }
    return _enabled(view) != 0;
  });

  void _send(int message, int event, [int detail = 0]) {
    if (_post(_window, message, event, detail) == 0) {
      throw StateError('Cannot notify the test window');
    }
  }

  // WM_WTSSESSION_CHANGE
  void lock() => _send(0x02b1, 7, _session);
  void unlock() => _send(0x02b1, 8, _session);
  void disconnect() => _send(0x02b1, 4, _session);
  void reconnect() => _send(0x02b1, 3, _session);

  // WM_POWERBROADCAST
  void suspend() => _send(0x0218, 4);
  void resume() => _send(0x0218, 18);
  void userPresent() => _send(0x0218, 7);
}
