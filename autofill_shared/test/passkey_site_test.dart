import 'package:autofill_shared/passkey_site.dart';
import 'package:test/test.dart';

void main() {
  PasskeySite? site(String origin, [String? rpId]) =>
      PasskeySite.of(origin: origin, rpId: rpId);

  test('uses the host without a site id', () {
    final found = site('https://login.example.com:8443')!;
    expect(found.rpId, 'login.example.com');
    expect(found.origin, 'https://login.example.com:8443');
  });

  test('accepts the host and its parents up to the registrable domain', () {
    for (final (origin, rpId) in [
      ('https://example.com', 'example.com'),
      ('https://a.b.example.com', 'b.example.com'),
      ('https://a.b.example.com', 'example.com'),
      ('https://a.b.example.com:8443', 'example.com'),
      ('https://shop.example.co.uk', 'example.co.uk'),
      ('https://www.alice.github.io', 'alice.github.io'),
    ]) {
      expect(site(origin, rpId)?.rpId, rpId, reason: '$origin $rpId');
    }
  });

  test('refuses every other site id', () {
    for (final (origin, rpId) in [
      ('https://example.com', 'login.example.com'),
      ('https://example.com', 'other.com'),
      ('https://notexample.com', 'example.com'),
      ('https://example.com.evil.net', 'example.com'),
      ('https://login.example.com', 'com'),
      ('https://shop.example.co.uk', 'co.uk'),
      ('https://alice.github.io', 'github.io'),
      ('https://alice.github.io', 'bob.github.io'),
      ('https://login.example.com', ''),
      ('https://login.example.com', '.example.com'),
      ('https://login.example.com', 'example.com.'),
      ('https://login.example.com', 'EXAMPLE.com'),
      ('https://login.example.com', 'https://example.com'),
      ('https://login.example.com:8443', 'login.example.com:8443'),
      ('https://a.unknown-suffix', 'unknown-suffix'),
    ]) {
      expect(site(origin, rpId), isNull, reason: '$origin $rpId');
    }
  });

  test('refuses origins that are not plain https names', () {
    for (final origin in [
      '',
      'null',
      'http://example.com',
      'https://example.com/',
      'https://example.com:443',
      'https://EXAMPLE.com',
      'https://user@example.com',
      'https://localhost',
      'https://127.0.0.1',
      'https://[::1]',
      'https://xn--bcher-kva.example',
      'chrome-extension://abcdefghijklmnop',
    ]) {
      expect(site(origin), isNull, reason: origin);
    }
  });

  test('knows a passkey made on the same host', () {
    final docs = site('https://docs.example.com', 'example.com')!;
    expect(docs.isOwn('https://docs.example.com'), isTrue);
    expect(docs.isOwn('https://docs.example.com:8443'), isTrue);
    expect(docs.isOwn('https://example.com'), isFalse);
    expect(docs.isOwn('https://www.example.com'), isFalse);
    // Made on Android by an app, on a Mac, or somewhere else.
    expect(docs.isOwn('android:apk-key-hash:abc'), isFalse);
    expect(docs.isOwn('macos'), isFalse);
    expect(docs.isOwn(null), isFalse);
    expect(docs.otherHost('https://docs.example.com'), isNull);
    expect(docs.otherHost('https://www.example.com'), 'www.example.com');
    expect(docs.otherHost('macos'), isNull);
    // The site id is this very host, so nobody else can be meant.
    expect(site('https://example.com', 'example.com')!.isOwn(null), isTrue);
  });
}
