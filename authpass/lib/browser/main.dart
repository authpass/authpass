import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass_totp/fillable_code.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:simple_json_persistence/simple_json_persistence.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:uuid/uuid.dart';

import 'desktop_browser.dart';
import 'frame.dart';
import 'group.dart';
import 'linux/main.dart' as linux;
import 'new_login.dart';
import 'open_files.dart';
import 'pairing.dart';
import 'panel.dart';
import 'passkeys.dart';
import 'presence.dart';
import 'request_screen.dart';
import 'sample_files.dart';
import 'settings.dart';
import 'smoke.dart';
import 'typed_login.dart';
import 'windows/main.dart' as windows;

part 'desktop.dart';

bool get _headed =>
    !smoke || Platform.environment['DEMO_HEADED'] == '1'; // NON-NLS

// Check the signed Mac launcher on the same connection, before and after the
// first frame.
Future<Stream<DemoConnection>> _bindMac(Demo demo) async {
  final server = await bindGroupSocket();
  return server.map(
    (socket) => DemoConnection(
      socket,
      () => acceptLauncher(
        socket,
        firefox: demo.browser == DesktopBrowser.firefox,
      ),
      () => trustedPeer(socket),
      (bytes) async {
        socket.add(bytes);
        await socket.flush();
      },
      socket.destroy,
    ),
  );
}

class DemoConnection {
  DemoConnection(this.input, this.accept, this.trusted, this.send, this.close);
  final Stream<List<int>> input;
  final Future<bool> Function() accept;
  final bool Function() trusted;
  final Future<void> Function(List<int>) send;
  final void Function() close;
}

Future<void> _serve(
  Future<Stream<DemoConnection>> Function(Demo) bind, {
  required OpenFiles files,
  required PreviewVisibility visible,
  required SimpleJsonPersistenceWithDefault<AppData> preferences,
  required void Function(Demo, Widget) attach,
  Future<void> Function()? closeSample,
  Future<void> Function()? reopenSample,
}) async {
  const origin = 'https://login.example.com:8443'; // NON-NLS
  // Minted here, not supplied by the launcher. Old signed requests remain
  // unusable even if a later run reuses the same HTTPS port.
  final run = const Uuid().v4();
  final demo = Demo(
    run,
    origin,
    files,
    configured:
        await demoChannel.invokeMethod<bool>('configured') == true, // NON-NLS
    // On a Mac, the system asks AuthPass itself.
    passkeys: Platform.isWindows || Platform.isLinux,
    // Only there AuthPass also locks by itself. The smoke test checks the
    // separate lock, which all other systems have.
    followsApp: Platform.isMacOS && !smoke,
  );
  if (smoke && !Platform.isMacOS && DesktopBrowser.firefox.available) {
    demo.browser = DesktopBrowser.firefox;
  }
  final Stream<DemoConnection> server;
  try {
    server = await bind(demo);
  } on Object {
    return;
  }
  // On a Mac, the page in Chrome can also start AuthPass with a link.
  Future<void> showLink() async {
    if (await demoChannel.invokeMethod<bool>(nonNls('takeLink')) ?? false) {
      _showPairing(demo, visible);
    }
  }

  demoChannel.setMethodCallHandler((call) async {
    if (call.method == nonNls('lock')) {
      if (!demo.followsApp) {
        demo.lock();
      }
    } else if (call.method == nonNls('link')) {
      await showLink();
    }
  });
  if (smoke && Platform.environment[nonNls('DEMO_RESET')] == nonNls('1')) {
    await demo.forget();
  } else {
    await demo.restore();
  }
  final panel = ChromePanel(
    demo,
    visible,
    files: files,
    appData: preferences.cachedValue,
    appDataChanged: preferences.onValueChanged,
  );
  attach(demo, panel);
  if (Platform.isMacOS) {
    await showLink();
  }

  if (smoke) {
    unawaited(
      startDriver(
        demo,
        showSettings: () => visible.value = true,
        // On a Mac, AuthPass hides after each request, and draws nothing then.
        comeBack: Platform.isMacOS && _headed
            ? () =>
                  demoChannel.invokeMethod<void>('activate') // NON-NLS
            : null,
        closeSample: closeSample,
        reopenSample: reopenSample,
      ),
    );
    stdout.writeln('ready'); // NON-NLS
  }
  try {
    await for (final socket in server) {
      unawaited(
        handle(
          socket,
          demo,
          visible,
          analytics: smoke || demo.browser == DesktopBrowser.firefox
              ? null
              : files.bloc.analytics,
        ),
      );
    }
  } finally {
    demo.lock();
  }
}

