import 'dart:async';

import 'package:another_flushbar/flushbar_helper.dart';
import 'package:another_flushbar/flushbar_route.dart' as flushbar_route;
import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/autofill/engine_probe.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/recovery_store.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_authpass_cloud.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/env/fdroid.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/onboarding/onboarding.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/android_vault_lock.dart';
import 'package:authpass/ui/widgets/app_auto_lock.dart';
import 'package:authpass/ui/widgets/lock_activity.dart';
import 'package:authpass/ui/widgets/platform_menu_bar.dart';
import 'package:authpass/utils/cache_manager.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/diac_utils.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/file_picker_writable_noop.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/logging_utils.dart';
import 'package:authpass/utils/macos_clock_stub.dart'
    if (dart.library.io) 'package:authpass/utils/macos_clock.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/secure_window.dart';
import 'package:authpass/utils/winsparkle_init_noop.dart'
    if (dart.library.io) 'package:authpass/utils/winsparkle_init.dart';
import 'package:collection/collection.dart';
import 'package:diac_client/diac_client.dart';
import 'package:file/local.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:flutter_store_listing/flutter_store_listing.dart';
import 'package:flutter_windowmanager/flutter_windowmanager.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:simple_json_persistence/simple_json_persistence.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('main');

void initIsolate({bool fromMain = false}) {
  LoggingUtils().setupLogging(fromMainIsolate: fromMain);
}

void main() => throw Exception('Run some env/*.dart');

final startupStopwatch = Stopwatch();

Future<void> startApp(Env env) async {
  startupStopwatch
    ..start()
    ..reset();

  StoreBackend.defaultBaseDirectoryBuilder = () async =>
      (await PathUtils().getAppDataDirectory()).path;

  // Both ids are passed: flutter_store_listing defaults the mac one to the
  // iOS one, and they are different apps. Android needs nothing here, the
  // package reads the package name.
  FlutterStoreListing.configure(
    appStoreId: env.appStoreId,
    macAppStoreId: env.macAppStoreId,
  );

  initIsolate(fromMain: true);
  _setTargetPlatformForDesktop();
  _logger.info(
    'Initialized logger. '
    '(${AuthPassPlatform.operatingSystem}, ${AuthPassPlatform.operatingSystemVersion}) ${startupStopwatch.elapsedMilliseconds}',
  );
  if (!AuthPassPlatform.isWeb) {
    _logger.info('${AuthPassPlatform.debugInfo()}');
    unawaited(
      Future<dynamic>.delayed(const Duration(seconds: 10)).then((
        dynamic value,
      ) async {
        _logger.info('DeviceInfo: ${await LoggingUtils.getDebugDeviceInfo()}');
      }),
    );
  }

  final navigatorKey = GlobalKey<NavigatorState>();

  if (env.overrideFlutterOnError) {
    FlutterError.onError = (errorDetails) {
      _logger.shout(
        'Unhandled Flutter framework (${errorDetails.library}) error.',
        errorDetails.exception,
        errorDetails.stack,
      );
      _logger.fine(errorDetails.summary.toString());
      Analytics.trackError(
        ErrorSource.flutter,
        errorDetails.summary.toString(),
        true,
      );
    };
  }

  FutureTaskStateMixin.defaultShowErrorDialog = (error) {
    navigatorKey.currentState?.overlay?.context.let((context) {
      DialogUtils.showErrorDialog(
        context,
        error.title,
        error.message,
      );
    });
  };

  PlatformDispatcher.instance.onError = (error, stackTrace) {
    _logger.shout('Unhandled error in app.', error, stackTrace);
    final errorString = error is Exception
        ? error.toStringWithCause()
        : error.toString();
    Analytics.trackError(ErrorSource.dart, error.toString(), true);
    navigatorKey.currentState?.overlay?.context.let((context) {
      String? message = 'Unexpected error: $errorString'; // NON-NLS
      try {
        message = AppLocalizations.of(context).unexpectedError(errorString);
      } catch (e, stackTrace) {
        _logger.fine('Error while localizing error message', e, stackTrace);
      }
      DialogUtils.showErrorDialog(context, null, message);
    });
    return true;
  };

  WidgetsFlutterBinding.ensureInitialized();
  final deps = Deps(env: env);
  deps.kdbxBloc.delegate = KdbxBlocDelegateHandler(navigatorKey);
  final appData = await deps.appDataBloc.store.load();
  final recovery = env.featureAutoLock
      ? VaultRecovery(deps.kdbxBloc, RecoveryStore())
      : null;
  final pending = await recovery?.pending(appData) ?? const <RecoveryCopy>[];
  runApp(
    AuthPassApp(
      env: env,
      deps: deps,
      recovery: recovery,
      pending: pending,
      navigatorKey: navigatorKey,
      isFirstRun: appData.previousFiles.isEmpty,
    ),
  );
}

