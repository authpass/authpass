import 'dart:convert';

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass_totp/fillable_code.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:clock/clock.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// A submission indicates a handoff to Android. The destination does not
/// tell AuthPass whether the login succeeded.
enum AutofillOutcome { submitted, cancelled, unavailable, failed }

/// What the form which is asking can take. Never more than one of them.
enum AndroidFillFields {
  login,
  usernameOnly,
  passwordOnly,

  /// The current one-time code (TOTP).
  code;

  @NonNls
  static AndroidFillFields of(Map<Object?, Object?> plan) =>
      switch ((plan['code'], plan['username'], plan['usernameOnly'])) {
        (true, _, _) => code,
        (_, true, true) => usernameOnly,
        (_, true, _) => login,
        _ => passwordOnly,
      };

  /// Null for the legacy plugin, which has no plan.
  @NonNls
  static AndroidFillFields? fromMetadata(Map<Object?, Object?> data) =>
      data['popupPicker'] == true ? of(data) : null;
}

/// Recognizes the login of an old suggestion, without the native side knowing
/// which one it is. The key is new for each process, so the hash is useless
/// anywhere else.
@NonNls
String autofillLoginHash(KdbxEntry entry, Uint8List key, {String? username}) {
  final vault = entry.file.body.rootGroup.uuid.uuid;
  final identity = '$vault ${entry.uuidOrNull?.uuid ?? ''}';
  final mac = Hmac.sha256().toSync().calculateMacSync(
    // A sync between steps can move a login to a different destination.
    // Bind even protected URLs without disclosing them to the native picker.
    utf8.encode(
      username == null
          ? identity
          : jsonEncode([identity, username, entry.autofillUrls.toList()]),
    ),
    secretKeyData: SecretKeyData(key),
    nonce: const [],
  );
  return base64.encode(mac.bytes);
}

/// What somebody allowed the app which is asking. The native side keeps this on
/// the device, with the certificate of the app, and checks that at every fill.
@NonNls
class _AppPermission {
  _AppPermission(Map<Object?, Object?> data)
    : offered = data['offered'] == true, // NON-NLS
      _key = data['key'] as Uint8List, // NON-NLS
      _allowed = {...(data[nonNls('allowed')] as List).cast<String>()},
      _unasked = {...(data[nonNls('unasked')] as List).cast<String>()},
      changed = data['changed'] == true; // NON-NLS

  /// Whether Android tells enough about the app to recognize it again.
  final bool offered;

  /// A login was allowed here, but the app is signed by somebody else now.
  final bool changed;
  final Uint8List _key;
  final Set<String> _allowed;

  /// Those of [_allowed] which need no question. For a one-time code, somebody
  /// must have allowed the login a while ago.
  final Set<String> _unasked;
  late final Set<String> _starts = {
    for (final hash in _allowed) ...{hash.split(':').first}, // NON-NLS
  };

  /// Unlike the hash of an old suggestion, this one stays the same. It starts
  /// with a bit of the random id of the entry, see [allows].
  ///
  /// Null for an entry without an id, which a damaged file can have. Several of
  /// them would share one permission, as nothing tells them apart. They don't
  /// count as duplicates in [KdbxFile.duplicateUuidsOnOpen] either.
  String? hash(KdbxEntry entry) => switch (_start(entry)) {
    final start? => '$start:${autofillLoginHash(entry, _key)}', // NON-NLS
    null => null,
  };

  static String? _start(KdbxEntry entry) {
    final id = entry.uuidOrNull;
    return id == null || id.isNil || id.uuid.length < 2
        ? null
        : id.uuid.substring(0, 2);
  }

  /// Hashing every login of a large vault takes over a second on a phone, and
  /// Android gets no suggestions then. So leave out those which start
  /// differently, which are nearly all.
  bool allows(KdbxEntry entry) =>
      _starts.contains(_start(entry)) && _allowed.contains(hash(entry));

  bool allowsUnasked(KdbxEntry entry) =>
      allows(entry) && _unasked.contains(hash(entry));
}

