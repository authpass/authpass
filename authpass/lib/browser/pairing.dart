import 'dart:async';
import 'dart:convert';

import 'package:authpass/autofill/login_writer.dart';
import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/kdbx_bloc.dart' show UndoWebsiteLink, WebsiteLink;
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_totp/fillable_code.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:uuid/uuid.dart';

import 'codes.dart';
import 'database.dart';
import 'desktop_browser.dart';
import 'new_login.dart';
import 'open_files.dart';
import 'passkeys.dart';
import 'presence.dart';
import 'sample_files.dart';
import 'typed_login.dart';

export 'database.dart' show Database, DatabaseState;

/// The extension that belongs to this app. Has to match its manifest.
@NonNls
const extensionVersion = '1.1.0';
@NonNls
final _version = RegExp(r'^\d{1,5}\.\d{1,5}\.\d{1,5}$');

/// The steps that ask a person to choose or create something to fill.
@NonNls
const _fills = [
  'both',
  'username',
  'password',
  'code',
  NewLoginForm.step,
  SaveChannel.step,
];

/// The steps for passkeys.
const _passkeys = PasskeyPrompt.steps;

/// The steps with `options`.
const _described = {..._passkeys, NewLoginForm.step, SaveChannel.step};

// Each instance belongs to one app-initiated attempt. A later pairing gets
// fresh keys and a new instance, even when it chooses the same databases.
class Profile {
  Profile(
    this.run,
    this.origin,
    bool configured, {
    Frequency? restored,
    this.browser = DesktopBrowser.chrome,
  }) : presence = MacPresence(configured, restored: restored);

  final saves = SaveChannel();
  final DesktopBrowser browser;

  // Only an authenticated password request can reference the nonce of
  // the previous username fill. This hint never authorizes a release.
  LoginChoice? previous;

  final MacPresence presence;
  final String run;
  final String origin;
  final _used = <String>{};
  final _confirmation =
      Completer<({Set<Database> scope, Frequency frequency})?>();
  bool get confirmed => _confirmation.isCompleted;
  String? app;
  String? code;
  bool comparing = false;
  String? _challenge;
  bool get awaitingStorage => _challenge != null;
  Set<Database> _selected = const {};
  Set<Database> _scope = const {};
  Set<Database> get scope => _scope;

  /// Only a manual installation needs a reminder to update.
  String? _manual;

  /// Version from the last authorized request, if the client provided one.
  /// The copy from the store used to omit it. Never infer it from the app.
  String? get clientVersion => _clientVersion;
  String? _clientVersion;

  @NonNls
  bool get outdated {
    if (_manual == null) {
      return false;
    }
    final installed = _manual!.split('.').map(int.parse).toList();
    final current = extensionVersion.split('.').map(int.parse).toList();
    for (var i = 0; i < current.length; i++) {
      if (installed[i] != current[i]) {
        return installed[i] < current[i];
      }
    }
    return false;
  }

  bool canApprove(Set<Database> selected) =>
      comparing && !confirmed && selected.isNotEmpty && presence.configured;

  void approve(Set<Database> selected, Frequency frequency) {
    if (!canApprove(selected)) {
      return;
    }
    _confirmation.complete((
      scope: Set.unmodifiable(selected),
      frequency: frequency,
    ));
  }

  Future<String?>? _commitment;

  /// Chrome tried to pair without asking for our commitment first.
  bool get tooOld => _tooOld;
  bool _tooOld = false;

  /// Fixes our key before Chrome sends its own. Without that, a program between
  /// the two could pick keys that make both sides show the same code.
  ///
  /// Asking again returns the same answer, and none once there is an offer.
  @NonNls
  Future<String?> commit() async => app != null
      ? null
      : await (_commitment ??= demoChannel.invokeMethod<String>('commit', {
          'run': run,
        }));

  @NonNls
  Future<String?> offer(Map<String, dynamic> data) async {
    if (app == null && data.length == 3 && data.containsKey('box')) {
      // Never pair this way, not even to be compatible.
      _tooOld = true;
      return null;
    }
    final commitment = await _commitment;
    if (app != null ||
        commitment == null ||
        data.length != 4 ||
        data['commitment'] != commitment ||
        data['run'] != run ||
        data['signing'] is! String ||
        data['box'] is! String) {
      return null;
    }
    final result = await demoChannel.invokeMapMethod<String, String>(
      'offer',
      data,
    );
    code = result?['code'];
    app = result?['app'];
    if (app != null) {
      _tooOld = false;
    }
    return app;
  }

