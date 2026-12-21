import 'dart:typed_data';

import 'package:base32/base32.dart';
import 'package:otp/otp.dart' show Algorithm;

export 'package:otp/otp.dart' show Algorithm;

/// Parameters for a time-based token. Treat [secret] and [toUri] as sensitive.
final class OtpAuth {
  OtpAuth({
    required this.secret,
    this.label = '',
    this.algorithm = _defaultAlgorithm,
    this.digits = _defaultDigits,
    this.period = _defaultPeriod,
  }) {
    // otp uses an integer power of ten as the modulus and pads to this
    // width. Keep even extended KeeOTP widths within signed 64-bit range.
    if (secret.isEmpty || digits < 1 || digits > 18 || period < 1) {
      throw const FormatException('Invalid TOTP parameters');
    }
  }

  /// Manual entry and QR import accept an otpauth URI or a bare seed.
  factory OtpAuth.fromInput(String value) {
    if (value.startsWith(_uriPrefix)) {
      return OtpAuth.parse(value);
    }
    return OtpAuth(secret: _decode(value));
  }

  /// Parses a stored token. TrayTOTP settings apply only to a bare seed.
  factory OtpAuth.parse(String value, {String? settings}) {
    try {
      if (value.startsWith(_uriPrefix)) {
        final uri = Uri.parse(value);
        final params = uri.queryParameters;
        return OtpAuth(
          label: uri.pathSegments.firstOrNull ?? '',
          secret: _decode(params['secret']),
          algorithm: _algorithms[params['algorithm']] ?? _defaultAlgorithm,
          digits: _number(params['digits'], _defaultDigits),
          period: _number(params['period'], _defaultPeriod),
        );
      }
      if (value.contains('key=')) {
        // KeeOTP stores a query string without the URI prefix.
        final params = Uri.splitQueryString(value);
        return OtpAuth(
          secret: _decode(params['key']),
          digits: _number(params['size'], _defaultDigits),
          period: _number(params['step'], _defaultPeriod),
        );
      }
      final options = settings == null || settings.isEmpty
          ? const <String>[]
          : settings.split(';');
      return OtpAuth(
        secret: _decode(value),
        period: _number(options.firstOrNull, _defaultPeriod),
        digits: _number(options.elementAtOrNull(1), _defaultDigits),
      );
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
  static final _spaces = RegExp(r'\s+');

  final Uint8List secret;
  final String label;
  final Algorithm algorithm;
  final int digits;
  final int period;

  static int _number(String? value, int fallback) =>
      value == null ? fallback : int.parse(value);

  static Uint8List _decode(String? value) {
    // base32 handles both padded and unpadded RFC 4648 input.
    final normalized = (value ?? '').replaceAll(_spaces, '').toUpperCase();
    return base32.decode(normalized);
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