/// One private AutofillActivity owns both this request and the result channel.
/// A route name or a resource package from a view cannot establish identity.
class AndroidAutofillRequest {
  AndroidAutofillRequest._(
    this.requester,
    this._browser,
    this._webTargetsCovered,
    this._claims,
    this._page,
    this.popupFields,
    this._account,
    this._old,
    this._login,
    this._loginKey,
    this._appName,
    this._permission,
  );

  factory AndroidAutofillRequest.fromMetadata(Map<String, dynamic> data) {
    final package = data['requester'] as String?; // NON-NLS
    final domains = data['webDomains'] as List<dynamic>; // NON-NLS
    final page = data['page'] as Map<dynamic, dynamic>?; // NON-NLS
    final permission = data['permission']; // NON-NLS
    return AndroidAutofillRequest._(
      package != null && _package.hasMatch(package) ? package : null,
      data['trustedBrowser'] == true, // NON-NLS
      data['webTargetsCovered'] == true, // NON-NLS
      domains.map((dynamic value) {
        final domain = AutofillWebDomain.fromJson(
          value as Map<dynamic, dynamic>,
        );
        return _claim(domain);
      }).toList(),
      // An address that can't be read belongs to another website.
      page == null
          ? null
          : _claim(AutofillWebDomain.fromJson(page)) ?? '', // NON-NLS
      AndroidFillFields.fromMetadata(data),
      data['account'] as String?, // NON-NLS
      data['old'] == true, // NON-NLS
      data['login'] as String?, // NON-NLS
      data['loginKey'] as Uint8List?, // NON-NLS
      data['appName'] as String?, // NON-NLS
      permission is Map<Object?, Object?> ? _AppPermission(permission) : null,
    );
  }

  @NonNls
  static const _channel = OptionalMethodChannel('app.authpass/autofill');

  static Future<AndroidAutofillRequest?> load() async {
    final data = await _channel.invokeMapMethod<String, dynamic>(
      'getRequest', // NON-NLS
    );
    if (data == null) {
      return null;
    }
    return AndroidAutofillRequest.fromMetadata(data);
  }

  final String? requester;
  final bool _browser;
  final bool _webTargetsCovered;
  final List<String?> _claims;

  /// The page around an embedded form, if that has another address.
  final String? _page;
  // Null selects the legacy plugin. Only the private picker supplies a plan.
  final AndroidFillFields? popupFields;
  final String? _account;

  /// Bind a follow-up to the exact account without keeping the username
  /// outside the vault or reading the password during the first step.
  @NonNls
  static String? accountHash(KdbxEntry entry, Uint8List key, String username) =>
      switch (_AppPermission._start(entry)) {
        final start? =>
          '$start:${autofillLoginHash(entry, key, username: username)}',
        null => null,
      };

  /// Without a usable entry id only the username can be filled safely.
  @NonNls
  Map<String, String> firstStep(KdbxEntry entry, String username) {
    final key = _loginKey!;
    return {
      'username': username,
      if (accountHash(entry, key, username) case final account?) ...{
        'login': autofillLoginHash(entry, key),
        'account': account,
      },
    };
  }

  // Somebody tapped an old suggestion before the vault was open. The app with
  // the form could have sent that tap by itself, so every login needs a question.
  final bool _old;
  // The login of an old suggestion, from [autofillLoginHash].
  final String? _login;
  final Uint8List? _loginKey;
  // An app chooses its name freely. The native side shortens it to one line.
  final String? _appName;
  // Null for a website, and in the legacy plugin.
  final _AppPermission? _permission;
  bool _busyOrSent = false;
  bool _triedContinuation = false;

  @NonNls
  static final _package = RegExp(r'^[a-zA-Z]\w*(\.[a-zA-Z]\w*)+$');
  @NonNls
  static final _label = RegExp(
    r'^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$',
  );

  @NonNls
  static bool _validHost(String host) =>
      host.length <= 253 && host.split('.').every(_label.hasMatch);

