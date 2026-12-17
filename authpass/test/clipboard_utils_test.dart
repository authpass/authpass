import 'dart:io';

import 'package:authpass/utils/clipboard_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const miscChannel = MethodChannel('app.authpass/misc');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> miscCalls;
  late List<MethodCall> clipboardCalls;

  void mockMisc(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(miscChannel, (call) {
      miscCalls.add(call);
      return handler(call);
    });
  }

  setUp(() {
    miscCalls = [];
    clipboardCalls = [];
    mockMisc((call) async => null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      clipboardCalls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(miscChannel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  void expectPlainCopy(String text) {
    expect(clipboardCalls, hasLength(1));
    expect(clipboardCalls.single.method, 'Clipboard.setData');
    expect(clipboardCalls.single.arguments, {'text': text});
  }

  group('ClipboardWriter', () {
    test('a sensitive copy on Android goes through the native flag', () async {
      await ClipboardWriter(isAndroid: () => true).copy(
        's3cret',
        sensitive: true,
      );

      expect(miscCalls, hasLength(1));
      expect(miscCalls.single.method, 'copySensitiveText');
      expect(miscCalls.single.arguments, {'text': 's3cret'});
      expect(clipboardCalls, isEmpty);
    });

    test('a copy that is not sensitive stays a plain copy', () async {
      await ClipboardWriter(
        isAndroid: () => true,
      ).copy('a username', sensitive: false);

      expect(miscCalls, isEmpty);
      expectPlainCopy('a username');
    });

    test('a sensitive copy elsewhere than Android is a plain copy', () async {
      await ClipboardWriter(isAndroid: () => false).copy(
        's3cret',
        sensitive: true,
      );

      expect(miscCalls, isEmpty);
      expectPlainCopy('s3cret');
    });

    test('a failing native call still copies the text', () async {
      mockMisc((call) async {
        throw PlatformException(code: 'copy_failed');
      });

      await ClipboardWriter(isAndroid: () => true).copy(
        's3cret',
        sensitive: true,
      );

      expect(miscCalls, hasLength(1));
      expectPlainCopy('s3cret');
    });

    test('a native side without the method still copies the text', () async {
      messenger.setMockMethodCallHandler(miscChannel, null);

      await ClipboardWriter(isAndroid: () => true).copy(
        's3cret',
        sensitive: true,
      );

      expectPlainCopy('s3cret');
    });
  });

  // The flag only helps where a copy goes through [copyToClipboard]; a direct
  // Clipboard.setData would copy a secret without it.
  test('nothing in lib/ copies to the clipboard directly', () {
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.endsWith('clipboard_utils.dart') &&
            file.readAsStringSync().contains('Clipboard.setData('))
          file.path,
    ];
    expect(offenders, isEmpty);
  });
}
