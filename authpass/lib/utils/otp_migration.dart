import 'dart:convert';

import 'package:otpauth_migration/generated/GoogleAuthenticatorImport.pb.dart';
import 'package:otpauth_migration/otpauth_migration.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The `otpauth:` addresses in a QR code exported by Google Authenticator.
///
/// [OtpAuthMigration.decode] calls every token time-based, which would make
/// wrong codes for a counter-based one. This one keeps the type.
@NonNls
List<String> decodeOtpMigration(String migration) {
  final tokens = OtpAuthMigration().decode(migration);
  if (tokens.isEmpty) {
    return tokens;
  }
  final types = GoogleAuthenticatorImport.fromBuffer(
    base64.decode(Uri.parse(migration).queryParameters['data']!),
  ).otpParameters.map((it) => it.type).toList();
  return [
    for (final (index, token) in tokens.indexed) ...[
      if (types[index] == GoogleAuthenticatorImport_OtpType.OTP_TYPE_HOTP) ...[
        token.replaceFirst('otpauth://totp/', 'otpauth://hotp/'),
      ] else ...[
        token,
      ],
    ],
  ];
}