  // Keep invalid claims as unknowns. Dropping one could turn an ambiguous
  // request into an apparently trustworthy single origin.
  @NonNls
  static String? _claim(AutofillWebDomain domain) {
    if (!_validHost(domain.domain)) {
      return null;
    }
    final host = domain.domain.toLowerCase();
    return switch (domain.scheme?.toLowerCase()) {
      'https' => 'https://$host',
      'http' => 'http://$host',
      null || '' || 'null' => host,
      _ => null,
    };
  }

  @NonNls
  String? get _httpsSite {
    final claim = matchTarget;
    return claim != null && claim.startsWith('https://') ? claim : null;
  }

  /// Never turn a website choice into an association with its browser.
  @NonNls
  String? get nativeLink => !_browser && _claims.isEmpty && requester != null
      ? 'androidapp://$requester'
      : null;

  /// What a new login for this app or website gets as its address. Null if
  /// Android doesn't say for sure who is asking.
  String? get newLink => nativeLink ?? _httpsSite;

  /// Whether [entry] has the address of exactly this app or website. Unlike in
  /// [isVerified], the scheme can be missing in the entry, because nothing is
  /// filled here. What an app is allowed on this device doesn't count.
  @NonNls
  bool isSavedFor(KdbxEntry entry) {
    if (nativeLink case final link?) {
      return entry.autofillUrls.contains(link);
    }
    final site = _httpsSite;
    return site != null &&
        entry.autofillUrls
            .map(_destination)
            .any((url) => url == site || 'https://$url' == site);
  }

  /// The title for a new login.
  @NonNls
  String? get newTitle {
    final host = switch (_httpsSite) {
      final site? => Uri.parse(site).host,
      null => null,
    };
    for (final name in [host ?? _appName, requester]) {
      final title = _short(name ?? '');
      if (title.isNotEmpty) {
        return title;
      }
    }
    return null;
  }

  /// Not in the middle of a character.
  static String _shorten(String text, int length) {
    final result = StringBuffer();
    for (final rune in text.runes) {
      final character = String.fromCharCode(rune);
      if (result.length + character.length > length) {
        break;
      }
      result.write(character);
    }
    return result.toString().trimRight();
  }

  static const _titleLength = 48;