  // Only process a nonce once. The signature covers the exact serialized
  // request, also used as associated data for its encrypted reply.
  @NonNls
  Future<String?> authorize(
    String body,
    String signature, {
    bool Function(String)? allowSite,
  }) async {
    if (app == null) {
      return null;
    }
    final verified = await demoChannel.invokeMethod<bool>('verify', {
      'app': app,
      'body': body,
      'signature': signature,
    });
    if (verified != true) {
      return null;
    }
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic> ||
        data.length !=
            5 +
                [
                  'manual',
                  'version',
                  'above',
                  'options',
                ].where(data.containsKey).length ||
        data['run'] != run ||
        data['app'] != app) {
      return null;
    }
    final manual = data['manual'];
    if (data.containsKey('manual') &&
        (manual is! String || !_version.hasMatch(manual))) {
      return null;
    }
    final step = data['step'];
    if (browser == DesktopBrowser.firefox &&
        (data.containsKey('above') || _passkeys.contains(step))) {
      return null;
    }
    final site = data['origin'];
    final asks = _fills.contains(step) || _passkeys.contains(step);
    final version = data['version'];
    if (data.containsKey('version') &&
        (!asks ||
            manual != null ||
            version is! String ||
            !_version.hasMatch(version))) {
      return null;
    }
    if (step == 'password' && data.containsKey('options')) {
      final previous = data['options'];
      if (data.containsKey('above') ||
          previous is! String ||
          !RegExp(
            r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
          ).hasMatch(previous)) {
        return null;
      }
    } else if (_described.contains(step)
        ? data['options'] is! String
        : data.containsKey('options')) {
      return null;
    }
    // Control traffic always uses the pairing origin. Only a scoped,
    // signed fill can name a different destination.
    if (site is! String || (site != origin && (scope.isEmpty || !asks))) {
      return null;
    }
    if (data.containsKey('above') &&
        (!_fills.contains(step) || !_sameSite(site, data['above']))) {
      return null;
    }
    final nonce = data['nonce'];
    if (nonce is! String || nonce.length != 36 || _used.contains(nonce)) {
      return null;
    }
    if (awaitingStorage) {
      if (step != 'stored' || nonce != _challenge) {
        return null;
      }
    } else if (scope.isEmpty) {
      if (step != 'pair') {
        return null;
      }
    } else if (step != 'status' && !asks) {
      return null;
    }
    // A verified request denied by the current site preference must not
    // become usable if the person later enables other sites.
    _used.add(nonce);
    // Chrome can still take over a passkey for a site that isn't allowed, so
    // the caller decides about that.
    if (site != origin &&
        !_passkeys.contains(step) &&
        allowSite?.call(site) != true) {
      return null;
    }
    _manual = manual as String?;
    _clientVersion = _manual ?? version as String?;
    return step as String;
  }

  /// Whether every page [above] an embedded one belongs to the same site. Two
  /// customers of a shared host don't, and only the public suffix list tells.
  static bool _sameSite(String site, Object? above) {
    final domain = HumanAutofillMatcher(frameOrigin: site).registrableDomain;
    return domain != null &&
        above is List &&
        above.isNotEmpty &&
        above.length <= 4 &&
        above.every(
          (page) =>
              page is String &&
              HumanAutofillMatcher(frameOrigin: page).registrableDomain ==
                  domain &&
              Uri.parse(page).origin == page,
        );
  }

  @NonNls
  Future<String?> seal(String body, Map<String, Object> reply) =>
      demoChannel.invokeMethod<String>('seal', {
        'app': app,
        'body': body,
        'reply': jsonEncode(reply),
      });

  /// The logins a person can choose from, or the entries with a usable [code].
  List<KdbxEntry> candidates(
    Map<Database, KdbxFile> databases, {
    bool code = false,
  }) => [
    for (final db in scope) ...[
      if (databases[db] case final file?) ...[
        ...searchableEntries(file.body.rootGroup, code: code),
      ],
    ],
  ];

  @NonNls
  Future<bool> save(
    String method,
    Set<Database> databases,
    ChromeFiles files, {
    required bool otherSites,
  }) async =>
      await demoChannel.invokeMethod<bool>(method, {
        'app': app,
        'files': files.identity(databases),
        'scope': databases.map((db) => db.name).join(','),
        'frequency': presence.frequency.name,
        if (browser != DesktopBrowser.chrome) ...{'browser': browser.name},
        'configured': presence.configured.toString(),
        'otherSites': otherSites.toString(),
        'databases': ?_details(databases),
      }) ==
      true;

  /// The names and locations, in the order of the scope. They only help people
  /// and find a file again. Windows allows 4096 bytes for everything, so with
  /// many databases the names are shortened or left out.
  @NonNls
  static String? _details(Set<Database> databases) {
    for (final limit in const [120, 30, 0]) {
      final details = jsonEncode([
        for (final db in databases) ...[
          {
            if (db.named && limit > 0) ...{
              'label': String.fromCharCodes(db.label.runes.take(limit)),
            },
            'location': ?db.location,
          },
        ],
      ]);
      // The record there quotes this text once more.
      final size = utf8.encode(jsonEncode(details)).length;
      if (size + 45 * databases.length < 3200) {
        return details;
      }
    }
    return null;
  }
}

/// A shortcut to the same entry in an open vault. Never keep a closed vault
/// alive or resolve an id against a different copy after a refresh.
class LoginChoice {
  LoginChoice(this.origin, this.nonce, KdbxEntry entry)
    : _entry = WeakReference(entry),
      _modified = entry.times.lastModificationTime.get(),
      _until = clock.now().add(const Duration(minutes: 5));

  final String origin;
  final String nonce;
  final WeakReference<KdbxEntry> _entry;
  final DateTime? _modified;
  final DateTime _until;

  KdbxEntry? match(String site, Object? token, List<KdbxEntry> candidates) {
    final entry = _entry.target;
    if (site != origin ||
        token != nonce ||
        entry == null ||
        !clock.now().isBefore(_until) ||
        entry.times.lastModificationTime.get() != _modified ||
        !candidates.any((candidate) => identical(candidate, entry))) {
      return null;
    }
    return entry;
  }
}

class Request {
  Request(
    this.origin,
    this.step,
    this.entries, {
    this.top,
    this.form,
    this.typed,
    this.previous,
    this.previousNonce,
  });

  final LoginChoice? previous;
  final String? previousNonce;
  KdbxEntry? get continuation =>
      previous?.match(origin, previousNonce, entries);

  final BrowserLogin? typed;
  bool saved = false;

  final String origin;

  /// Set if the page asks for a new password. Then nothing gets filled but the
  /// login that this request created, never a saved password.
  final NewLoginForm? form;

  /// The page in the address bar, if it embeds the one that asks.
  final String? top;
  final String step;
  final List<KdbxEntry> entries;
  final choice = Completer<KdbxEntry?>();
  final _cancellation = Completer<void>();
  bool get cancelled => _cancellation.isCompleted;
  Future<void> get whenCancelled => _cancellation.future;

  /// What the system's question says if the vaults have to be unlocked for
  /// this request, or null for the usual text.
  String? get checkReason => null;

  /// The system confirmed who is there, with the text of [checkReason].
  void checked() {}

  /// Chrome asks for a one-time code instead of a login.
  bool get code => step == 'code'; // NON-NLS

  /// The code is about to expire, so AuthPass waits to fill the next one.
  bool get waiting => _waiting;
  bool _waiting = false;

  /// The one login a person confirmed for this site although it is saved for
  /// a different one, or for none.
  KdbxEntry? get elsewhere => _elsewhere;
  KdbxEntry? _elsewhere;

  /// The login that gets this website after the fill, if a person asked for it.
  KdbxEntry? get remember => _remember;
  KdbxEntry? _remember;

  /// Linking is a separate choice. No form inside another page, even one
  /// from the same origin, can ask for a lasting link.
  @NonNls
  bool get canLink =>
      top == null && const ['both', 'username', 'password'].contains(step);

  WebsiteLink? get link => _link;
  WebsiteLink? _link;

