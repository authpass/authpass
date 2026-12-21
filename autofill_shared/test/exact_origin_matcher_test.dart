import 'package:autofill_shared/credential_matcher.dart';
import 'package:autofill_shared/exact_origin_matcher.dart';
import 'package:kdbx/kdbx.dart';
import 'package:test/test.dart';

void main() {
  const site = 'https://example.com';
  final matcher = ExactOriginMatcher(frameOrigin: site);

  bool matches(String? frame, String? url) =>
      ExactOriginMatcher(frameOrigin: frame).matchesUrl(url);

  test('only stored URLs can have a path, query or fragment', () {
    for (final suffix in [
      '/',
      '/login/a%20b?next=https://other.test/#section',
      '/..',
      '?',
      '?query',
      '#',
      '#fragment',
    ]) {
      expect(matcher.matchesUrl('$site$suffix'), isTrue, reason: suffix);
      expect(matches('$site$suffix', site), isFalse, reason: suffix);
    }
    expect(matcher.matchesUrl('https://other.test/?next=$site'), isFalse);
  });

  test('compares the complete host case insensitively', () {
    expect(
      matches('HTTPS://WWW.Example.com', 'https://www.EXAMPLE.com'),
      isTrue,
    );
    expect(matches('https://www.example.com', site), isFalse);
    expect(matcher.matchesUrl('$site.evil.test'), isFalse);
    expect(matcher.matchesUrl('https://notexample.com'), isFalse);
    expect(matches('https://xn-example.com', 'https://xn-example.com'), isTrue);
  });

  test('rejects IDN labels until browser-compatible validation is available', () {
    for (final host in [
      // Uri accepts these as DNS labels, but the WHATWG URL parser rejects them.
      'xn--a.example',
      'xn--0.example',
      'xn--zzzzzz.example',
      'login.XN--abc.example',
      'example.xn--a',
      // Valid IDNs are also outside the supported set.
      'xn--bcher-kva.example',
      'bücher.example',
    ]) {
      final origin = 'https://$host';
      expect(matches(origin, '$origin/login'), isFalse, reason: host);
    }
  });

  test('compares effective HTTPS ports in both directions', () {
    expect(matcher.matchesUrl('$site:443/login'), isTrue);
    expect(matches('$site:443', site), isTrue);
    expect(matches('$site:8443', '$site:8443/login'), isTrue);
    expect(matches('$site:65535', '$site:65535'), isTrue);
    expect(matches('$site:8443', site), isFalse);
    expect(matches('$site:8443', '$site:443'), isFalse);
    expect(matches('$site:8443', '$site:8444'), isFalse);
  });

  test('suggestions may rank without an exact origin match', () {
    const related = 'https://accounts.example.com';
    final normalizedHosts = [
      'https://www.example.com',
      'example.com',
      'http://example.com',
      '$site:8443',
    ];
    final ranked = CredentialMatcher.instance.rank(
      [CredentialRequest.web(site)],
      [related, ...normalizedHosts],
      (url) => [url],
    );
    expect(ranked, [...normalizedHosts, related]);
    expect(ranked.where(matcher.matchesUrl), isEmpty);
    expect(matches('https://login.example.com', related), isFalse);
  });

  test('localhost and IP literals never match even themselves', () {
    for (final host in [
      'localhost',
      'LOCALHOST.',
      'login.LocalHost',
      '192.0.2.1',
      '127.1',
      '2130706433',
      '0177.0.0.1',
      '0x7f000001',
      '0x7f.0x1',
      '[::1]',
      '[2001:db8::1]',
      '[::ffff:127.0.0.1]',
    ]) {
      final url = 'https://$host';
      expect(matches(url, url), isFalse, reason: host);
    }
  });

  test('rejects malformed or ambiguous values on either side', () {
    for (final value in [
      null,
      '',
      'null',
      'example.com',
      '//example.com',
      'http://example.com',
      'androidapp://example.com',
      'https://',
      'https:///example.com',
      'https://intranet',
      'https://example..com',
      'https://-example.com',
      'https://example-.com',
      'https://ex_ample.com',
      'https://${'a' * 64}.com',
      'https://${'a.' * 126}com',
      '$site.',
      ' $site',
      '$site\n',
      '$site\u0000',
      'https://exam\tple.com',
      'https://%65xample.com',
      'https://@example.com',
      'https://user:pass@example.com',
      '$site@other.test',
      r'https://example.com\@other.test',
      '$site:',
      '$site:+443',
      '$site:0443',
      '$site:0',
      '$site:65536',
      '$site:999999999999999999999',
      '$site:443:443',
      '$site:abc',
      '$site/%zz',
    ]) {
      expect(matches(value, value), isFalse, reason: value);
      expect(matches(value, site), isFalse, reason: value);
      expect(matcher.matchesUrl(value), isFalse, reason: value);
    }
  });

  test('checks the main and additional URLs independently', () {
    final file = KdbxFormat().create(
      Credentials.composite(ProtectedValue.fromString('test'), null),
      'test',
    );
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    expect(matcher.matchesEntry(entry), isFalse);
    entry
      ..setString(KdbxKeyCommon.URL, PlainValue('https://other.test/login'))
      ..setString(KdbxKey('Notes'), PlainValue(site))
      ..setString(KdbxKey('KP2A_URL'), PlainValue('http://example.com'))
      ..setString(KdbxKey('KP2A_URL2'), PlainValue('$site:8443'));
    expect(matcher.matchesEntry(entry), isFalse);
    expect(
      ExactOriginMatcher(frameOrigin: 'https://other.test').matchesEntry(entry),
      isTrue,
    );
    expect(
      ExactOriginMatcher(frameOrigin: '$site:8443').matchesEntry(entry),
      isTrue,
    );
    entry.setString(KdbxKey('kp2a_url_1'), PlainValue('$site/login'));
    expect(matcher.matchesEntry(entry), isTrue);
    expect(ExactOriginMatcher(frameOrigin: null).matchesEntry(entry), isFalse);
  });
}
