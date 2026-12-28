import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'credential_matcher.dart';
import 'src/web_url.dart';

/// A website that asks for a passkey through the Chrome extension, where
/// nobody has compared the site id (`rpId`) with the page before us.
///
/// Follows the rules of WebAuthn. Passwords are matched more loosely, so never
/// use [CredentialMatcher.match] or its relatives for a passkey.
@NonNls
final class PasskeySite {
  PasskeySite._(this.origin, this.host, this.rpId);

  /// The website at [origin], or null if it may not use passkeys for [rpId].
  ///
  /// [origin] is what the browser reports, never what the page says. Without
  /// an [rpId], the site id is the host of the page.
  ///
  /// IP addresses, `localhost` and names with `xn--` are refused, as for
  /// passwords. The browser can still answer them.
  static PasskeySite? of({required String origin, required String? rpId}) {
    final uri = WebUrl.frameOrigin(origin);
    // Only the exact text of an origin may end up in the signed client data.
    if (uri == null || uri.origin != origin) {
      return null;
    }
    final host = uri.host;
    final id = rpId ?? host;
    if (id != host && !_isParent(id, host)) {
      return null;
    }
    return PasskeySite._(origin, host, id);
  }

  /// `example.com` for `login.example.com`, but never a suffix that belongs to
  /// different owners, such as `co.uk` or `github.io`.
  static bool _isParent(String id, String host) {
    final domain = CredentialMatcher.instance.registrableDomainOfHost(host);
    return domain != null &&
        host.endsWith('.$id') &&
        (id == domain || id.endsWith('.$domain'));
  }

  final String origin;
  final String host;
  final String rpId;

  /// Whether a passkey that was made at [createdAt] was made on this host. If
  /// not, a person has to look at both addresses first, because a parent
  /// domain can have subdomains of somebody else.
  bool isOwn(String? createdAt) =>
      rpId == host || WebUrl.frameOrigin(createdAt)?.host == host;

  /// The host where a passkey was made at [createdAt], if it is another one.
  String? otherHost(String? createdAt) {
    final other = WebUrl.frameOrigin(createdAt)?.host;
    return other == host ? null : other;
  }
}