  void chooseAndLink(WebsiteLink review) {
    if (!choice.isCompleted &&
        canLink &&
        review.origin == origin &&
        entries.contains(review.entry) &&
        review.current) {
      _link = review;
      chooseElsewhere(review.entry, remember: true);
    }
  }

  /// The new login that was saved for this request.
  KdbxEntry? _created;

  /// Ends once a new login is saved or not, also after the website is gone.
  Future<KdbxEntry?>? get creating => _creating;
  Future<KdbxEntry?>? _creating;

  void choose(KdbxEntry entry, {bool remember = false}) {
    if (!choice.isCompleted) {
      _remember = remember ? entry : null;
      choice.complete(entry);
    }
  }

  void chooseElsewhere(KdbxEntry entry, {required bool remember}) {
    if (!choice.isCompleted) {
      _elsewhere = entry;
      choose(entry, remember: remember);
    }
  }

  void _cancel() {
    if (!cancelled) {
      _cancellation.complete();
    }
    if (!choice.isCompleted) {
      choice.complete(null);
    }
  }
}

class Demo extends ChangeNotifier {
  Demo(
    this.run,
    this.origin,
    this._files, {
    required this.configured,
    this.passkeys = false,
    this.followsApp = false,
  });

  /// Whether the vaults which are open in AuthPass are also open for the
  /// browser. Otherwise somebody has to unlock that separately.
  ///
  /// This needs an app which locks by itself, see `AutoLock`.
  final bool followsApp;

  /// AuthPass is locked, but keeps vaults open behind that because of an edit.
  /// Only with [followsApp].
  bool get appLocked => _appLocked;
  bool _appLocked = false;
  set appLocked(bool value) {
    if (_appLocked == value) {
      return;
    }
    _appLocked = value;
    if (value) {
      lock();
    }
    filesChanged();
  }

  /// The paired vaults which were open when the files last changed.
  Set<Database> _openVaults = const {};

  Set<Database> get _openNow => {
    if (!_appLocked) ...{
      for (final MapEntry(key: db, value: state) in states.entries) ...{
        if (state != DatabaseState.closed) ...{db},
      },
    },
  };

  /// Notices if somebody opened one of the paired vaults since the last time.
  /// That counts like a check before filling.
  void _noticeOpened() {
    if (!followsApp || !isPaired) {
      return;
    }
    final open = _openNow;
    final presence = profile?.presence;
    if (open.isEmpty) {
      presence?.lock();
    } else if (!_openVaults.containsAll(open)) {
      unawaited(presence?.opened());
    }
    _openVaults = open;
  }

  /// Lets the browser use the vaults which are open and saved, if
  /// [followsApp]. They can change at any time, so this runs after everything
  /// that ended the last session.
  Future<void> _follow() async {
    final current = profile;
    final usable = _usable;
    if (!followsApp ||
        _disposed ||
        current == null ||
        usable.isEmpty ||
        !locked ||
        opening ||
        saving ||
        writing ||
        storageError ||
        !configured ||
        current.presence.checking) {
      return;
    }
    final before = generation;
    _approving = usable;
    final opened = await _open(usable);
    if (identical(_approving, usable)) {
      _approving = null;
    }
    if (generation != before || profile != current) {
      return;
    }
    if (!opened) {
      // Trying again can't fix a broken file. The next change of one can.
      // The settings say why one isn't ready any more.
      fileError = fileError && _usable.containsAll(usable);
      _unlock?.complete(false);
      _unlock = null;
      notifyListeners();
      return;
    }
    _unlock?.complete(true);
    _unlock = null;
    saveFailed = false;
    savedOnly = false;
    notifyListeners();
  }

  void _followSoon() {
    if (followsApp) {
      scheduleMicrotask(() => unawaited(_follow()));
    }
  }

  bool _disposed = false;

  /// Whether Chrome may ask for passkeys. Not on a Mac, where Chrome gets
  /// them from the system.
  final bool passkeys;

  final String run;
  final String origin;
  final ChromeFiles _files;
  bool _otherSites = true;
  bool get otherSites => _otherSites;

  // Other HTTPS sites are allowed by default. Turning this off limits
  // fills to the pairing origin until it is turned back on.
  void setOtherSites(bool value) {
    if (busy || saving || locked || profile?.scope.isNotEmpty != true) {
      return;
    }
    _otherSites = value;
    notifyListeners();
  }

  bool allowsSite(String site) {
    if (site == origin) {
      return true;
    }
    if (!_otherSites ||
        site.length > 270 ||
        HumanAutofillMatcher(frameOrigin: site).registrableDomain == null) {
      return false;
    }
    return Uri.parse(site).origin == site;
  }

  List<Database> get available => _files.available;

  /// The paired databases, and whether Chrome could use each of them now.
  Map<Database, DatabaseState> get states => {
    for (final MapEntry(key: db, value: found) in _find().entries) ...{
      db: found.state,
    },
  };

  /// The databases that are open, but not paired.
  Map<Database, DatabaseState> get others =>
      _files.others(profile?.scope ?? const {});

  /// Those of [others] that could be added to the pairing now.
  List<Database> get addable => [
    for (final MapEntry(key: db, value: state) in others.entries) ...[
      if (state == DatabaseState.ready) ...[db],
    ],
  ];

  Map<Database, ({Database database, DatabaseState state})> _find() =>
      _files.find(profile?.scope ?? const {});

  Set<Database> get _usable => {
    if (!_appLocked) ...{
      for (final MapEntry(key: db, value: state) in states.entries) ...{
        if (state == DatabaseState.ready) ...{db},
      },
    },
  };

  /// The name of [db], see [DatabaseLabels.label].
  String label(Database db) => _files.label(db, profile?.scope ?? const {});

  /// [scope] with the names and locations that are known now.
  Set<Database> _described(Set<Database> scope) => Set.unmodifiable({
    for (final found in _files.find(scope).values) ...{found.database},
  });
  final _watchers = <StreamSubscription<dynamic>>[];
  Map<Database, KdbxFile> _databases = const {};
  Map<Database, KdbxFile> get databases => _databases;
  Timer? _monitor;
  bool opening = false;
  bool fileError = false;
  final bool configured;
  Profile? profile;
  DesktopBrowser browser = DesktopBrowser.chrome;

  /// Whether both sides compared the code and vaults were chosen. That stays
  /// after a restart.
  bool get isPaired => profile?.scope.isNotEmpty ?? false;

