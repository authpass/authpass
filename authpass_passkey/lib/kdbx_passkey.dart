import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';

import 'passkey.dart';
import 'passkey_key.dart';
import 'src/encoding.dart';

/// What a system may show about a passkey. It has no private key.
typedef PasskeyAccount = ({
  String relyingParty,
  String username,
  Uint8List credentialId,
  Uint8List userHandle,
});

/// The `KPEX_PASSKEY_*` fields KeePassXC and other KeePass applications share.
abstract final class KdbxPasskey {
  static final credentialId = KdbxKey('KPEX_PASSKEY_CREDENTIAL_ID');
  static final privateKey = KdbxKey('KPEX_PASSKEY_PRIVATE_KEY_PEM');
  static final userHandle = KdbxKey('KPEX_PASSKEY_USER_HANDLE');
  static final relyingParty = KdbxKey('KPEX_PASSKEY_RELYING_PARTY');
  static final username = KdbxKey('KPEX_PASSKEY_USERNAME');
  static final backupEligible = KdbxKey('KPEX_PASSKEY_FLAG_BE');
  static final backedUp = KdbxKey('KPEX_PASSKEY_FLAG_BS');

  /// Older names. They win over the current ones, as in KeePassXC. Despite its
  /// name the first one holds the credential id.
  static final legacyCredentialId = KdbxKey('KPEX_PASSKEY_GENERATED_USER_ID');
  static final legacyUsername = KdbxKey('KPXC_PASSKEY_USERNAME');

  /// Where a passkey was created: the verified origin of the website or app.
  /// Only AuthPass writes it. Unlike the entry's URL, nobody edits it.
  static final origin = KdbxKey('AUTHPASS_PASSKEY_ORIGIN');

  static final _fields = List<KdbxKey>.unmodifiable([
    credentialId,
    privateKey,
    userHandle,
    relyingParty,
    username,
    backupEligible,
    backedUp,
    legacyCredentialId,
    legacyUsername,
  ]);

  /// Every field reserved for passkeys, with the older names and [origin].
  static final fields = List<KdbxKey>.unmodifiable([..._fields, origin]);

  /// Whether [key] is one of [fields].
  static bool isField(KdbxKey key) => fields.contains(key);

  /// Whether the entry has any passkey field, readable or not.
  static bool isPresent(KdbxEntry entry) =>
      _fields.any((field) => entry.getString(field) != null);

  /// Whether the entry has a passkey but no password. AutoFill must not offer
  /// such an entry as a password.
  static bool isWithoutPassword(KdbxEntry entry) {
    if (!isPresent(entry)) {
      return false;
    }
    try {
      return (entry.getString(KdbxKeyCommon.PASSWORD)?.getText() ?? '').isEmpty;
    } on FormatException {
      // There is one, even if it can't be read.
      return false;
    }
  }

  /// Returns null if the entry has no passkey. Throws a [FormatException] if
  /// it is damaged or uses an unsupported key.
  static Passkey? read(KdbxEntry entry) {
    if (!isPresent(entry)) {
      return null;
    }
    return Passkey(
      relyingParty: _required(entry, relyingParty),
      username: _username(entry),
      credentialId: _credentialId(entry),
      userHandle: decodeBase64Url(_required(entry, userHandle)),
      key: PasskeyKey.fromPem(_required(entry, privateKey)),
      backupEligible: _flag(entry, backupEligible),
      backedUp: _flag(entry, backedUp),
    );
  }

  /// The name for a system suggestion, with a public title or site in place
  /// of a protected account. A missing username stays empty.
  static String suggestionName(KdbxEntry entry, {required String fallback}) =>
      hasHiddenUsername(entry) ? fallback : shownUsername(entry) ?? '';

  /// The account of a passkey for a list or suggestion, or null if it is empty or
  /// protected, see [hasHiddenUsername].
  // AutoFill rule: protected-names (docs/autofill/rules.md)
  static String? shownUsername(KdbxEntry entry) {
    final value = _account(entry);
    final text = value is PlainValue ? value.getText() : null;
    return text == null || text.isEmpty ? null : text;
  }

  /// Whether the account of a passkey has a name that must not be shown.
  static bool hasHiddenUsername(KdbxEntry entry) =>
      _account(entry) is ProtectedValue && !_isEmpty(_account(entry));

