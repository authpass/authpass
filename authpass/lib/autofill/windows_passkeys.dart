import 'dart:async';
import 'dart:convert';

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('windows_passkeys');

/// Whether Windows asks AuthPass for passkeys.
enum WindowsPasskeyState {
  /// Windows doesn't know AuthPass.
  off,

  /// Windows knows it, but the user has to turn it on in the settings.
  waiting,
  on,

  /// Windows didn't tell.
  unknown,
}

/// What the window about a request shows.
enum WindowsPasskeyStage {
  /// Somebody has to open a vault first, so this must not cover the vaults.
  open,

  /// The matching passkeys, or the vaults for a new one. Both can be none.
  choose,

  /// Waiting for Windows Hello, or for the end of the request.
  busy,

  /// A new passkey is on its way to the vault. Nothing stops that any more.
  saving,

  /// Why there is no new passkey.
  problem,

  /// The vault has the new passkey, but the website didn't get it.
  savedOnly,
}

/// A website or app asks for a passkey through Windows.
class WindowsPasskeyRequest {
  WindowsPasskeyRequest._(
    this._id, {
    required this.site,
    required Uint8List clientDataHash,
    required List<Uint8List> accepted,
    required NewPasskeyRequest? newPasskey,
  }) : _clientDataHash = clientDataHash,
       _accepted = accepted,
       _newPasskey = newPasskey;

  bool _delivered = false;

  /// Throws if something is missing.
  @NonNls
  static WindowsPasskeyRequest _read(Map<Object?, Object?> args) {
    final site = args['site'] as String;
    // A program can name any site, so none may look like another one.
    if (!RegExp(r'^[a-z0-9._-]{1,253}$').hasMatch(site)) {
      throw const FormatException('Not a site');
    }
    final credentials = (args['credentials'] as List<Object?>)
        .cast<Uint8List>();
    return WindowsPasskeyRequest._(
      args['id'] as int,
      site: site,
      clientDataHash: args['clientDataHash'] as Uint8List,
      accepted: credentials,
      newPasskey: args['new'] as bool
          ? NewPasskeyRequest(
              rpId: site,
              userHandle: args['userHandle'] as Uint8List,
              username: args['username'] as String,
              algorithms: (args['algorithms'] as List<Object?>).cast<int>(),
              excluded: credentials,
            )
          : null,
    );
  }

  final int _id;

  /// A browser has checked that the website may ask for it. For any other
  /// program, nobody did.
  final String site;
  final Uint8List _clientDataHash;
  final List<Uint8List> _accepted;
  final NewPasskeyRequest? _newPasskey;

  bool get isNew => _newPasskey != null;

  /// The website chose this name.
  late final String username = OpenPasskeys.clean(_newPasskey?.username);

  WindowsPasskeyStage get stage => _stage;
  WindowsPasskeyStage _stage = WindowsPasskeyStage.busy;

  /// The passkeys to choose from.
  List<(KdbxEntry, Passkey)> get matches => _matches;
  List<(KdbxEntry, Passkey)> _matches = const [];

  /// The vaults that can take a new passkey.
  List<KdbxFile> get vaults => _vaults;
  List<KdbxFile> _vaults = const [];

  NewPasskeyProblem? get problem => _problem;
  NewPasskeyProblem? _problem;

  /// Windows Hello couldn't check who is there.
  bool get failed => _failed;
  bool _failed = false;

  /// Changes whenever there is something new to look at.
  int get step => _step;
  int _step = 0;

  /// The passkey is in a vault which isn't open yet.
  bool _wantsAnotherVault = false;

  final _cancelled = Completer<void>();

  /// The person or Windows gave up.
  bool get cancelled => _cancelled.isCompleted;

  void _cancel() {
    if (!cancelled) {
      _cancelled.complete();
    }
  }

  Completer<Object?>? _question;
  Completer<String>? _check;
}

/// Connects the passkeys of the open vaults with Windows 11.
///
/// Windows starts AuthPass if it isn't running. passkey_provider.cpp checks
/// that a request comes from Windows, and only passes an answer on if Windows
/// Hello confirmed the user for it. Only the package from the Microsoft Store
/// can do this.
///
/// Never log or throw anything that contains a request or an entry.
class WindowsPasskeys extends ChangeNotifier {
  WindowsPasskeys(this._bloc) : _open = OpenPasskeys(_bloc);