  /// Whether somebody came from Chrome to pair it. The AutoFill page then
  /// starts with Chrome, until it closes.
  bool get pairingAsked => _pairingAsked;
  bool _pairingAsked = false;

  /// Only leads to where pairing starts. Starting it takes a click there.
  /// Returns false while a request needs the attention.
  bool askForPairing() {
    if (busy || saving || pending != null || requestedUnlock) {
      return false;
    }
    _pairingAsked = true;
    notifyListeners();
    return true;
  }

  void pairingPageClosed() => _pairingAsked = false;
  Timer? _timeout;
  Request? _pending;
  bool busy = false;

  void releaseSession() {
    busy = false;
    // While a passkey is still being saved, the end of that decides.
    if (_reloaded && !writing) {
      _reloaded = false;
      if (!locked && checkFiles()) {
        lock();
      }
    }
    _endIfMoreReady();
    notifyListeners();
  }

  bool storageError = false;
  bool saving = false;
  int generation = 0;
  bool get locked => databases.isEmpty;
  Completer<bool>? _unlock;
  bool get requestedUnlock => _unlock != null;

  @NonNls
  Future<void> restore() async {
    try {
      final saved = await demoChannel.invokeMapMethod<String, String>(
        'restore',
      );
      if (saved == null) {
        throw const FormatException();
      }
      if (saved.isEmpty) {
        return;
      }
      if (!configured) {
        throw const FormatException();
      }
      // Pairings made by AuthPass 1.10.0 or older have no names.
      final ids = saved['scope']!.split(',');
      final details = switch (saved['databases']) {
        null => List.filled(ids.length, const <String, dynamic>{}),
        final text => (jsonDecode(text) as List).cast<Map<String, dynamic>>(),
      };
      if (details.length != ids.length) {
        throw const FormatException();
      }
      final scope = {
        for (final (index, id) in ids.indexed) ...{
          _saved(_files.resolve(id), details[index]),
        },
      };
      final frequency = Frequency.values.byName(saved['frequency']!);
      // Grants written before the site preference existed carry five
      // entries and keep the current default. Newer grants add a sixth.
      final otherSites = switch (saved['otherSites']) {
        null => true,
        'true' => true,
        'false' => false,
        _ => throw const FormatException(),
      };
      final added = const [
        'otherSites',
        'databases',
        'browser',
      ].where(saved.containsKey);
      if (saved.length != 5 + added.length ||
          saved['files'] != _files.identity(scope) ||
          saved['app']!.isEmpty ||
          saved['configured'] != 'true') {
        throw const FormatException();
      }
      _otherSites = otherSites;
      final selected = DesktopBrowser.values.byName(
        saved['browser'] ?? 'chrome',
      );
      if (!selected.available) {
        throw const FormatException();
      }
      browser = selected;
      profile =
          Profile(
              run,
              origin,
              configured,
              restored: frequency,
              browser: browser,
            )
            ..app = saved['app']
            .._scope = Set.unmodifiable(scope);
    } on Object {
      storageError = true;
    }
  }

  @NonNls
  static Database _saved(Database db, Map<String, dynamic> details) {
    final label = details['label'] as String?;
    final location = details['location'] as String?;
    return label == null && location == null
        ? db
        : Database(
            db.name,
            label ?? db.label,
            location: location,
            named: label != null,
          );
  }

  // Publish a complete selection only. A close, timeout or disconnect can
  // occur during decryption, including between two files in the same scope.
  Future<bool> _open(Set<Database> scope) async {
    if (opening || !locked || scope.isEmpty) {
      return false;
    }
    final before = generation;
    final opened = <Database, KdbxFile>{};
    opening = true;
    fileError = false;
    notifyListeners();
    try {
      for (final db in scope) {
        final file = await _files.open(db);
        if (file == null) {
          return false;
        }
        opened[db] = file;
        if (generation != before) {
          return false;
        }
      }
      if (!_files.current(opened)) {
        return false;
      }
      _databases = Map.unmodifiable(opened);
      opened.clear();
      _monitor = Timer.periodic(
        const Duration(seconds: 1),
        (_) {
          if (checkFiles()) {
            _endIfMoreReady();
          }
        },
      );
      void invalidate() {
        if (before == generation) {
          lock();
        }
      }

      for (final file in databases.values) {
        _watchers.add(
          file.dirtyObjectsChanged.listen(
            (_) {
              // A background refresh also announces itself here. It replaces
              // logins in place and leaves the file clean, so an approval
              // would otherwise carry over to contents nobody saw.
              if (!writing) {
                invalidate();
              }
            },
            onDone: invalidate,
          ),
        );
      }
      return true;
    } finally {
      opened.values.forEach(_files.release);
      if (before == generation) {
        opening = false;
        fileError = locked;
        notifyListeners();
      }
    }
  }

  /// Whether at least one paired database is open and saved, so that Chrome
  /// access can be unlocked for it.
  bool get ready => _usable.isNotEmpty;

  /// Whether [ready] held when the files last changed during a request.
  bool _wasReady = false;

  /// An approval covers the databases that were ready at that time. When
  /// another paired one becomes ready, ask again. That neither adds it
  /// silently nor leaves people wondering why Chrome doesn't offer its logins.
  void _endIfMoreReady() {
    if (!locked &&
        !busy &&
        !writing &&
        !opening &&
        !saving &&
        _pending == null &&
        !databases.keys.toSet().containsAll(_usable)) {
      lock();
    }
  }

  /// What [unlock] asks about right now, until the vaults are open.
  Set<Database>? _approving;

  /// Whether the question of [unlock] can go on after a change. Others can open
  /// meanwhile, as Quick Unlock opens one after the other. They don't count.
  bool get _stillApproving =>
      _approving != null && _usable.containsAll(_approving!);

  void filesChanged() {
    _noticeOpened();
    if (profile != null &&
        (profile!.scope.isEmpty || (opening && !_stillApproving))) {
      lock();
      return;
    }
    if (!locked && !checkFiles()) {
      if (locked) {
        // Others can still be ready to unlock.
        _filesReady(this.ready);
      }
      return;
    }
    _endIfMoreReady();
    // A request can wait until the person has opened a paired database,
    // whatever else changes meanwhile. Closing the last one ends it, and once
    // approval starts, closing any of those it is about.
    final ready = this.ready;
    if (locked &&
        ((requestedUnlock && _wasReady && !ready) ||
            ((profile?.presence.checking ?? false) && !_stillApproving))) {
      lock();
      return;
    }
    _filesReady(ready);
  }

