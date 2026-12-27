import 'package:authpass/utils/login_site.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (text, name, url) in [
    ('Netflix', 'Netflix', 'https://www.netflix.com/login'),
    (' netflix ', 'Netflix', 'https://www.netflix.com/login'),
    ('Google.com', 'Google', 'https://accounts.google.com'),
    ('mail.google.com', 'mail.google.com', 'https://mail.google.com'),
    ('google.com/maps', 'google.com', 'https://google.com/maps'),
    ('library.org', 'library.org', 'https://library.org'),
    ('www.library.org', 'library.org', 'https://www.library.org'),
    ('http://library.org/a', 'library.org', 'http://library.org/a'),
    ('PayPal.com/', 'PayPal', 'https://www.paypal.com/signin'),
    ('//library.org', 'library.org', 'https://library.org'),
    // At home.
    ('192.168.0.1', '192.168.0.1', 'http://192.168.0.1'),
    ('localhost:8080/a', 'localhost', 'http://localhost:8080/a'),
    ('https://nas.local', 'nas.local', 'https://nas.local'),
    // No address for a browser.
    ('javascript://a.com/%0Aalert(1)', 'javascript://a.com/%0Aalert(1)', null),
    ('androidapp://com.example.app', 'androidapp://com.example.app', null),
    ('ftp://192.168.0.1', 'ftp://192.168.0.1', null),
    ('City library', 'City library', null),
    ('library', 'library', null),
    ('alex@example.com', 'alex@example.com', null),
  ]) {
    test('understands “$text”', () {
      final site = LoginSite.parse(text);
      expect((site.name, site.url), (name, url));
    });
  }

  test('AutoFill finds the known sites', () {
    for (final site in LoginSite.known) {
      expect(
        CredentialMatcher.instance.registrableDomain(site.url),
        '${site.name.toLowerCase()}.com',
      );
    }
  });
}
