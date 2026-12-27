import 'package:autofill_shared/credential_matcher.dart';
import 'package:collection/collection.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Where somebody signs in, as far as what they typed tells it.
class LoginSite {
  const LoginSite(this.name, [this.url]);

  /// Takes a name or an address.
  factory LoginSite.parse(String text) {
    final value = text.trim();
    final byName = known.firstWhereOrNull(
      (site) => site.name.toLowerCase() == value.toLowerCase(),
    );
    if (byName != null) {
      return byName;
    }
    // An email address has a domain, too, but often not the one of the site.
    final domain = value.contains(nonNls('@'))
        ? null
        : CredentialMatcher.instance.registrableDomain(value);
    if (domain == null) {
      return LoginSite(value);
    }
    final host = CredentialMatcher.hostOf(value)!;
    // The page to sign in is known. But not for another part of the site.
    return known.firstWhereOrNull(
          (site) =>
              value.toLowerCase() == domain &&
              CredentialMatcher.instance.registrableDomain(site.url) == domain,
        ) ??
        LoginSite(host, withScheme(value));
  }

  /// Sites with one address everywhere, and the page to sign in there.
  @NonNls
  static const known = [
    LoginSite('Google', 'https://accounts.google.com'),
    LoginSite('Facebook', 'https://www.facebook.com'),
    LoginSite('Instagram', 'https://www.instagram.com'),
    LoginSite('Netflix', 'https://www.netflix.com/login'),
    LoginSite('Spotify', 'https://accounts.spotify.com'),
    LoginSite('PayPal', 'https://www.paypal.com/signin'),
  ];

  @NonNls
  static String withScheme(String address) =>
      address.contains('://') ? address : 'https://$address';

  final String name;

  /// Null if it isn't known. AutoFill finds a login by its address.
  final String? url;
}