  /// Control characters, and those which change the direction of a text.
  @NonNls
  static final _unsafe = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]',
  );
  @NonNls
  static final _line = RegExp(r'[\r\n]+');
  @NonNls
  static final _email = RegExp(r'([^\s@])[^\s@]*@[^\s@]+', unicode: true);
  @NonNls
  static final _handle = RegExp(r'(?<!\S)@(\S)\S*', unicode: true);
  @NonNls
  static final _scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://');

  /// One line which can't pass for a website or an account.
  @NonNls
  static String _short(String text) {
    final title = text
        .replaceAll(RegExp(r'[/\\@]'), ' ')
        .replaceAll(_unsafe, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return title.length <= _titleLength
        ? title
        : '${_shorten(title, _titleLength - 1)}…';
  }

  /// The [title] of a login for a suggestion, which Android and the keyboard
  /// get to see. Only its first line, and never a whole email address or the
  /// whole [username].
  // AutoFill rule: names-in-suggestions (docs/autofill/rules.md)
  @NonNls
  static String suggestedTitle(String title, {String username = ''}) {
    String mask(Match match) => '${match[1]}•••';
    var line = _lines(title).firstOrNull ?? '';
    final name = username.runes.toList();
    if (name.length >= 3) {
      final start = RegExp.escape(String.fromCharCode(name.first));
      final rest = RegExp.escape(String.fromCharCodes(name.skip(1)));
      line = line.replaceAllMapped(
        RegExp(
          '(?<![\\p{L}\\p{N}])($start)$rest(?![\\p{L}\\p{N}])',
          caseSensitive: false,
          unicode: true,
        ),
        mask,
      );
    }
    return _short(
      line
          .replaceFirst(_scheme, '')
          .replaceAllMapped(_email, mask)
          .replaceAllMapped(_handle, mask),
    );
  }

  /// A title or username for a window of AuthPass, which shows all of it.
  static String wholeName(String name) =>
      _lines(name).join(CharConstants.newLine);

  @NonNls
  static Iterable<String> _lines(String text) => text
      .split(_line)
      .map((line) => line.replaceAll(_unsafe, '').trim())
      .where((line) => line.isNotEmpty);

  /// The website to add to [entry], if that is safe to offer. A fake page looks
  /// like the real one, so a login for another domain never gets it here.
  String? newWebsite(KdbxEntry entry) {
    final site = _httpsSite;
    if (site == null || matchesPreview(entry)) {
      return null;
    }
    // [KdbxBloc.addAutofillWebsite] refuses some websites, such as an IP address.
    if (!HumanAutofillMatcher(frameOrigin: site).canRemember(entry)) {
      return null;
    }
    final websites = entry.autofillUrls
        .where((url) => CredentialMatcher.applicationOf(url) == null)
        .toList();
    final domain = _domain(site);
    return websites.isEmpty ||
            (domain != null && websites.every((url) => _domain(url) == domain))
        ? site
        : null;
  }

  @NonNls
  static String? _domain(String url) {
    final destination = _destination(url);
    if (destination == null) {
      return null;
    }
    final bare = !destination.contains('://');
    final uri = Uri.parse(bare ? 'https://$destination' : destination);
    return CredentialMatcher.instance.registrableDomainOfHost(uri.host);
  }

  /// Whether [entry] is always allowed in the app which is asking.
  bool isAllowed(KdbxEntry entry) =>
      nativeLink != null && (_permission?.allows(entry) ?? false);

  /// Whether to fill [entry] in this app without a question.
  bool isUnasked(KdbxEntry entry) =>
      nativeLink != null && (_permission?.allowsUnasked(entry) ?? false);

  /// Whether [entry] is saved for exactly the website which is asking.
  bool isVerified(KdbxEntry entry) =>
      _httpsSite != null && savedDestinations(entry).contains(_httpsSite);

  /// What the native side stores to always allow [entry] in this app.
  String? permit(KdbxEntry entry) =>
      nativeLink == null ? null : _permission?.hash(entry);

  /// The addresses of [entry], for the native side to check a website itself.
  /// Never show them, because some can be protected. Null for an app.
  List<String>? addresses(KdbxEntry entry) => _httpsSite == null
      ? null
      : entry.autofillUrls.map(_destination).whereType<String>().toList();

  /// Says what an app or website gets if nobody can verify it.
  static String warningFor(AppLocalizations loc, AndroidFillFields fields) =>
      switch (fields) {
        AndroidFillFields.login ||
        AndroidFillFields.usernameOnly => loc.autofillWarning,
        AndroidFillFields.passwordOnly => loc.autofillPasswordOnlyWarning,
        AndroidFillFields.code => loc.autofillCodeWarning,
      };

  /// The text for the checkbox, and what it does.
  (String, String) alwaysTexts(AppLocalizations loc) =>
      switch ((_httpsSite, _appName ?? requester)) {
        (final site?, _) => (
          loc.autofillAlwaysWebsite(Uri.parse(site).host),
          loc.autofillAlwaysWebsiteHint,
        ),
        (_, final app) => (
          loc.autofillAlwaysApp(app ?? loc.autofillUnknown),
          loc.autofillAlwaysAppHint,
        ),
      };

  /// Whether the form belongs to another website than the page around it. Two
  /// customers of a shared host do, and only the public suffix list tells.
  // AutoFill rule: embedded-forms (docs/autofill/rules.md)
  @NonNls
  late final bool isRefused = switch ((_page, _claims.singleOrNull)) {
    (null, _) => false,
    (final page?, final site?) =>
      !page.startsWith('https://') ||
          !site.startsWith('https://') ||
          _domain(site) == null ||
          _domain(page) != _domain(site),
    _ => true,
  };

  /// Names the page around an embedded form, because the browser shows that.
  String? embedded(AppLocalizations loc) => switch (_page) {
    final page? when !isRefused => loc.autofillEmbedded(page),
    _ => null,
  };

  /// Older Android versions may omit the scheme. A signed browser can
  /// suggest entries for that host, but still needs confirmation to fill.
  @NonNls
  String? get matchTarget {
    if (requester == null) {
      return null;
    }
    if (!_browser) {
      return _claims.isEmpty ? requester : null;
    }
    if (!_webTargetsCovered || isRefused) {
      return null;
    }
    final claim = _claims.singleOrNull;
    return claim != null && !claim.startsWith('http://') ? claim : null;
  }

  @NonNls
  List<T> rank<T>(List<T> entries, KdbxEntry Function(T) entryOf) {
    final target = matchTarget;
    if (target == null) {
      return [];
    }
    if (!_browser) {
      return entries.where((item) => _isForApp(entryOf(item))).toList();
    }
    return CredentialMatcher.instance.rank(
      [CredentialRequest.web(target)],
      entries,
      (item) =>
          entryOf(item).autofillUrls.map(_destination).whereType<String>(),
    );
  }

  /// The system menu exposes account labels before the user selects one.
  /// Restrict previews to explicit package links, logins which are allowed in
  /// the app, or exact HTTPS matches.
  @NonNls
  bool matchesPreview(KdbxEntry entry) {
    final target = matchTarget;
    if (target == null) {
      return false;
    }
    if (!_browser) {
      return _isForApp(entry);
    }
    return _httpsSite != null &&
        entry.autofillUrls.map(_destination).contains(target);
  }

  /// A login can be allowed without a link, because the vault can't be written
  /// after an unlock.
  bool _isForApp(KdbxEntry entry) =>
      entry.autofillUrls.contains(nativeLink) || isAllowed(entry);

  /// The login of the suggestion that somebody tapped before the vault was
  /// open. Null if it is gone, or doesn't belong to this app or website now.
  KdbxEntry? tappedLogin(KdbxBloc bloc) => switch ((_login, _loginKey)) {
    (final login?, final key?) => findLogin(
      eligibleVaults(bloc)
          .expand((file) => file.body.rootGroup.getAllEntries())
          .where((e) => canSuggest(e, popupFields ?? AndroidFillFields.login)),
      login,
      key,
      account: _account,
    ),
    _ => null,
  };

  /// Two open copies of a vault have the same login twice. They can differ, so
  /// don't choose one.
  KdbxEntry? findLogin(
    Iterable<KdbxEntry> entries,
    String login,
    Uint8List key, {
    String? account,
  }) {
    final prefix = account?.split(':').first; // NON-NLS
    final candidate = entries
        .where(
          (entry) => prefix == null
              ? matchesPreview(entry)
              : _AppPermission._start(entry) == prefix,
        )
        .where((entry) => autofillLoginHash(entry, key) == login)
        .singleOrNull;
    if (candidate == null || account == null) {
      return candidate;
    }
    return _sameAccount(candidate, account, key) ? candidate : null;
  }

  bool _sameAccount(KdbxEntry entry, String account, Uint8List key) {
    final user = entry.getString(KdbxKeyCommon.USER_NAME)?.getText();
    return user != null &&
        user.isNotEmpty &&
        accountHash(entry, key, user) == account;
  }

  /// Safe for display in private search results and their confirmation.
  static Set<String> savedDestinations(KdbxEntry entry) => entry
      .unprotectedAutofillUrls
      .map(_destination)
      .whereType<String>()
      .toSet();

  // Reconstruct only the destination. Never display userinfo, paths, query
  // strings or arbitrary text from a URL field in the security dialog.
  @NonNls
  static String? _destination(String url) {
    final value = url.trim();
    if (value.startsWith('androidapp://')) {
      return _package.hasMatch(value.substring('androidapp://'.length))
          ? value
          : null;
    }
    final bare = !value.contains('://');
    final uri = Uri.tryParse(bare ? 'https://$value' : value);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        !_validHost(uri.host)) {
      return null;
    }
    return bare ? uri.host + (uri.hasPort ? ':${uri.port}' : '') : uri.origin;
  }

  static Iterable<KdbxFile> eligibleVaults(KdbxBloc bloc) => bloc
      .openedFiles
      .values
      .where((opened) => opened.openedFile.autofillEnabledOrDefault)
      .map((opened) => opened.kdbxFile)
      .where((file) => file.duplicateUuidsOnOpen.isEmpty);

  /// A one-time code needs neither a password nor a username.
  static bool canSuggest(KdbxEntry entry, AndroidFillFields fields) =>
      !entry.isRemovedByMerge &&
      !entry.isInRecycleBin() &&
      switch (fields) {
        AndroidFillFields.code => fillableToken(entry) != null,
        AndroidFillFields.passwordOnly => _present(
          entry.getString(KdbxKeyCommon.PASSWORD),
        ),
        AndroidFillFields.usernameOnly || AndroidFillFields.login =>
          _present(entry.getString(KdbxKeyCommon.PASSWORD)) &&
              _present(entry.getString(KdbxKeyCommon.USER_NAME)),
      };

  /// What the native side fills into [fields]. Null if [entry] lacks any of it.
  // AutoFill rule: code-fields (docs/autofill/rules.md)
  @NonNls
  static Map<String, String>? valuesFor(
    KdbxEntry entry,
    AndroidFillFields fields,
  ) {
    if (fields == AndroidFillFields.code) {
      final code = codeForFill(entry, clock.now());
      return code == null ? null : {'code': code};
    }
    if (fields == AndroidFillFields.usernameOnly) {
      if (!_present(entry.getString(KdbxKeyCommon.PASSWORD))) {
        return null;
      }
      final username = entry.getString(KdbxKeyCommon.USER_NAME)?.getText();
      return username == null || username.isEmpty
          ? null
          : {'username': username};
    }
    final password = entry.getString(KdbxKeyCommon.PASSWORD)?.getText();
    if (password == null || password.isEmpty) {
      return null;
    }
    if (fields == AndroidFillFields.passwordOnly) {
      return {'password': password};
    }
    final username = entry.getString(KdbxKeyCommon.USER_NAME)?.getText();
    return username == null || username.isEmpty
        ? null
        : {'username': username, 'password': password};
  }

  static bool _present(StringValue? value) => switch (value) {
    ProtectedValue() => value.valueLength > 0,
    PlainValue() => value.text?.isNotEmpty ?? false,
    _ => false,
  };

  static bool _live(BuildContext context, KdbxEntry entry) =>
      !entry.isRemovedByMerge &&
      !entry.isInRecycleBin() &&
      eligibleVaults(context.read<KdbxBloc>()).any(
        (file) =>
            identical(file, entry.file) &&
            file.body.rootGroup.getAllEntries().any((e) => identical(e, entry)),
      );

  /// One-tap release requires a signed browser and an exact HTTPS host
  /// covering every fill target. Android reports scheme and host only.
  /// A saved non-default port requires confirmation, but we cannot detect
  /// a non-default port on the requesting page.
  ///
  /// A login which is always allowed in the app needs no question either. The
  /// native side then checks the certificate of the app again. After an old
  /// suggestion there is always a question.
  Future<bool> fill(
    BuildContext context,
    KdbxEntry entry,
    CommonFields fields,
    ValueChanged<AutofillOutcome> onOutcome,
  ) async {
    final wanted = popupFields;
    if (_busyOrSent || isRefused || !_live(context, entry)) {
      return false;
    }
    _busyOrSent = true;
    var sent = false;
    var outcome = AutofillOutcome.unavailable;
    try {
      final urls = entry.autofillUrls.toList();
      final modified = entry.times.lastModificationTime.get();
      final allowed = isUnasked(entry);
      final certain = allowed || isVerified(entry);
      final continuation =
          wanted == AndroidFillFields.passwordOnly &&
          !_triedContinuation &&
          !_old &&
          _account != null &&
          _loginKey != null &&
          _sameAccount(entry, _account, _loginKey);
      // If the offer expires during unlock, the next tap is a fresh choice.
      _triedContinuation = true;
      final ask = _old || (!certain && !continuation);
      var always = false;
      if (ask) {
        final approved = await _confirm(
          context,
          entry,
          fields.userName.stringValue(entry),
          certain: certain,
        );
        always = approved ?? false;
        if (approved == null ||
            !context.mounted ||
            entry.isRemovedByMerge ||
            !listEquals(urls, entry.autofillUrls.toList())) {
          if (approved == null) {
            outcome = AutofillOutcome.cancelled;
          }
          return false;
        }
      }
      if (!_live(context, entry) ||
          modified != entry.times.lastModificationTime.get()) {
        return false;
      }
      if (wanted != null) {
        // Only now, as somebody can take a while to answer the question.
        final filled = valuesFor(entry, wanted);
        if (filled == null) {
          return false;
        }
        final values = <String, Object>{
          if (wanted == AndroidFillFields.usernameOnly)
            ...firstStep(entry, filled['username']!) // NON-NLS
          else
            ...filled,
          if (continuation) ...{'continuation': true}, // NON-NLS
          if (allowed && !ask) ...{'allowed': permit(entry)!}, // NON-NLS
          if (always) ...{'always': permit(entry)!}, // NON-NLS
        };
        const method = 'fill'; // NON-NLS
        sent = await _channel.invokeMethod<bool>(method, values) == true;
        return sent;
      }
      sent = await AutofillService().resultWithDataset(
        label: entry.label,
        username: fields.userName.stringValue(entry),
        password: fields.password.stringValue(entry),
      );
      return sent;
    } catch (_) {
      outcome = AutofillOutcome.failed;
      rethrow;
    } finally {
      _busyOrSent = sent;
      onOutcome(sent ? AutofillOutcome.submitted : outcome);
    }
  }

  /// Returns whether to always allow it, or null to share nothing.
  ///
  /// Only an old suggestion asks although the match is [certain]. A website
  /// can't be added here, because the vault is read-only after an unlock.
  Future<bool?> _confirm(
    BuildContext context,
    KdbxEntry entry,
    String? username, {
    required bool certain,
  }) {
    final loc = AppLocalizations.of(context);
    final heading = Theme.of(context).textTheme.titleSmall;
    final title = entry.label;
    final destinations = savedDestinations(entry);
    final permission = nativeLink == null ? null : _permission;
    final forCode = popupFields == AndroidFillFields.code;
    final offered =
        !certain && (permission?.offered ?? false) && permit(entry) != null;
    final (alwaysLabel, alwaysHint) = alwaysTexts(loc);
    final warning = switch (permission) {
      _ when certain => loc.autofillOldWarning,
      _AppPermission(changed: true) => loc.autofillChangedWarning,
      _ => warningFor(loc, popupFields ?? AndroidFillFields.login),
    };
    var always = false;
    final claims = _claims.map((claim) => claim ?? loc.autofillUnknown).toSet();
    return showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          scrollable: true,
          title: Text(
            forCode ? loc.autofillConfirmCodeTitle : loc.autofillConfirmTitle,
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null) ...[
                Text(title, style: Theme.of(context).textTheme.titleMedium),
              ],
              if (username != null && username.isNotEmpty) ...[
                Text(username, textDirection: TextDirection.ltr),
              ],
              const SizedBox(height: 12),
              Text(warning),
              const SizedBox(height: 12),
              Text(loc.autofillRequester, style: heading),
              // On a line of its own, so that it can't look like the package.
              if (_appName case final name?) ...[
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
              Text(
                requester ?? loc.autofillUnknown,
                textDirection: TextDirection.ltr,
              ),
              const SizedBox(height: 12),
              Text(loc.autofillClaim, style: heading),
              Text(
                claims.isEmpty ? loc.autofillUnknown : claims.join(Nls.NL),
                textDirection: TextDirection.ltr,
              ),
              if (embedded(loc) case final text?) ...[
                Text(text),
              ],
              const SizedBox(height: 12),
              Text(loc.autofillDestination, style: heading),
              Text(
                destinations.isEmpty
                    ? loc.autofillUnknown
                    : destinations.join(Nls.NL),
                textDirection: TextDirection.ltr,
              ),
              if (offered) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(alwaysLabel),
                  subtitle: Text(alwaysHint),
                  value: always,
                  onChanged: (value) => setState(() => always = value == true),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(loc.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, always),
              child: Text(
                always ? loc.autofillShareAlways : loc.autofillConfirmOnce,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
