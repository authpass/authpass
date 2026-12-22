import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../s1/group.dart';
import 'frame.dart';
import 'pairing.dart';
import 'presence.dart';
import 'setup.dart';
import 'smoke.dart';

final _headed = Platform.environment['DEMO_HEADED'] == '1';

// Only this demo entry point owns a socket. Never open a vault file.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final port = int.parse(Platform.environment['DEMO_PORT']!);
  final origin = 'https://login.example.com:$port';
  // Minted here, not supplied by the launcher. Old signed requests remain
  // unusable even if a later run reuses the same HTTPS port.
  final run = const Uuid().v4();
  smoke = await demoChannel.invokeMethod<bool>('smoke') == true;
  final demo = Demo(
    run,
    origin,
    () => fixtures(port),
    configured: await demoChannel.invokeMethod<bool>('configured') != false,
  );
  final ServerSocket server;
  try {
    server = await bindGroupSocket();
  } on Object {
    exit(1);
  }
  demoChannel.setMethodCallHandler((call) async {
    if (call.method == 'lock') {
      demo.lock();
    }
  });
  if (smoke && Platform.environment['DEMO_RESET'] == '1') {
    await demo.forget();
  } else {
    await demo.restore();
  }
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: ListenableBuilder(
        listenable: demo,
        builder: (_, _) {
          final request = demo.pending;
          return Scaffold(
            appBar: AppBar(
              title: Text(
                smoke
                    ? 'AuthPass  ·  Simulated authentication'
                    : 'AuthPass  ·  Chrome demo',
              ),
              actions: [
                if (demo.profile?.scope.isNotEmpty ?? false) ...[
                  if (!demo.locked) ...[
                    TextButton(
                      key: smokeKey('lock'),
                      onPressed: demo.lock,
                      child: const Text('Lock'),
                    ),
                  ],
                  TextButton(
                    key: smokeKey('disconnect'),
                    onPressed: demo.forget,
                    child: const Text('Disconnect Chrome'),
                  ),
                ],
              ],
            ),
            body: request == null || demo.locked
                ? Setup(demo)
                : Chooser(request, () => demo.cancel(request)),
          );
        },
      ),
    ),
  );

  if (smoke) {
    unawaited(startDriver(demo));
  }
  stdout.writeln('ready $run');
  await for (final socket in server) {
    unawaited(handle(socket, demo));
  }
}

