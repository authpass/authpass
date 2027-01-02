import 'dart:async';

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/android_passkeys.dart';
import 'package:authpass/autofill/android_saves.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/entry_search.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/utils/constants.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// A lock invalidates all credentials, including prompts behind other routes.
/// Only the result of the picker that caused the departure may still arrive.
class AndroidCredentialLock extends ChangeNotifier {
  int pickerEpoch = 0;
  Completer<void>? _resume;

  void reset({required bool forFilePicker, required bool hasVault}) {
    resume();
    if (!forFilePicker) {
      pickerEpoch++;
    } else if (hasVault) {
      _resume = Completer<void>();
    }
    notifyListeners();
  }

  /// Don't navigate or attach a document behind the authentication screen.
  Future<bool> canUseSelection(int epoch) async {
    await _resume?.future;
    return epoch == pickerEpoch;
  }

  void resume() {
    _resume?.complete();
    _resume = null;
  }

  @override
  void dispose() {
    pickerEpoch++;
    resume();
    super.dispose();
  }
}

/// What a window of AuthPass that only unlocks a vault was opened for. It opens
/// vaults under the same rules as the picker, but fills no passwords. The native
/// side knows it by its name.
enum UnlockRequest {
  passkey,

  /// To save a login which somebody typed into another app or a website.
  login,
}

/// The native service holds only display labels and request-scoped row numbers.
/// Keep one active menu. No handle can keep a closed vault alive.
class AndroidPopupSession {
  AndroidPopupSession(
    this._bloc, {
    this.readOnly = false,
    this.request,
    this.onLock,
    this.onEdit,
    this.onSave,
  }) : _passkeys = AndroidPasskeys(_bloc),
       _saves = AndroidLoginSaves(
         _bloc,
         loadFirst: request == UnlockRequest.login,
         onSave: onSave,
       ) {
    _channel.setMethodCallHandler(_handle);
    _files = _bloc.openedFilesChanged.listen(_watch);
  }

  // Only the native host knows the build variant, API level and activity.
  // The legacy picker also identifies itself in a rollback build.
  static String? _session;
  @NonNls
  static Future<void> initialize() async {
    _session = await _channel.invokeMethod<String>('session');
  }

  static UnlockRequest? get unlockRequest =>
      UnlockRequest.values.asNameMap()[_session];
  static bool get isPicker =>
      _session == 'picker' || unlockRequest != null; // NON-NLS
  static bool get isAutofill => isPicker || _session == 'legacy'; // NON-NLS
  static bool get isLauncher => _session == 'launcher'; // NON-NLS

  @NonNls
  static Future<bool> previews() async =>
      await _channel.invokeMethod<bool>('previews') == true;

  @NonNls
  static Future<bool> setPreviews(bool enabled) async =>
      await _channel.invokeMethod<bool>('setPreviews', enabled) == true;

  /// Whether to offer suggestions in the keyboard instead of the dropdown.
  @NonNls
  static Future<bool> inline() async =>
      await _channel.invokeMethod<bool>('inline') == true;

  @NonNls
  static Future<bool> setInline(bool enabled) async =>
      await _channel.invokeMethod<bool>('setInline', enabled) == true;

  /// Tells the windows of AutoFill about the setting for screenshots.
  @NonNls
  static Future<void> allowScreenshots(bool allowed) =>
      _channel.invokeMethod<void>('allowScreenshots', allowed);

  /// Whether Android asks to save a login after signing in. Null if nobody has
  /// chosen yet. It is off then, but a later version may turn it on.
  @NonNls
  static Future<bool?> offerSave() => _channel.invokeMethod<bool>('offerSave');

  @NonNls
  static Future<bool> setOfferSave(bool enabled) async {
    final saved =
        await _channel.invokeMethod<bool>('setOfferSave', enabled) == true;
    if (saved) {
      _offerSaveChanges.value++;
    }
    return saved;
  }

  /// Tells that the answer of [offerSave] is another one.
  static ValueListenable<int> get offerSaveChanges => _offerSaveChanges;
  static final _offerSaveChanges = ValueNotifier(0);

