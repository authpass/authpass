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
  final visible = PreviewVisibility(smoke);
  late KdbxBloc bloc;
  await startApp(
    _Preview(),
    wrap: (deps, app) {
      bloc = deps.kdbxBloc;
      return ChromeWorkspace(app, panel, visible);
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
    visible: visible,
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

class PreviewVisibility extends ValueNotifier<bool> {
  PreviewVisibility(super.value);

  final switchFocus = FocusNode(debugLabel: 'Chrome workspace switch');

  @override
  void dispose() {
    switchFocus.dispose();
    super.dispose();
  }

  void toggle() => value = !value;

  Future<void> dismissIfShown() async {
    // On Mac, dismiss hides the entire application. A withdrawal or timeout
    // must not interrupt someone who switched back to open their vault.
    if (value) {
      await demoChannel.invokeMethod<void>('dismiss');
    }
  }
}

// Keep the app's Navigator mounted while Chrome shows the chooser.
class ChromeWorkspace extends StatelessWidget {
  const ChromeWorkspace(this.app, this.panel, this.visible, {super.key});
  final Widget app;
  final ValueNotifier<Widget?> panel;
  final PreviewVisibility visible;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    builder: (_, _) => ListenableBuilder(
      listenable: Listenable.merge([panel, visible]),
      builder: (_, _) {
        final shown = visible.value && panel.value != null;
        return CallbackShortcuts(
          bindings: {
            if (panel.value != null) ...{
              // Each nested navigator keeps Tab within its current route.
              const SingleActivator(LogicalKeyboardKey.f6): () =>
                  visible.switchFocus.requestFocus(),
              SingleActivator(
                LogicalKeyboardKey.keyY,
                shift: true,
                meta: Platform.isMacOS,
                control: !Platform.isMacOS,
                includeRepeats: false,
              ): visible.toggle,
            },
          },
          // Keep the shortcuts in the focus path while the outgoing route
          // loses focus and the incoming navigator has no focused control.
          child: FocusScope(
            child: Column(
              children: [
                if (panel.value != null) ...[
                  SizedBox(
                    height: 40,
                    width: double.infinity,
                    child: TextButton(
                      focusNode: visible.switchFocus,
                      onPressed: visible.toggle,
                      style: TextButton.styleFrom(
                        backgroundColor: const Color(0xff00564e),
                        foregroundColor: Colors.white,
                        shape: const RoundedRectangleBorder(),
                      ),
                      child: Text(
                        shown ? 'Back to AuthPass' : 'Chrome autofill preview',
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
            ),
          ),
        );
      },
    ),
  );
}