  @NonNls
  static const _channel = OptionalMethodChannel(
    'design.codeux.authpass/windows_passkeys',
  );

  /// Windows doesn't say which program or website asks, only for which site.
  @NonNls
  static const createdAt = 'windows';

  /// Several vaults can open one after the other.
  static const _settle = Duration(milliseconds: 300);

  final KdbxBloc _bloc;
  final OpenPasskeys _open;
  StreamSubscription<OpenedKdbxFiles>? _files;

  /// Whether this Windows and this build can provide passkeys at all.
  bool get isAvailable => _isAvailable;
  bool _isAvailable = false;

  WindowsPasskeyState get state => _state;
  WindowsPasskeyState _state = WindowsPasskeyState.unknown;

  WindowsPasskeyRequest? get request => _request;
  WindowsPasskeyRequest? _request;

  @NonNls
  Future<void> start() async {
    try {
      _channel.setMethodCallHandler(_handle);
      if (await _channel.invokeMethod<bool>('start') != true) {
        return;
      }
      _isAvailable = true;
      notifyListeners();
      _files = _bloc.openedFilesChanged.listen((files) {
        unawaited(_quietly('setOpen', {'open': files.length > 0}));
        final open = {
          for (final vault in files.values) ...{vault.openedFile.uuid},
        };
        // The list stays while the vaults are locked, also if only some of
        // them are open again.
        if (open.isNotEmpty) {
          // Locking closes all of them at once. One which goes alone was closed
          // or moved to another place, where it has a new id.
          _openVaults.difference(open).forEach(_lists.remove);
          unawaited(publish());
        }
        // Opening one puts it back into the list of vaults.
        open.difference(_openVaults).forEach(_hidden.remove);
        _openVaults = open;
      });
      await refresh();
    } on Exception catch (e) {
      _logger.warning('Unable to offer passkeys to Windows. ${e.runtimeType}');
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_files?.cancel());
    _request?._cancel();
    super.dispose();
  }

  /// Looks at the settings of Windows, which don't tell us about a change.
  @NonNls
  Future<void> refresh() async {
    if (!_isAvailable) {
      return;
    }
    final before = _state;
    final name = await _quietly('state');
    _state = WindowsPasskeyState.values.firstWhere(
      (state) => state.name == name,
      orElse: () => WindowsPasskeyState.unknown,
    );
    if (_state != before) {
      if (_state != WindowsPasskeyState.unknown) {
        _bloc.analytics.trackSetting(
          UsageSetting.passkeyProvider,
          _state == WindowsPasskeyState.on,
        );
      }
      notifyListeners();
      if (_state == WindowsPasskeyState.waiting ||
          _bloc.openedFiles.length > 0) {
        await publish();
      }
    }
  }

  bool get _isRegistered =>
      _state == WindowsPasskeyState.on || _state == WindowsPasskeyState.waiting;

  /// Tells Windows about AuthPass and opens its settings. Only there somebody
  /// can turn it on.
  @NonNls
  Future<bool> turnOn() async {
    if (!_isRegistered && await _quietly('turnOn') != true) {
      return false;
    }
    await refresh();
    if (_state == WindowsPasskeyState.waiting) {
      await openSettings();
    }
    return _isRegistered;
  }

  /// Also removes the list of passkeys from Windows.
  @NonNls
  Future<bool> turnOff() async {
    final done = await _quietly('turnOff') == true;
    _published = null;
    _lists.clear();
    await refresh();
    return done;
  }

  @NonNls
  Future<bool> openSettings() async => await _quietly('openSettings') == true;

  @NonNls
  Future<Object?> _quietly(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on PlatformException {
      return null;
    }
  }

  /// Null if nobody knows what Windows has.
  List<Map<String, Object>>? _published;
  Future<void> _publishing = Future.value();

  /// What Windows got from each vault since AuthPass started.
  final _lists = <String, List<Map<String, Object>>>{};

  /// The ids of the vaults which were removed from the list of vaults and not
  /// opened since. One can still be open, and its passkeys would stay in the
  /// list of Windows after a lock.
  final _hidden = <String>{};

  /// The ids of the vaults which were open after the last change.
  Set<String> _openVaults = const {};

