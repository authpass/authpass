import 'package:authpass/utils/secret_clipboard.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records what is copied as if this was Android, and in which way. A text is
/// copied as a secret, or with Flutter's own clipboard, which shows a preview.
/// With [fails], Android refuses every copy after recording it.
List<(String, {bool isSecret})> recordCopiesOnAndroid({
  bool isAndroid = true,
  bool fails = false,
}) {
  final copies = <(String, {bool isSecret})>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const secrets = MethodChannel('app.authpass/misc');
  debugSecretClipboardIsAndroid = isAndroid;
  messenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final data = call.arguments as Map<Object?, Object?>;
        copies.add((data['text']! as String, isSecret: false));
        if (fails) {
          throw PlatformException(code: 'error');
        }
      }
      return null;
    })
    ..setMockMethodCallHandler(secrets, (call) async {
      if (call.method == 'copySecret') {
        copies.add((call.arguments as String, isSecret: true));
        if (fails) {
          throw PlatformException(code: 'error');
        }
      }
      return null;
    });
  addTearDown(() {
    debugSecretClipboardIsAndroid = null;
    messenger
      ..setMockMethodCallHandler(SystemChannels.platform, null)
      ..setMockMethodCallHandler(secrets, null);
  });
  return copies;
}
