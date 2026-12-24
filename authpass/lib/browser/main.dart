import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:uuid/uuid.dart';

import 'frame.dart';
import 'group.dart';
import 'open_files.dart';
import 'pairing.dart';
import 'presence.dart';
import 'request_screen.dart';
import 'sample_files.dart';
import 'settings.dart';
import 'setup.dart';
import 'smoke.dart';
import 'windows/main.dart' as windows;

part 'desktop.dart';

bool get _headed =>
    !smoke || Platform.environment['DEMO_HEADED'] == '1'; // NON-NLS

// The signed Mac launcher changes identity at exec. Check both identities
// on the same connection, before and after the first frame.
Future<Stream<DemoConnection>> _bindMac() async {
  final server = await bindGroupSocket();
  return server.map(
    (socket) => DemoConnection(
      socket,
      () => acceptLauncher(socket),
      () => trustedPeer(socket, runtime: true),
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
  Future<Stream<DemoConnection>> Function() bind, {
  required OpenFiles files,
  required PreviewVisibility visible,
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
  );
  final Stream<DemoConnection> server;
  try {
    server = await bind();
  } on Object {
    return;
  }
  demoChannel.setMethodCallHandler((call) async {
    if (call.method == nonNls('lock')) {
      demo.lock();
    }
  });
  if (smoke && Platform.environment[nonNls('DEMO_RESET')] == nonNls('1')) {
    await demo.forget();
  } else {
    await demo.restore();
  }
  final panel = MaterialApp(
    debugShowCheckedModeBanner: false,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(
      colorSchemeSeed: AuthPassTheme.primaryColor,
      useMaterial3: true,
    ),
    home: ListenableBuilder(
      listenable: demo,
      builder: (context, _) {
        final loc = AppLocalizations.of(context);
        return Scaffold(
          appBar: AppBar(
            title: Text(
              smoke
                  ? 'AuthPass  ·  Simulated authentication' // NON-NLS
                  : loc.chromeAutofill,
            ),
            actions: [
              if (demo.profile?.scope.isNotEmpty ?? false) ...[
                if (!demo.locked) ...[
                  TextButton(
                    key: smokeKey('lock'), // NON-NLS
                    onPressed: demo.lock,
                    child: Text(loc.chromeLock),
                  ),
                ],
                TextButton(
                  key: smokeKey('disconnect'), // NON-NLS
                  onPressed: demo.forget,
                  child: Text(loc.chromeDisconnect),
                ),
              ],
            ],
          ),
          body: Setup(
            demo,
            openDatabase: () => visible.value = false,
            visible: visible,
          ),
        );
      },
    ),
  );
  attach(demo, panel);

  if (smoke) {
    unawaited(
      startDriver(
        demo,
        showSettings: () => visible.value = true,
        closeSample: closeSample,
        reopenSample: reopenSample,
      ),
    );
    stdout.writeln('ready'); // NON-NLS
  }
  try {
    await for (final socket in server) {
      unawaited(handle(socket, demo, visible));
    }
  } finally {
    demo.lock();
  }
}

@NonNls
Future<void> handle(
  DemoConnection socket,
  Demo demo,
  PreviewVisibility visible,
) async {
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
  void withdraw() {
    closed = true;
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
    final step = await profile.authorize(
      body,
      signature,
      // Simulated approvals can exercise only a second port on the fixture.
      allowSite: (site) =>
          (!smoke || site == 'https://login.example.com:8444') &&
          demo.allowsSite(site),
    );
    if (step == null ||
        (step != 'status' && (profile.presence.checking || demo.opening)) ||
        closed ||
        demo.profile != profile ||
        generation != demo.generation) {
      return;
    }
    if (step != 'status' && demo.writing) {
      await demo.written;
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
      reply = {'paired': true, 'locked': demo.locked};
    } else {
      final site =
          (jsonDecode(body) as Map<String, dynamic>)['origin'] as String;
      if (demo.locked) {
        waiting = asked = true;
        final unlocked = demo.requestUnlock(site);
        if (_headed) {
          await demoChannel.invokeMethod<void>('activate');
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
        profile.candidates(demo.databases),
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
            !await profile.presence.fill(request.origin) ||
            closed ||
            request.cancelled ||
            demo.pending != request ||
            !demo.allows(profile, entry)) {
          return;
        }
      }
      final password = entry != null && step != 'username'
          ? samplePasswordForFill(entry)
          : null;
      if (entry != null && step != 'username' && password == null) {
        return;
      }
      reply = {
        if (entry != null && step != 'password') ...{
          'username': entry.getString(KdbxKeyCommon.USER_NAME)!.getText()!,
        },
        if (password != null) ...{
          'password': password,
        },
      };
    }
    // A cancellation before selection still sends the bound empty reply.
    final sealed = await profile.seal(body, reply);
    if (sealed == null ||
        closed ||
        demo.profile != profile ||
        generation != demo.generation ||
        (active != null &&
            reply.isNotEmpty &&
            (active.cancelled || !demo.checkFiles()))) {
      return;
    }
    await socket.send(Frame.encode({'sealed': sealed}));
    delivered = true;
    if (paired && _headed && visible.value) {
      // Chrome has one more question.
      await demoChannel.invokeMethod<void>('dismiss');
    }
    if (active case Request(remember: true, :final elsewhere?)) {
      remember = elsewhere;
    }
  } on Exception {
    // Drop malformed, timed out and disconnected requests without logging input.
  } finally {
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
    if (ended) {
      if (smoke) {
        // Retire the last chooser's controls before the next request can
        // reuse their test keys, even when the window is about to hide.
        await WidgetsBinding.instance.endOfFrame;
        stdout.writeln('idle');
      }
      // On Mac, dismiss hides the entire application. A withdrawal or timeout
      // must not interrupt someone who switched back to open their vault.
      if (shown && _headed && demo.profile == profile && !demo.storageError) {
        await demoChannel.invokeMethod<void>('dismiss');
      }
    }
    // Start saving before another request can reserve the session. The fill
    // is done and Chrome is in front again, so a slow or failed save must not
    // hold up either.
    Future<void>? remembered;
    if (remember case final entry?) {
      remembered = demo.rememberSite(entry, active!.origin);
    }
    if (reserved) {
      demo.releaseSession();
    }
    await subscription?.cancel();
    socket.close();
    await remembered;
  }
}
