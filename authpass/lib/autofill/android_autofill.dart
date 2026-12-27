import 'dart:convert';

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:autofill_shared/credential_matcher.dart';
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

/// Recognizes the login of an old suggestion, without the native side knowing
/// which one it is. The key is new for each process, so the hash is useless
/// anywhere else.
@NonNls
String autofillLoginHash(KdbxEntry entry, Uint8List key) {
  final vault = entry.file.body.rootGroup.uuid.uuid;
  final mac = Hmac.sha256().toSync().calculateMacSync(
    utf8.encode('$vault ${entry.uuid.uuid}'),
    secretKeyData: SecretKeyData(key),
    nonce: const [],
  );
  return base64.encode(mac.bytes);
}

/// One private AutofillActivity owns both this request and the result channel.
/// A route name or a resource package from a view cannot establish identity.
class AndroidAutofillRequest {
  AndroidAutofillRequest._(
    this.requester,
    this._browser,
    this._webTargetsCovered,
    this._claims,
    this.popupNeedsUsername,
    this._login,
    this._loginKey,
  );

  factory AndroidAutofillRequest.fromMetadata(Map<String, dynamic> data) {
    final package = data['requester'] as String?; // NON-NLS
    final domains = data['webDomains'] as List<dynamic>; // NON-NLS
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
      data['popupPicker'] == true ? data['username'] as bool : null, // NON-NLS
      data['login'] as String?, // NON-NLS
      data['loginKey'] as Uint8List?, // NON-NLS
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
  // Null selects the legacy plugin. Only the private picker supplies a plan.
  final bool? popupNeedsUsername;
  // The login of an old suggestion, from [autofillLoginHash].
  final String? _login;
  final Uint8List? _loginKey;
  bool _busyOrSent = false;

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
    if (!_webTargetsCovered) {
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
      return entries.where((item) {
        return entryOf(item).autofillUrls.contains('androidapp://$target');
      }).toList();
    }
    return CredentialMatcher.instance.rank(
      [CredentialRequest.web(target)],
      entries,
      (item) =>
          entryOf(item).autofillUrls.map(_destination).whereType<String>(),
    );
  }

  /// The system menu exposes account labels before the user selects one.
  /// Restrict previews to explicit package links or exact HTTPS matches.
  @NonNls
  bool matchesPreview(KdbxEntry entry) {
    final target = matchTarget;
    if (target == null) {
      return false;
    }
    if (!_browser) {
      return entry.autofillUrls.contains('androidapp://$target');
    }
    return _httpsSite != null &&
        entry.autofillUrls.map(_destination).contains(target);
  }

  /// The login of the suggestion that somebody tapped before the vault was
  /// open. Null if it is gone, or doesn't belong to this app or website now.
  KdbxEntry? tappedLogin(KdbxBloc bloc) => switch ((_login, _loginKey)) {
    (final login?, final key?) => findLogin(
      eligibleVaults(bloc)
          .expand((file) => file.body.rootGroup.getAllEntries())
          .where((e) => canSuggest(e, username: popupNeedsUsername ?? true)),
      login,
      key,
    ),
    _ => null,
  };

  /// Two open copies of a vault have the same login twice. They can differ, so
  /// don't choose one.
  KdbxEntry? findLogin(
    Iterable<KdbxEntry> entries,
    String login,
    Uint8List key,
  ) => entries
      .where(matchesPreview)
      .where((entry) => autofillLoginHash(entry, key) == login)
      .singleOrNull;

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

  static bool canSuggest(KdbxEntry entry, {required bool username}) =>
      !entry.isRemovedByMerge &&
      !entry.isInRecycleBin() &&
      _present(entry.getString(KdbxKeyCommon.PASSWORD)) &&
      (!username || _present(entry.getString(KdbxKeyCommon.USER_NAME)));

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
  /// [old] is for [tappedLogin]. The app with the form could have sent that
  /// tap by itself, so it always leads to a question.
  Future<bool> fill(
    BuildContext context,
    KdbxEntry entry,
    CommonFields fields,
    ValueChanged<AutofillOutcome> onOutcome, {
    bool old = false,
  }) async {
    final username = popupNeedsUsername;
    if (_busyOrSent || !_live(context, entry)) {
      return false;
    }
    _busyOrSent = true;
    var sent = false;
    var outcome = AutofillOutcome.unavailable;
    try {
      final urls = entry.autofillUrls.toList();
      final modified = entry.times.lastModificationTime.get();
      final destinations = savedDestinations(entry);
      final site = _httpsSite;
      final verified = site != null && destinations.contains(site);
      if (old || !verified) {
        final approved = await _confirm(
          context,
          entry,
          fields.userName.stringValue(entry),
          destinations,
          verified: verified,
        );
        if (!approved ||
            !context.mounted ||
            entry.isRemovedByMerge ||
            !listEquals(urls, entry.autofillUrls.toList())) {
          if (!approved) {
            outcome = AutofillOutcome.cancelled;
          }
          return false;
        }
      }
      if (!_live(context, entry) ||
          modified != entry.times.lastModificationTime.get()) {
        return false;
      }
      if (username != null) {
        final password = fields.password.stringValue(entry);
        final user = username ? fields.userName.stringValue(entry) : null;
        if (password == null ||
            password.isEmpty ||
            (username && (user == null || user.isEmpty))) {
          return false;
        }
        final values = <String, String>{
          if (user != null) ...{'username': user}, // NON-NLS
          'password': password, // NON-NLS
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

  Future<bool> _confirm(
    BuildContext context,
    KdbxEntry entry,
    String? username,
    Set<String> destinations, {
    required bool verified,
  }) async {
    final loc = AppLocalizations.of(context);
    final heading = Theme.of(context).textTheme.titleSmall;
    final title = entry.label;
    final claims = _claims.map((claim) => claim ?? loc.autofillUnknown).toSet();
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(loc.autofillConfirmTitle),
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
            Text(
              verified
                  ? loc.autofillOldWarning
                  : popupNeedsUsername == false
                  ? loc.autofillPasswordOnlyWarning
                  : loc.autofillWarning,
            ),
            const SizedBox(height: 12),
            Text(loc.autofillRequester, style: heading),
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
            const SizedBox(height: 12),
            Text(loc.autofillDestination, style: heading),
            Text(
              destinations.isEmpty
                  ? loc.autofillUnknown
                  : destinations.join(Nls.NL),
              textDirection: TextDirection.ltr,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(loc.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(loc.autofillConfirmOnce),
          ),
        ],
      ),
    );
    return approved == true;
  }
}