bool _showPairing(Demo demo, PreviewVisibility visible) {
  if (!demo.askForPairing()) {
    return false;
  }
  visible.value = true;
  return true;
}

/// Whether the extension gets nothing from the vaults, so that it doesn't
/// matter if they are still open.
@NonNls
bool _isRefusal(Map<String, Object> reply) =>
    reply.containsKey('use') || reply.containsKey('error');

@NonNls
Future<void> handle(
  DemoConnection socket,
  Demo demo,
  PreviewVisibility visible, {
  Analytics? analytics,
}) async {
  IntegrationAction? action;
  String? clientVersion;
  var outcome = IntegrationResult.failed;
  final profile = demo.profile;
  final generation = demo.generation;
  var reserved = false;
  var pairing = false;
  var paired = false;
  var delivered = false;
  var waiting = false;
  var asked = false;
  Request? active;
  KdbxEntry? remember;
  StreamSubscription<List<int>>? subscription;
  final input = Completer<List<int>?>();
  var closed = false;
  // A passkey is being created, and what ends waiting for it.
  Future<Map<String, Object>>? creating;
  final late = Completer<Map<String, Object>>();
  void giveUp() {
    if (!late.isCompleted) {
      late.complete(const {'error': 'NotAllowedError'});
    }
  }

  void withdraw() {
    closed = true;
    // Saving goes on, but must not keep AuthPass busy.
    giveUp();
    if (!input.isCompleted) {
      input.complete(null);
    }
    if (active case final request?) {
      demo.cancel(request);
    }
    if (waiting && demo.requestedUnlock) {
      demo.lock();
    }
    if (pairing && !delivered && demo.profile == profile) {
      unawaited(demo.forget());
    }
  }

  try {
    if (!await socket.accept()) {
      return;
    }
    final frame = Frame();
    subscription = socket.input.listen(
      (chunk) {
        if (input.isCompleted) {
          withdraw();
          return;
        }
        try {
          final bytes = frame.add(chunk);
          if (bytes != null) {
            input.complete(bytes);
          }
        } on FormatException {
          withdraw();
        }
      },
      onDone: withdraw,
      onError: (Object _) => withdraw(),
      cancelOnError: true,
    );
    final raw = await input.future.timeout(const Duration(seconds: 5));
    if (raw == null || closed || !socket.trusted()) {
      return;
    }
    final data = jsonDecode(utf8.decode(raw.sublist(4)));
    if (data is! Map<String, dynamic>) {
      return;
    }
    // Public freshness value only. Never return pairing state, lock state
    // or profile keys to an unsigned probe, or reserve the chooser for it.
    if (data.length == 1 && data['discover'] == true) {
      await socket.send(Frame.encode({'run': demo.run}));
      return;
    }
    // Before pairing, Chrome asks for our commitment. An answer without one
    // means that AuthPass isn't waiting, no answer that it is too old. Unlike
    // the question above, this tells anyone whether AuthPass is waiting.
    if (data.length == 2 && data['discover'] == true && data['pairing'] == 2) {
      // A connection from before a cancelled attempt must not replace the key
      // of the current one.
      final commitment = demo.profile == profile
          ? await profile?.commit()
          : null;
      if (!closed) {
        await socket.send(
          Frame.encode({
            'run': demo.run,
            if (commitment != null && demo.profile == profile) ...{
              'commitment': commitment,
            },
          }),
        );
      }
      return;
    }
    // The page in Chrome leads to the one where pairing starts. This shows
    // nothing else, changes nothing and tells nothing about the pairing.
    if (data.length == 1 && data['open'] == 'pairing') {
      if (_showPairing(demo, visible)) {
        if (_headed) {
          await demoChannel.invokeMethod<void>('activate');
        }
        await socket.send(Frame.encode({'run': demo.run}));
      }
      return;
    }
    // Remembering a website can still be saving after the last fill.
    if (!demo.locked && !demo.writing && !demo.checkFiles()) {
      return;
    }
    if (profile == null ||
        demo.profile != profile ||
        generation != demo.generation ||
        demo.storageError ||
        demo.saving ||
        demo.busy) {
      return;
    }
    // Reserve the single session before any asynchronous key operation.
    reserved = demo.busy = true;
    if (profile.app == null) {
      final app = await profile.offer(data);
      if (app != null && !closed && demo.profile == profile) {
        await socket.send(Frame.encode({'app': app}));
      }
      return;
    }
    final body = data['body'];
    final signature = data['signature'];
    if (data.length != 2 || body is! String || signature is! String) {
      return;
    }
    // Simulated approvals can exercise only a second port on the fixture.
    bool allowSite(String site) =>
        (!smoke || site == 'https://login.example.com:8444') &&
        demo.allowsSite(site);
    final step = await profile.authorize(
      body,
      signature,
      allowSite: allowSite,
    );
    if (step == null ||
        (step != 'status' && (profile.presence.checking || demo.opening)) ||
        closed ||
        demo.profile != profile ||
        generation != demo.generation) {
      return;
    }
    // Only count authorized requests, never bridge probes or status polls.
    clientVersion = profile.clientVersion;
    action = switch (step) {
      PasskeyPrompt.signIn => IntegrationAction.chromePasskeySign,
      PasskeyPrompt.create => IntegrationAction.chromePasskeyCreate,
      'code' => IntegrationAction.chromeCode,
      SaveChannel.step => IntegrationAction.chromeSave,
      'username' ||
      'password' ||
      'both' ||
      NewLoginForm.step => IntegrationAction.chromeFill,
      _ => null,
    };
    // A passkey has a window for that, see [PasskeyPrompt.answer].
    if (step != 'status' &&
        !PasskeyPrompt.steps.contains(step) &&
        demo.writing) {
      await Future.any([demo.written, late.future]);
      if (closed || demo.profile != profile || generation != demo.generation) {
        return;
      }
    }
    final Map<String, Object> reply;
    if (step == 'pair') {
      pairing = true;
      if (_headed) {
        // Somebody just clicked in Chrome. That is where to return to.
        await demoChannel.invokeMethod<void>('requested');
      }
      final challenge = await demo.confirm(profile);
      if (challenge == null) {
        return;
      }
      reply = {'challenge': challenge};
    } else if (step == 'stored') {
      pairing = true;
      if (!await demo.activate(profile)) {
        return;
      }
      paired = true;
      reply = {'paired': true};
    } else if (step == 'status') {
      // AuthPass 1.10.0 can't fill codes or embedded pages, or save a login for
      // a form with a new password. The extension asks to update it if these are
      // missing.
      reply = {
        'paired': true,
        'locked': demo.locked,
        'codes': true,
        'newLogin': true,
        'splitLogin': true,
        if (demo.canReceiveLogin) ...{'saveKey': await profile.saves.offer()},
        if (profile.browser != DesktopBrowser.firefox) ...{
          'frames': true,
          'extensionVersion': true,
        },
        // Without this, the extension leaves passkeys to Chrome.
        if (demo.passkeys && profile.browser != DesktopBrowser.firefox) ...{
          'passkeys': ['get', 'create'],
        },
      };
    } else if (PasskeyPrompt.steps.contains(step)) {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final site = data['origin'] as String;
      final prompt = demo.passkeys && (site == demo.origin || allowSite(site))
          ? PasskeyPrompt.parse(
              step: step,
              origin: site,
              options: data['options'] as String,
            )
          : null;
      if (prompt == null) {
        // Without a window. Nothing about the vaults decided this.
        reply = {'use': 'browser'};
      } else {
        active = prompt;
        waiting = asked = true;
        demo.pending = prompt;
        if (_headed) {
          await demoChannel.invokeMethod<void>('activate');
        }
        if (smoke) {
          await WidgetsBinding.instance.endOfFrame;
          stdout.writeln('prompt');
        }
        final limit = Timer(const Duration(minutes: 5), () {
          // Once saving started, only its end counts.
          if (prompt.stage.value != PasskeyStage.saving) {
            demo.cancel(prompt);
            giveUp();
          }
        });
        unawaited(
          prompt.whenCancelled.then((_) {
            // Loading the vault goes on, but nothing is saved any more.
            if (demo.writing && prompt.stage.value != PasskeyStage.saving) {
              giveUp();
            }
          }),
        );
        try {
          final answer = prompt.answer(demo, profile);
          if (prompt is NewPasskeyPrompt) {
            creating = answer;
          }
          reply = await Future.any([answer, late.future]);
        } finally {
          limit.cancel();
        }
      }
    } else {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final site = data['origin'] as String;
      final above = data['above'] as List<dynamic>?;
      final previous = profile.previous;
      profile.previous = null;
      final typed = step == SaveChannel.step && demo.canReceiveLogin
          ? await profile.saves.open(site, data['options'] as String)
          : null;
      if (step == SaveChannel.step &&
          (typed == null ||
              closed ||
              demo.profile != profile ||
              generation != demo.generation)) {
        return;
      }
      final form = step == NewLoginForm.step
          ? NewLoginForm.parse(data['options'] as String)
          : null;
      if (step == NewLoginForm.step && form == null) {
        return;
      }
      if (demo.locked) {
        waiting = asked = true;
        final unlocked = demo.requestUnlock(site);
        if (_headed) {
          await demoChannel.invokeMethod<void>('activate');
        }
        // Whoever clicked in Chrome wants a login, so ask right away. If that
        // fails, the page still has its button. The smoke test unlocks itself.
        if (!smoke) {
          unawaited(demo.unlockFor(unlocked));
        }
        // Leave time to open a paired database first.
        if (!await unlocked.timeout(const Duration(minutes: 5)) ||
            closed ||
            demo.profile != profile ||
            generation != demo.generation ||
            demo.locked) {
          return;
        }
        waiting = false;
      }
      if (!demo.checkFiles()) {
        return;
      }
      final request = Request(
        site,
        step,
        form == null
            ? profile.candidates(demo.databases, code: step == 'code')
            : const [],
        top: above?.last as String?,
        form: form,
        typed: typed,
        previous: step == 'password' && above == null ? previous : null,
        previousNonce: step == 'password' ? data['options'] as String? : null,
      );
      active = request;
      asked = true;
      demo.pending = request;
      if (_headed) {
        await demoChannel.invokeMethod<void>('activate');
      }
      if (smoke) {
        await WidgetsBinding.instance.endOfFrame;
        stdout.writeln('prompt');
      }
      // Leave time to search, or to type a new login.
      final entry = await request.choice.future.timeout(
        const Duration(minutes: 5),
      );
      if (closed || demo.profile != profile) {
        return;
      }
      if (entry != null) {
        if (request.cancelled ||
            !demo.allows(profile, entry) ||
            !await demo.approve(profile, request, entry) ||
            closed ||
            request.cancelled ||
            demo.pending != request ||
            !demo.allows(profile, entry)) {
          return;
        }
      }
      if (typed != null && request.saved) {
        reply = {'saved': true};
      } else if (entry != null && request.code) {
        // Only after the approval, which can take longer than a code lasts.
        await demo.waitForCode(request, entry);
        if (closed ||
            request.cancelled ||
            demo.pending != request ||
            !demo.allows(profile, entry)) {
          return;
        }
        final code = codeForFill(entry, clock.now());
        if (code == null) {
          return;
        }
        reply = {'code': code};
      } else {
        final password = entry != null && step != 'username'
            ? samplePasswordForFill(entry)
            : null;
        if (entry != null && step != 'username' && password == null) {
          return;
        }
        if (entry != null && step == 'username' && above == null) {
          profile.previous = LoginChoice(site, data['nonce'] as String, entry);
        }
        reply = {
          if (entry != null && (form?.fillsUsername ?? step != 'password')) ...{
            'username': entry.getString(KdbxKeyCommon.USER_NAME)!.getText()!,
          },
          if (password != null) ...{
            'password': password,
          },
        };
      }
    }
    // A cancellation before selection still sends the bound empty reply.
    final sealed = await profile.seal(body, reply);
    // A new passkey is in the vault already. Its website has to know that, and
    // only gets the public key.
    final created = active is NewPasskeyPrompt && active.saved;
    if (sealed == null ||
        closed ||
        demo.profile != profile ||
        (!created &&
            // The end of a session cancels a request for a passkey, unless it
            // still waits and has seen nothing of the vaults.
            ((generation != demo.generation && active is! PasskeyPrompt) ||
                (active != null &&
                    reply.isNotEmpty &&
                    !_isRefusal(reply) &&
                    (active.cancelled || !demo.checkFiles()))))) {
      return;
    }
    // The vault could have become read-only while sealing the reply.
    if (active?.link case final link?) {
      if (demo.pending != active || !demo.allows(profile, link.entry)) {
        return;
      }
    }
    await socket.send(Frame.encode({'sealed': sealed}));
    delivered = true;
    outcome = switch (reply) {
      {'saved': true} => IntegrationResult.saved,
      {'use': _} => IntegrationResult.unavailable,
      {'error': 'NotAllowedError'} => IntegrationResult.cancelled,
      {'error': _} => IntegrationResult.failed,
      _ when reply.isEmpty => IntegrationResult.cancelled,
      _ => IntegrationResult.submitted,
    };
    if (paired && _headed && visible.value) {
      // Chrome has one more question.
      await demoChannel.invokeMethod<void>('dismiss');
    }
    remember = active?.remember;
  } on Exception {
    // Drop malformed, timed out and disconnected requests without logging input.
  } finally {
    if (action != null) {
      analytics?.trackIntegration(
        action,
        outcome,
        chromeVersion: clientVersion,
      );
    }
    if (pairing && !delivered && demo.profile == profile) {
      await demo.forget();
    }
    if (waiting && demo.requestedUnlock) {
      demo.lock();
    }
    final ended = waiting || (active != null && demo.pending == active);
    if (ended) {
      demo.pending = null;
    }
    // Also after disconnecting, which already ended the request.
    final shown = asked && visible.restore();
    final created = active is NewPasskeyPrompt ? active : null;
    final notice = created == null
        ? null
        : created.failedUnseen
        ? PasskeyNotice.failed
        : !delivered && created.saved
        ? PasskeyNotice.savedOnly
        : null;
    if (delivered && created != null && created.saved) {
      demo.passkeyDelivered(created);
    }
    if (notice != null) {
      demo.tellPasskey(notice, created!);
    } else if (created != null &&
        created.stage.value == PasskeyStage.saving &&
        !created.saved) {
      // The website is gone. Tell how it ended once that is known.
      unawaited(
        creating
            ?.whenComplete(() {
              demo.tellPasskey(
                created.saved ? PasskeyNotice.savedOnly : PasskeyNotice.failed,
                created,
              );
              // Another request shows it once it ends.
              if (demo.pending == null) {
                visible.tell();
              }
            })
            .catchError((_) => const <String, Object>{}),
      );
    }
    if (active?.form != null && (!delivered || active!.cancelled)) {
      // Saving goes on after the website is gone. Nobody would look for a login
      // they never got to use.
      unawaited(
        active!.creating?.then((created) {
          if (created != null) {
            demo.tellSavedForForm();
          }
          // A lock during the write withholds the entry. The save itself
          // sets the notice then. Another request shows it once it ends.
          if (demo.savedForForm && demo.pending == null) {
            visible.tell();
          }
        }),
      );
    }
    if (ended) {
      if (smoke) {
        // Retire the last chooser's controls before the next request can
        // reuse their test keys, even when the window is about to hide.
        await WidgetsBinding.instance.endOfFrame;
        stdout.writeln('idle');
      }
      // This can also be about an earlier passkey or login, saved during this
      // request.
      if (demo.passkeyNotice != null ||
          demo.savedForForm ||
          shown &&
              active != null &&
              demo.locked &&
              (demo.saveFailed || demo.savedOnly)) {
        // Saving the new login also ended the session, which closed the
        // chooser. The settings tell whether it was saved. Also after a new
        // passkey that the website doesn't know.
        visible.tell();
      } else if (shown &&
          _headed &&
          demo.profile == profile &&
          !demo.storageError) {
        // On Mac, dismiss hides the entire application. A withdrawal or
        // timeout must not interrupt someone who switched back to open their
        // vault.
        await demoChannel.invokeMethod<void>('dismiss');
      }
    }
    // Start saving before another request can reserve the session. The fill
    // is done and Chrome is in front again, so a slow or failed save must not
    // hold up either.
    Future<void>? remembered;
    if (remember case final entry?) {
      final link = active!.link;
      if (link == null) {
        remembered = demo.rememberSite(entry, active.origin);
      } else if (!active.cancelled &&
          generation == demo.generation &&
          demo.profile == profile) {
        remembered = demo.linkWebsite(link).then((_) {
          if (shown && demo.pending == null && generation == demo.generation) {
            visible.tell();
          }
        });
      }
    }
    if (reserved) {
      demo.releaseSession();
    }
    await subscription?.cancel();
    socket.close();
    await remembered;
  }
}
