import 'dart:async';
import 'dart:convert';

import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/passkey_request.dart';
import 'package:autofill_shared/passkey_site.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'pairing.dart';
import 'presence.dart';

/// Where a person wants to take the passkey from.
enum PasskeyOwner { authPass, chrome, alwaysChrome }

/// What the window of a request shows.
enum PasskeyStage {
  /// AuthPass or another passkey. Says nothing about what the vaults hold.
  offer,

  /// A new passkey is for a whole domain, not only for this host.
  look,

  /// The matching passkeys, if any, or the vaults for a new one.
  choose,

  /// Waiting for the system, for a vault or for the end of the request.
  busy,

  /// A new passkey is on its way to the vault. Nothing stops that any more.
  saving,

  /// Why there is no new passkey.
  problem,
}

/// How a new passkey ended after its website or the person had left.
enum PasskeyNotice {
  /// The vault has it, but the website doesn't know that.
  savedOnly,
  failed,
}

/// A passkey that fits the request.
class PasskeyMatch {
  PasskeyMatch(this.entry, this.passkey, PasskeySite site)
    : title = OpenPasskeys.clean(
        OpenPasskeys.plain(entry, KdbxKeyCommon.TITLE),
      ),
      username = OpenPasskeys.clean(passkey.username) {
    final createdAt = OpenPasskeys.plain(entry, KdbxPasskey.origin);
    needsLook = !site.isOwn(createdAt);
    createdOn = site.otherHost(createdAt);
  }

  final KdbxEntry entry;
  final Passkey passkey;
  final String title;
  final String username;

  /// It belongs to a parent domain, and nobody used it on this host before.
  late final bool needsLook;

  /// The other host where it was created, if that is known.
  late final String? createdOn;

  String get label => username.isNotEmpty
      ? username
      : (title.isNotEmpty ? title : passkey.relyingParty);
}

/// A website in Chrome asks for a passkey.
///
/// Never log or throw anything that contains a request or a match.
sealed class PasskeyPrompt extends Request {
  PasskeyPrompt._(this.site, String step) : super(site.origin, step, const []);

  /// The steps of the bridge for this.
  @NonNls
  static const signIn = 'passkey-get';
  @NonNls
  static const create = 'passkey-create';
  static const steps = {signIn, create};

  /// Null if Chrome should answer the request itself, because of an option or
  /// a site id that AuthPass doesn't support. The extension checks the options
  /// too, but only what is checked here counts.
  @NonNls
  static PasskeyPrompt? parse({
    required String step,
    required String origin,
    required String options,
  }) {
    try {
      final data = jsonDecode(options);
      if (data is! Map<String, dynamic> ||
          data.keys.any((key) => key != 'publicKey' && key != 'mediation') ||
          !const [
            null,
            'optional',
            'required',
          ].contains(data['mediation'])) {
        return null;
      }
      final json = data['publicKey'];
      if (json is! Map<String, dynamic>) {
        return null;
      }
      return step == create
          ? NewPasskeyPrompt._parse(origin, json)
          : PasskeySignIn._parse(origin, json);
    } on FormatException {
      return null;
    }
  }

  /// What both kinds of requests have in common, with the passkeys the website
  /// [lists].
  @NonNls
  static bool _supported(Map<String, dynamic> json, Object? lists) {
    final challenge = json['challenge'];
    if (challenge is! String ||
        // 16 to 1024 bytes, without padding.
        challenge.length < 22 ||
        challenge.length > 1366) {
      return false;
    }
    final listed = lists ?? const <Object?>[];
    if (listed is! List ||
        // Leaving one out could turn a short list into "any passkey", or
        // create a second passkey for an account.
        listed.any((it) => it is! Map || it['type'] != 'public-key')) {
      return false;
    }
    final hints = json['hints'] ?? const <Object?>[];
    if (hints is! List ||
        const ['security-key', 'hybrid'].contains(hints.firstOrNull)) {
      return false;
    }
    final extensions = json['extensions'] ?? const <String, dynamic>{};
    return extensions is Map && !extensions.containsKey('payment');
  }

  final PasskeySite site;

  final _stage = ValueNotifier(PasskeyStage.offer);
  ValueListenable<PasskeyStage> get stage => _stage;

