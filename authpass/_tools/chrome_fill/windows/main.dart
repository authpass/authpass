import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/development.dart';
import 'package:authpass/main.dart' show startApp;
import 'package:ffi/ffi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../frame.dart';
import '../main.dart' show DemoConnection, startDemo;
import '../pairing.dart';
import '../presence.dart';
import '../sample_files.dart';
import 'channel.dart';
import 'open_files.dart';
import 'security.dart';

const _smoke = bool.fromEnvironment('WINDOWS_SMOKE');

class _Preview extends Development {
  @override
  String get storageNamespace => _smoke ? 'chrome-test' : 'chrome-preview';

  @override
  bool get featureOnboarding => false;

  @override
  bool get featureCloudStorageProprietary => false;

  @override
  bool get featureFetchWebsiteIconEnabledByDefault => false;
}

int _epoch = 0;

Future<void> main() async {
  if (!Platform.isWindows || startMonitor() != 1) {
    exit(64);
  }
  for (var i = 0; i < 500 && _epoch == 0; i++) {
    await Future<void>.delayed(_tick);
    _epoch = sessionEpoch();
  }
  if (_epoch == 0) {
    exit(65);
  }
  demoChannel = WindowsChannel(const PairingStore(), simulated: _smoke);
  final panel = ValueNotifier<Widget?>(null);
  final visible = ValueNotifier(_smoke);
  late KdbxBloc bloc;
  await startApp(
    _Preview(),
    wrap: (deps, app) {
      bloc = deps.kdbxBloc;
      return _Workspace(app, panel, visible);
    },
  );
  final samples = _smoke ? SampleFiles.bundled() : null;
  Future<void> openSample(Database db) async {
    final path = p.join(samples!.directory.path, db.filename);
    final source = FileSourceLocal(
      FileSourceLocal.localFile(path),
      uuid: db.name,
    );
    await bloc.openFile(source, db.credentials).drain<void>();
  }

  if (_smoke) {
    // Test the actual OS availability probe, never prompt the desktop.
    final state = await hello(0);
    stdout.writeln('Windows Hello availability: $state');
    for (final db in Database.values) {
      await openSample(db);
    }
    stdout.writeln('Opened both samples in AuthPass');
  }
  await startDemo(
    _bind,
    files: OpenFiles(bloc, samples: samples),
    closeSample: _smoke
        ? () async {
            await bloc.close(
              bloc.openedFiles.values
                  .singleWhere(
                    (item) => item.fileSource.uuid == Database.personal.name,
                  )
                  .kdbxFile,
            );
          }
        : null,
    reopenSample: _smoke ? () => openSample(Database.personal) : null,
    attach: (demo, widget) {
      panel.value = widget;
      var prompting = false;
      demo.addListener(() {
        final next = demo.pending != null || demo.requestedUnlock;
        if (next && !prompting) {
          visible.value = true;
        }
        prompting = next;
      });
      var previous = bloc.openedFiles;
      bloc.openedFilesChanged.listen((current) {
        if (!identical(previous, current)) {
          demo.filesChanged(onlyAdded: OpenFiles.onlyAdded(previous, current));
          previous = current;
        }
      });
      Timer.periodic(_tick, (_) {
        final next = sessionEpoch();
        if (next != _epoch) {
          demo.lock();
          _epoch = next;
        }
      });
    },
  );
  // Loss of the pipe must never terminate a vault with unsaved edits.
  panel.value = const MaterialApp(
    home: Scaffold(
      body: Center(
        child: Text(
          'Chrome access stopped. Save your changes and restart AuthPass to reconnect.',
        ),
      ),
    ),
  );
}

// Keep the app's Navigator mounted while Chrome shows the chooser.
class _Workspace extends StatelessWidget {
  const _Workspace(this.app, this.panel, this.visible);
  final Widget app;
  final ValueNotifier<Widget?> panel;
  final ValueNotifier<bool> visible;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: ListenableBuilder(
      listenable: Listenable.merge([panel, visible]),
      builder: (_, _) {
        final shown = visible.value && panel.value != null;
        return Column(
          children: [
            if (panel.value != null) ...[
              ColoredBox(
                color: const Color(0xff00564e),
                child: GestureDetector(
                  onTap: () => visible.value = !shown,
                  child: SizedBox(
                    height: 40,
                    width: double.infinity,
                    child: Center(
                      child: Text(
                        shown ? 'Back to AuthPass' : 'Chrome autofill preview',
                        style: const TextStyle(
                          fontSize: 15,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            Expanded(
              key: const ValueKey('workspace'),
              child: IndexedStack(
                index: shown ? 1 : 0,
                children: [
                  ExcludeFocus(excluding: shown, child: app),
                  ExcludeFocus(
                    excluding: !shown,
                    child: panel.value ?? const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

typedef _Handle = Pointer<Void>;
typedef _Check = Int32 Function(_Handle);
typedef _CheckDart = int Function(_Handle);

final _library = library;
final _listen = _library
    .lookupFunction<_Handle Function(Int32), _Handle Function(int)>(
      'listenPipe',
    );
final _accept = _library.lookupFunction<_Check, _CheckDart>('acceptPipe');
final _trusted = _library.lookupFunction<_Check, _CheckDart>('trustedClient');
final _read = _library
    .lookupFunction<
      Int32 Function(_Handle, Pointer<Uint8>),
      int Function(_Handle, Pointer<Uint8>)
    >('readPipe');
final _reply = _library
    .lookupFunction<
      Int32 Function(_Handle, Pointer<Uint8>, Int32),
      int Function(_Handle, Pointer<Uint8>, int)
    >('replyPipe');
final _close = _library
    .lookupFunction<Void Function(_Handle), void Function(_Handle)>(
      'closePipe',
    );

const _tick = Duration(milliseconds: 10);

Future<Stream<DemoConnection>> _bind() async {
  var listener = _listen(1);
  if (listener == nullptr) {
    return const Stream.empty();
  }
  return Stream.periodic(_tick, (_) {
        final pipe = listener;
        final result = _accept(pipe);
        if (result == 0) {
          return null;
        }
        // Always retain a handle to the name while rotating the listener.
        listener = _listen(0);
        if (listener == nullptr || result < 0) {
          _close(pipe);
          return null;
        }
        return _connection(pipe);
      })
      .takeWhile((_) => listener != nullptr)
      .where((connection) => connection != null)
      .cast<DemoConnection>();
}

DemoConnection _connection(_Handle pipe) {
  final buffer = malloc<Uint8>(Frame.limit + 4);
  // Cancelling must stop polling even when the host never writes again.
  // An async* loop waiting to yield the next frame would deadlock on cancel.
  final input = Stream.periodic(_tick, (_) => _read(pipe, buffer))
      .takeWhile((count) => count >= 0)
      .where((count) => count > 0)
      .map((count) => Uint8List.fromList(buffer.asTypedList(count)));

  return DemoConnection(
    input,
    () async => _trusted(pipe) == 1,
    () => _trusted(pipe) == 1,
    (bytes) async {
      if (sessionEpoch() != _epoch || bytes.length > Frame.limit + 4) {
        throw const FormatException();
      }
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      if (_reply(pipe, buffer, bytes.length) != 1) {
        throw const SocketException('Disconnected');
      }
    },
    () {
      malloc.free(buffer);
      _close(pipe);
    },
  );
}
