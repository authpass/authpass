part of 'main.dart';

Widget attach(
  KdbxBloc bloc,
  GlobalKey<NavigatorState> navigator,
  Widget app,
) {
  final panel = ValueNotifier<Widget?>(null);
  final visible = PreviewVisibility(smoke);
  unawaited(_run(bloc, navigator, panel, visible));
  return ChromeWorkspace(
    app,
    panel,
    visible,
    // Only the standalone test kits include the sample database pins.
    showPreviewSwitch: const bool.hasEnvironment('DEMO_FILES'), // NON-NLS
  );
}

Future<void> _run(
  KdbxBloc bloc,
  GlobalKey<NavigatorState> navigator,
  ValueNotifier<Widget?> panel,
  PreviewVisibility visible,
) async {
  try {
    if (Platform.isWindows) {
      await windows.initialize();
    }
    if (await demoChannel.invokeMethod<bool>(nonNls('smoke')) != smoke) {
      return;
    }
    await _listen(bloc, navigator, panel, visible);
  } on Object {
    // Platform errors can contain private paths. Keep the vault usable.
  } finally {
    visible.value = false;
    panel.value = null;
  }
}

Future<void> _listen(
  KdbxBloc bloc,
  GlobalKey<NavigatorState> navigator,
  ValueNotifier<Widget?> panel,
  PreviewVisibility visible,
) async {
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
    stdout.writeln('Opened both samples in AuthPass'); // NON-NLS
  }
  await _serve(
    Platform.isWindows ? windows.bind : _bindMac,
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
      showRequests(demo, navigator, visible);
      var previous = bloc.openedFiles;
      bloc.openedFilesChanged.listen((current) {
        if (!identical(previous, current)) {
          demo.filesChanged(onlyAdded: OpenFiles.onlyAdded(previous, current));
          previous = current;
        }
      });
      if (Platform.isWindows) {
        windows.monitor(demo);
      }
    },
  );
}

// Keep the app's Navigator mounted while the Chrome settings are open.
class ChromeWorkspace extends StatelessWidget {
  const ChromeWorkspace(
    this.app,
    this.panel,
    this.visible, {
    this.showPreviewSwitch = false,
    super.key,
  });
  final bool showPreviewSwitch;
  final Widget app;
  final ValueNotifier<Widget?> panel;
  final PreviewVisibility visible;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (_, _) => ListenableBuilder(
      listenable: Listenable.merge([panel, visible]),
      builder: (context, _) {
        final shown = visible.value && panel.value != null;
        final showSwitch = shown || (showPreviewSwitch && panel.value != null);
        return BrowserSettings(
          open: panel.value == null ? null : () => visible.value = true,
          child: CallbackShortcuts(
            bindings: {
              if (showSwitch) ...{
                // Each nested navigator keeps Tab within its current route.
                const SingleActivator(LogicalKeyboardKey.f6): () =>
                    visible.switchFocus.requestFocus(),
              },
              if (panel.value != null) ...{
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
                  if (showSwitch) ...[
                    SizedBox(
                      height: 40,
                      width: double.infinity,
                      child: TextButton(
                        focusNode: visible.switchFocus,
                        onPressed: visible.toggle,
                        style: TextButton.styleFrom(
                          backgroundColor: AuthPassTheme.primaryColor,
                          foregroundColor: Colors.white,
                          shape: const RoundedRectangleBorder(),
                        ),
                        child: Text(
                          shown
                              ? AppLocalizations.of(context).chromeBack
                              : AppLocalizations.of(context).chromeAutofill,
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
          ),
        );
      },
    ),
  );
}
