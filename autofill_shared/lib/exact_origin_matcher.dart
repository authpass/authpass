import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'credential_matcher.dart';

/// Compares one frame's HTTPS origin with the URLs stored on an entry.
///
/// Supply the browser's serialized frame origin (no trailing slash, path,
/// query or fragment). The caller is responsible for verifying its source.
/// A missing or malformed origin matches nothing.
///
/// Both sides require an explicit HTTPS scheme and a dotted ASCII hostname
/// without a trailing dot. Internationalized names (including punycode),
/// IP literals, localhost and its subdomains, userinfo and noncanonical ports
/// are rejected.
///
/// [CredentialMatcher] ranks suggestions for people. Its host normalization
/// loses the scheme, port and leading www label, all significant here.
@NonNls
final class ExactOriginMatcher {
  ExactOriginMatcher({required String? frameOrigin})
    : _frameOrigin = _originOf(frameOrigin, frame: true);

  final String? _frameOrigin;

  /// The main URL and each KP2A_URL* field are independent candidates.
  bool matchesEntry(KdbxEntry entry) =>
      _frameOrigin != null && entry.autofillUrls.any(matchesUrl);

  /// A stored URL must specify HTTPS. Its path, query and fragment do not
  /// participate in the comparison. An omitted port means 443 on either side.
  bool matchesUrl(String? storedUrl) =>
      _frameOrigin != null &&
      _frameOrigin == _originOf(storedUrl, frame: false);

  // Check the raw authority before Uri can normalize away an empty port,
  // empty userinfo or escapes. Only canonical decimal ports 1..65535 qualify.
  static final _httpsAuthority = RegExp(
    r'^https://[a-z0-9.-]{1,253}(?::[1-9][0-9]{0,4})?(?=[/?#]|$)',
    caseSensitive: false,
  );
  static final _label = RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$');
  static final _invalidUrl = RegExp(r'[\s\x00-\x1f\x7f\\]|%(?![0-9a-fA-F]{2})');
  static final _numericLabel = RegExp(r'^(?:[0-9]+|0x[0-9a-f]*)$');

  // Uri accepts labels such as xn--a that browsers reject. Decoding punycode
  // alone cannot validate IDNs. Exclude them until we have UTS #46 validation.
  static bool _validLabel(String label) =>
      !label.startsWith('xn--') && _label.hasMatch(label);

  static String? _originOf(String? value, {required bool frame}) {
    if (value == null) {
      return null;
    }
    final authority = _httpsAuthority.firstMatch(value);
    if (authority == null ||
        (frame && authority.end != value.length) ||
        _invalidUrl.hasMatch(value)) {
      return null;
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.port > 65535) {
      return null;
    }

    // Reject numeric final labels to catch short, octal and hex IPv4 forms.
    // Exact equality requires no public suffix lookup.
    final labels = uri.host.split('.');
    if (labels.length < 2 ||
        labels.last == 'localhost' ||
        _numericLabel.hasMatch(labels.last) ||
        !labels.every(_validLabel)) {
      return null;
    }
    return uri.origin;
  }
}
