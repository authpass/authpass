import 'dart:async';
import 'dart:convert';

import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:uuid/uuid.dart';

import 'database.dart';
import 'presence.dart';
import 'sample_files.dart';

export 'database.dart' show Database;

// Each instance belongs to one app-initiated attempt. A later pairing gets
// fresh keys and a new instance, even when it chooses the same databases.
class Profile {
  Profile(this.run, this.origin, bool configured, {Frequency? restored})
    : presence = MacPresence(configured, restored: restored);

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

  @NonNls
  Future<String?> offer(Map<String, dynamic> data) async {
    if (app != null ||
        data.length != 3 ||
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
        data.length != 5 ||
        data['run'] != run ||
        data['app'] != app) {
      return null;
    }
    final step = data['step'];
    final site = data['origin'];
    // Control traffic always uses the pairing origin. Only a scoped,
    // signed fill can name a different destination.
    if (site is! String ||
        (site != origin &&
            (scope.isEmpty ||
                !const ['both', 'username', 'password'].contains(step)))) {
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
    } else if (!const [
      'username',
      'password',
      'both',
      'status',
    ].contains(step)) {
      return null;
    }
    // A verified request denied by the current site preference must not
    // become usable if the person later enables other sites.
    _used.add(nonce);
    if (site != origin && allowSite?.call(site) != true) {
      return null;
    }
    return step as String;
  }

  @NonNls
  Future<String?> seal(String body, Map<String, Object> reply) =>
      demoChannel.invokeMethod<String>('seal', {
        'app': app,
        'body': body,
        'reply': jsonEncode(reply),
      });

  List<KdbxEntry> candidates(Map<Database, KdbxFile> databases) => [
    for (final db in scope) ...[
      if (databases[db] case final file?) ...[
        ...searchableEntries(file.body.rootGroup),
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
        'configured': presence.configured.toString(),
        'otherSites': otherSites.toString(),
      }) ==
      true;
}

class Request {
  Request(this.origin, this.step, this.entries, {this.labels = const {}});

  final String origin;
  final String step;
  final List<KdbxEntry> entries;
  final Map<KdbxFile, String> labels;
  final choice = Completer<KdbxEntry?>();
  bool _cancelled = false;
  bool get cancelled => _cancelled;

  void choose(KdbxEntry entry) {
    if (!choice.isCompleted) {
      choice.complete(entry);
    }
  }

  void _cancel() {
    _cancelled = true;
    if (!choice.isCompleted) {
      choice.complete(null);
    }
  }
}

class Demo extends ChangeNotifier {
  Demo(this.run, this.origin, this._files, {required this.configured});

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
  String label(Database db) => _files.resolve(db.name).label;
  final _watchers = <StreamSubscription<dynamic>>[];
  Map<Database, KdbxFile> _databases = const {};
  Map<Database, KdbxFile> get databases => _databases;
  Timer? _monitor;
  bool opening = false;
  bool fileError = false;
  final bool configured;
  Profile? profile;
  Timer? _timeout;
  Request? _pending;
  bool busy = false;

  void releaseSession() {
    busy = false;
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
      final scope = saved['scope']!.split(',').map(_files.resolve).toSet();
      final frequency = Frequency.values.byName(saved['frequency']!);
      // Grants written before the site preference existed carry five
      // entries and keep the current default. Newer grants add a sixth.
      final otherSites = switch (saved['otherSites']) {
        null => true,
        'true' => true,
        'false' => false,
        _ => throw const FormatException(),
      };
      if ((saved.length != 5 && saved.length != 6) ||
          (saved.length == 6) != saved.containsKey('otherSites') ||
          saved['files'] != _files.identity(scope) ||
          saved['app']!.isEmpty ||
          saved['configured'] != 'true') {
        throw const FormatException();
      }
      _otherSites = otherSites;
      profile = Profile(run, origin, configured, restored: frequency)
        ..app = saved['app']
        .._scope = Set.unmodifiable(scope);
    } on Object {
      storageError = true;
    }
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
        (_) => checkFiles(),
      );
      void invalidate() {
        if (before == generation) {
          lock();
        }
      }

