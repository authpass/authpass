part of 'main.dart';

class _Preview extends Development {
  @override
  String get storageNamespace => smoke ? 'chrome-test' : 'chrome-preview';

  @override
  bool get featureOnboarding => false;

  @override
  bool get featureCloudStorageProprietary => false;

  @override
  bool get featureFetchWebsiteIconEnabledByDefault => false;
}

Future<void> startDemo(
  Future<Stream<DemoConnection>> Function() bind, {
  void Function(Demo)? monitor,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  smoke = await demoChannel.invokeMethod<bool>('smoke') == true;
  final panel = ValueNotifier<Widget?>(null);
  final visible = ValueNotifier(smoke);
  late KdbxBloc bloc;
  await startApp(
    _Preview(),
    wrap: (deps, app) {
      bloc = deps.kdbxBloc;
      return _Workspace(app, panel, visible);
    },
  );
  final samples = smoke ? SampleFiles.bundled() : null;
  Future<void> openSample(Database db) async {
    final path = p.join(samples!.directory.path, db.filename);
    final source = FileSourceLocal(
      FileSourceLocal.localFile(path),
      uuid: db.name,
    );
    await bloc.openFile(source, db.credentials).drain<void>();
  }

  if (smoke) {
    for (final db in Database.values) {
      await openSample(db);
    }
    stdout.writeln('Opened both samples in AuthPass');
  }
  await _serve(
    bind,
    files: OpenFiles(bloc, samples: samples),
    closeSample: smoke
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
    reopenSample: smoke ? () => openSample(Database.personal) : null,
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
      monitor?.call(demo);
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