  /// An open file was edited or saved. Unlike [filesChanged], this never ends
  /// a request: a person may still have to save before they can unlock.
  void contentsChanged() {
    // Open sessions watch their own files, and an approval opens them again.
    _endIfMoreReady();
    if (!locked || opening || (profile?.presence.checking ?? false)) {
      // The settings also show the state of the other databases.
      notifyListeners();
      return;
    }
    _filesReady(ready);
  }

  void _filesReady(bool ready) {
    _wasReady = ready;
    if (ready) {
      // The person did what the message asked for.
      fileError = false;
    }
    notifyListeners();
    _followSoon();
    // With only some of them, the next one would need another question.
    final request = _askWhenOpen;
    if (request != null && ready && _usable.length == states.length) {
      _askWhenOpen = null;
      unawaited(unlockFor(request));
    }
  }

  bool checkFiles() {
    if (locked || writing) {
      return false;
    }
    if (!_files.current(databases)) {
      fileError = true;
      lock();
      return false;
    }
    return true;
  }

  void _close() {
    generation++;
    _linked = null;
    profile?.previous = null;
    opening = false;
    _approving = null;
    _monitor?.cancel();
    for (final watcher in _watchers) {
      unawaited(watcher.cancel());
    }
    _watchers.clear();
    databases.values.forEach(_files.release);
    _databases = const {};
  }

  @override
  void dispose() {
    _disposed = true;
    _timeout?.cancel();
    _close();
    super.dispose();
  }

  void lock() {
    final current = profile;
    if (current == null) {
      return;
    }
    if (current.scope.isEmpty) {
      unawaited(forget());
      return;
    }
    _close();
    _endCheck(current);
    _pending?._cancel();
    _unlock?.complete(false);
    _unlock = null;
    notifyListeners();
    _followSoon();
  }

  /// With [followsApp], the session also ends when a vault changes. What
  /// somebody confirmed stays valid until AuthPass locks.
  void _endCheck(Profile current) {
    if (followsApp && _openNow.isNotEmpty) {
      current.presence.cancel();
    } else {
      current.presence.lock();
    }
  }

  /// Ends the session because a save loaded another version of a vault. A
  /// request for a passkey that came meanwhile waits for the end of the save,
  /// has seen nothing of the vaults, and goes on with a new approval.
  void _endSession({Request? asking}) {
    final waiting = _pending;
    if (waiting is! PasskeyPrompt || waiting == asking) {
      lock();
      return;
    }
    _close();
    if (profile case final current?) {
      _endCheck(current);
    }
    notifyListeners();
  }

  String? unlockSite;

  Future<bool> requestUnlock([String? site]) {
    unlockSite = site ?? origin;
    _wasReady = ready;
    final request = _unlock = Completer<bool>();
    notifyListeners();
    _followSoon();
    return request.future;
  }

  /// The request which waits for the vaults to be opened, see [unlockFor].
  Future<bool>? _askWhenOpen;

  /// Asks the system by itself for the [request] of [requestUnlock], unless
  /// that ended meanwhile. If no paired vault is open yet, as right after
  /// AuthPass started, it asks once all of them are. A website can have its
  /// visitors click again and again, so without success the next question needs
  /// a click in AuthPass for a while.
  Future<void> unlockFor(Future<bool> request) async {
    final last = _unanswered;
    // With [followsApp], it goes on once a vault is open.
    if (_unlock?.future != request || followsApp) {
      return;
    }
    if (!ready) {
      _askWhenOpen = request;
      return;
    }
    if (last != null &&
        clock.now().difference(last).abs() < const Duration(seconds: 30)) {
      return;
    }
    // From the start, as the system can take a moment to end a question. An
    // approval clears it.
    _unanswered = clock.now();
    if (!await unlock()) {
      _unanswered = clock.now();
    }
  }

  /// When [unlockFor] last asked, or its question ended without an approval.
  DateTime? _unanswered;

  Future<bool> unlock() async {
    final current = profile;
    final before = generation;
    if (current == null ||
        current.scope.isEmpty ||
        !locked ||
        opening ||
        saving ||
        storageError ||
        !configured ||
        // A second attempt must not touch what the first one asks about.
        current.presence.checking) {
      return false;
    }
    // Another one can open while the person approves. That needs a new
    // approval, so only these count.
    final approved = _usable;
    if (approved.isEmpty) {
      return false;
    }
    _approving = approved;
    try {
      return await _unlockAll(approved, current, before);
    } finally {
      // Another question can have replaced a cancelled one.
      if (identical(_approving, approved)) {
        _approving = null;
      }
    }
  }

  Future<bool> _unlockAll(
    Set<Database> approved,
    Profile current,
    int before,
  ) async {
    final waiting = _pending;
    final site = requestedUnlock ? unlockSite : null;
    final reason =
        waiting?.checkReason ??
        (site == null ? null : browserStrings.chromeUnlockForReason(site));
    if (!await current.presence.unlock(reason) ||
        profile != current ||
        generation != before) {
      return false;
    }
    if (_pending == waiting) {
      waiting?.checked();
    }
    if (!await _open(approved) || generation != before) {
      // Unlike a cancelled presence prompt, retrying cannot fix a broken
      // bundle. Release Chrome's waiting request and clear the approval.
      if (generation == before && fileError) {
        // The settings say why one isn't ready any more.
        fileError = _usable.containsAll(approved);
        lock();
      }
      return false;
    }
    await _keepDetails(current);
    if (profile != current || generation != before) {
      return false;
    }
    _unlock?.complete(true);
    _unlock = null;
    _unanswered = null;
    saveFailed = false;
    savedOnly = false;
    notifyListeners();
    return true;
  }

  /// Remembers new names and locations. Only right after an approval, since a
  /// failed write ends the pairing on some systems.
  Future<void> _keepDetails(Profile current) async {
    ({String label, String? location, bool named}) details(Database db) =>
        (label: db.label, location: db.location, named: db.named);
    final now = _described(current.scope);
    if (listEquals(
      now.map(details).toList(),
      current.scope.map(details).toList(),
    )) {
      return;
    }
    current._scope = now;
    await _store(current);
  }