  /// The person refused the system's question, or it failed.
  bool get failed => _failed;
  bool _failed = false;

  @override
  String get checkReason;

  /// Runs since the system confirmed who is there, for this request only.
  Stopwatch? _verified;

  @override
  void checked() => _verified = Stopwatch()..start();

  bool get _isVerified =>
      (_verified?.elapsed ?? const Duration(days: 1)) <
      const Duration(seconds: 60);

  Completer<Object?>? _question;

  void _show(PasskeyStage stage) => _stage.value = stage;

  /// Shows [stage] and waits for the person. Null once the request is over.
  Future<Object?> _ask(PasskeyStage stage) {
    final question = _question = Completer<Object?>();
    _show(stage);
    return _orCancelled(question.future);
  }

  void _reply(Object answer) {
    if (_question case final question? when !question.isCompleted) {
      question.complete(answer);
    }
  }

  /// Answers the question of [PasskeyStage.offer]. The way to another passkey
  /// stays open in every later question.
  void useOwner(PasskeyOwner owner) {
    if (owner != PasskeyOwner.authPass || stage.value == PasskeyStage.offer) {
      _reply(owner);
    }
  }

  Future<T?> _orCancelled<T>(Future<T?> answer) =>
      Future.any([answer, whenCancelled.then((_) => null)]);

  @NonNls
  static const _refused = {'error': 'NotAllowedError'};

  @NonNls
  static Map<String, Object>? _handOver(Object? answer) => switch (answer) {
    PasskeyOwner.chrome => const {'use': 'browser'},
    PasskeyOwner.alwaysChrome => const {'use': 'browser', 'always': true},
    _ => null,
  };

  /// Leads through the request and returns the reply for the extension.
  @NonNls
  Future<Map<String, Object>> answer(Demo demo, Profile profile) async {
    bool valid() =>
        !cancelled && demo.pending == this && demo.profile == profile;
    do {
      final owner = await _ask(PasskeyStage.offer);
      if (_handOver(owner) case final reply?) {
        return reply;
      }
      if (owner == null || !valid()) {
        return _refused;
      }
      _show(PasskeyStage.busy);
      // Forget how an earlier check ended, also one for something else.
      _failed = profile.presence.failed = false;
      // The last passkey can still be on its way to a slow storage.
      if (demo.writing) {
        await Future.any([demo.written, whenCancelled]);
        if (!valid()) {
          return _refused;
        }
      }
      if (demo.locked) {
        final bool unlocked;
        if (demo.ready) {
          unlocked = await demo.unlock();
        } else {
          // Leave time to open a paired vault first.
          final request = demo.requestUnlock(origin);
          unawaited(demo.unlockFor(request));
          unlocked = await _orCancelled(request) ?? false;
        }
        if (!valid()) {
          return _refused;
        }
        // Something else can also be in the way, such as another check.
        _failed = !unlocked && profile.presence.failed;
      }
    } while (demo.locked);
    return _finish(demo, profile, valid);
  }

  /// Goes on once the vaults are unlocked for this request.
  Future<Map<String, Object>> _finish(
    Demo demo,
    Profile profile,
    bool Function() valid,
  );

  /// Whether the system confirmed who is there. If not, the request is over
  /// or the person can try again, which [failed] says.
  Future<bool> _verify(Profile profile) async {
    if (!_isVerified) {
      _failed = !await profile.presence.passkey(checkReason);
      if (_failed) {
        return false;
      }
      checked();
    }
    return true;
  }
}

/// A website asks to sign in with a passkey.
class PasskeySignIn extends PasskeyPrompt {
  PasskeySignIn._(PasskeySite site, this._request)
    : super._(site, PasskeyPrompt.signIn);

  @NonNls
  static PasskeySignIn? _parse(String origin, Map<String, dynamic> json) {
    final rpId = json['rpId'];
    if (!PasskeyPrompt._supported(json, json['allowCredentials']) ||
        rpId is! String?) {
      return null;
    }
    final site = PasskeySite.of(origin: origin, rpId: rpId);
    return site == null
        ? null
        : PasskeySignIn._(
            site,
            PasskeyRequest.parse(jsonEncode({...json, 'rpId': site.rpId})),
          );
  }

