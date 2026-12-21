import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Shared syntax checks for browser origins and saved web URLs.
@NonNls
abstract final class WebUrl {
  // Check the raw authority before Uri can normalize away an empty port,
  // empty userinfo or escapes. Only canonical decimal ports 1..65535 qualify.
  static const _hostPort = r'[a-z0-9.-]{1,253}(?::[1-9][0-9]{0,4})?(?=[/?#]|$)';
  static final _https = RegExp('^https://$_hostPort', caseSensitive: false);
  static final _http = RegExp('^http://$_hostPort', caseSensitive: false);
  static final _label = RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$');
  static final _invalidUrl = RegExp(r'[\s\x00-\x1f\x7f\\]|%(?![0-9a-fA-F]{2})');
  static final _numericLabel = RegExp(r'^(?:[0-9]+|0x[0-9a-f]*)$');

  static Uri? frameOrigin(
    String? value, [
    bool Function(String)? idnaValidator,
  ]) {
    final uri = _parse(value, _https, frame: true);
    if (uri == null) {
      return null;
    }
    // Validate only the browser host. Never pass vault data to a validator.
    if (_hasIdn(uri)) {
      try {
        if (idnaValidator?.call(uri.host) != true) {
          return null;
        }
      } catch (_) {
        return null;
      }
    }
    return uri;
  }

  static bool _hasIdn(Uri uri) =>
      uri.host.split('.').any((label) => label.startsWith('xn--'));

  static Uri? storedHttps(String? value) => _parse(value, _https);

  /// Only human suggestions accept HTTP and bare hosts. A different stored
  /// host cannot rely on IDNA validation of the frame host.
  static Uri? humanSuggestion(String? value) {
    if (value == null) {
      return null;
    }
    final url = value.trim();
    final uri = _http.hasMatch(url)
        ? _parse(url, _http)
        : storedHttps(_https.hasMatch(url) ? url : 'https://$url');
    return uri == null || _hasIdn(uri) ? null : uri;
  }

  static Uri? _parse(String? value, RegExp authority, {bool frame = false}) {
    if (value == null) {
      return null;
    }
    final match = authority.firstMatch(value);
    if (match == null ||
        (frame && match.end != value.length) ||
        _invalidUrl.hasMatch(value)) {
      return null;
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.port > 65535) {
      return null;
    }

    // Reject numeric final labels to catch short, octal and hex IPv4 forms.
    final labels = uri.host.split('.');
    if (labels.length < 2 ||
        labels.last == 'localhost' ||
        _numericLabel.hasMatch(labels.last) ||
        !labels.every(_label.hasMatch)) {
      return null;
    }
    return uri;
  }
}
