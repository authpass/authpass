import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../s1/group.dart';
import 'frame.dart';
import 'smoke.dart';

const _window = MethodChannel('authpass/chrome-demo');
final _headed = Platform.environment['DEMO_HEADED'] == '1';

// Only this demo entry point owns a socket. Never open a file or load plugins.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final port = int.parse(Platform.environment['DEMO_PORT']!);
  final origin = 'https://login.example.com:$port';
  final run = Platform.environment['DEMO_RUN']!;
  final entries = fixtures(port);
  final pending = ValueNotifier<Request?>(null);
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: Scaffold(
        appBar: AppBar(title: const Text('AuthPass  ·  Chrome demo')),
        body: ValueListenableBuilder(
          valueListenable: pending,
          builder: (_, request, _) => request == null
              ? const Center(
                  child: Text(
                    'Choose AuthPass in Chrome to fill a demo login.',
                  ),
                )
              : Chooser(request, entries),
        ),
      ),
    ),
  );

  final ServerSocket server;
  try {
    server = await bindGroupSocket();
  } on Object {
    exit(1);
  }
  if (smoke) {
    unawaited(startDriver());
  }
  stdout.writeln('ready');
  await for (final socket in server) {
    unawaited(handle(socket, pending, origin, run));
  }
}

class Request {
  Request(this.origin, this.step);

  final String origin;
  final String step;
  final choice = Completer<KdbxEntry?>();

  void choose(KdbxEntry? entry) {
    if (!choice.isCompleted) {
      choice.complete(entry);
    }
  }
}

Future<void> handle(
  Socket socket,
  ValueNotifier<Request?> pending,
  String origin,
  String run,
) async {
  Request? active;
  StreamSubscription<List<int>>? subscription;
  final input = Completer<List<int>?>();
  var closed = false;
  void withdraw() {
    closed = true;
    if (!input.isCompleted) {
      input.complete(null);
    }
    active?.choose(null);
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
        pending.value != null ||
        !trustedPeer(socket, runtime: true)) {
      return;
    }
    final data = jsonDecode(utf8.decode(raw.sublist(4)));
    if (data is! Map<String, dynamic> ||
        data.length != 3 ||
        data['run'] != run ||
        data['origin'] != origin ||
        !const ['username', 'password', 'both'].contains(data['step'])) {
      return;
    }
    final request = Request(origin, data['step'] as String);
    active = request;
    pending.value = request;
    if (_headed) {
      await _window.invokeMethod<void>('activate');
    }
    if (smoke) {
      // Announce the rendered chooser, not just the pending state update.
      await WidgetsBinding.instance.endOfFrame;
      stdout.writeln('prompt');
    }
    final entry = await request.choice.future.timeout(
      const Duration(seconds: 90),
    );
    if (closed) {
      return;
    }
    socket.add(
      Frame.encode({
        if (entry != null && request.step != 'password') ...{
          'username': entry.getString(KdbxKeyCommon.USER_NAME)!.getText()!,
        },
        if (entry != null && request.step != 'username') ...{
          'password': entry.getString(KdbxKeyCommon.PASSWORD)!.getText()!,
        },
      }),
    );
    await socket.flush();
  } on Exception {
    // Drop malformed, timed out and disconnected requests without logging input.
  } finally {
    if (active != null && pending.value == active) {
      pending.value = null;
      if (smoke) {
        // Retire the last chooser's controls before the next request can
        // reuse their test keys, even when the window is about to hide.
        await WidgetsBinding.instance.endOfFrame;
        stdout.writeln('idle');
      }
      if (_headed) {
        await _window.invokeMethod<void>('dismiss');
      }
    }
    await subscription?.cancel();
    socket.destroy();
  }
}

List<KdbxEntry> fixtures(int port) {
  final file = KdbxFormat().create(
    Credentials.composite(ProtectedValue.fromString('demo'), null),
    'Demo',
  );
  KdbxEntry account(String name, String host) =>
      KdbxEntry.create(file, file.body.rootGroup)
        ..setString(KdbxKeyCommon.URL, PlainValue('$host:$port'))
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue('$name@example.com'))
        ..setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString('demo-$name'),
        );

  return [
    account('shared', 'accounts.example.com'),
    account('personal', 'login.example.com'),
    account('elsewhere', 'unrelated.test'),
    account('work', 'http://login.example.com'),
  ];
}

class Chooser extends StatefulWidget {
  Chooser(this.request, this.entries) : super(key: ObjectKey(request));

  final Request request;
  final List<KdbxEntry> entries;

  @override
  State<Chooser> createState() => _ChooserState();
}

class _ChooserState extends State<Chooser> {
  KdbxEntry? related;

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final matcher = HumanAutofillMatcher(frameOrigin: request.origin);
    final groups = matcher.rank(widget.entries);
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
            request.choose(entry);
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
            if (selected == null) ...[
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
                onPressed: () => request.choose(selected),
                child: const Text('Fill once'),
              ),
            ],
            TextButton(
              key: smokeKey('cancel'),
              onPressed: () => request.choose(null),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