  final PasskeyRequest _request;

  List<PasskeyMatch> _matches = const [];
  List<PasskeyMatch> get matches => _matches;

  @override
  String get checkReason => browserStrings.chromePasskeyReason(site.host);

  /// Signs in with [match]. One that needs a second look has to be [seen] by
  /// a person together with both addresses.
  void pick(PasskeyMatch match, {bool seen = false}) {
    if (_matches.contains(match) && (seen || !match.needsLook)) {
      _reply(match);
    }
  }

  @override
  @NonNls
  Future<Map<String, Object>> _finish(
    Demo demo,
    Profile profile,
    bool Function() valid,
  ) async {
    while (true) {
      if (!valid() || !demo.checkFiles()) {
        return PasskeyPrompt._refused;
      }
      _matches = _find(demo);
      final only = _matches.singleOrNull;
      final Object? match;
      if (only != null &&
          !_failed &&
          !only.needsLook &&
          only.createdOn == null) {
        // Nothing to decide. The system's question still comes.
        match = only;
      } else {
        match = await _ask(PasskeyStage.choose);
        if (PasskeyPrompt._handOver(match) case final reply?) {
          return reply;
        }
      }
      if (match is! PasskeyMatch || !valid()) {
        return PasskeyPrompt._refused;
      }
      _show(PasskeyStage.busy);
      final verified = await _verify(profile);
      if (!valid()) {
        return PasskeyPrompt._refused;
      }
      if (!verified) {
        continue;
      }
      if (!demo.checkFiles() || !_isCurrent(demo, match)) {
        return PasskeyPrompt._refused;
      }
      return {
        'response': await _request.sign(match.passkey, origin: site.origin),
      };
    }
  }

  /// Only the vaults that Chrome may use and that are unlocked for it.
  List<PasskeyMatch> _find(Demo demo) {
    final found = <String, PasskeyMatch>{};
    for (final (entry, passkey) in OpenPasskeys.findIn(
      demo.databases.values,
      site.rpId,
    )) {
      if (_request.accepts(passkey)) {
        // The same vault can be open twice, for example as a copy.
        found.putIfAbsent(
          base64Encode(passkey.credentialId),
          () => PasskeyMatch(entry, passkey, site),
        );
      }
    }
    return found.values.toList();
  }

  bool _isCurrent(Demo demo, PasskeyMatch match) => _find(demo).any(
    (it) =>
        identical(it.entry, match.entry) &&
        listEquals(it.passkey.credentialId, match.passkey.credentialId),
  );
}

/// A website asks to create a passkey.
class NewPasskeyPrompt extends PasskeyPrompt {
  NewPasskeyPrompt._(PasskeySite site, this._request)
    : username = OpenPasskeys.clean(_request.username),
      super._(site, PasskeyPrompt.create);

  @NonNls
  static NewPasskeyPrompt? _parse(String origin, Map<String, dynamic> json) {
    final rp = json['rp'];
    final parameters = json['pubKeyCredParams'];
    final selection =
        json['authenticatorSelection'] ?? const <String, dynamic>{};
    final extensions = json['extensions'];
    if (!PasskeyPrompt._supported(json, json['excludeCredentials']) ||
        rp is! Map<String, dynamic> ||
        parameters is! List ||
        selection is! Map ||
        !const [
          null,
          'platform',
        ].contains(selection['authenticatorAttachment']) ||
        json['attestation'] == 'enterprise' ||
        // The website insists on something that AuthPass can't do.
        (extensions is Map &&
            (extensions['largeBlob'] == 'required' ||
                extensions['enforceCredentialProtectionPolicy'] == true))) {
      return null;
    }
    // Nothing in the list stands for the usual algorithms.
    if (parameters.isNotEmpty &&
        !parameters.any(
          (it) =>
              it is Map && it['type'] == 'public-key' && it['alg'] == _es256,
        )) {
      return null;
    }
    final rpId = rp['id'];
    if (rpId is! String?) {
      return null;
    }
    final site = PasskeySite.of(origin: origin, rpId: rpId);
    return site == null
        ? null
        : NewPasskeyPrompt._(
            site,
            NewPasskeyRequest.parse(
              jsonEncode({
                ...json,
                'rp': {'id': site.rpId},
                'pubKeyCredParams': const [
                  {'type': 'public-key', 'alg': _es256},
                ],
              }),
            ),
          );
  }

