import 'package:autofill_shared/credential_matcher.dart';
import 'package:autofill_shared/exact_origin_matcher.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:kdbx/kdbx.dart';
import 'package:test/test.dart';

void main() {
  const site = 'https://example.com';
  const exact = CredentialMatchQuality.host;
  const related = CredentialMatchQuality.registrableDomain;
  final matcher = HumanAutofillMatcher(frameOrigin: site);

  group('human suggestions', () {
    test('accepts legacy saved URLs without relaxing exact origin', () {
      final strict = ExactOriginMatcher(frameOrigin: site);
      for (final url in [
        'example.com',
        '  EXAMPLE.com/login  ',
        'example.com/path?next=https://other.test',
        'http://example.com',
        'HTTP://www.example.com:80/login',
        'https://WWW.Example.com:443/path?q=a%20b#form',
      ]) {
        expect(matcher.matchUrl(url), exact, reason: url);
        expect(strict.matchesUrl(url), isFalse, reason: url);
      }
      final www = HumanAutofillMatcher(frameOrigin: 'HTTPS://WWW.Example.com');
      expect(www.matchUrl('$site/login'), exact);
      expect(www.matchUrl('www2.example.com'), related);
      expect(www.matchUrl('example.com.evil.test'), isNull);
      expect(www.matchUrl('notexample.com'), isNull);
    });

    test('requires a serialized HTTPS frame origin', () {
      for (final origin in [
        null,
        '',
        'null',
        'example.com',
        'http://example.com',
        ' https://example.com',
        'https://user@example.com',
        'https://%65xample.com',
        'https://xn--bcher-kva.example.com',
        '$site/',
        '$site?query',
        '$site#fragment',
        '$site:',
        '$site:0443',
      ]) {
        final invalid = HumanAutofillMatcher(frameOrigin: origin);
        expect(invalid.matchUrl(site), isNull);
        expect(invalid.matchUrl('login.example.com'), isNull);
        expect(invalid.registrableDomain, isNull);
      }
    });

    test('excludes local hosts and IPs even for identical URLs', () {
      for (final host in ['localhost', 'a.localhost', '192.0.2.1', '[::1]']) {
        final origin = 'https://$host';
        final local = HumanAutofillMatcher(frameOrigin: origin);
        expect(local.matchUrl(origin), isNull);
      }
    });

    test('ignores malformed, non-web and ambiguous saved values', () {
      for (final url in [
        null,
        '',
        'androidapp://example.com',
        'otpauth://example.com',
        'ftp://example.com',
        'https:///example.com',
        'https://example.com.evil.test/?next=$site',
        'user@example.com',
        'https://@example.com',
        r'https://example.com\@other.test',
        'https://%65xample.com',
        'xn--bcher-kva.example.com',
        'bücher.example.com',
        'bad..example.com',
        'example.com.',
        'example.com:0',
        'example.com:65536',
        'http://example.com:080',
        '$site/%zz',
      ]) {
        expect(matcher.matchUrl(url), isNull, reason: url);
      }
    });

    test('compares non-default ports in both groups and directions', () {
      final custom = HumanAutofillMatcher(frameOrigin: '$site:8443');
      for (final host in ['example.com', 'login.example.com']) {
        final quality = host == 'example.com' ? exact : related;
        for (final url in [host, 'https://$host:443', 'http://$host:80']) {
          expect(matcher.matchUrl(url), quality);
          expect(custom.matchUrl(url), isNull);
        }
        for (final prefix in ['', 'http://', 'https://']) {
          expect(custom.matchUrl('$prefix$host:8443/login'), quality);
          expect(custom.matchUrl('$prefix$host:8444'), isNull);
          expect(matcher.matchUrl('$prefix$host:8443'), isNull);
        }
      }
      expect(matcher.matchUrl('$site:80'), isNull);
      expect(matcher.matchUrl('http://example.com:443'), isNull);
    });
  });

  group('registrable domain', () {
    test('respects multi-label suffixes and private tenants', () {
      final uk = HumanAutofillMatcher(frameOrigin: 'https://id.example.co.uk');
      expect(uk.registrableDomain, 'example.co.uk');
      expect(uk.matchUrl('http://mail.example.co.uk'), related);
      expect(uk.matchUrl('other.co.uk'), isNull);
      expect(uk.matchUrl('co.uk'), isNull);

      final tenant = HumanAutofillMatcher(frameOrigin: 'https://a.github.io');
      expect(tenant.registrableDomain, 'a.github.io');
      expect(tenant.matchUrl('www.a.github.io'), exact);
      expect(tenant.matchUrl('id.a.github.io'), related);
      expect(tenant.matchUrl('b.github.io'), isNull);
      expect(tenant.matchUrl('github.io'), isNull);
    });

    test('a private rule can override a shared parent domain', () {
      final parent = HumanAutofillMatcher(frameOrigin: 'https://amazonaws.com');
      expect(parent.matchUrl('id.amazonaws.com'), related);
      expect(parent.matchUrl('a.s3.amazonaws.com'), isNull);
      expect(parent.matchUrl('a.b.compute.amazonaws.com'), isNull);
    });

    test('www may itself be a tenant or a public suffix', () {
      final www = HumanAutofillMatcher(frameOrigin: 'https://www.github.io');
      expect(www.registrableDomain, 'www.github.io');
      expect(www.matchUrl('id.www.github.io'), related);
      expect(www.matchUrl('github.io'), isNull);
      final parent = HumanAutofillMatcher(frameOrigin: 'https://github.io');
      expect(parent.matchUrl('www.github.io'), isNull);
      final ro = HumanAutofillMatcher(frameOrigin: 'https://a.www.ro');
      expect(ro.matchUrl('b.www.ro'), isNull);
    });

    test('preserves www inside a registrable domain in both directions', () {
      for (final domain in ['www.github.io', 'www.ck']) {
        final bare = HumanAutofillMatcher(frameOrigin: 'https://$domain');
        final alias = HumanAutofillMatcher(frameOrigin: 'https://www.$domain');
        expect(bare.matchUrl('www.$domain'), exact);
        expect(alias.matchUrl(domain), exact);
      }
      expect(matcher.matchUrl('www.www.example.com'), related);
    });

    test('unknown suffixes allow identical hosts only', () {
      final unknown = HumanAutofillMatcher(frameOrigin: 'https://a.test');
      expect(unknown.registrableDomain, isNull);
      expect(unknown.matchUrl('a.test'), exact);
      expect(unknown.matchUrl('b.a.test'), isNull);
    });
  });

  group('entry ranking', () {
    final file = KdbxFormat().create(
      Credentials.composite(ProtectedValue.fromString('test'), null),
      'test',
    );
    KdbxEntry entry(Map<String, String> fields) {
      final result = KdbxEntry.create(file, file.body.rootGroup);
      for (final field in fields.entries) {
        result.setString(KdbxKey(field.key), PlainValue(field.value));
      }
      return result;
    }

    test('keeps input order within groups and uses the best URL once', () {
      final first = entry({'URL': 'mail.example.com'});
      final promoted = entry({
        'URL': 'login.example.com',
        'KP2A_URL': '$site:8443',
        'kp2a_url_1': 'http://example.com',
        'KP2A_URL2': 'mail.example.com',
      });
      final skipped = entry({'URL': 'other.test', 'Notes': site});
      final second = entry({'KP2A_URL2': 'id.example.com'});
      final direct = entry({'URL': site, 'KP2A_URL': 'login.example.com'});
      final groups = matcher.rank([first, promoted, skipped, second, direct]);
      expect(groups.exactHost, [promoted, direct]);
      expect(groups.otherLogins, [first, second]);
      expect(matcher.matchEntry(skipped), isNull);
    });

    test('link review skips unresolved references like the chooser', () {
      for (final url in [
        'https://other.net/{REF:U@I:0123}',
        'https://other.net/login?user={ref:U@I:0123}',
      ]) {
        final login = entry({'URL': url});
        expect(matcher.savedOriginForLink(login, site), isNull);
        login.setString(KdbxKey('KP2A_URL'), PlainValue('shop.example.net'));
        expect(
          matcher.savedOriginForLink(login, site),
          'https://shop.example.net',
        );
      }
    });

    test('only public origins can be compared for a separate link', () {
      final login = entry({'URL': 'https://other.net:8443/path?q=private'});
      expect(matcher.savedOriginForLink(login, site), 'https://other.net:8443');
      expect(matcher.canRemember(login), isFalse);
      for (final invalid in [
        'http://example.com',
        '$site/',
        '$site:443',
        '$site?query',
        'https://xn--bcher-kva.example.com',
      ]) {
        final page = HumanAutofillMatcher(frameOrigin: invalid);
        expect(page.savedOriginForLink(login, invalid), isNull);
      }
      for (final url in [
        'router',
        'https://mail.example.com',
        'https://user@other.net',
        'androidapp://org.example.app',
      ]) {
        expect(matcher.savedOriginForLink(entry({'URL': url}), site), isNull);
      }
      login.setString(
        KdbxKeyCommon.URL,
        ProtectedValue.fromString('other.net'),
      );
      expect(matcher.savedOriginForLink(login, site), isNull);
      login.setString(KdbxKey('KP2A_URL'), PlainValue('shop.example.net'));
      expect(
        matcher.savedOriginForLink(login, site),
        'https://shop.example.net',
      );
    });

    group('remembering this website', () {
      for (final MapEntry(key: name, value: fields) in {
        'without an address': <String, String>{},
        'with an empty address': {'URL': '  '},
        'of an app': {'URL': 'androidapp://com.example.app'},
        'of another host here': {'URL': 'mail.example.com'},
        'of another port here': {'URL': '$site:8443'},
        'of this and another website': {
          'URL': 'https://other.net',
          'KP2A_URL': 'http://login.example.com',
        },
      }.entries) {
        test('is possible for a login $name', () {
          expect(matcher.canRemember(entry(fields)), isTrue);
        });
      }

      for (final url in [
        'https://other.net',
        'other.net',
        'https://example.com.other.net',
        'https://example.com@other.net',
        'https://192.168.1.1',
        'https://nas/',
        'localhost:8080',
        'router',
        'other。net',
        '{TITLE}',
        'my bank',
        'https://bücher.de',
        'https://xn--bcher-kva.de',
        '{REF:A@I:0123}',
      ]) {
        test('is refused for a login of $url', () {
          expect(matcher.canRemember(entry({'URL': url})), isFalse);
          expect(matcher.canRemember(entry({'KP2A_URL_1': url})), isFalse);
        });
      }

      test('is refused for a protected address of another website', () {
        final hidden = entry({})
          ..setString(
            KdbxKeyCommon.URL,
            ProtectedValue.fromString('https://other.net'),
          );
        expect(matcher.canRemember(hidden), isFalse);
      });

      test('keeps customers of a shared host apart', () {
        final page = HumanAutofillMatcher(frameOrigin: 'https://a.github.io');
        expect(page.canRemember(entry({'URL': 'b.github.io'})), isFalse);
        expect(page.canRemember(entry({'URL': 'x.a.github.io'})), isTrue);
      });

      test('needs a page with a valid https address', () {
        for (final page in [null, 'http://example.com', 'https://1.2.3.4']) {
          final matcher = HumanAutofillMatcher(frameOrigin: page);
          expect(matcher.canRemember(entry({})), isFalse, reason: page);
        }
      });
    });
  });
}
