part of 'main.dart';

Widget attach(
  KdbxBloc bloc,
  GlobalKey<NavigatorState> navigator,
  Widget app,
) {
  if (Platform.isWindows &&
      const bool.fromEnvironment('AUTHPASS_MSIX') && // NON-NLS
      !windows.storeReady) {
    return app;
  }
  final panel = ValueNotifier<Widget?>(null);
  final visible = PreviewVisibility(smoke);
  final failed = ValueNotifier(false);
  final connected = ValueNotifier(false);
  unawaited(
    _run(
      bloc,
      navigator,
      panel,
      visible,
      connected,
    ).whenComplete(() => failed.value = true),
  );
  return ChromeWorkspace(
    app,
    panel,
    visible,
    failed: failed,
    connected: connected,
    // Only the standalone test kits include the sample database pins.
    showPreviewSwitch: const bool.hasEnvironment('DEMO_FILES'), // NON-NLS
  );
}

Future<void> _run(
  KdbxBloc bloc,
  GlobalKey<NavigatorState> navigator,
  ValueNotifier<Widget?> panel,
  PreviewVisibility visible,
  ValueNotifier<bool> connected,
) async {
  try {
    if (Platform.isWindows) {
      await windows.initialize();
    }
    if (Platform.isLinux) {
      await linux.initialize();
    }
    if (await demoChannel.invokeMethod<bool>(nonNls('smoke')) != smoke) {
      return;
    }
    await _listen(bloc, navigator, panel, visible, connected);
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
  ValueNotifier<bool> connected,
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
  final files = OpenFiles(bloc, samples: samples);
  await _serve(
    Platform.isWindows
        ? windows.bind
        : Platform.isLinux
        ? linux.bind
        : _bindMac,
    files: files,
    visible: visible,
    preferences: bloc.appDataBloc.store,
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
      void update() {
        connected.value = demo.isPaired;
        if (!smoke) {
          bloc.analytics.trackSetting(UsageSetting.chromePaired, demo.isPaired);
        }
      }

      demo.addListener(update);
      update();
      bloc.holdChangesWhile(() => demo.isAnswering);
      showRequests(demo, navigator, visible);
      files.watch(
        onFiles: demo.filesChanged,
        onContents: demo.contentsChanged,
      );
      if (demo.followsApp) {
        void follow() {
          final locked = bloc.lockedWithOpenVaults.value;
          visible.appLocked = locked;
          demo.appLocked = locked;
        }

        bloc.lockedWithOpenVaults.addListener(follow);
        follow();
        // Somebody can have opened a vault before this was ready.
        demo.filesChanged();
      }
      if (Platform.isWindows) {
        windows.monitor(demo);
      }
      if (Platform.isLinux) {
        linux.monitor(demo);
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
    this.failed,
    this.connected,
    super.key,
  });
  final bool showPreviewSwitch;
  final Widget app;
  final ValueNotifier<Widget?> panel;
  final PreviewVisibility visible;

  /// Whether the bridge couldn't start, or stopped.
  final ValueListenable<bool>? failed;

  /// Whether Chrome was paired.
  final ValueListenable<bool>? connected;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: authPassLightTheme,
    darkTheme: authPassDarkTheme,
    builder: (_, _) => ListenableBuilder(
      listenable: Listenable.merge([panel, visible, failed, connected]),
      builder: (context, _) {
        final shown = visible.value && panel.value != null;
        final showSwitch = showPreviewSwitch && panel.value != null;
        return BrowserSettings(
          open: panel.value == null ? null : () => visible.value = true,
          failed: failed?.value ?? false,
          connected: connected?.value ?? false,
          child: CallbackShortcuts(
            bindings: {
              if (shown || showSwitch) ...{
                // Each nested navigator keeps Tab within its current route.
                const SingleActivator(LogicalKeyboardKey.f6): showSwitch
                    ? visible.switchFocus.requestFocus
                    : visible.focusBack,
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
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.primary,
                          foregroundColor: Theme.of(
                            context,
                          ).colorScheme.onPrimary,
                          shape: const RoundedRectangleBorder(),
                        ),
                        child: Text(
                          shown
                              ? AppLocalizations.of(context).chromeBack
                              : AppLocalizations.of(context).autofillPageTitle,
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
