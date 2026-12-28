import 'dart:convert';

import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'sample_files.dart';

/// Control characters, line breaks, and everything that can't be seen or
/// reorders the text around it. fields.js refuses the same.
@NonNls
final _misleading = RegExp(r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]', unicode: true);

/// A form in Chrome that asks for a new password, such as a sign-up.
@immutable
class NewLoginForm {
  const NewLoginForm._({
    required this.username,
    required this.fillsUsername,
    required this.maxLength,
  });

  /// The step of the bridge for this.
  @NonNls
  static const step = 'new-login';

  /// What the page has as the username already. The page chose this text, so
  /// say that wherever it is shown. Null if the person has to type one.
  final String? username;

  /// Whether the page has an empty field for the username.
  final bool fillsUsername;

  /// The longest password that the website takes, if it says so.
  final int? maxLength;

  bool takes(String password) =>
      password.length <= (maxLength ?? password.length);

  /// Null if AuthPass can't save a login for this form. The extension checks
  /// the same, but only what is checked here counts.
  @NonNls
  static NewLoginForm? parse(String options) {
    final Object? data;
    try {
      data = jsonDecode(options);
    } on FormatException {
      return null;
    }
    if (data is! Map<String, dynamic> ||
        data.keys.any((key) => key != 'username' && key != 'maxLength')) {
      return null;
    }
    final username = data['username'];
    final maxLength = data['maxLength'];
    if (username is! String? ||
        maxLength is! int? ||
        (maxLength != null && maxLength < 1)) {
      return null;
    }
    final shown = username?.trim() ?? '';
    if (username != null &&
        username.isNotEmpty &&
        // Never save another name than the one that the page has.
        (!isFillable(shown) ||
            shown.length > 100 ||
            _misleading.hasMatch(username))) {
      return null;
    }
    return NewLoginForm._(
      username: shown.isEmpty ? null : shown,
      fillsUsername: username != null && username.isEmpty,
      maxLength: maxLength,
    );
  }
}

/// The logins for [username] that [files] already have for the website at
/// [origin]. Also those that Chrome never gets to choose from, for example
/// because their group is excluded from searching. An entry without a password,
/// such as one for a passkey, is no login.
Iterable<KdbxEntry> savedLogins(
  Iterable<KdbxFile> files, {
  required String origin,
  required String username,
}) {
  final matcher = HumanAutofillMatcher(frameOrigin: origin);
  final name = OpenPasskeys.oneLine(username);
  return files
      .expand((file) => file.body.rootGroup.getAllEntries())
      .where(
        (entry) =>
            !entry.isRemovedByMerge &&
            !entry.isInRecycleBin() &&
            !OpenPasskeys.plain(
              entry,
              KdbxKeyCommon.PASSWORD,
            ).isNullOrEmpty() &&
            OpenPasskeys.oneLine(
                  OpenPasskeys.plain(entry, KdbxKeyCommon.USER_NAME),
                ) ==
                name &&
            matcher.matchEntry(entry) == CredentialMatchQuality.host,
      );
}
