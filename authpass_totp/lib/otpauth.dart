import 'dart:typed_data';

import 'package:base32/base32.dart';
import 'package:otp/otp.dart' show Algorithm;

export 'package:otp/otp.dart' show Algorithm;

/// The token asks for codes that [OtpAuth] can't describe, for example counter
/// based ones. Codes made from the time or with SHA1 instead would be wrong.
final class const UnsupportedTokenException() extends FormatException {
  this : super('Unsupported kind of one-time password');
}

/// Parameters for a time-based token. Treat [secret] and [toUri] as sensitive.
final class OtpAuth({
  required final Uint8List secret,
  final String label = '',
  final Algorithm algorithm = _defaultAlgorithm,
  final int digits = _defaultDigits,
  final int period = _defaultPeriod,
}) {
  this {
    // otp uses an integer power of ten as the modulus and pads to this
    // width. Keep even extended KeeOTP widths within signed 64-bit range.
    if (secret.isEmpty || digits < 1 || digits > 18 || period < 1) {
      throw const FormatException('Invalid TOTP parameters');
    }
  }

  /// Manual entry and QR import accept an otpauth URI or a bare seed.
  factory fromInput(String value) {
    if (value.startsWith(_uriPrefix)) {
      return OtpAuth.parse(value);
    }
    return OtpAuth(secret: _decode(value));
  }

  /// Parses a stored token. Only a bare seed needs [readSettings], so
  /// self-contained tokens work even if the TrayTOTP settings are unreadable.
  factory parse(String value, {String? Function()? readSettings}) {
    try {
      if (value.startsWith(_uriPrefix)) {
        final uri = Uri.parse(value);
        final params = uri.queryParameters;
        final label = uri.pathSegments.firstOrNull ?? '';
        // `otpauth:hotp/label` has no host. Any other host counts as TOTP,
        // because somebody can have left out the type.
        final type = uri.host.isEmpty ? label : uri.host;
        if (_otherTypes.contains(type.toLowerCase()) ||
            _values(uri, 'encoder').isNotEmpty) {
          throw const UnsupportedTokenException();
        }
        return OtpAuth(
          label: label,
          secret: _decode(params['secret']),
          algorithm: _algorithm(uri, 'algorithm'),
          digits: _number(params['digits'], _defaultDigits),
          period: _number(params['period'], _defaultPeriod),
        );
      }
      if (value.startsWith('key=') || value.contains('&key=')) {
        // KeeOTP stores a query string without the URI prefix.
        final params = Uri.splitQueryString(value);
        final uri = Uri(query: value);
        if (_values(uri, 'type').any((it) => it != 'totp') ||
            _values(uri, 'encoding').any((it) => it != 'base32') ||
            _values(uri, 'encoder').isNotEmpty) {
          throw const UnsupportedTokenException();
        }
        return OtpAuth(
          secret: _decode(params['key']),
          algorithm: _algorithm(uri, 'otphashmode'),
          digits: _number(params['size'], _defaultDigits),
          period: _number(params['step'], _defaultPeriod),
        );
      }
      final secret = _decode(value);
      final settings = readSettings?.call();
      final options = settings == null || settings.isEmpty
          ? const <String>[]
          : settings.split(';');
      final digits = options.elementAtOrNull(1);
      if (digits?.trim().toUpperCase() == 'S') {
        // A Steam token, whose codes are not made of digits.
        throw const UnsupportedTokenException();
      }
      return OtpAuth(
        secret: secret,
        period: _number(options.firstOrNull, _defaultPeriod),
        digits: _number(digits, _defaultDigits),
      );
    } on UnsupportedTokenException {
      rethrow;
    } on FormatException {
      // URI and integer parsing errors can include the original input.
      throw const FormatException('Invalid TOTP data');
    } on ArgumentError {
      // Uri.splitQueryString can also reject malformed percent escapes.
      throw const FormatException('Invalid TOTP data');
    }
  }

  static const _scheme = 'otpauth';
  static const _uriPrefix = '$_scheme:';
  static const _defaultAlgorithm = Algorithm.SHA1;
  static const _defaultDigits = 6;
  static const _defaultPeriod = 30;
  static final _algorithms = Algorithm.values.asNameMap();
  static const _otherTypes = {'hotp', 'steam', 'motp', 'yaotp'};
  static final _spaces = RegExp(r'\s+');
  static final _base32Text = RegExp(r'^[A-Za-z2-7]+=*$');
  static final _algorithmExtras = RegExp('^HMAC|[-_ ]');

  /// Every non-empty value of a parameter, in lower case. Apps and people
  /// write names and values in different cases, or a parameter twice.
  static Iterable<String> _values(Uri uri, String lowerCaseName) => uri
      .queryParametersAll
      .entries
      .where((it) => it.key.toLowerCase() == lowerCaseName)
      .expand((it) => it.value)
      .where((it) => it.isNotEmpty)
      .map((it) => it.toLowerCase());

  /// Accepts spellings like `sha256`, `SHA-256` and `HmacSHA256`, but not two
  /// different algorithms.
  static Algorithm _algorithm(Uri uri, String lowerCaseName) {
    final names = {
      for (final name in _values(uri, lowerCaseName)) ...{
        name.toUpperCase().replaceAll(_algorithmExtras, ''),
      },
    };
    if (names.isEmpty) {
      return _defaultAlgorithm;
    }
    return (names.length == 1 ? _algorithms[names.single] : null) ??
        (throw const UnsupportedTokenException());
  }

  static int _number(String? value, int fallback) =>
      value == null ? fallback : int.parse(value);

  static Uint8List _decode(String? value) {
    final normalized = (value ?? '').replaceAll(_spaces, '');
    // Validate before uppercasing. Unicode case conversion can change length.
    if (!_base32Text.hasMatch(normalized)) {
      throw const FormatException('Invalid Base32 seed');
    }
    // base32 stops at the first '=' and silently drops an incomplete
    // final group. Never turn a truncated seed into a different token.
    final padding = normalized.indexOf('=');
    final length = padding < 0 ? normalized.length : padding;
    if (length % 8 case 1 || 3 || 6) {
      throw const FormatException('Invalid Base32 length');
    }
    if (padding >= 0 &&
        (normalized.length % 8 != 0 || normalized.length - padding > 6)) {
      throw const FormatException('Invalid Base32 padding');
    }
    return base32.decode(normalized.toUpperCase());
  }

  Uri toUri() => Uri(
    scheme: _scheme,
    host: 'totp',
    pathSegments: [label],
    queryParameters: {
      'secret': base32.encode(secret),
      'algorithm': algorithm.name,
      'digits': digits.toString(),
      'period': period.toString(),
    },
  );
}