Future<void> handle(Socket socket, Demo demo) async {
  final profile = demo.profile;
  final generation = demo.generation;
  var reserved = false;
  var pairing = false;
  var delivered = false;
  var waiting = false;
  Request? active;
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
    if (!await acceptLauncher(socket)) {
      return;
    }
    final frame = Frame();
    subscription = socket.listen(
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
    if (raw == null ||
        closed ||
        profile == null ||
        demo.profile != profile ||
        generation != demo.generation ||
        demo.storageError ||
        demo.saving ||
        demo.busy ||
        !trustedPeer(socket, runtime: true)) {
      return;
    }
    final data = jsonDecode(utf8.decode(raw.sublist(4)));
    if (data is! Map<String, dynamic>) {
      return;
    }
    // Reserve the single session before any asynchronous key operation.
    reserved = demo.busy = true;
    if (profile.app == null) {
      final app = await profile.offer(data);
      if (app != null && !closed && demo.profile == profile) {
        socket.add(Frame.encode({'app': app}));
        await socket.flush();
      }
      return;
    }
    final body = data['body'];
    final signature = data['signature'];
    if (data.length != 2 || body is! String || signature is! String) {
      return;
    }
    final step = await profile.authorize(body, signature);
    if (step == null ||
        (step != 'status' && profile.presence.checking) ||
        closed ||
        demo.profile != profile ||
        generation != demo.generation) {
      return;
    }
    final Map<String, Object> reply;
    if (step == 'pair') {
      pairing = true;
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
      reply = {'paired': true};
    } else if (step == 'status') {
      reply = {'paired': true};
    } else {
      if (demo.locked) {
        waiting = true;
        final unlocked = demo.requestUnlock();
        if (_headed) {
          await demoChannel.invokeMethod<void>('activate');
        }
        if (!await unlocked.timeout(const Duration(seconds: 90)) ||
            closed ||
            demo.profile != profile ||
            generation != demo.generation ||
            demo.locked) {
          return;
        }
        waiting = false;
      }
      final request = Request(
        demo.origin,
        step,
        profile.candidates(demo.databases),
      );
      active = request;
      demo.pending = request;
      if (_headed) {
        await demoChannel.invokeMethod<void>('activate');
      }
      if (smoke) {
        await WidgetsBinding.instance.endOfFrame;
        stdout.writeln('prompt');
      }
      final entry = await request.choice.future.timeout(
        const Duration(seconds: 90),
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
      reply = {
        if (entry != null && step != 'password') ...{
          'username': entry.getString(KdbxKeyCommon.USER_NAME)!.getText()!,
        },
        if (entry != null && step != 'username') ...{
          'password': entry.getString(KdbxKeyCommon.PASSWORD)!.getText()!,
        },
      };
    }
    // A cancellation before selection still sends the bound empty reply.
    final sealed = await profile.seal(body, reply);
    if (sealed == null ||
        closed ||
        demo.profile != profile ||
        generation != demo.generation ||
        (active?.cancelled == true && reply.isNotEmpty)) {
      return;
    }
    socket.add(Frame.encode({'sealed': sealed}));
    await socket.flush();
    delivered = true;
  } on Exception {
    // Drop malformed, timed out and disconnected requests without logging input.
  } finally {
    if (pairing && !delivered && demo.profile == profile) {
      await demo.forget();
    }
    if (waiting && demo.requestedUnlock) {
      demo.lock();
    }
    if (waiting || (active != null && demo.pending == active)) {
      demo.pending = null;
      if (smoke) {
        // Retire the last chooser's controls before the next request can
        // reuse their test keys, even when the window is about to hide.
        await WidgetsBinding.instance.endOfFrame;
        stdout.writeln('idle');
      }
      if (_headed && demo.profile == profile && !demo.storageError) {
        await demoChannel.invokeMethod<void>('dismiss');
      }
    }
    if (reserved) {
      demo.busy = false;
    }
    await subscription?.cancel();
    socket.destroy();
  }
}

Map<Database, KdbxFile> fixtures(int port) {
  KdbxFile database(Database id) => KdbxFormat().create(
    Credentials.composite(ProtectedValue.fromString(id.samplePassword), null),
    id.label,
  );
  final personal = database(Database.personal);
  final work = database(Database.work);
  void account(KdbxFile file, String name, String host) {
    final entry = KdbxEntry.create(file, file.body.rootGroup)
      ..setString(KdbxKeyCommon.URL, PlainValue('$host:$port'))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('$name@example.com'))
      ..setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('demo-$name'),
      );
    file.body.rootGroup.addEntry(entry);
  }

  account(personal, 'personal', 'login.example.com');
  account(personal, 'elsewhere', 'unrelated.test');
  account(work, 'shared', 'accounts.example.com');
  account(work, 'work', 'http://login.example.com');
  return {Database.personal: personal, Database.work: work};
}

class Chooser extends StatefulWidget {
  Chooser(this.request, this.onCancel) : super(key: ObjectKey(request));

  final Request request;
  final VoidCallback onCancel;

  @override
  State<Chooser> createState() => _ChooserState();
}

class _ChooserState extends State<Chooser> {
  KdbxEntry? related;

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final matcher = HumanAutofillMatcher(frameOrigin: request.origin);
    final groups = matcher.rank(request.entries);
    final fields = request.step == 'both'
        ? 'username and password'
        : request.step;
    final selected = related;
    Widget row(KdbxEntry entry, {bool confirm = false}) {
      final name = entry.getString(KdbxKeyCommon.USER_NAME)!.getText()!;
      return ListTile(
        key: smokeKey(name),
        leading: const Icon(Icons.person_outline),
        title: Text(name),
        subtitle: Text(entry.getString(KdbxKeyCommon.URL)!.getText()!),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          if (confirm) {
            setState(() => related = entry);
          } else {
            setState(() => request.choose(entry));
          }
        },
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Fill $fields in Chrome?',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            SelectableText(request.origin),
            const SizedBox(height: 16),
            if (request.choice.isCompleted) ...[
              const Text('Waiting for AuthPass to finish…'),
            ] else if (selected == null) ...[
              for (final entry in groups.exactHost) ...[
                row(entry),
              ],
              if (groups.otherLogins.isNotEmpty) ...[
                const Divider(),
                Text('Other logins on ${matcher.registrableDomain}'),
                for (final entry in groups.otherLogins) ...[
                  row(entry, confirm: true),
                ],
              ],
            ] else ...[
              Text(
                'Use ${selected.getString(KdbxKeyCommon.USER_NAME)!.getText()} '
                'saved for ${selected.getString(KdbxKeyCommon.URL)!.getText()} here?',
              ),
              FilledButton(
                key: smokeKey('once'),
                onPressed: () => setState(() => request.choose(selected)),
                child: const Text('Fill once'),
              ),
            ],
            TextButton(
              key: smokeKey('cancel'),
              onPressed: widget.onCancel,
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
