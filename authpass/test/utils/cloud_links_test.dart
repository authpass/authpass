import 'package:authpass/utils/cloud_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('design.codeux.authpass/cloud_link');
  const first = 'https://in.authpass.app/signin#abcdefgh.482913';
  const second = 'https://in.authpass.app/signin#hgfedcba.319284';

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('gets the link which started AuthPass, and later ones', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'listen');
      return first;
    });
    final links = <String>[];
    await CloudLinks().listen((link) => links.add('$link'));
    expect(links, [first]);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('open', second)),
      (_) {},
    );
    expect(links, [first, second]);
  });

  test('works without the native side', () async {
    await CloudLinks().listen((_) => fail('There is no link'));
  });
}