  static const _es256 = -7;

  /// A normal answer has about 2 KB, most of it the challenge.
  static const _limit = 8 * 1024;

  final NewPasskeyRequest _request;

  /// The website chose this name.
  final String username;

  List<Database> _vaults = const [];
  List<Database> get vaults => _vaults;

  /// Whether [other] is about the same account of the same website.
  bool isSameAccount(NewPasskeyPrompt other) =>
      site.rpId == other.site.rpId &&
      listEquals(_request.userHandle, other._request.userHandle);

  /// Why there is no passkey, in [PasskeyStage.problem].
  NewPasskeyProblem? get problem => _problem;
  NewPasskeyProblem? _problem;

  /// The vault has the passkey, whatever happens to the request.
  bool get saved => _saved;
  bool _saved = false;

  /// The person went on with something else while this was being saved.
  void leave() => _left = true;
  bool _left = false;

  /// It couldn't be saved, and nobody was there to read that.
  bool get failedUnseen => _failedUnseen;
  bool _failedUnseen = false;

  @override
  String get checkReason => browserStrings.chromePasskeyCreateReason(site.host);

  void save(Database vault) {
    if (_vaults.contains(vault)) {
      _reply(vault);
    }
  }

  /// Goes on after [PasskeyStage.look] and [PasskeyStage.problem].
  void confirm() {
    if (const [
      PasskeyStage.look,
      PasskeyStage.problem,
    ].contains(stage.value)) {
      _reply(true);
    }
  }

  @override
  @NonNls
  Future<Map<String, Object>> _finish(
    Demo demo,
    Profile profile,
    bool Function() valid,
  ) async {
    // Somebody else can run another host of the domain.
    if (site.rpId != site.host) {
      final answer = await _ask(PasskeyStage.look);
      if (PasskeyPrompt._handOver(answer) case final reply?) {
        return reply;
      }
      if (answer != true) {
        return PasskeyPrompt._refused;
      }
    }
    while (true) {
      if (!valid() || !demo.checkFiles()) {
        return PasskeyPrompt._refused;
      }
      _vaults = demo.passkeyVaults;
      final Object? vault;
      if (_vaults.length == 1 && !_failed) {
        vault = _vaults.single;
      } else {
        vault = await _ask(PasskeyStage.choose);
        if (PasskeyPrompt._handOver(vault) case final reply?) {
          return reply;
        }
      }
      if (vault is! Database || !valid()) {
        return PasskeyPrompt._refused;
      }
      _show(PasskeyStage.busy);
      final verified = await _verify(profile);
      if (!valid()) {
        return PasskeyPrompt._refused;
      }
      if (!verified) {
        continue;
      }
      final (response, problem) = await demo.createPasskey(
        vault,
        _request,
        createdAt: site.origin,
        // The last moment to stop. A passkey that is saved behind the back of
        // the website would be of no use.
        proceed: () {
          if (!valid()) {
            return false;
          }
          _show(PasskeyStage.saving);
          return true;
        },
        respond: (passkey) async {
          final response = await _request.respond(passkey, origin: site.origin);
          if (response.length > _limit) {
            throw const FormatException();
          }
          return response;
        },
      );
      if (response != null) {
        _saved = true;
        return {'response': response};
      }
      if (!valid()) {
        return PasskeyPrompt._refused;
      }
      if (_left) {
        _failedUnseen = true;
        return PasskeyPrompt._refused;
      }
      _problem = problem;
      final answer = await _ask(PasskeyStage.problem);
      if (PasskeyPrompt._handOver(answer) case final reply?) {
        return reply;
      }
      if (answer != true || !valid()) {
        return PasskeyPrompt._refused;
      }
      if (problem == NewPasskeyProblem.registered) {
        // Only now, as this tells the website that AuthPass knows it.
        return const {'error': 'InvalidStateError'};
      }
      if (problem != NewPasskeyProblem.failed) {
        return PasskeyPrompt._refused;
      }
    }
  }
}