  /// Gives Windows the list it shows when a website asks, from the open vaults
  /// that may be used for AutoFill. Those which are locked stay in it as they
  /// were.
  ///
  /// [closed] is the id of a vault which goes, and [hidden] of one which was
  /// removed from the list of vaults. [everythingClosed] also drops those which
  /// are locked.
  @NonNls
  Future<void> publish({
    String? closed,
    String? hidden,
    bool everythingClosed = false,
  }) => _publishing = _publishing.then((_) async {
    try {
      if (hidden != null) {
        _hidden.add(hidden);
      }
      _lists
        ..remove(hidden)
        ..remove(closed);
      // A list from before the start goes away as a whole, because nobody knows
      // from which vaults it is.
      await _publish(keepLocked: !everythingClosed);
    } catch (e) {
      // Without details, which can have an entry.
      _logger.warning('Unable to give Windows the list. ${e.runtimeType}');
    }
  });

  @NonNls
  Future<void> _publish({required bool keepLocked}) async {
    if (!_isAvailable || _state == WindowsPasskeyState.off) {
      return;
    }
    // Only while Windows uses it.
    if (!keepLocked || _state != WindowsPasskeyState.on) {
      _lists.clear();
    }
    for (final vault in _bloc.openedFiles.values) {
      _lists.remove(vault.openedFile.uuid);
    }
    if (_state == WindowsPasskeyState.on) {
      for (final file in AndroidAutofillRequest.eligibleVaults(_bloc)) {
        if (_hidden.contains(_open.id(file))) {
          continue;
        }
        _lists[_open.id(file)] = [
          for (final (entry, passkey) in OpenPasskeys.accounts(file)) ...[
            {
              'site': passkey.relyingParty,
              'username': nameOf(entry, passkey.relyingParty),
              'credentialId': passkey.credentialId,
              'userHandle': passkey.userHandle,
            },
          ],
        ];
      }
    }
    // The same vault can be open twice, for example as a copy.
    final seen = <String>{};
    final passkeys = [
      for (final passkey in _lists.values.expand((list) => list)) ...[
        if (seen.add(base64Encode(passkey['credentialId']! as Uint8List))) ...[
          passkey,
        ],
      ],
    ];
    if (const DeepCollectionEquality().equals(passkeys, _published)) {
      return;
    }
    // It replaces the list in two steps, and the second can fail.
    _published = null;
    if (await _quietly('publish', {'passkeys': passkeys}) == true) {
      _published = passkeys;
    }
  }

  /// How to call the passkey of [entry], both here and in Windows. Never what
  /// somebody protected in the vault, but always something.
  // AutoFill rule: protected-names (docs/autofill/rules.md)
  static String nameOf(KdbxEntry entry, String site) =>
      [
            entry.getString(KdbxPasskey.legacyUsername) ??
                entry.getString(KdbxPasskey.username),
            entry.getString(KdbxKeyCommon.USER_NAME),
            entry.getString(KdbxKeyCommon.TITLE),
          ]
          .whereType<PlainValue>()
          .map((value) => OpenPasskeys.clean(value.getText()))
          .firstWhere((name) => name.isNotEmpty, orElse: () => site);

  @NonNls
  Future<void> _handle(MethodCall call) async {
    switch ((call.method, call.arguments)) {
      case ('request', final Map<Object?, Object?> args):
        // Lasts until the person has answered.
        unawaited(_start(args));
      case ('checked', {'id': final int id, 'outcome': final String outcome}):
        if (_request case final request? when request._id == id) {
          request._check?.complete(outcome);
          request._check = null;
        }
      case ('cancelled', final int id):
        if (_request case final request? when request._id == id) {
          request._cancel();
        }
    }
  }

