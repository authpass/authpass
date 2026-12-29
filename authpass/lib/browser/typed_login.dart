import 'dart:convert';

import 'package:authpass/autofill/login_writer.dart';
import 'package:cryptography/cryptography.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'sample_files.dart' show isFillable;

/// One key per sealed status reply. A newer status or a failed attempt
/// invalidates the last one. No password crosses the native relay in clear.
@NonNls
class SaveChannel {
  static const step = 'save-login';
  SecretKey? _key;

  Future<String> offer() async {
    final key = await AesGcm.with256bits().newSecretKey();
    _key = key;
    return base64Encode(await key.extractBytes());
  }

  /// Only after verifying the signature, nonce, frame chain and site grant.
  @NonNls
  Future<BrowserLogin?> open(String origin, String options) async {
    final key = _key;
    _key = null;
    if (key == null || options.length > 15000) {
      return null;
    }
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox.fromConcatenation(
          base64Decode(options),
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: key,
        aad: utf8.encode(origin),
      );
      final data = jsonDecode(utf8.decode(clear));
      if (data is! Map<String, dynamic> ||
          !const {
            'username',
            'password',
            'current',
            'replace',
          }.containsAll(data.keys)) {
        return null;
      }
      final name = data['username'];
      final password = data['password'];
      final current = data['current'];
      final replace = data['replace'];
      if (name is! String ||
          name.length > 100 ||
          RegExp(r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]', unicode: true).hasMatch(name) ||
          name.isNotEmpty && (name.trim().isEmpty || !isFillable(name)) ||
          password is! String ||
          !_valid(password) ||
          !isFillable(password) ||
          replace is! bool ||
          (current != null &&
              (current is! String || !_valid(current) || replace)) ||
          name.isEmpty && current == null) {
        return null;
      }
      return BrowserLogin(
        TypedLogin.browser(
          origin: origin,
          username: name,
          password: password,
          current: current as String?,
        ),
        replace: replace,
      );
    } catch (_) {
      // Neither parsing errors nor the decrypted form belong in a log.
      return null;
    }
  }

  bool _valid(String value) =>
      value.isNotEmpty &&
      value.length <= 1024 &&
      !RegExp(r'[\x00\r\n]').hasMatch(value);
}

class BrowserLogin {
  const BrowserLogin(this.login, {required this.replace});
  final TypedLogin login;

  /// Only ordinary username/password forms can switch to filling instead.
  final bool replace;
}