  /// Writes the settings of [current]. If that fails, access ends.
  @NonNls
  Future<void> _store(Profile current) async {
    saving = true;
    notifyListeners();
    var stored = false;
    try {
      stored = await current.save(
        'update',
        current.scope,
        _files,
        otherSites: _otherSites,
      );
    } on Exception {
      // The same as a failed write.
    } finally {
      saving = false;
      if (!stored && current == profile) {
        storageError = true;
        lock();
      }
      notifyListeners();
      _followSoon();
    }
  }

  /// Whether the paired databases can be changed. Also while access is locked,
  /// even if Chrome waits, because that is when people need it.
  bool get canChangeDatabases =>
      profile?.scope.isNotEmpty == true &&
      !saving &&
      !storageError &&
      !opening &&
      !writing &&
      !(profile?.presence.checking ?? false) &&
      (locked || !busy);

  /// Allows Chrome to use [db] as well, after an approval that names it. Does
  /// not unlock access, but if it is unlocked already, this includes [db].
  /// Returns whether it was added.
  Future<bool> add(Database db) async {
    final current = profile;
    if (current == null ||
        !configured ||
        !canChangeDatabases ||
        !addable.contains(db)) {
      return false;
    }
    var before = generation;
    saving = true;
    notifyListeners();
    try {
      if (!await current.presence.add(label(db)) ||
          profile != current ||
          generation != before ||
          !addable.contains(db)) {
        return false;
      }
      // It can be in the scope already, with a location that no longer fits.
      // A set would keep that one.
      current._scope = _described({
        ...{...current.scope}..remove(db),
        db,
      });
      await _store(current);
      if (profile != current || storageError) {
        return false;
      }
      // Locking meanwhile ends the session, but the approval was given.
      if (!locked && generation == before) {
        final session = {...databases.keys, db};
        _close();
        before = generation;
        if (!await _open(session) && generation == before) {
          lock();
        }
      }
    } finally {
      saving = false;
      _filesReady(ready);
    }
    return true;
  }

  /// Takes [db] away from Chrome at once. Without any database left there is
  /// nothing to pair with, so removing the last one disconnects Chrome.
  Future<void> remove(Database db) async {
    final current = profile;
    if (current == null || saving || !current.scope.contains(db)) {
      return;
    }
    final left = {...current.scope}..remove(db);
    if (left.isEmpty) {
      return forget();
    }
    current._scope = Set.unmodifiable(left);
    final session = {...databases.keys}..remove(db);
    if (current.presence.checking || opening) {
      lock();
    } else if (session.length < databases.length) {
      if (session.isEmpty || busy || writing || _pending != null) {
        lock();
      } else {
        // Nothing new, so the approval stays valid for the others.
        _close();
        final before = generation;
        if (!await _open(session) && generation == before) {
          lock();
        }
      }
    }
    if (profile == current) {
      await _store(current);
      _filesReady(ready);
    }
  }

  @NonNls
  Future<void> changeFrequency(Frequency next) async {
    final current = profile;
    if (current == null || locked || saving || busy) {
      return;
    }
    saving = true;
    notifyListeners();
    try {
      if (await current.presence.change(next) && current == profile) {
        await _store(current);
      }
    } finally {
      saving = false;
      notifyListeners();
      _followSoon();
    }
  }

  @NonNls
  Future<void> changeOtherSites(bool value) async {
    final current = profile;
    if (current == null || current.scope.isEmpty || saving || busy) {
      return;
    }
    setOtherSites(value);
    if (current != profile || _otherSites != value) {
      return;
    }
    await _store(current);
  }

  Request? get pending => _pending;
  set pending(Request? value) {
    // The finished request showed the failure. One that happened after a
    // fill, with no window open, stays until the next request has shown it.
    // One that also ended the session stays until the next approval.
    if (value == null && _pending != null && !locked) {
      saveFailed = false;
    }
    if (value != null && !_noticeIsNew) {
      _savedForForm = false;
      _passkeyNotice = null;
      _noticeOf = null;
    }
    _pending = value;
    notifyListeners();
  }

  void cancel(Request request) {
    if (_pending == request) {
      request._cancel();
      profile?.presence.cancel();
    }
  }

  /// Waits until the code of [entry] stays valid long enough to be used, or
  /// until [request] is cancelled.
  Future<void> waitForCode(Request request, KdbxEntry entry) async {
    while (!request.cancelled) {
      final delay = switch (fillableToken(entry)) {
        null => Duration.zero,
        final token => codeDelay(token, clock.now()),
      };
      if (delay == Duration.zero) {
        return;
      }
      request._waiting = true;
      notifyListeners();
      await request._cancellation.future.timeout(delay, onTimeout: () {});
    }
  }

  /// The last pairing ended because nobody finished it in time.
  bool expired = false;

  void start() {
    if (profile != null || saving || storageError || !configured) {
      return;
    }
    profile = Profile(run, origin, configured, browser: browser);
    expired = false;
    _limit();
    notifyListeners();
  }