  @NonNls
  Future<void> _start(Map<Object?, Object?> args) async {
    final WindowsPasskeyRequest request;
    try {
      request = WindowsPasskeyRequest._read(args);
    } catch (_) {
      await _quietly('refuse', {'id': args['id'], 'reason': 'failed'});
      return;
    }
    // Windows only sends one at a time. What is left is a passkey which is
    // still being saved, or a message about it.
    _request?._cancel();
    choose(true);
    _request = request;
    unawaited(_quietly('show'));
    var outcome = IntegrationResult.failed;
    try {
      final reason = await (request.isNew ? _create(request) : _sign(request));
      outcome = switch (reason) {
        null when request._delivered => IntegrationResult.submitted,
        null when request.isNew => IntegrationResult.savedOnly,
        'cancelled' => IntegrationResult.cancelled,
        'notFound' => IntegrationResult.unavailable,
        _ => IntegrationResult.failed,
      };
      if (reason != null) {
        await _quietly('refuse', {'id': request._id, 'reason': reason});
      }
    } on PasskeyNotSupportedException {
      // The site accepts none of the keys AuthPass creates.
      await _quietly('refuse', {'id': request._id, 'reason': 'notSupported'});
    } catch (e) {
      // Never forward an entry-bearing exception.
      _logger.warning('Unable to answer Windows. ${e.runtimeType}');
      await _quietly('refuse', {'id': request._id, 'reason': 'failed'});
    } finally {
      _bloc.analytics.trackIntegration(
        request.isNew
            ? IntegrationAction.passkeyCreate
            : IntegrationAction.passkeySign,
        outcome,
      );
      if (_request == request) {
        _request = null;
        notifyListeners();
      }
    }
  }

  /// Chooses [answer]: a passkey or a vault which the window shows, or true to
  /// go on after a problem.
  void choose(Object answer) {
    if (_request?._question case final question? when !question.isCompleted) {
      question.complete(answer);
    }
  }

  void cancel() => _request?._cancel();

  void _show(WindowsPasskeyRequest request, WindowsPasskeyStage stage) {
    request
      .._stage = stage
      .._step += 1;
    if (_request == request) {
      notifyListeners();
    }
  }

  Future<T?> _orCancelled<T>(
    WindowsPasskeyRequest request,
    Future<T?> answer,
  ) => Future.any([answer, request._cancelled.future.then((_) => null)]);

  /// Shows [stage] and waits for the person. Null once the request is over.
  Future<Object?> _ask(
    WindowsPasskeyRequest request,
    WindowsPasskeyStage stage,
  ) {
    final question = request._question = Completer<Object?>();
    _show(request, stage);
    return _orCancelled(request, question.future);
  }

  /// Goes back to AuthPass, to open the vault with the passkey.
  void openAnotherVault() {
    _request?._wantsAnotherVault = true;
    choose(false);
  }

  /// Waits until a vault is open. False once the request is over.
  @NonNls
  Future<bool> _waitForVault(WindowsPasskeyRequest request) async {
    while (_bloc.openedFiles.length == 0 || request._wantsAnotherVault) {
      request._wantsAnotherVault = false;
      _show(request, WindowsPasskeyStage.open);
      var known = {
        for (final file in _bloc.openedFiles.entries) ...[
          file.key,
        ],
      };
      await _orCancelled(
        request,
        _bloc.openedFilesChanged.firstWhere((files) {
          final now = {
            for (final file in files.entries) ...[
              file.key,
            ],
          };
          final opened = !known.containsAll(now);
          known = now;
          return opened;
        }),
      );
      await _orCancelled(request, Future<Object?>.delayed(_settle));
      if (request.cancelled) {
        return false;
      }
    }
    return !request.cancelled;
  }

  /// Like [_ask] for [WindowsPasskeyStage.choose], but answers with false when
  /// the vaults changed, as somebody can open or lock one meanwhile.
  Future<Object?> _askOrChange(WindowsPasskeyRequest request) async {
    final changed = Completer<Object?>();
    // The first one is what is open already.
    final subscription = _bloc.openedFilesChanged
        .skip(1)
        .listen((_) => changed.isCompleted ? null : changed.complete(false));
    try {
      return await Future.any([
        _ask(request, WindowsPasskeyStage.choose),
        changed.future,
      ]);
    } finally {
      await subscription.cancel();
    }
  }

  /// Windows Hello names the account and [hint].
  @NonNls
  Future<bool> _verify(
    WindowsPasskeyRequest request, {
    required String username,
    required String hint,
  }) async {
    _show(request, WindowsPasskeyStage.busy);
    final check = request._check = Completer<String>();
    final asked = await _quietly('verify', {
      'id': request._id,
      'username': username,
      'hint': hint,
    });
    final outcome = asked == true
        ? await _orCancelled(request, check.future)
        : 'failed';
    if (outcome == 'cancelled') {
      request._cancel();
    }
    request._failed = outcome != 'verified';
    return !request._failed;
  }

  AppLocalizations get _loc => lookupAppLocalizations(
    basicLocaleListResolution(
      [
        ?_bloc.appDataBloc.store.cachedValue?.locale,
        ...WidgetsBinding.instance.platformDispatcher.locales,
      ],
      AppLocalizations.supportedLocales,
    ),
  );