      for (final file in databases.values) {
        _watchers.add(
          file.dirtyObjectsChanged.listen(
            (_) => invalidate(),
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

  void filesChanged({bool onlyAdded = false}) {
    if (profile != null && (profile!.scope.isEmpty || opening)) {
      lock();
      return;
    }
    if (!locked && !checkFiles()) {
      return;
    }
    // Reopening a missing vault can satisfy a waiting request. Once
    // approval starts, any change must invalidate it.
    if (locked &&
        ((requestedUnlock && !onlyAdded) ||
            (profile?.presence.checking ?? false))) {
      lock();
      return;
    }
    notifyListeners();
  }

  bool checkFiles() {
    if (locked) {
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
    opening = false;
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
    current.presence.lock();
    _pending?._cancel();
    _unlock?.complete(false);
    _unlock = null;
    notifyListeners();
  }

  String? unlockSite;

  Future<bool> requestUnlock([String? site]) {
    unlockSite = site ?? origin;
    final request = _unlock = Completer<bool>();
    notifyListeners();
    return request.future;
  }

  Future<bool> unlock() async {
    final current = profile;
    final before = generation;
    if (current == null ||
        current.scope.isEmpty ||
        !locked ||
        opening ||
        storageError ||
        !configured) {
      return false;
    }
    if (!await current.presence.unlock() ||
        profile != current ||
        generation != before) {
      return false;
    }
    if (!await _open(current.scope) || generation != before) {
      // Unlike a cancelled presence prompt, retrying cannot fix a broken
      // bundle. Release Chrome's waiting request and clear the approval.
      if (generation == before && fileError) {
        lock();
      }
      return false;
    }
    _unlock?.complete(true);
    _unlock = null;
    notifyListeners();
    return true;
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
        if (!await current.save(
              'update',
              current.scope,
              _files,
              otherSites: _otherSites,
            ) &&
            current == profile) {
          storageError = true;
          lock();
        }
      }
    } finally {
      saving = false;
      notifyListeners();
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
    saving = true;
    notifyListeners();
    try {
      if (!await current.save(
            'update',
            current.scope,
            _files,
            otherSites: _otherSites,
          ) &&
          current == profile) {
        storageError = true;
        lock();
      }
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  Request? get pending => _pending;
  set pending(Request? value) {
    _pending = value;
    notifyListeners();
  }

  void cancel(Request request) {
    if (_pending == request) {
      request._cancel();
      profile?.presence.cancel();
    }
  }

  void start() {
    if (profile != null || saving || storageError || !configured) {
      return;
    }
    profile = Profile(run, origin, configured);
    _timeout = Timer(const Duration(seconds: 90), forget);
    notifyListeners();
  }

  @NonNls
  Future<String?> confirm(Profile attempt) async {
    if (profile != attempt || attempt.code == null || attempt.comparing) {
      return null;
    }
    attempt.comparing = true;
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
    // Keep the original deadline and no access until Chrome has decrypted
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
    if (!await _open(attempt._selected) ||
        profile != attempt ||
        !await attempt.save(
          'remember',
          attempt._selected,
          _files,
          otherSites: _otherSites,
        ) ||
        profile != attempt ||
        !checkFiles()) {
      return false;
    }
    _timeout?.cancel();
    attempt._challenge = null;
    attempt._scope = attempt._selected;
    notifyListeners();
    return true;
  }

  bool allows(Profile session, KdbxEntry entry) =>
      profile == session &&
      checkFiles() &&
      session.candidates(databases).any((item) => identical(item, entry)) &&
      allowsSite(pending?.origin ?? origin) &&
      matchingUrl(
            HumanAutofillMatcher(frameOrigin: pending?.origin ?? origin),
            entry,
          ) !=
          null;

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
    saving = true;
    notifyListeners();
    storageError = await demoChannel.invokeMethod<bool>('forget') != true;
    saving = false;
    notifyListeners();
  }
}
