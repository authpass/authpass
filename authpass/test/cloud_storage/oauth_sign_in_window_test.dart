import 'dart:async';

import 'package:authpass/cloud_storage/oauth_redirect.dart';
import 'package:authpass/cloud_storage/oauth_sign_in_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('design.codeux.authpass/sign_in_window');
  const page = 'https://example.com/login';
  late List<MethodCall> calls;
  late OAuthSignInWindow window;
  late Future<OAuthAnswer?> answer;

  /// What iOS answers when the window closes.
  void onOpen(FutureOr<String?> Function() link) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'open' ? await link() : null;
    });
  }

  setUp(() {
    calls = [];
    window = OAuthSignInWindow(Uri.parse('com.example.test:/redirect'));
    answer = window.waitForAnswer(doneMessage: '', failedMessage: '');
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('takes the answer from the window', () async {
    onOpen(
      () =>
          'com.example.test:/redirect?state=${window.state}'
          '&code=test&picked_file_ids=a',
    );
    expect(await window.openPage(page), isTrue);
    expect((await answer)!.code, 'test');
    expect((await answer)!.files, ['a']);
    expect(calls.single.arguments, {
      'page': page,
      'scheme': 'com.example.test',
    });
  });

  test('ends the sign-in if the user closes the window', () async {
    onOpen(() => null);
    expect(await window.openPage(page), isTrue);
    expect(await answer, isNull);
    expect(calls.map((call) => call.method), ['open']);
  });

  test('does not take the answer to another sign-in', () async {
    onOpen(() => 'com.example.test:/redirect?state=other&code=test');
    expect(await window.openPage(page), isTrue);
    expect(await answer, isNull);
  });

  test('still takes a link if the window did not open', () async {
    onOpen(() => throw PlatformException(code: 'failed'));
    expect(await window.openPage(page), isFalse);
    expect(
      window.handleLink(
        Uri.parse(
          'com.example.test:/redirect?state=${window.state}&code=late',
        ),
      ),
      isTrue,
    );
    expect((await answer)!.code, 'late');
  });

  test('closes the window if the user cancels in AuthPass', () async {
    final link = Completer<String?>();
    onOpen(() => link.future);
    final opened = window.openPage(page);
    await window.close();
    expect(await answer, isNull);
    expect(calls.map((call) => call.method), ['open', 'close']);
    link.complete(null);
    expect(await opened, isTrue);
  });
}