class KdbxBlocDelegateHandler extends KdbxBlocDelegate {
  KdbxBlocDelegateHandler(this.navigatorKey);

  GlobalKey<NavigatorState> navigatorKey;

  @override
  void conflictMerged(
    FileSource fileSource,
    KdbxFile file,
    MergeContext merge,
  ) {
    final context = navigatorKey.currentContext;
    if (context == null) {
      return;
    }
    final loc = AppLocalizations.of(context);
    DialogUtils.showSimpleAlertDialog(
      context,
      loc.mergeSuccessDialogTitle,
      loc.mergeSuccessDialogMessage(
        fileSource.displayName,
        merge.debugSummary(),
      ),
      routeAppend: 'merged',
    );
  }

  @override
  void quickUnlockSetupCanceled() {
    final context = navigatorKey.currentContext;
    if (context == null) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).quickUnlockSetupCanceled),
      ),
    );
  }

  @override
  void autofillCopyNotRemoved() {
    final context = navigatorKey.currentContext;
    if (context == null) {
      return;
    }
    // Not a dialog: the screen which closed the file is about to navigate, and
    // would close the dialog instead of itself.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          AppLocalizations.of(context).databaseAutofillCopyNotRemoved,
        ),
        duration: const Duration(seconds: 10),
      ),
    );
  }
}

/// If the current platform is desktop, override the default platform to
/// a supported platform (iOS for macOS, Android for Linux and Windows).
/// Otherwise, do nothing.
void _setTargetPlatformForDesktop() {
  // this is no longer needed.

  // TargetPlatform? targetPlatform;
  // /*if (AuthPassPlatform.isMacOS) {
  //   targetPlatform = TargetPlatform.iOS;
  // } else */
  // if (AuthPassPlatform.isLinux || AuthPassPlatform.isWindows) {
  //   targetPlatform = TargetPlatform.android;
  // }
  // _logger.info('targetPlatform: $targetPlatform');
  // if (targetPlatform != null) {
  //   debugDefaultTargetPlatformOverride = targetPlatform;
  // }
}

class AuthPassApp extends StatefulWidget {
  const AuthPassApp({
    super.key,
    required this.env,
    required this.navigatorKey,
    required this.deps,
    required this.isFirstRun,
    this.recovery,
    this.pending = const [],
  });

  final Env env;
  final Deps deps;
  final GlobalKey<NavigatorState> navigatorKey;
  final bool isFirstRun;
  final VaultRecovery? recovery;
  final List<RecoveryCopy> pending;
  @visibleForTesting
  static GlobalKey<NavigatorState>? currentNavigatorKey;

  @override
  // ignore: no_logic_in_create_state
  _AuthPassAppState createState() {
    currentNavigatorKey = navigatorKey;
    return _AuthPassAppState();
  }
}

