import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/cloud_storage/oauth_loopback.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the browser does with the address of the redirect.
Future<({int status, String body, HttpHeaders headers})> _browse(
  Uri uri, {
  String method = 'GET',
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, uri);
    final response = await request.close();
    return (
      status: response.statusCode,
      body: await utf8.decodeStream(response),
      headers: response.headers,
    );
  } finally {
    client.close();
  }
}

void main() {
  late OAuthLoopbackRedirect redirect;
  late Future<String?> code;

  Uri answer(Map<String, String> parameters) => redirect.redirectUri.replace(
    path: '/',
    queryParameters: {'state': redirect.state, ...parameters},
  );

  setUp(() async {
    redirect = await OAuthLoopbackRedirect.bind();
    code = redirect.waitForCode(
      doneMessage: 'Done <b>',
      failedMessage: 'Failed',
    );
    addTearDown(redirect.close);
  });

  Future<void> expectClosed() => expectLater(
    _browse(redirect.redirectUri),
    throwsA(isA<SocketException>()),
  );

  test('listens on the loopback address only', () {
    expect(redirect.redirectUri.toString(), startsWith('http://127.0.0.1:'));
    expect(redirect.redirectUri.port, greaterThan(0));
    unawaited(code);
  });

  test('uses a new state for every sign-in', () async {
    final other = await OAuthLoopbackRedirect.bind();
    addTearDown(other.close);
    expect(other.state, isNot(redirect.state));
    expect(
      base64Url.decode(base64Url.normalize(redirect.state)),
      hasLength(32),
    );
  });

  test('returns the code and tells the user', () async {
    final page = await _browse(answer({'code': 'test-code'}));
    expect(await code, 'test-code');
    expect(page.status, 200);
    expect(page.body, contains('Done &lt;b&gt;'));
    expect(page.body, isNot(contains('test-code')));
    expect(page.headers.value('cache-control'), 'no-store');
    expect(page.headers.value('referrer-policy'), 'no-referrer');
    await expectClosed();
  });

  test('ignores everything which is not the answer', () async {
    final wrongState = answer({'code': 'other', 'state': 'x'});
    for (final uri in [
      redirect.redirectUri.replace(path: '/favicon.ico'),
      redirect.redirectUri.replace(path: '/', query: 'code=other'),
      wrongState,
      answer({'code': 'other'}).replace(path: '/other'),
      Uri.parse('${redirect.redirectUri}/?state=%FF&code=other'),
    ]) {
      expect((await _browse(uri)).status, 404, reason: '$uri');
    }
    expect(
      (await _browse(answer({'code': 'other'}), method: 'POST')).status,
      404,
    );
    // The sign-in goes on.
    await _browse(answer({'code': 'test-code'}));
    expect(await code, 'test-code');
  });

  test('returns null if the user refused', () async {
    final page = await _browse(answer({'error': 'access_denied'}));
    expect(await code, isNull);
    expect(page.body, contains('Failed'));
  });

  test('reports other errors, but only their code', () async {
    final failure = expectLater(
      code,
      throwsA(
        isA<OAuthTokenException>().having(
          (e) => e.message,
          'message',
          contains('(invalid_scope)'),
        ),
      ),
    );
    await _browse(answer({'error': 'invalid_scope'}));
    await failure;
  });

  test('does not repeat text from the browser', () async {
    final failure = expectLater(
      code,
      throwsA(
        isA<OAuthTokenException>().having(
          (e) => e.message,
          'message',
          isNot(contains('call')),
        ),
      ),
    );
    await _browse(answer({'error': 'Please call 555'}));
    await failure;
  });

  test('returns null when closed', () async {
    await redirect.close();
    expect(await code, isNull);
    await expectClosed();
  });
}
