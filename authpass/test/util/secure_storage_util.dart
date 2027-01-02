import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The encrypted storage of the system, in memory. Every record is written one
/// after the other, and each write can fail or be the last one.
class FakeSecureStorage {
  FakeSecureStorage() {
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, _handle);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  static const _channel = MethodChannel('biometric_storage');

  final records = <String, String>{};

  /// Names of records which can't be read now, like with a locked keyring.
  final unreadable = <String>{};

  /// Counts writing and deleting.
  int changes = 0;

  /// The change with this number fails, and only has an effect with
  /// [failsAfterwards].
  int? failingChange;
  bool failsAfterwards = false;

  /// Runs before each record is read.
  Future<void> Function(String name)? beforeRead;

  /// AuthPass is closed after so many changes: nothing works any more.
  int? closedAfter;

  /// Like on Windows.
  int? maxLength;

  /// AuthPass starts again with what is stored.
  void restart() {
    changes = 0;
    failingChange = null;
    closedAfter = null;
  }

  Future<Object?> _handle(MethodCall call) async {
    final arguments = call.arguments as Map<dynamic, dynamic>;
    final name = arguments['name'] as String;
    if (call.method == 'init') {
      return true;
    }
    if (call.method == 'read') {
      if (unreadable.contains(name) || _isClosed) {
        throw PlatformException(code: 'locked');
      }
      final content = records[name];
      await beforeRead?.call(name);
      return content;
    }
    if (_isClosed) {
      throw PlatformException(code: 'closed');
    }
    changes++;
    final fails = changes == failingChange;
    if (unreadable.contains(name) || (fails && !failsAfterwards)) {
      throw PlatformException(code: 'failed');
    }
    final result = _change(call, name, arguments);
    if (fails) {
      throw PlatformException(code: 'failed');
    }
    return result;
  }

  Object? _change(
    MethodCall call,
    String name,
    Map<dynamic, dynamic> arguments,
  ) {
    switch (call.method) {
      case 'write':
        final content = arguments['content'] as String;
        if (maxLength case final max? when content.length > max) {
          throw PlatformException(code: 'tooLong');
        }
        records[name] = content;
        return null;
      case 'delete':
        return records.remove(name) != null;
    }
    throw UnimplementedError(call.method);
  }

  bool get _isClosed => closedAfter != null && changes >= closedAfter!;
}
