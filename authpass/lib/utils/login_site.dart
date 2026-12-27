import 'package:authpass/utils/constants.dart';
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
      return _local(value) ?? LoginSite(value);
    }
    final address = webAddress(value);
    if (address == null) {
      return LoginSite(value);
    }
    // The page to sign in is known. But not for another part of the site.
    return known.firstWhereOrNull(
          (site) =>
              value.toLowerCase().replaceFirst(
                    _slashAtEnd,
                    CharConstants.empty,
                  ) ==
                  domain &&
              CredentialMatcher.instance.registrableDomain(site.url) == domain,
        ) ??
        LoginSite(CredentialMatcher.hostOf(value)!, address);
  }

  /// For example a router.
  static LoginSite? _local(String value) {
    final uri = Uri.tryParse(
      value.contains(_schemeEnd) ? value : 'http://$value', // NON-NLS
    );
    if (uri == null || !_schemes.contains(uri.scheme) || !_isLocal(uri.host)) {
      return null;
    }
    return LoginSite(uri.host, uri.toString());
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
  static final _slashAtEnd = RegExp(r'/$');
  @NonNls
  static const _schemeEnd = '://';
  @NonNls
  static const _schemes = {'http', 'https'};

  @NonNls
  static final _ipAddress = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

  @NonNls
  static bool _isLocal(String host) =>
      host == 'localhost' ||
      host.endsWith('.local') ||
      _ipAddress.hasMatch(host);

  /// Null if [address] is not one for a browser.
  @NonNls
  static String? webAddress(String address) {
    if (address.startsWith('//')) {
      return 'https:$address';
    }
    final end = address.indexOf(_schemeEnd);
    if (end < 0) {
      return 'https://$address';
    }
    return _schemes.contains(address.substring(0, end).toLowerCase())
        ? address
        : null;
  }

  final String name;

  /// Null if it isn't known. AutoFill finds a login by its address.
  final String? url;
}
