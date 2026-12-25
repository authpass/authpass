import 'dart:typed_data';

import 'package:base32/base32.dart';
import 'package:otp/otp.dart' show Algorithm;

export 'package:otp/otp.dart' show Algorithm;

/// The token can be fine, but this package can't make its codes. It needs a
/// counter, another alphabet, another hash or another way to read the seed.
final class UnsupportedTokenException extends FormatException {
  const UnsupportedTokenException() : super('Unsupported token');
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
  ///
  /// Throws an [UnsupportedTokenException] instead of returning a token which
  /// would make wrong codes.
  factory parse(String value, {String? Function()? readSettings}) {
    try {
      if (value.startsWith(_uriPrefix)) {
        final uri = Uri.parse(value);
        final params = _parameters(uri);
        // Some leave out the slashes, and the type is then part of the path.
        // Any other text in its place is a mistake in a time-based token.
        final type = uri.host.isEmpty
            ? uri.pathSegments.where((it) => it.isNotEmpty).firstOrNull
            : uri.host;
        if ([
          type,
          ...?params['encoder'],
        ].any((it) => _otherTypes.contains(it?.toLowerCase()))) {
          throw const UnsupportedTokenException();
        }
        return OtpAuth(
          label: uri.pathSegments.firstOrNull ?? '',
          secret: _decode(params['secret']?.last),
          algorithm: _algorithm(params['algorithm']),
          digits: _number(params['digits']?.last, _defaultDigits),
          period: _number(params['period']?.last, _defaultPeriod),
        );
      }
      if (value.startsWith('key=') || value.contains('&key=')) {
        // KeeOTP stores a query string without the URI prefix.
        final params = _parameters(Uri(query: value));
        _expect(params['type'], _totp);
        _expect(params['encoder'], _totp);
        _expect(params['encoding'], 'base32');
        return OtpAuth(
          secret: _decode(params['key']?.last),
          algorithm: _algorithm(params['otphashmode']),
          digits: _number(params['size']?.last, _defaultDigits),
          period: _number(params['step']?.last, _defaultPeriod),
        );
      }
      final secret = _decode(value);
      final settings = readSettings?.call();
      final options = settings == null || settings.isEmpty
          ? const <String>[]
          : settings.split(';');
      final digits = options.elementAtOrNull(1);
      if (digits?.trim().toUpperCase() == _traySteam) {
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
      // Reading a query can also reject malformed percent escapes.
      throw const FormatException('Invalid TOTP data');
    }
  }

  static const _scheme = 'otpauth';
  static const _uriPrefix = '$_scheme:';
  static const _totp = 'totp';
  static const _otherTypes = {'hotp', 'steam', 'motp', 'yaotp'};

  /// Stands for Steam in place of the digits in the TrayTOTP settings.
  static const _traySteam = 'S';
  static const _defaultAlgorithm = Algorithm.SHA1;
  static const _defaultDigits = 6;
  static const _defaultPeriod = 30;
  static final _algorithms = Algorithm.values.asNameMap();
  static final _algorithmNoise = RegExp('^HMAC|[^A-Z0-9]');
  static final _spaces = RegExp(r'\s+');
  static final _base32Text = RegExp(r'^[A-Za-z2-7]+=*$');

  /// Every value of each parameter, by its name in lower case. Names are
  /// sometimes typed by hand, and an ignored one leads to wrong codes. An
  /// empty value counts as missing.
  static Map<String, List<String>> _parameters(Uri uri) {
    final params = <String, List<String>>{};
    for (final MapEntry(:key, value: values)
        in uri.queryParametersAll.entries) {
      for (final value in values.where((it) => it.isNotEmpty)) {
        params.putIfAbsent(key.toLowerCase(), () => []).add(value);
      }
    }
    return params;
  }

  /// Refuses a token which asks for anything but [supported].
  static void _expect(List<String>? values, String supported) {
    for (final value in values ?? const <String>[]) {
      if (value.toLowerCase() != supported) {
        throw const UnsupportedTokenException();
      }
    }
  }

  /// Knows names such as `SHA256`, `Sha256` and `HMAC-SHA-256`, but refuses
  /// two different algorithms.
  static Algorithm _algorithm(List<String>? values) {
    final names = {
      for (final value in values ?? const <String>[]) ...{
        value.toUpperCase().replaceAll(_algorithmNoise, ''),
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
    host: _totp,
    pathSegments: [label],
    queryParameters: {
      'secret': base32.encode(secret),
      'algorithm': algorithm.name,
      'digits': digits.toString(),
      'period': period.toString(),
    },
  );
}
