import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart';
import 'package:uuid/uuid.dart';

const demoChannel = MethodChannel('authpass/chrome-demo');

enum Database {
  personal('Personal'),
  work('Work');

  const Database(this.label);
  final String label;
}

// Each instance belongs to one app-initiated attempt. A later pairing gets
// fresh keys and a new instance, even when it chooses the same databases.
class Profile {
  Profile(this.run, this.origin);

  final String run;
  final String origin;
  final _used = <String>{};
  final confirmation = Completer<Set<Database>?>();
  String? app;
  String? code;
  bool comparing = false;
  String? _challenge;
  bool get awaitingStorage => _challenge != null;
  Set<Database> _selected = const {};
  Set<Database> _scope = const {};
  Set<Database> get scope => _scope;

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
  Future<String?> authorize(String body, String signature) async {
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
        data['app'] != app ||
        data['origin'] != origin) {
      return null;
    }
    final step = data['step'];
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
    } else if (!const ['username', 'password', 'both'].contains(step)) {
      return null;
    }
    _used.add(nonce);
    return step as String;
  }

  Future<String?> seal(String body, Map<String, Object> reply) =>
      demoChannel.invokeMethod<String>('seal', {
        'app': app,
        'body': body,
        'reply': jsonEncode(reply),
      });

  List<KdbxEntry> candidates(Map<Database, KdbxFile> databases) => scope
      .expand((database) => databases[database]!.body.rootGroup.entries)
      .toList(growable: false);
}

class Request {
  Request(this.origin, this.step, this.entries);

  final String origin;
  final String step;
  final List<KdbxEntry> entries;
  final choice = Completer<KdbxEntry?>();

  void choose(KdbxEntry? entry) {
    if (!choice.isCompleted) {
      choice.complete(entry);
    }
  }
}

class Demo extends ChangeNotifier {
  Demo(this.run, this.origin, Map<Database, KdbxFile> files)
    : databases = Map.unmodifiable(files);

  final String run;
  final String origin;
  final Map<Database, KdbxFile> databases;
  Profile? profile;
  Timer? _timeout;
  Request? _pending;
  bool busy = false;

  Request? get pending => _pending;
  set pending(Request? value) {
    _pending = value;
    notifyListeners();
  }

  void start() {
    if (profile != null) {
      return;
    }
    profile = Profile(run, origin);
    _timeout = Timer(const Duration(seconds: 90), forget);
    notifyListeners();
  }

  Future<String?> confirm(Profile attempt) async {
    if (profile != attempt || attempt.code == null || attempt.comparing) {
      return null;
    }
    attempt.comparing = true;
    notifyListeners();
    final selected = await attempt.confirmation.future;
    if (profile != attempt || selected == null || selected.isEmpty) {
      return null;
    }
    // Keep the original deadline and no access until Chrome has decrypted
    // this challenge, stored its keys and signed the completion request.
    attempt._challenge = const Uuid().v4();
    attempt._selected = Set.unmodifiable(selected);
    attempt.code = null;
    attempt.comparing = false;
    notifyListeners();
    return attempt._challenge;
  }

  bool activate(Profile attempt) {
    if (profile != attempt || !attempt._used.contains(attempt._challenge)) {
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
      session.candidates(databases).any((item) => identical(item, entry));

  void forget() {
    _timeout?.cancel();
    final attempt = profile;
    profile = null;
    attempt?._scope = const {};
    if (attempt != null && !attempt.confirmation.isCompleted) {
      attempt.confirmation.complete(null);
    }
    _pending?.choose(null);
    _pending = null;
    unawaited(demoChannel.invokeMethod<void>('forget'));
    notifyListeners();
  }
}