  /// The apps in which a login is always allowed. The name is null if Android
  /// doesn't tell, for example once the app is gone.
  @NonNls
  static Future<List<({String package, String? name})>> allowedApps() async {
    final apps = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'allowedApps',
    );
    return [
      for (final app in apps ?? const <Map<Object?, Object?>>[]) ...[
        (package: app['package'] as String, name: app['name'] as String?),
      ],
    ];
  }

  @NonNls
  static Future<bool> removeAllowedApp(String package) async =>
      await _channel.invokeMethod<bool>('removeAllowedApp', package) == true;

  /// Logins which somebody wanted to save, but which no window has reported yet.
  /// They are usually lost. Nothing about them is known except the time.
  @NonNls
  static Future<List<({String id, DateTime time, bool saved})>>
  lostLogins() async {
    final logins = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'lostLogins',
    );
    return [
      for (final login in logins ?? const <Map<Object?, Object?>>[]) ...[
        (
          id: login['id'] as String,
          time: DateTime.fromMillisecondsSinceEpoch(login['time'] as int),
          saved: login['saved'] == true,
        ),
      ],
    ];
  }

  /// A window has shown them.
  @NonNls
  static Future<void> forgetLostLogins(List<String> ids) =>
      _channel.invokeMethod<void>('forgetLostLogins', ids);

  /// Null if this Android version has no passkey providers.
  @NonNls
  static Future<bool?> passkeyStatus() =>
      _channel.invokeMethod<bool>('passkeyStatus');

  @NonNls
  static Future<bool> openPasskeySettings() async =>
      await _channel.invokeMethod<bool>('passkeySettings') == true;

  @NonNls
  static const _misc = OptionalMethodChannel('app.authpass/misc');

  /// Whether Android asked for the settings of AutoFill. Only true once.
  @NonNls
  static Future<bool> takeAutofillSettings() async =>
      await _misc.invokeMethod<bool>('takeAutofillSettings') == true;

  @NonNls
  static const _unlockChannel = OptionalMethodChannel('app.authpass/passkey');

  /// Lets the native side answer [unlockRequest] from the vaults that are open
  /// now. Returns null once it was answered. Otherwise returns the site that has
  /// no passkey here, or an empty string if no vault can take a new one. For a
  /// login, the empty string means that the user wants to open another vault.
  @NonNls
  static Future<String?> unlocked() =>
      _unlockChannel.invokeMethod<String>('unlocked');

  static OpenedFile? soleVault(AppData data) => data.previousFiles
      .where((file) => file.autofillEnabledOrDefault)
      .singleOrNull;

  @NonNls
  static const _channel = OptionalMethodChannel('app.authpass/popup/v1');
  final Future<void> Function(int token, bool forFilePicker)? onLock;

  /// Whether saving a login or a new password worked, for the statistics.
  final void Function({required bool success})? onSave;

  /// Opens the form of a login which was just saved.
  final void Function(KdbxEntry entry)? onEdit;

  /// Software keyboard input can bypass Activity.onUserInteraction.
  /// Call only from user edits. No text or field identity crosses the channel.
  @NonNls
  static void userEdit() {
    if (isLauncher || unlockRequest == UnlockRequest.login) {
      unawaited(_channel.invokeMethod<void>('userEdit'));
    }
  }

  @NonNls
  static Future<Map<String, Object>?> timeouts() =>
      _channel.invokeMapMethod<String, Object>('timeouts');

  @NonNls
  static Future<bool> setTimeouts(int idle, int reuse) async =>
      await _channel.invokeMethod<bool>('setTimeouts', {
        'idle': idle,
        'reuse': reuse,
      }) ==
      true;

  @NonNls
  static Future<void> pickingFile(bool picking) =>
      _channel.invokeMethod<void>('pickingFile', picking);

  @NonNls
  static Future<bool> resumeDrafts(int token) async =>
      await _channel.invokeMethod<bool>('resumeDrafts', token) == true;

  final KdbxBloc _bloc;
  final AndroidPasskeys _passkeys;
  final AndroidLoginSaves _saves;
  // A detached picker has no activity for storage prompts and can coexist
  // with an expired launcher holding a different revision of the same file.
  // Creating a passkey and saving a login are the exceptions. The native side
  // only asks for them in an attached window, and while no launcher has a file
  // open.
  final bool readOnly;

  /// What this window unlocks a vault for, if it does nothing else.
  final UnlockRequest? request;
  late final StreamSubscription<OpenedKdbxFiles> _files;
  final _edits = <StreamSubscription<Object?>>[];
  AppLocalizations? localizations;

  /// The setting for where the search of AuthPass looks.
  String? searchFields;

  /// What the search goes through. Only kept until the request is over.
  List<EntryViewModel>? _searched;
  final _choices = <_Choice>[];
  final _results = <_Choice>[];
  int _revision = 0;
  ({int id, AndroidAutofillRequest target, AndroidFillFields fields})? _request;
  ({int id, _Choice choice, String link})? _pendingLink;
  bool? _wasOpen;

  @NonNls
  void _watch(OpenedKdbxFiles files) {
    _invalidate();
    _stopWatching();
    for (final opened in files.values) {
      _edits.add(
        opened.kdbxFile.dirtyObjectsChanged.listen((_) => _invalidate()),
      );
    }
    // Saving or refreshing an open file also updates openedFilesChanged.
    // Invalidate its rows, but never renew an expired or revoked session
    // until the vaults have been closed and opened again.
    final open = files.length > 0;
    if (_wasOpen != open) {
      _wasOpen = open;
      if (!open) {
        _saves.forget();
      }
      unawaited(_channel.invokeMethod<void>('open', open));
    }
  }

  void _stopWatching() {
    for (final sub in _edits) {
      unawaited(sub.cancel());
    }
    _edits.clear();
  }

  void _clear() {
    _pendingLink = null;
    _request = null;
    _choices.clear();
    _results.clear();
    _searched = null;
    _revision = 0;
  }

  @NonNls
  void _invalidate() {
    _clear();
    unawaited(_channel.invokeMethod<void>('invalidate'));
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_files.cancel());
    _stopWatching();
    _invalidate();
  }

  // Separate from the menu. A site can ask for passkeys while the user is
  // choosing a password, and neither request may disturb the other.
  @NonNls
  Future<Object?> _handlePasskey(MethodCall call) async {
    final action = switch (call.method) {
      'passkeyCreate' => IntegrationAction.passkeyCreate,
      'passkeySign' => IntegrationAction.passkeySign,
      _ => null,
    };
    var result = IntegrationResult.failed;
    try {
      if (call.method == 'passkeyVaults') {
        return _passkeys.vaults();
      }
      final args = call.arguments as Map<Object?, Object?>;
      final request = args['request'] as String;
      if (call.method == 'passkeyCreate') {
        final answer = await _passkeys.create(
          request,
          site: args['site'] as String,
          vault: args['vault'] as String,
          createdAt: args['createdAt'] as String,
          origin: args['origin'] as String?,
        );
        if (answer.containsKey('response')) {
          result = IntegrationResult.submitted;
        }
        return answer;
      }
      if (call.method == 'passkeyMatches') {
        final rows = _passkeys.matches(request);
        // Without an answer, Android offers to unlock another vault.
        return rows.isEmpty && await _passkeys.hasClosedVault() ? null : rows;
      }
      final answer = await _passkeys.sign(
        request,
        args['id'] as String,
        site: args['site'] as String,
        clientDataHash: args['hash'] as Uint8List?,
        origin: args['origin'] as String?,
      );
      result = answer == null
          ? IntegrationResult.unavailable
          : IntegrationResult.submitted;
      return answer;
    } catch (_) {
      // Never forward an entry-bearing exception through the channel.
      return null;
    } finally {
      if (action != null) {
        _bloc.analytics.trackIntegration(action, result);
      }
    }
  }

  @NonNls
  Future<Object?> _handle(MethodCall call) async {
    if (const {
      'passkeyMatches',
      'passkeySign',
      'passkeyVaults',
      'passkeyCreate',
    }.contains(call.method)) {
      return _handlePasskey(call);
    }
    if (const {
      'loginTexts',
      'loginCheck',
      'loginSave',
      'loginUpdate',
      'loginUndo',
    }.contains(call.method)) {
      final loc = localizations;
      // Only the app itself and a window for this may write.
      return readOnly && request != UnlockRequest.login || loc == null
          ? null
          : _saves.handle(
              call.method,
              (call.arguments as Map<Object?, Object?>).cast<String, dynamic>(),
              loc,
            );
    }
    if (const {'editLogin', 'forgetLogin'}.contains(call.method)) {
      final save = (call.arguments as Map<Object?, Object?>)['save'] as String;
      if (call.method == 'forgetLogin') {
        _saves.forget(save);
      } else if (_saves.savedEntry(save) case final entry?) {
        onEdit?.call(entry);
      }
      return null;
    }
    try {
      final forFilePicker = call.method == 'lockForFilePicker';
      if ((call.method == 'autoLock' || forFilePicker) &&
          !readOnly &&
          onLock != null) {
        _clear();
        _saves.forget();
        await onLock!(call.arguments as int, forFilePicker);
        return true;
      }
      final args = call.arguments as Map<Object?, Object?>;
      final id = args['id'] as int;
      switch (call.method) {
        case 'matches':
          return _matches(id, args.cast<String, dynamic>());
        case 'search':
          return _search(id, args['revision'] as int, args['query'] as String);
        case 'find':
          return _find(
            id,
            args['revision'] as int,
            args['login'] as String,
            args['loginKey'] as Uint8List,
            args['account'] as String?,
          );
        case 'cancel':
          if (id == _pendingLink?.id) {
            _pendingLink = null;
          }
          if (id == _request?.id) {
            final revision = args['revision'] as int?;
            if (revision == null) {
              _clear();
            } else if (revision >= _revision) {
              _revision = revision;
              _results.clear();
              _searched = null;
            }
          }
          return null;
        case 'resolveSearch':
          return _resolve(
            id,
            args['index'] as int,
            revision: args['revision'] as int,
            confirmed: args['confirmed'] == true,
            remember: args['remember'] == true,
          );
        case 'remember':
          return await _remember(id);
        case 'names':
          return _names(id, args['index'] as int);
        case 'resolve':
          return _resolve(id, args['index'] as int);
      }
    } catch (_) {
      // Never forward an entry-bearing exception through the channel.
      _invalidate();
    }
    return null;
  }

  Iterable<KdbxFile> get _vaults =>
      AndroidAutofillRequest.eligibleVaults(_bloc);

  Iterable<KdbxEntry> _eligible(AndroidFillFields fields) sync* {
    for (final file in _vaults) {
      for (final entry in file.body.rootGroup.getAllEntries()) {
        if (AndroidAutofillRequest.canSuggest(entry, fields)) {
          yield entry;
        }
      }
    }
  }

  @NonNls
  Map<String, Object>? _matches(int id, Map<String, dynamic> args) {
    _clear();
    final loc = localizations;
    final request = AndroidAutofillRequest.fromMetadata(args);
    if (request.isRefused) {
      return {'refused': true};
    }
    final target = request.matchTarget;
    if (loc == null || target == null || _vaults.isEmpty) {
      return null;
    }
    final fields = AndroidFillFields.of(args);
    final entries = <KdbxEntry>[];
    final candidates = args['previews'] == true
        ? _eligible(fields)
        : const <KdbxEntry>[];
    for (final entry in candidates) {
      if (!request.matchesPreview(entry)) {
        continue;
      }
      entries.add(entry);
    }
    // Leave the third visible row for Search. The text of a row depends on all
    // of them, so that nobody takes it for one which isn't there.
    final texts = _tellApart(entries);
    for (final (index, entry) in entries.take(2).indexed) {
      _choices.add(_Choice(entry, _label(entry), text: texts[index]));
    }
    _request = (id: id, target: request, fields: fields);
    final key = args['loginKey'] as Uint8List;
    final (always, alwaysHint) = request.alwaysTexts(loc);
    return {
      'id': id,
      'labels': _choices.map((choice) => choice.text).toList(),
      'logins': [
        for (final choice in _choices) ...[
          autofillLoginHash(choice.reference.target!, key),
        ],
      ],
      // One for each label, so that no login gets the permission of another one.
      'permits': [
        for (final choice in _choices) ...[
          request.permit(choice.reference.target!),
        ],
      ],
      'addresses': [
        for (final choice in _choices) ...[
          request.addresses(choice.reference.target!),
        ],
      ],
      'search': loc.autofillSearch,
      'continue': loc.autofillContinueLogin,
      'clear': loc.clear,
      'hint': loc.autofillSearchHint,
      'empty': loc.autofillSearchEmpty,
      'refine': loc.autofillSearchRefine,
      'claim': loc.autofillClaim,
      'website': loc.fieldWebsite,
      'unknown': loc.autofillUnknown,
      'title': fields == AndroidFillFields.code
          ? loc.autofillConfirmCodeTitle
          : loc.autofillConfirmTitle,
      'warning': AndroidAutofillRequest.warningFor(loc, fields),
      'oldWarning': loc.autofillOldWarning,
      'changedWarning': loc.autofillChangedWarning,
      'requester': loc.autofillRequester,
      'destination': loc.autofillDestination,
      'target': target,
      'embedded': ?request.embedded(loc),
      'share': loc.autofillConfirmOnce,
      'always': always,
      'alwaysHint': alwaysHint,
      'shareAlways': loc.autofillShareAlways,
      'rememberFailed': loc.autofillLinkFailed,
      'cancel': loc.cancel,
    };
  }

  /// The login of an old row, as the only search result. No result if it is
  /// gone, or doesn't belong to the app or website any more.
  @NonNls
  Map<String, Object>? _find(
    int id,
    int revision,
    String login,
    Uint8List key,
    String? account,
  ) {
    final request = _request;
    if (request == null || request.id != id || revision <= _revision) {
      return null;
    }
    _revision = revision;
    _results.clear();
    final entry = request.target.findLogin(
      _eligible(request.fields),
      login,
      key,
      account: account,
    );
    if (entry != null) {
      _results.add(_Choice(entry, _label(entry), destination: _saved(entry)));
    }
    return {
      'rows': _results.map((result) => _row(request.target, result)).toList(),
    };
  }

  /// A result for the protected window, which decides whether to ask.
  @NonNls
  Map<String, Object> _row(
    AndroidAutofillRequest target,
    _Choice result,
  ) {
    final entry = result.reference.target!;
    return {
      ..._fullNames(entry, number: result.number),
      'saved': result.destination!,
      'permit': ?target.permit(entry),
      if (target.isVerified(entry)) ...{
        'verified': true,
        'addresses': target.addresses(entry)!,
      },
      if (result.link != null) ...{'canRemember': true},
    };
  }

  /// The app or website that can be added to [entry] after a confirmation.
  /// Not when sharing a code, as this also decides about the password.
  String? _newLink(
    AndroidAutofillRequest target,
    KdbxEntry entry,
    AndroidFillFields fields,
  ) {
    if (readOnly ||
        fields == AndroidFillFields.code ||
        target.matchesPreview(entry) ||
        !_bloc.canAddAutofillLink(entry.file)) {
      return null;
    }
    return target.nativeLink ?? target.newWebsite(entry);
  }

  // Only the protected activity can request a search. Never send the query
  // back, retain it, or put private search results in a system presentation.
  @NonNls
  Map<String, Object>? _search(int id, int revision, String query) {
    final request = _request;
    if (request == null || request.id != id || revision <= _revision) {
      return null;
    }
    _revision = revision;
    _results.clear();
    final search = EntrySearch(query, fields: searchFields);
    final found = query.trim().isEmpty || query.length > 128
        ? const <KdbxEntry>[]
        : search
              .filter(
                _searched ??= [
                  for (final entry in _eligible(request.fields)) ...[
                    EntryViewModel(entry, _bloc),
                  ],
                ],
              )
              .map((vm) => vm.entry)
              .toList();
    // A number for those which look the same in every way.
    final counts = <String, int>{};
    String looks(KdbxEntry entry) =>
        [..._fullNames(entry).values, _saved(entry)].join('\u0000');
    for (final entry in found) {
      counts.update(looks(entry), (count) => count + 1, ifAbsent: () => 1);
    }
    final numbers = <String, int>{};
    for (final entry in found.take(_searchRows)) {
      final look = looks(entry);
      _results.add(
        _Choice(
          entry,
          _label(entry),
          number: counts[look]! > 1
              ? numbers.update(look, (number) => number + 1, ifAbsent: () => 1)
              : null,
          destination: _saved(entry),
          link: _newLink(request.target, entry, request.fields),
        ),
      );
    }
    return {
      'revision': revision,
      'refine': found.length > _searchRows,
      'rows': _results.map((result) => _row(request.target, result)).toList(),
    };
  }

  /// The names of a suggestion, for the question in the window of AuthPass.
  Map<String, String>? _names(int id, int index) {
    final choice = _request?.id == id ? _choices.elementAtOrNull(index) : null;
    final entry = choice?.reference.target;
    return entry == null ? null : _fullNames(entry);
  }

  /// What the windows of AuthPass show of [entry], like its own list. Nothing
  /// says that a username is missing or protected.
  // AutoFill rule: names-in-suggestions (docs/autofill/rules.md)
  @NonNls
  Map<String, String> _fullNames(KdbxEntry entry, {int? number}) {
    final title = _plain(entry, KdbxKeyCommon.TITLE);
    final user = _plain(entry, KdbxKeyCommon.USER_NAME);
    return {
      'label': [
        title.isEmpty ? _otherName(entry) : title,
        if (number != null) ...['($number)'],
      ].join(' '),
      if (user.isNotEmpty) ...{'user': user},
    };
  }

  /// Empty if it is missing or protected.
  // AutoFill rule: protected-names (docs/autofill/rules.md)
  static String _plain(KdbxEntry entry, KdbxKey key) =>
      switch (entry.getString(key)) {
        PlainValue(:final text?) => AndroidAutofillRequest.wholeName(text),
        _ => CharConstants.empty,
      };

  /// For an entry without a title, or with a protected one. Only for the
  /// windows of AuthPass.
  @NonNls
  String _otherName(KdbxEntry entry) =>
      AndroidAutofillRequest.savedDestinations(entry)
          .where((saved) => !saved.startsWith('androidapp://'))
          .map(EntrySearch.withoutScheme)
          .firstOrNull ??
      localizations!.noTitle;

  @NonNls
  static String _saved(KdbxEntry entry) =>
      AndroidAutofillRequest.savedDestinations(entry).take(3).join('\n');

  static const _searchRows = 10;

  /// The text of the suggestion for each of [entries]. Those with the same
  /// [_label] show a second letter of the username. If they still look the same,
  /// or if that doesn't help, they get a number.
  @NonNls
  List<String> _tellApart(List<KdbxEntry> entries) {
    final texts = [
      for (final entry in entries) ...[
        _label(entry),
      ],
    ];
    Map<String, List<int>> groups() {
      final groups = <String, List<int>>{};
      for (final (index, text) in texts.indexed) {
        groups.putIfAbsent(text, () => []).add(index);
      }
      return groups;
    }

    for (final same in groups().values) {
      final longer = [
        for (final index in same) ...[
          _label(entries[index], letters: 2),
        ],
      ];
      // Not a letter more than necessary.
      if (longer.toSet().length > 1) {
        for (final (position, index) in same.indexed) {
          texts[index] = longer[position];
        }
      }
    }
    final found = groups();
    final taken = found.keys.toSet();
    for (final MapEntry(key: text, value: same) in found.entries) {
      if (same.length < 2) {
        continue;
      }
      var number = 0;
      for (final index in same) {
        // A title can look like a number was added.
        do {
          number++;
          texts[index] = '$text ($number)';
        } while (!taken.add(texts[index]));
      }
    }
    return texts;
  }

  /// What a suggestion shows of [entry], with [letters] of the username, but
  /// never more than half of it.
  // AutoFill rule: names-in-suggestions (docs/autofill/rules.md)
  @NonNls
  String _label(KdbxEntry entry, {int letters = 1}) {
    final user = _plain(entry, KdbxKeyCommon.USER_NAME);
    final title = AndroidAutofillRequest.suggestedTitle(
      _plain(entry, KdbxKeyCommon.TITLE),
      username: user,
    );
    // Never an address instead, as it can be another one than the one asking.
    final name = title.isEmpty ? localizations!.noTitle : title;
    final local = user.split('@').first;
    if (local.length < 3 || local.contains(CharConstants.newLine)) {
      return name;
    }
    final runes = local.runes.toList();
    // Some characters can't be seen.
    final shown =
        letters == 2 &&
            runes.length >= 4 &&
            _visible.hasMatch(String.fromCharCode(runes[1]))
        ? 2
        : 1;
    return '$name · ${String.fromCharCodes(runes.take(shown))}•••';
  }

  @NonNls
  static final _visible = RegExp(r'[\p{L}\p{N}]', unicode: true);

  @NonNls
  Map<String, String>? _resolve(
    int id,
    int index, {
    int? revision,
    bool confirmed = false,
    bool remember = false,
  }) {
    final request = _request;
    final choices = revision == null ? _choices : _results;
    if (request == null ||
        request.id != id ||
        (revision != null && revision != _revision) ||
        index < 0 ||
        index >= choices.length) {
      return null;
    }
    final choice = choices[index];
    final entry = choice.reference.target;
    if (revision != null &&
        !confirmed &&
        (entry == null ||
            !request.target.isVerified(entry) &&
                !request.target.isUnasked(entry))) {
      return null;
    }
    _clear();
    if (entry == null ||
        !_eligible(request.fields).any((item) => identical(item, entry)) ||
        (revision == null
            ? !request.target.matchesPreview(entry)
            : choice.destination != _saved(entry)) ||
        _label(entry) != choice.label ||
        entry.times.lastModificationTime.get() != choice.modified) {
      return null;
    }
    final values = AndroidAutofillRequest.valuesFor(entry, request.fields);
    if (values == null) {
      return null;
    }
    final link = choice.link;
    if (remember && revision != null && link != null) {
      _pendingLink = (id: id, choice: choice, link: link);
    }
    if (request.fields == AndroidFillFields.usernameOnly) {
      return request.target.firstStep(entry, values['username']!);
    }
    return values;
  }

  // Only Android's accepted result can commit the opt-in. Writing before
  // that point would invalidate the menu and could save a cancelled choice.
  Future<bool> _remember(int id) async {
    final pending = _pendingLink;
    if (readOnly || pending == null || pending.id != id) {
      return false;
    }
    _pendingLink = null;
    final choice = pending.choice;
    final entry = choice.reference.target;
    if (entry == null ||
        !_eligible(
          AndroidFillFields.passwordOnly,
        ).any((item) => identical(item, entry)) ||
        entry.times.lastModificationTime.get() != choice.modified ||
        _label(entry) != choice.label ||
        _saved(entry) != choice.destination) {
      return false;
    }
    return pending.link.startsWith(nonNls('https://'))
        ? _bloc.addAutofillWebsite(entry, pending.link)
        : _bloc.addAutofillLink(entry, pending.link);
  }
}

class _Choice {
  _Choice(
    KdbxEntry entry,
    this.label, {
    String? text,
    this.number,
    this.destination,
    this.link,
  }) : reference = WeakReference(entry),
       text = text ?? label,
       modified = entry.times.lastModificationTime.get();

  final WeakReference<KdbxEntry> reference;
  final DateTime? modified;

  /// Of the entry alone, to notice if that changes.
  final String label;

  /// What the suggestion shows. It can differ if others look the same.
  final String text;

  /// Tells apart results which look the same.
  final int? number;
  final String? destination;
  final String? link;
}