  /// The username of the entry, if the passkey has none.
  static StringValue? _account(KdbxEntry entry) {
    final own = entry.getString(legacyUsername) ?? entry.getString(username);
    return _isEmpty(own) ? entry.getString(KdbxKeyCommon.USER_NAME) : own;
  }

  static bool _isEmpty(StringValue? value) => value is ProtectedValue
      ? value.valueLength == 0
      : (value?.getText() ?? '').isEmpty;

  /// Like [read], but never looks at the private key. So it can't tell whether
  /// that is damaged.
  static PasskeyAccount? readAccount(KdbxEntry entry) {
    if (!isPresent(entry)) {
      return null;
    }
    if (entry.getString(privateKey) == null) {
      throw const FormatException('Incomplete passkey');
    }
    return (
      relyingParty: _required(entry, relyingParty),
      username: _username(entry),
      credentialId: _credentialId(entry),
      userHandle: decodeBase64Url(_required(entry, userHandle)),
    );
  }

  /// Stores [passkey] in an entry that has none.
  ///
  /// Use a new entry. A merge keeps one whole version of an entry that changed
  /// on two devices, which could drop a passkey added to an existing one.
  ///
  /// [origin] is where it was created, if the caller has verified that.
  static void write(KdbxEntry entry, Passkey passkey, {String? origin}) {
    if (isPresent(entry)) {
      throw StateError('The entry already has a passkey');
    }
    void secret(KdbxKey key, String value) =>
        entry.setString(key, ProtectedValue.fromString(value));
    void plain(KdbxKey key, String value) =>
        entry.setString(key, PlainValue(value));
    secret(credentialId, encodeBase64Url(passkey.credentialId));
    secret(privateKey, passkey.key.toPem());
    secret(userHandle, encodeBase64Url(passkey.userHandle));
    plain(relyingParty, passkey.relyingParty);
    plain(username, passkey.username);
    plain(backupEligible, passkey.backupEligible ? '1' : '0');
    plain(backedUp, passkey.backedUp ? '1' : '0');
    if (origin != null) {
      plain(KdbxPasskey.origin, origin);
    }
  }

  /// Fills a new entry for a new [passkey], as every platform creates it.
  static void writeNew(
    KdbxEntry entry,
    Passkey passkey, {
    required String origin,
  }) {
    entry
      ..setString(KdbxKeyCommon.TITLE, PlainValue(passkey.relyingParty))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue(passkey.username))
      ..setString(
        KdbxKeyCommon.URL,
        PlainValue('https://${passkey.relyingParty}'),
      );
    write(entry, passkey, origin: origin);
  }

  /// Whether [entry] was created at [origin] in the last ten minutes.
  ///
  /// The system can lose the answer after a passkey was stored, for example when
  /// Android ends the browser's dialog to free memory, or when the user closes
  /// the window on a Mac. The site never saw that passkey and does not list it,
  /// so trying again returns it instead of refusing. Only for a short time:
  /// later on, the user expects a new key.
  static bool isRetry(
    KdbxEntry entry, {
    required String origin,
    required DateTime now,
  }) {
    final created = entry.times.creationTime.get();
    if (created == null ||
        now.difference(created).abs() >= const Duration(minutes: 10)) {
      return false;
    }
    try {
      return _text(entry, KdbxPasskey.origin) == origin;
    } on FormatException {
      return false;
    }
  }

  static String _username(KdbxEntry entry) =>
      _text(entry, legacyUsername) ?? _text(entry, username) ?? '';

  static Uint8List _credentialId(KdbxEntry entry) => decodeBase64Url(
    _text(entry, legacyCredentialId) ?? _required(entry, credentialId),
  );

  static String _required(KdbxEntry entry, KdbxKey key) {
    final text = _text(entry, key);
    if (text == null || text.isEmpty) {
      throw const FormatException('Incomplete passkey');
    }
    return text;
  }

  static bool _flag(KdbxEntry entry, KdbxKey key) {
    final text = _text(entry, key);
    return text == null || text == '1' || text.toLowerCase() == 'true';
  }

  static String? _text(KdbxEntry entry, KdbxKey key) {
    try {
      return entry.getString(key)?.getText();
    } on FormatException {
      // ProtectedValue may include the original bytes in a UTF-8 error.
      throw const FormatException('Invalid passkey field encoding');
    }
  }
}
