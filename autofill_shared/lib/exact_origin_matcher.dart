import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'credential_matcher.dart';
import 'src/web_url.dart';

/// Compares one frame's HTTPS origin with the URLs stored on an entry.
///
/// Supply the browser's serialized frame origin (no trailing slash, path,
/// query or fragment). The caller is responsible for verifying its source.
/// A missing or malformed origin matches nothing.
///
/// Both sides require an explicit HTTPS scheme and a dotted ASCII hostname
/// without a trailing dot. Punycode requires an explicit IDNA validator.
/// Raw Unicode hosts, IP literals, localhost and its subdomains, userinfo
/// and noncanonical ports are rejected.
///
/// [CredentialMatcher] ranks suggestions for people. Its host normalization
/// loses the scheme, port and leading www label, all significant here.
@NonNls
final class ExactOriginMatcher {
  /// If any label starts with `xn--`, [idnaValidator] receives the entire
  /// lowercase ASCII hostname once. Return true only if IDNA validation
  /// succeeds and the canonical ASCII result equals the input. Decoding
  /// punycode alone is insufficient. A missing, rejecting or throwing
  /// validator makes the frame ineligible.
  ExactOriginMatcher({
    required String? frameOrigin,
    bool Function(String asciiHost)? idnaValidator,
  }) : _frameOrigin = WebUrl.frameOrigin(frameOrigin, idnaValidator)?.origin;

  final String? _frameOrigin;

  /// The main URL and each KP2A_URL* field are independent candidates.
  bool matchesEntry(KdbxEntry entry) =>
      _frameOrigin != null && entry.autofillUrls.any(matchesUrl);

  /// A stored URL must specify HTTPS. Its path, query and fragment do not
  /// participate in the comparison. An omitted port means 443 on either side.
  bool matchesUrl(String? storedUrl) =>
      _frameOrigin != null &&
      _frameOrigin == WebUrl.storedHttps(storedUrl)?.origin;
}