class _AuthPassAppState extends State<AuthPassApp>
    with StreamSubscriberMixin, WidgetsBindingObserver {
  late final Deps _deps = widget.deps;
  AppData? _appData;
  late final FilePickerState _filePickerState = _initFilePickerState();
  final _secureWindow = SecureWindow();
  late final AppLifecycleListener _lifecycleListener;
  AndroidEngineProbe? _engineProbe;
  AndroidPopupSession? _popup;
  final _vaultLock = GlobalKey<AndroidVaultLockState>();
  // Keep the lock session when a font-size change inserts a MediaQuery.
  final _autoLockKey = GlobalKey<AppAutoLockState>();
  late final _elapsed = AuthPassPlatform.isMacOS
      ? macOSElapsed
      : PortableLockClock().now;

  // Register before MaterialApp so system Back cannot pop the hidden editor.
  @override
  Future<bool> didPopRoute() async =>
      _autoLockKey.currentState?.handleBack() ?? false;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) =>
      _autoLockKey.currentState?.blocksNavigation ?? false;

  @override
  void handleCommitBackGesture() {
    _autoLockKey.currentState?.handleBack();
  }

  GlobalKey<NavigatorState>? get _navigatorKey => widget.navigatorKey;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _popup?.dispose();
    _engineProbe?.dispose();
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.env.featureAutoLock) {
      WidgetsBinding.instance.addObserver(this);
    }
    PathUtils.runAppFinished.complete(true);
    if (kDebugMode && AuthPassPlatform.isAndroid) {
      const popup = bool.fromEnvironment('AUTOFILL_POPUP'); // NON-NLS
      const ping = bool.fromEnvironment('AUTOFILL_ENGINE_PROBE'); // NON-NLS
      if (popup) {
        _popup = AndroidPopupSession(
          _deps.kdbxBloc,
          readOnly: AndroidPopupSession.isPicker,
          onLock: (token, forFilePicker) async {
            final lock = _vaultLock.currentState;
            if (lock == null) {
              _deps.kdbxBloc.cancelPendingUnlocks();
              return;
            }
            await lock.lock(token, forFilePicker: forFilePicker);
          },
        );
      } else if (ping) {
        _engineProbe = AndroidEngineProbe(_deps.kdbxBloc);
      }
    }
    unawaited(_deps.kdbxBloc.retryAutofillRemovals());
    _lifecycleListener = AppLifecycleListener(
      onResume: () => unawaited(_deps.kdbxBloc.retryAutofillRemovals()),
    );
    _appData = _deps.appDataBloc.store.cachedValue;
    handleSubscription(
      _deps.appDataBloc.store.onValueChangedAndLoad.listen((appData) {
        if (_appData != appData) {
          setState(() {
            _appData = appData;
          });
        }
      }),
    );
    // One setting, two mechanisms: Android has a window flag for this, iOS
    // needs the native side to cover the window while the system photographs
    // it for the app switcher. Both default to off.
    if (AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS) {
      handleSubscription(
        _deps.appDataBloc.store.onValueChangedAndLoad
            .map((event) => event.secureWindowOrDefault)
            .distinct()
            .listen((secureWindowOrDefault) {
              if (AuthPassPlatform.isAndroid) {
                if (secureWindowOrDefault || AndroidPopupSession.isPicker) {
                  FlutterWindowManager.addFlags(
                    FlutterWindowManager.FLAG_SECURE,
                  );
                } else {
                  FlutterWindowManager.clearFlags(
                    FlutterWindowManager.FLAG_SECURE,
                  );
                }
              } else {
                unawaited(_secureWindow.setSecure(secureWindowOrDefault));
              }
            }),
      );
    }
    if (AuthPassPlatform.isWindows) {
      if (AuthPassPlatform.isWindowsWinAutoUpdate) {
        _logger.info('Initializing winsparkle.');
        initWinSparkle(widget.env);
      } else {
        _logger.info('Disabled winsparkle.');
      }
    }
  }

  FilePickerState _initFilePickerState() {
    // file picker writable currently has only ios, android, macos support.
    if (AuthPassPlatform.isIOS ||
        AuthPassPlatform.isAndroid ||
        AuthPassPlatform.isMacOS) {
      _logger.fine('Register FilePickerWritable listeners.');
      return FilePickerWritable().init()
        ..registerUriHandler((uri) {
          _logger.fine('we have received uri: $uri');
          return false;
        })
        ..registerFileOpenHandler((fileInfo, file) async {
          _logger.fine('got a new fileInfo: $fileInfo');
          Future<void> openRoute() async {
            var i = 0;
            while (_navigatorKey?.currentState == null) {
              _logger.finest('No navigator yet. waiting. $i');
              await Future<void>.delayed(const Duration(milliseconds: 100));
              if (i++ > 100) {
                _logger.warning('Giving up $fileInfo');
                return;
              }
            }
            final bytes = await file.readAsBytes();
            final navigator = _navigatorKey?.currentState;
            if (navigator == null ||
                !navigator.mounted ||
                navigator.context.read<LockActivity?>()?.allowCommand() ==
                    false) {
              return;
            }
            await navigator.push(
              CredentialsScreen.route(
                FileSourceLocal(
                  (const LocalFileSystem()).file(file.path),
                  uuid: AppDataBloc.createUuid(),
                  filePickerIdentifier: fileInfo.toJsonString(),
                  initialCachedContent: FileContent(bytes),
                ),
              ),
            );
          }

          await openRoute();
          return true;
        })
        ..registerErrorEventHandler((errorEvent) async {
          _logger.severe('Error received from file picker. $errorEvent');
          Analytics.trackError(
            ErrorSource.app,
            'FilePickerWritable: $errorEvent',
            false,
          );
          return true;
        });
    } else {
      return FilePickerStateNoop();
    }
  }

  @override
  Widget build(BuildContext context) {
    // TODO generate localizations.
    final view = View.maybeOf(context);
    _logger.fine(
      'Building AuthPass App state. route: '
      '${view?.platformDispatcher.defaultRouteName}',
    );
    return MultiProvider(
      providers: [
        Provider<DiacBloc>(
          create: (context) => _createDiacBloc(),
          dispose: (context, diac) => diac.dispose(),
        ),
        Provider<FilePickerState>.value(value: _filePickerState),
        Provider<Env>.value(value: _deps.env),
        Provider<Deps>.value(value: _deps),
        Provider<Analytics>.value(value: _deps.analytics),
        Provider<CloudStorageBloc>.value(value: _deps.cloudStorageBloc),
        Provider<AppDataBloc>.value(value: _deps.appDataBloc),
        Provider<AuthPassCacheManager>(
          create: (context) => AuthPassCacheManager(
            pathUtils: PathUtils(),
            env: _deps.env,
          ),
          dispose: (context, obj) => obj.store.dispose(),
        ),
        StreamProvider<AppData>(
          create: (context) => _deps.appDataBloc.store.onValueChangedAndLoad,
          initialData: _deps.appDataBloc.store.cachedValue ?? AppData(),
        ),
        ProxyProvider2<AppData, Env, FeatureFlags>(
          update: (_, appData, env, _) {
            if (appData.manualUserType == AppData.manualUserTypeAdmin) {
              return (env.featureFlags.toBuilder()..authpassCloud = true)
                  .build();
            }
            return env.featureFlags;
          },
        ),
        ListenableProxyProvider<FeatureFlags, AuthPassCloudBloc>(
          create: (_) => AuthPassCloudBlocDummy(),
          update: (_, featureFlags, previous) {
            _logger.info('creating AuthPassCloudBloc.');
            if (previous != null &&
                previous is! AuthPassCloudBlocDummy &&
                previous.featureFlags == featureFlags) {
              return previous;
            }
            //            previous?.dispose();
            final bloc = AuthPassCloudBloc(
              env: _deps.env,
              featureFlags: featureFlags,
            );

            _deps.cloudStorageBloc.availableCloudStorage
                .whereType<AuthPassCloudProvider>()
                .firstOrNull
                ?.let((that) => that.authPassCloudBloc = bloc);
            return bloc;
          },
          dispose: (_, prev) {
            prev.dispose();
          },
          // eagerly create bloc so everything is loaded once we
          // get into the context menu
          lazy: false,
        ),
        StreamProvider<KdbxBloc>(
          create: (context) => _deps.kdbxBloc.openedFilesChanged
              .map((_) => _deps.kdbxBloc)
              .doOnData((data) {
                _logger.info('KdbxBloc updated.');
              }),
          updateShouldNotify: (a, b) => true,
          initialData: _deps.kdbxBloc,
        ),
        StreamProvider<OpenedKdbxFiles>.value(
          value: _deps.kdbxBloc.openedFilesChanged,
          initialData: _deps.kdbxBloc.openedFilesChanged.value,
        ),
      ],
      child: MaterialApp(
        navigatorObservers: [AnalyticsNavigatorObserver(_deps.analytics)],
        title: AppConstants.authPass,
        navigatorKey: widget.navigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        debugShowCheckedModeBanner: false,
        theme: _customizeTheme(authPassLightTheme, _appData),
        darkTheme: _customizeTheme(authPassDarkTheme, _appData),
        themeMode: _toThemeMode(_appData?.theme),
        locale: _parseLocale(_appData?.localeOverride),
        //        themeMode: ThemeMode.light,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          final physicalSize = view?.physicalSize;
          _deps.analytics.updateSizes(
            viewportSizeWidth: mq.size.width,
            viewportSizeHeight: mq.size.height,
            displaySizeWidth: physicalSize?.width,
            displaySizeHeight: physicalSize?.height,
            devicePixelRatio: view?.devicePixelRatio,
          );
          final locale = Localizations.localeOf(context);
          final localizations = AppLocalizations.of(context);
          _popup?.localizations = localizations;
          Widget ret = MultiProvider(
            providers: [
              Provider.value(value: FormatUtils(locale: locale.toString())),
              Provider<CommonFields>.value(value: CommonFields(localizations)),
            ],
            child: PlatformMenuBarWrapper(
              navigatorKey: _navigatorKey!,
              child: _popup != null && !_popup!.readOnly
                  ? AndroidVaultLock(
                      key: _vaultLock,
                      navigatorKey: widget.navigatorKey,
                      child: child ?? const SizedBox.shrink(),
                    )
                  : child ?? Container(),
            ),
          );
          if (widget.env.featureAutoLock) {
            ret = AppAutoLock(
              key: _autoLockKey,
              navigatorKey: widget.navigatorKey,
              timeout: (_appData ?? AppData()).idleTimeout,
              now: _elapsed,
              nativeSignals: AuthPassPlatform.isMacOS,
              recovery: widget.recovery,
              pending: widget.pending,
              child: ret,
            );
          }
          if (_appData?.themeFontSizeFactor != null) {
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(
                begin: _appData!.themeFontSizeFactor,
                end: _appData!.themeFontSizeFactor,
              ),
              duration: const Duration(milliseconds: 100),
              builder: (context, value, child) {
                return MediaQuery(
                  data: mq.copyWith(textScaler: TextScaler.linear(value)),
                  child: ret,
                );
              },
            );
          }
          return ret;
        },
        // onNavigationNotification: (notification) {
        //   _logger.fine(
        //       'onNavigationNotification: canHandlePop:${notification.canHandlePop} ()');
        //   SystemNavigator.setFrameworkHandlesBack(notification.canHandlePop);
        //   return true;
        // },
        onGenerateInitialRoutes: (initialRoute) {
          _logger.fine('initialRoute: $initialRoute');
          _deps.analytics.trackScreen(initialRoute);
          _deps.analytics.events.trackLaunch(
            systemBrightness: view?.platformDispatcher.platformBrightness,
          );
          if (startupStopwatch.isRunning) {
            startupStopwatch.stop();
            _deps.analytics.trackTiming(
              'startup',
              startupStopwatch.elapsedMilliseconds,
              category: 'startup',
              label: widget.isFirstRun ? 'startup firstRun' : 'startup run',
            );
          }
          if (AndroidPopupSession.isPicker) {
            return [SelectFileScreen.route()];
          }
          if (widget.pending.isNotEmpty ||
              widget.recovery?.discoveryFailed == true) {
            return [SelectFileScreen.route(skipQuickUnlock: true)];
          }
          if (initialRoute.startsWith(AppConstants.routeOpenFile)) {
            final uri = Uri.parse(initialRoute);
            final token =
                uri.queryParameters[AppConstants.routeOpenFileParamToken];
            if (token != null) {
              return [
                AuthPassCloudLoadFileLaunch.route(token: token),
              ];
            }
            final file =
                uri.queryParameters[AppConstants.routeOpenFileParamFile];
            _logger.finer('uri: $uri /// file: $file');
            return [
              //              MaterialPageRoute<void>(
              //                  builder: (context) => const SelectFileScreen()),
              CredentialsScreen.route(
                FileSourceLocal(
                  (const LocalFileSystem().file(file)),
                  uuid: AppDataBloc.createUuid(),
                ),
              ),
            ];
          }
          return [
            (widget.isFirstRun && widget.env.featureOnboarding
                    ? OnboardingScreen.route()
                    : SelectFileScreen.route())
                as Route<dynamic>,
          ];
        },
        // this is actually never used. But i still have to define it,
        // because of https://github.com/flutter/flutter/blob/f64f6e2b6bf5802f23d6a0e3896541b213be490a/packages/flutter/lib/src/widgets/app.dart#L226-L243
        // (defining a navigatorKey requires defining a `routes`)
        routes: {
          AppConstants.routeOpen: (context) => const SelectFileScreen(),
        },
        //        home: const SelectFileScreen(),
      ),
    );
  }

  // TODO maybe support more than language code?
  Locale? _parseLocale(String? localeString) {
    if (localeString == null) {
      return null;
    }
    final parts = localeString.split(CharConstants.underScore);
    if (parts.length == 1) {
      return Locale(parts[0]);
    }
    return Locale(parts[0], parts[1]);
  }

  ThemeMode? _toThemeMode(AppDataTheme? theme) {
    if (theme == null) {
      return null;
    }
    switch (theme) {
      case AppDataTheme.light:
        return ThemeMode.light;
      case AppDataTheme.dark:
        return ThemeMode.dark;
    }
  }

  ThemeData _customizeTheme(ThemeData theme, AppData? appData) {
    if (appData == null) {
      return theme;
    }

    final visualDensity = appData.themeVisualDensity != null
        ? VisualDensity(
            horizontal: appData.themeVisualDensity!,
            vertical: appData.themeVisualDensity!,
          )
        : theme.visualDensity;
    _logger.fine('appData.themeFontSizeFactor: ${appData.themeFontSizeFactor}');
    //    final textTheme = appData.themeFontSizeFactor != null
    //        ? theme.textTheme.apply(fontSizeFactor: appData.themeFontSizeFactor)
    //        : theme.textTheme;
    return theme.copyWith(
      visualDensity: visualDensity,
      //      textTheme: textTheme,
    );
  }

  DiacBloc _createDiacBloc() {
    final disableOnlineMessages =
        _deps.env.diacDefaultDisabled && _appData!.diacOptIn != true;
    _logger.finest(
      '_createDiacBloc: $disableOnlineMessages = '
      '${_deps.env.diacDefaultDisabled} && ${_appData!.diacOptIn}',
    );
    return DiacBloc(
        opts: DiacOpts(
          endpointUrl: _deps.env.diacEndpoint,
          disableConfigFetch: disableOnlineMessages,
          // always reload after a new start.
          refetchIntervalCold: Duration.zero,
          initialConfig: !disableOnlineMessages || _deps.env.diacHidden
              ? null
              : DiacConfig(
                  updatedAt: DateTime(2020, 5, 18),
                  messages: nonNls([
                    DiacMessage(
                      uuid: 'e7373fa7-a793-4ed5-a2d1-d0a037ad778a',
                      body:
                          'Hello ${widget.env is FDroid ? 'F-Droid user' : 'there'}, thanks for using AuthPass! '
                          'I would love to occasionally display relevant news, surveys, etc (like this one ;), '
                          'no ads, spam, etc). You can disable it anytime.',
                      key: 'ask-opt-in',
                      expression: 'user.days > 0',
                      actions: const [
                        DiacMessageAction(
                          key: 'yes',
                          label: '👍️ Yes, Opt In',
                          url: 'diac:diacOptIn',
                        ),
                        DiacMessageAction(
                          key: 'no',
                          label: 'No, Sorry',
                          url: 'diac:diacNoOptIn',
                        ),
                      ],
                    ),
                  ]),
                ),
          packageInfo: () async =>
              (await _deps.env.getAppInfo()).toDiacPackageInfo(),
        ),
        contextBuilder: () async => nonNls({
          'env': <String, Object>{
            'isDebug': _deps.env.isDebug,
            'isGoogleStore':
                (await _deps.env.getAppInfo()).packageName ==
                    'design.codeux.authpass' &&
                AuthPassPlatform.isAndroid,
            'isIOS': AuthPassPlatform.isIOS,
            'isAndroid': AuthPassPlatform.isAndroid,
            'operatingSystem': AuthPassPlatform.operatingSystem,
          },
          'appData': {
            'manualUserType': _appData?.manualUserType,
          },
        }),
        // TODO: This should probably be translated. Although right now all
        //       messages are english anyway..
        customActions: nonNls({
          'launchReview': (event) async {
            _deps.analytics.trackGenericEvent('review', 'reviewLaunch');
            // writeReview: true keeps what this action did on 1.x, where the
            // write-a-review page was the default. The user asked for it from
            // a message inviting them to review, so the review form is the
            // page they meant, not the listing.
            final outcome = await FlutterStoreListing.instance.openStoreListing(
              writeReview: true,
            );
            // Logged, because the enum is the whole reason for being on 2.x
            // and diac only ever reports the bool. storeIdUnavailable (a wrong
            // id in Env) is reported rather than asserted in release builds,
            // so without this line the one failure that only happens in
            // release is also the one nothing records.
            _logger.fine('openStoreListing() = $outcome');
            if (outcome.isSuccess) {
              return true;
            }
            // Linux and Windows are unsupportedPlatform to a package that
            // knows only the three app stores, so this would otherwise be a
            // dead button there. Env sends them to the store they most likely
            // did install from.
            final fallback = _deps.env.reviewFallbackUri;
            if (fallback == null) {
              return false;
            }
            return await DialogUtils.openUri(fallback);
          },
          'requestReview': (event) async {
            _deps.analytics.trackGenericEvent('review', 'reviewRequest');
            // ReviewFallback.none is the old onlyNative: true -- ask StoreKit
            // and report, never send the user out to the store behind the
            // prompt's back. So no reviewFallbackUri here either, unlike
            // launchReview above: navigating somewhere is the one thing
            // ReviewFallback.none exists to rule out.
            final outcome = await FlutterStoreListing.instance.requestReview(
              fallback: ReviewFallback.none,
            );
            _logger.fine('requestReview() = $outcome');
            return outcome.isSuccess;
          },
          'diacOptIn': (event) async {
            final flushbar = FlushbarHelper.createSuccess(
              message: 'Thanks! 🎉️',
            );
            final route = flushbar_route.showFlushbar<void>(
              context: context,
              flushbar: flushbar,
            );
            unawaited(widget.navigatorKey.currentState?.push<void>(route));
            await _deps.appDataBloc.update(
              (builder, data) => builder.diacOptIn = true,
            );
            return true;
          },
          'diacNoOptIn': (event) async {
            final flushbar = FlushbarHelper.createInformation(
              message:
                  '😢️ Too bad, if you ever change your mind, '
                  'check out the preferences 🙏️.',
            );
            final route = flushbar_route.showFlushbar<void>(
              context: context,
              flushbar: flushbar,
            );
            await widget.navigatorKey.currentState?.push<void>(route);
            return true;
          },
        }),
      )
      ..events.listen((event) {
        _deps.analytics.trackGenericEvent(
          'diac',
          event is DiacEventWithAction
              ? '${event.type.toStringBare()}:${event.action?.key}'
              : event.type.toStringBare(),
          label: event.message.key,
        );
      });
  }
}

class AnalyticsNavigatorObserver extends NavigatorObserver {
  AnalyticsNavigatorObserver(this.analytics);

  final Analytics analytics;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _logger.finest('didPush');
    _sendScreenView(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _sendScreenView(newRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _sendScreenView(previousRoute);
  }

  String _screenNameFor(Route<dynamic>? route) {
    final name = route?.settings.name;
    if (name != null) {
      return name;
    }
    assert(
      (() {
        if (route is PopupRoute) {
          return true;
        }
        _logger.severe(
          'Route does not have a named RouteSettings! $route',
          null,
          StackTrace.current,
        );
        return true;
      })(),
    );
    return (route?.runtimeType).toString(); // NON-NLS
  }

  void _sendScreenView(Route<dynamic>? route) {
    final screenName = _screenNameFor(route);
    analytics.trackScreen(screenName);
  }
}
