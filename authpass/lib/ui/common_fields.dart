import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/entry_field_draft.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

class CommonField {
  CommonField({
    required this.key,
    required this.displayName,
    this.includeInSearch = false,
    this.protect = false,
    this.keyboardType,
    this.autocorrect = false,
    this.enableSuggestions = false,
    this.textCapitalization = TextCapitalization.none,
    this.icon = AppIcons.field,
    this.showByDefault = true,
    this.legacy = false,
  });

  final KdbxKey key;
  final String displayName;
  final bool includeInSearch;
  final bool protect;
  final TextInputType? keyboardType;
  final bool autocorrect;
  final bool enableSuggestions;
  final TextCapitalization textCapitalization;
  final IconData icon;
  final bool showByDefault;

  /// Field which is still read and displayed if an entry contains it, but is
  /// not offered when adding a new field (a newer field replaced it).
  final bool legacy;

  String? stringValue(KdbxEntry entry) => entry.getString(key)?.getText();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommonField &&
          runtimeType == other.runtimeType &&
          key == other.key;

  @override
  int get hashCode => key.hashCode;
}

class CommonFields {
  CommonFields(AppLocalizations loc)
    : fields = [
        CommonField(
          key: KdbxKeyCommon.TITLE,
          displayName: loc.fieldTitle,
          includeInSearch: true,
          icon: AppIcons.field,
          autocorrect: true,
          enableSuggestions: true,
          textCapitalization: TextCapitalization.sentences,
        ),
        CommonField(
          key: KdbxKeyCommon.URL,
          displayName: loc.fieldWebsite,
          includeInSearch: true,
          keyboardType: TextInputType.url,
          icon: AppIcons.link,
        ),
        CommonField(
          key: KdbxKeyCommon.USER_NAME,
          displayName: loc.fieldUserName,
          includeInSearch: true,
          keyboardType: TextInputType.emailAddress,
          icon: AppIcons.user,
        ),
        CommonField(
          key: KdbxKeyCommon.PASSWORD,
          displayName: loc.fieldPassword,
          protect: true,
          keyboardType: TextInputType.visiblePassword,
          icon: AppIcons.key,
        ),
        CommonField(
          key: KdbxTotp.otp,
          displayName: loc.fieldTotp,
          icon: AppIcons.time,
          protect: true,
          showByDefault: false,
        ),
        CommonField(
          key: KdbxTotp.legacy,
          displayName: loc.fieldTotp,
          icon: AppIcons.time,
          protect: true,
          showByDefault: false,
          legacy: true,
        ),
        CommonField(
          key: _notes,
          displayName: loc.fieldNotes,
          keyboardType: TextInputType.multiline,
          icon: AppIcons.field,
          autocorrect: true,
          enableSuggestions: true,
          textCapitalization: TextCapitalization.sentences,
        ),
      ] {
    assert(fields.map((f) => f.key).toSet().length == fields.length);
  }

  static final _notes = KdbxKey('Notes'); // NON-NLS

  CommonField get title => _fieldByKey(KdbxKeyCommon.TITLE);

  CommonField get url => _fieldByKey(KdbxKeyCommon.URL);

  CommonField get userName => _fieldByKey(KdbxKeyCommon.USER_NAME);

  CommonField get password => _fieldByKey(KdbxKeyCommon.PASSWORD);

  /// Standard attribute for TOTP, shared with KeePassXC and others. This is
  /// what newly added TOTP fields are stored in. The content is an
  /// otpauth:// url, modeled after
  /// https://github.com/google/google-authenticator/blob/master/mobile/ios/README
  /// otpauth://TYPE/LABEL?PARAMETERS
  CommonField get otp => _fieldByKey(KdbxTotp.otp);

  /// Attribute AuthPass used before it adopted [otp] (see issue #393).
  /// Same content as [otp]. Existing entries keep working, but new fields are
  /// never written to it, and existing fields are never renamed.
  ///
  /// If an entry has both, both are listed, and copying the TOTP code
  /// prefers [otp].
  CommonField get otpAuthLegacy => _fieldByKey(KdbxTotp.legacy);

  CommonField get notes => _fieldByKey(_notes);

  /// Stores the otpauth:// [url] in the standard [otp] field of [entry] and
  /// drops a legacy field, so re-adding TOTP replaces (and migrates) the old
  /// secret instead of leaving a second, stale TOTP field behind.
  void setTotp(EntryFieldDraft entry, String url) {
    entry.setString(otp.key, ProtectedValue.fromString(url));
    entry.removeString(otpAuthLegacy.key);
  }

  /// compatibility field to look OTP token for, used by TrayTOTP
  /// Contains a base32 encoded secret, parameters are stored in
  /// `TOTP Settings` [otpAuthCompat1Settings].
  final otpAuthCompat1 = _internalCommonField(KdbxTotp.seed);
  final otpAuthCompat1Settings = _internalCommonField(KdbxTotp.settings);

  /// Use the standard field's label for the empty-field message.
  CommonField preferredTotp(EntryFieldDraft entry) {
    final key = KdbxTotp.preferredField(entry.getString);
    if (key == null) {
      return otp;
    }
    return key == KdbxTotp.seed ? otpAuthCompat1 : _fieldByKey(key);
  }

  final List<CommonField> fields;

  bool isCommon(
    KdbxKey key,
  ) => //fields.firstWhere((f) => f.key == key, orElse: () => null) != null;
      this[key] != null;

  bool isTotp(KdbxKey key) => KdbxTotp.fields.contains(key);

  /// Whether [value] of the field [key] is a secret, so that a preview of what
  /// was copied must not show it. A password and a token always are, even if
  /// another app stored them without protection.
  bool isSecret(KdbxKey key, StringValue? value) =>
      key == password.key || isTotp(key) || value is ProtectedValue;

  CommonField? operator [](KdbxKey key) =>
      fields.firstWhereOrNull((f) => f.key == key);

  CommonField _fieldByKey(KdbxKey key) =>
      fields.firstWhere((f) => f.key == key);

  static CommonField _internalCommonField(KdbxKey key) =>
      CommonField(key: key, displayName: key.key);
}