  void _limit() {
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 90), () {
      expired = true;
      unawaited(forget());
    });
  }

  @NonNls
  Future<String?> confirm(Profile attempt) async {
    if (profile != attempt || attempt.code == null || attempt.comparing) {
      return null;
    }
    attempt.comparing = true;
    // Finding the page in Chrome can take a while. Start over for the codes.
    _limit();
    notifyListeners();
    final selected = await attempt._confirmation.future;
    if (profile != attempt || selected == null) {
      return null;
    }
    if (!available.toSet().containsAll(selected.scope)) {
      return null;
    }
    final databases = selected.scope.map(label).join(', ');
    if (!await attempt.presence.pair(selected.frequency, databases) ||
        profile != attempt) {
      return null;
    }
    // Keep the current deadline and no access until Chrome has decrypted
    // this challenge, stored its keys and signed the completion request.
    attempt._challenge = const Uuid().v4();
    attempt._selected = selected.scope;
    attempt.code = null;
    attempt.comparing = false;
    notifyListeners();
    return attempt._challenge;
  }

  @NonNls
  Future<bool> activate(Profile attempt) async {
    if (profile != attempt || !attempt._used.contains(attempt._challenge)) {
      return false;
    }
    final selected = _described(attempt._selected);
    if (!await _open(selected) ||
        profile != attempt ||
        !await attempt.save(
          'remember',
          selected,
          _files,
          otherSites: _otherSites,
        ) ||
        profile != attempt ||
        !checkFiles()) {
      return false;
    }
    _timeout?.cancel();
    attempt._challenge = null;
    attempt._scope = selected;
    // Pairing just asked.
    _openVaults = _openNow;
    notifyListeners();
    return true;
  }

  bool _allowsLink(KdbxEntry entry) {
    final link = pending?.link;
    return link == null ||
        (identical(link.entry, entry) && link.current && canSave(entry.file));
  }

  bool allows(Profile session, KdbxEntry entry) =>
      profile == session &&
      _allowsLink(entry) &&
      (pending?.typed?.replace ?? true) &&
      (pending?.form == null || identical(pending?._created, entry)) &&
      checkFiles() &&
      session
          .candidates(databases, code: pending?.code ?? false)
          .any((item) => identical(item, entry)) &&
      allowsSite(pending?.origin ?? origin) &&
      (identical(pending?.elsewhere, entry) ||
          matchingUrl(
                HumanAutofillMatcher(frameOrigin: pending?.origin ?? origin),
                entry,
              ) !=
              null);

  /// Asks the system before [entry] is filled for [request]. If that also saves
  /// something, it asks every time, whatever the person chose for filling.
  Future<bool> approve(
    Profile session,
    Request request,
    KdbxEntry entry,
  ) async {
    if (identical(request._created, entry)) {
      // It asked right before it saved this.
      return true;
    }
    return identical(request.remember, entry)
        ? session.presence.always(
            browserStrings.chromeRememberReason(request.origin),
          )
        : session.presence.fill(request.origin, code: request.code);
  }

  Completer<void>? _write;

  /// Whether AuthPass is saving a login or website of its own.
  bool get writing => _write != null;

  /// Whether Chrome waits for an answer, or somebody is just approving that.
  /// Another version of a vault would end it, so loading one has to wait.
  bool get isAnswering =>
      busy ||
      writing ||
      opening ||
      _pending != null ||
      (profile?.presence.checking ?? false);

  /// Completes when no such save is running any more.
  Future<void> get written => _write?.future ?? Future.value();

  /// The last attempt to save a login or website did not work.
  bool saveFailed = false;

  /// The last new login was saved, but could not be filled any more because
  /// the session had ended. Asking again fills it.
  bool savedOnly = false;

  /// A new login for a [Request.form] was saved, but the website didn't get it.
  /// Nothing can fill it there any more, so this stays until somebody could
  /// read it.
  bool get savedForForm => _savedForForm;
  bool _savedForForm = false;

  void tellSavedForForm() {
    _savedForForm = _noticeIsNew = true;
    notifyListeners();
  }

  /// What somebody still has to know about the last new passkey.
  PasskeyNotice? get passkeyNotice => _passkeyNotice;
  PasskeyNotice? _passkeyNotice;
  NewPasskeyPrompt? _noticeOf;

  /// Nobody could read it or [savedForForm] yet, so the next request must not
  /// hide them.
  bool _noticeIsNew = false;

  void tellPasskey(PasskeyNotice notice, NewPasskeyPrompt prompt) {
    _passkeyNotice = notice;
    _noticeOf = prompt;
    _noticeIsNew = true;
    notifyListeners();
  }

  /// The settings with the notice were in front. The next request replaces it.
  void noticeSeen() => _noticeIsNew = false;

  /// The website got the passkey of [prompt], maybe with a second try.
  void passkeyDelivered(NewPasskeyPrompt prompt) {
    if (_noticeOf?.isSameAccount(prompt) ?? false) {
      _passkeyNotice = null;
      _noticeOf = null;
      notifyListeners();
    }
  }

  bool canSave(KdbxFile file) => !locked && !writing && _files.canSave(file);

  /// Paired databases that can take a new login. One saved to a root that is
  /// excluded from searching could not be filled afterwards.
  List<Database> get writable => [
    for (final db in databases.entries) ...[
      if (canSave(db.value) &&
          db.value.body.rootGroup.enableSearching.get() != false) ...[
        db.key,
      ],
    ],
  ];

  /// Runs a save of our own. Until it ends the file counts as changed, which
  /// blocks every request but keeps the session. Any other change still ends
  /// the session afterwards, also if the save itself loaded a newer version of
  /// the file. A new login is saved then, but not filled without an approval.
  Future<T?> _save<T extends Object>(
    KdbxFile? file,
    Future<T?> Function(KdbxFile file) save, {
    Request? fills,
  }) async {
    if (file == null || !canSave(file) || !checkFiles()) {
      saveFailed = true;
      notifyListeners();
      return null;
    }
    final before = generation;
    final session = profile;
    // Loading another version replaces the body, our own changes do not.
    final bodies = {
      for (final file in databases.values) ...{file: file.body},
    };
    final write = _write = Completer<void>();
    saveFailed = false;
    savedOnly = false;
    notifyListeners();
    T? result;
    try {
      result = await save(file);
      // The file announces our own change asynchronously. Let that arrive
      // before other announcements count again.
      await Future<void>.delayed(Duration.zero);
    } catch (_) {
      // Reported below. Never log it: it could quote what was being saved.
      result = null;
    } finally {
      _write = null;
      saveFailed = result == null && profile == session;
      if (before == generation && checkFiles()) {
        if (bodies.entries.any((it) => !identical(it.key.body, it.value))) {
          _endSession();
        }
      }
      if (fills != null &&
          result != null &&
          before != generation &&
          profile == session) {
        if (fills.form == null) {
          savedOnly = true;
        } else {
          _savedForForm = _noticeIsNew = true;
        }
      }
      notifyListeners();
      write.complete();
      _followSoon();
    }
    return before == generation ? result : null;
  }

  /// Paired vaults that can take a new passkey.
  List<Database> get passkeyVaults => [
    for (final MapEntry(key: db, value: file) in databases.entries) ...[
      if (!writing && _files.canAddPasskey(file)) ...[db],
    ],
  ];

  /// Saving a passkey loaded another version of a vault. Nobody agreed to use
  /// that for logins, so the session ends, together with the request if that is
  /// still there.
  bool _reloaded = false;

  /// Saves a new passkey. Unlike [_save], nothing here ends the request, since
  /// the website would never get to know a passkey that is saved already.
  Future<(T?, NewPasskeyProblem?)> createPasskey<T extends Object>(
    Database db,
    NewPasskeyRequest request, {
    required String createdAt,
    required bool Function() proceed,
    required Future<T> Function(Passkey passkey) respond,
  }) async {
    final file = databases[db];
    if (file == null || !passkeyVaults.contains(db) || !checkFiles()) {
      return (null, NewPasskeyProblem.failed);
    }
    final bodies = {
      for (final file in databases.values) ...{file: file.body},
    };
    final asking = _pending;
    final write = _write = Completer<void>();
    try {
      final result = await _files.createPasskey(
        file,
        request,
        within: bodies.keys,
        createdAt: createdAt,
        proceed: proceed,
        respond: respond,
      );
      // As in [_save], let our own change arrive before others count again.
      await Future<void>.delayed(Duration.zero);
      return result;
    } catch (_) {
      // Never log it: it could quote the request.
      return (null, NewPasskeyProblem.failed);
    } finally {
      _write = null;
      _reloaded |= bodies.entries.any(
        (it) => !identical(it.key.body, it.value),
      );
      if (_reloaded && _pending != asking) {
        _reloaded = false;
        _endSession(asking: asking);
      }
      notifyListeners();
      write.complete();
    }
  }

  /// Keep Undo for the last successful link until another succeeds or we lock.
  ({WebsiteLink link, UndoWebsiteLink undo})? _linked;
  WebsiteLink? get linked => _linked?.link;

  Future<void> linkWebsite(WebsiteLink link) async {
    if (locked || !databases.containsValue(link.entry.file)) {
      return;
    }
    final undo = await _save(link.entry.file, (_) => _files.linkWebsite(link));
    if (undo != null) {
      _linked = (link: link, undo: undo);
      notifyListeners();
    }
  }

  Future<void> undoLink(WebsiteLink link) async {
    final saved = _linked;
    final session = profile;
    final file = link.entry.file;
    bool ready() =>
        !busy && !saving && pending == null && linked == link && canSave(file);
    if (saved == null ||
        session == null ||
        !ready() ||
        !await session.presence.always(
          browserStrings.browserUndoLinkReason(link.origin),
        ) ||
        !ready()) {
      return;
    }
    if (await _save(file, (_) async => await saved.undo() ? true : null) ==
        true) {
      _linked = null;
      notifyListeners();
    }
  }

  /// Adds the website after the fill. [approve] has asked for both at once.
  Future<void> rememberSite(KdbxEntry entry, String site) async {
    // Disconnecting or locking right after the fill also drops this.
    if (!locked) {
      await _save(
        entry.file,
        (_) async => await _files.addWebsite(entry, site) ? true : null,
      );
    }
  }

  /// The login that Chrome's vaults already have for [username] on the website
  /// of [request]. Another one would only be hard to tell from it.
  KdbxEntry? savedLogin(Request request, String username) => savedLogins(
    databases.values,
    origin: request.origin,
    username: username,
  ).firstOrNull;

  bool get canReceiveLogin => _files is OpenFiles && _files.samples == null;

  LoginWriter writerFor(Request request) {
    final before = generation;
    return LoginWriter(
      (_files as OpenFiles).bloc,
      within: databases.values.toSet(),
      proceed: () =>
          before == generation &&
          _pending == request &&
          !request.cancelled &&
          !request.choice.isCompleted &&
          _files.current(databases) &&
          allowsSite(request.origin),
    );
  }

  /// New entries, updates and undo all need a fresh system check. A
  /// confirmation for a fill can never authorize a write.
  Future<T?> writeLogin<T extends Object>(
    Request request,
    KdbxFile file,
    Future<T?> Function() write,
  ) async {
    final session = profile;
    final before = generation;
    bool active() =>
        session != null &&
        session == profile &&
        before == generation &&
        request.typed != null &&
        request == pending &&
        !request.cancelled &&
        !request.choice.isCompleted &&
        databases.containsValue(file) &&
        canReceiveLogin &&
        canSave(file) &&
        allowsSite(request.origin);
    if (!active() ||
        !await session!.presence.always(
          browserStrings.browserWriteReason(request.origin),
        ) ||
        !active()) {
      return null;
    }
    return _save(file, (_) => write());
  }

  /// Saves a new login, after asking the system. Returns null without asking if
  /// there is a [savedLogin], or if the website doesn't take the [password].
  Future<KdbxEntry?> createLogin(
    Request request,
    Database db, {
    required String username,
    required String password,
  }) async {
    final session = profile;
    final file = databases[db];
    // The session can end while this saves.
    final files = databases.values.toList();
    bool isNew() => savedLogins(
      files,
      origin: request.origin,
      username: username,
    ).isEmpty;
    if (_pending != request ||
        session == null ||
        request._creating != null ||
        !(request.form?.takes(password) ?? true) ||
        !isNew()) {
      return null;
    }
    // Nobody has to confirm a save that can't work. It fails below.
    if (file != null && canSave(file)) {
      final before = generation;
      final approved = await session.presence.always(
        browserStrings.chromeSaveReason(request.origin),
      );
      if (!approved ||
          request.cancelled ||
          _pending != request ||
          generation != before) {
        return null;
      }
    }
    final creating = request._creating = _save(
      file,
      (file) => _files.createLogin(
        file,
        clientVersion: session.clientVersion,
        origin: request.origin,
        username: username,
        password: password,
        isNew: isNew,
      ),
      fills: request,
    );
    final created = request._created = await creating;
    if (created == null) {
      // The person can try again.
      request._creating = null;
    }
    return created;
  }

  @NonNls
  Future<void> forget() async {
    _otherSites = true;
    _timeout?.cancel();
    _close();
    _unlock?.complete(false);
    _unlock = null;
    final attempt = profile;
    profile = null;
    attempt?.presence.revoke();
    attempt?._scope = const {};
    if (attempt != null && !attempt.confirmed) {
      attempt._confirmation.complete(null);
    }
    _pending?._cancel();
    _pending = null;
    saveFailed = false;
    savedOnly = false;
    saving = true;
    notifyListeners();
    storageError = await demoChannel.invokeMethod<bool>('forget') != true;
    saving = false;
    notifyListeners();
  }
}