  List<(KdbxEntry, Passkey)> _find(WindowsPasskeyRequest request) {
    final found = <String, (KdbxEntry, Passkey)>{};
    for (final (entry, passkey) in _open.find(request.site)) {
      if (passkey.matches(request.site, allowed: request._accepted)) {
        // The same vault can be open twice, for example as a copy.
        found.putIfAbsent(
          base64Encode(passkey.credentialId),
          () => (entry, passkey),
        );
      }
    }
    return found.values.toList();
  }

  /// Returns why there is no answer.
  @NonNls
  Future<String?> _sign(WindowsPasskeyRequest request) async {
    while (await _waitForVault(request)) {
      final matches = request._matches = _find(request);
      final Object? chosen;
      if (matches.length == 1 && !request._failed) {
        // Windows showed the website already, and Windows Hello comes next.
        chosen = matches.single;
      } else {
        chosen = await _askOrChange(request);
      }
      if (request.cancelled) {
        break;
      }
      if (chosen is! (KdbxEntry, Passkey)) {
        continue;
      }
      final (entry, passkey) = chosen;
      if (!await _verify(
        request,
        username: nameOf(entry, request.site),
        hint: _loc.windowsPasskeySignIn(request.site),
      )) {
        continue;
      }
      if (!_find(request).any(
        (it) =>
            identical(it.$1, entry) &&
            listEquals(it.$2.credentialId, passkey.credentialId),
      )) {
        // Gone while Windows Hello was asking.
        continue;
      }
      final assertion = await passkey.authenticate(
        rpId: request.site,
        clientDataHash: request._clientDataHash,
        userVerified: true,
      );
      if (request.cancelled) {
        break;
      }
      request._delivered =
          await _quietly('finish', {
            'id': request._id,
            'authenticatorData': assertion.authenticatorData,
            'signature': assertion.signature,
            'credentialId': passkey.credentialId,
            'userHandle': passkey.userHandle,
            'username': nameOf(entry, request.site),
          }) ==
          true;
      return null;
    }
    return request._matches.isEmpty && _bloc.openedFiles.length > 0
        ? 'notFound'
        : 'cancelled';
  }

  /// Returns why there is no answer.
  @NonNls
  Future<String?> _create(WindowsPasskeyRequest request) async {
    while (await _waitForVault(request)) {
      request._vaults = _open.vaults().toList();
      final vault = await _askOrChange(request);
      if (request.cancelled) {
        break;
      }
      if (vault is! KdbxFile) {
        continue;
      }
      if (!await _verify(
        request,
        username: request.username,
        hint: _loc.windowsPasskeyCreate(request.site),
      )) {
        continue;
      }
      if (!_open.vaults().any((it) => identical(it, vault))) {
        continue;
      }
      final (answer, problem) = await _open.create(
        request._newPasskey!,
        vault: _open.id(vault),
        createdAt: createdAt,
        // The last moment to stop.
        proceed: () {
          if (request.cancelled) {
            return false;
          }
          _show(request, WindowsPasskeyStage.saving);
          return true;
        },
        respond: (passkey) async => {
          'id': request._id,
          'authenticatorData': (await passkey.register(
            userVerified: true,
          )).authenticatorData,
        },
      );
      if (answer != null) {
        request._delivered = await _quietly('finish', answer) == true;
        if (!request._delivered && _request == request) {
          // Windows stopped waiting. The site can ask again, and gets this one.
          await _tell(request, WindowsPasskeyStage.savedOnly);
        }
        return null;
      }
      if (request.cancelled) {
        break;
      }
      request._problem = problem;
      if (await _ask(request, WindowsPasskeyStage.problem) != true) {
        break;
      }
      switch (problem) {
        case NewPasskeyProblem.registered:
          // Only now, as this tells the website that AuthPass knows it.
          return 'registered';
        case NewPasskeyProblem.exists:
          return 'cancelled';
        case NewPasskeyProblem.failed:
        case null:
          continue;
      }
    }
    return 'cancelled';
  }

  /// Waits until the person has read [stage], which nobody else ends.
  Future<void> _tell(
    WindowsPasskeyRequest request,
    WindowsPasskeyStage stage,
  ) async {
    final question = request._question = Completer<Object?>();
    _show(request, stage);
    await question.future;
  }
}
