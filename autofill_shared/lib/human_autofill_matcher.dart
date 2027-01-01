import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'credential_matcher.dart';
import 'src/web_url.dart';

/// Candidate selection for a person choosing a login in Chrome.
///
/// Supply the browser's serialized HTTPS frame origin and only entries in
/// scope for this profile. A match grants no permission to list or fill an
/// account. Agent fills and save updates require their own exact origin check.
/// As with the default exact origin policy, IP literals, localhost and
/// unvalidated IDNs are ineligible.
@NonNls
final class HumanAutofillMatcher {
  HumanAutofillMatcher({required String? frameOrigin})
    : _frame = WebUrl.frameOrigin(frameOrigin);

  final Uri? _frame;

  /// The domain to name above the second group, if any.
  late final String? registrableDomain = _frame == null
      ? null
      : CredentialMatcher.instance.registrableDomainOfHost(_frame.host);

  /// Bare hosts assume HTTPS. Uri omits each scheme's default port, so an
  /// old HTTP login on port 80 can match HTTPS on 443. Any non-default port
  /// must be present on both sides, even for the second group.
  CredentialMatchQuality? matchUrl(String? storedUrl) {
    final frame = _frame;
    if (frame == null) {
      return null;
    }
    final saved = WebUrl.humanSuggestion(storedUrl);
    if (saved == null ||
        saved.hasPort != frame.hasPort ||
        (saved.hasPort && saved.port != frame.port)) {
      return null;
    }
    if (saved.host == frame.host) {
      return CredentialMatchQuality.host;
    }

    // Check the full hosts before treating www as an alias. For example,
    // www.github.io and github.io belong to different parties.
    final domain = registrableDomain;
    if (domain == null || !_sharesDomain(saved.host, domain)) {
      return null;
    }
    // In www.github.io the www label names the tenant itself.
    String withoutAlias(String host) =>
        host != domain && host.startsWith('www.') ? host.substring(4) : host;

    return withoutAlias(saved.host) == withoutAlias(frame.host)
        ? CredentialMatchQuality.host
        : CredentialMatchQuality.registrableDomain;
  }

  static bool _sharesDomain(String host, String domain) {
    if (host == domain) {
      return true;
    }
    // Skip unrelated entries cheaply. A parent suffix alone is insufficient:
    // a more specific private rule may apply to the saved host.
    return host.endsWith('.$domain') &&
        CredentialMatcher.instance.registrableDomainOfHost(host) == domain;
  }

  /// The strongest match across the main URL and all KP2A_URL* fields.
  CredentialMatchQuality? matchEntry(KdbxEntry entry) {
    if (_frame == null) {
      return null;
    }
    CredentialMatchQuality? best;
    for (final url in entry.autofillUrls) {
      final quality = matchUrl(url);
      if (quality == CredentialMatchQuality.host) {
        return quality;
      }
      best ??= quality;
    }
    return best;
  }

  static final _reference = RegExp('{REF:', caseSensitive: false);

  /// The desktop chooser cannot resolve KeePass references, even when
  /// only part of a field refers to another entry.
  static bool hasReference(String value) => _reference.hasMatch(value);

  /// A saved origin to show in a separate review before linking an unrelated
  /// website. Never show a protected URL, a path or a query. Only accept the
  /// canonical HTTPS origin the browser sends, including a non-default port.
  String? savedOriginForLink(KdbxEntry entry, String origin) {
    if (_frame?.origin != origin ||
        registrableDomain == null ||
        canRemember(entry)) {
      return null;
    }
    for (final url in entry.unprotectedAutofillUrls) {
      if (hasReference(url)) {
        continue;
      }
      final saved = WebUrl.humanSuggestion(url);
      if (saved != null &&
          CredentialMatcher.instance.registrableDomainOfHost(saved.host) !=
              null) {
        return saved.origin;
      }
    }
    return null;
  }

  /// Whether the ordinary remember checkbox may save this website in [entry].
  /// Not if the entry belongs to another website, because one wrong
  /// choice on a fake page would be enough. Any other text counts as another
  /// website, because a single word can be a computer at home. Only names of
  /// apps don't. The port makes no difference.
  bool canRemember(KdbxEntry entry) {
    final frame = _frame;
    if (frame == null) {
      return false;
    }
    final domain = registrableDomain;
    final urls = entry.autofillUrls.map((url) => url.trim()).toList();
    return urls.every((url) => CredentialMatcher.applicationOf(url) != null) ||
        urls.any((url) {
          final host = WebUrl.humanSuggestion(url)?.host;
          return host != null &&
              (host == frame.host ||
                  (domain != null && _sharesDomain(host, domain)));
        });
  }

  /// Show `exactHost` first. `otherLogins` requires a separate choice.
  /// Each entry goes into at most one group, preserving input order in both.
  ({List<KdbxEntry> exactHost, List<KdbxEntry> otherLogins}) rank(
    Iterable<KdbxEntry> entries,
  ) {
    final exactHost = <KdbxEntry>[];
    final otherLogins = <KdbxEntry>[];
    for (final entry in entries) {
      final quality = matchEntry(entry);
      if (quality == CredentialMatchQuality.host) {
        exactHost.add(entry);
      } else if (quality == CredentialMatchQuality.registrableDomain) {
        otherLogins.add(entry);
      }
    }
    return (exactHost: exactHost, otherLogins: otherLogins);
  }
}
