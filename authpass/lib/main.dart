import 'dart:async';

import 'package:another_flushbar/flushbar_helper.dart';
import 'package:another_flushbar/flushbar_route.dart' as flushbar_route;
import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/autofill/engine_probe.dart';
import 'package:authpass/autofill/mac_passkeys.dart';
import 'package:authpass/autofill/waiting_passkeys.dart';
import 'package:authpass/autofill/windows_passkeys.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_code.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/stub.dart'
    if (dart.library.io) 'package:authpass/browser/main.dart'
    as chrome;
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_authpass_cloud.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/env/fdroid.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/cloud/cloud_link_screen.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/onboarding/onboarding.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/android_vault_lock.dart';
import 'package:authpass/ui/widgets/auto_lock.dart';
import 'package:authpass/ui/widgets/platform_menu_bar.dart';
import 'package:authpass/ui/widgets/sane_view_insets.dart';
import 'package:authpass/ui/widgets/savefile/save_csv_export.dart';
import 'package:authpass/ui/widgets/utils/old_material_bridge.dart';
import 'package:authpass/ui/widgets/windows_passkey_layer.dart';
import 'package:authpass/utils/cache_manager.dart';
import 'package:authpass/utils/cloud_links.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/diac_utils.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/file_picker_writable_noop.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/logging_utils.dart';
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
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:flutter_store_listing/flutter_store_listing.dart';
import 'package:flutter_windowmanager/flutter_windowmanager.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:material_ui/material_ui.dart';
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
  // The log file would leave out what is in quotes, which Windows adds.
  final osVersion = AuthPassPlatform.operatingSystemVersion.replaceAll(
    nonNls('"'),
    CharConstants.empty,
  );
  _logger.info(
    'Initialized logger. '
    '(${AuthPassPlatform.operatingSystem}, $osVersion) ${startupStopwatch.elapsedMilliseconds}',
  );
  if (!AuthPassPlatform.isWeb) {
    // The locations can contain the name of the user.
    _logger.fine('${AuthPassPlatform.debugInfo()}');
    unawaited(
      Future<dynamic>.delayed(const Duration(seconds: 10)).then((
        dynamic value,
      ) async {
        _logger.info('DeviceInfo: ${await LoggingUtils.getDebugDeviceInfo()}');
      }),
    );
  }

  final navigatorKey = GlobalKey<NavigatorState>();

  Analytics? analytics;
  if (env.overrideFlutterOnError) {
    FlutterError.onError = (errorDetails) {
      _logger.shout(
        'Unhandled Flutter framework (${errorDetails.library}) error.',
        errorDetails.exception,
        errorDetails.stack,
      );
      _logger.fine(errorDetails.summary.toString());
      analytics?.trackError(ErrorSource.flutter);
    };
  }

  FutureTaskStateMixin.defaultShowErrorDialog = (error) {
    navigatorKey.currentState?.overlay?.context.let((context) {
      if (error.error case StorageUnreachableException(:final nameOnScreen)) {
        DialogUtils.showNoConnection(
          context,
          AppLocalizations.of(context).noConnectionText(nameOnScreen),
        );
        return;
      }
      // All tasks which need a key also save.
      if (error.error
          case final Object cause && StoredFileUnreadableException() ||
              final Object cause && NotEnoughMemoryException()) {
        DialogUtils.showSaveError(context, cause);
        return;
      }
      DialogUtils.showErrorDialog(
        context,
        error.title,
        error.message,
        error: error.error as Object?,
        // The title has what the progress says, which can name a file.
        reportTitle: AppLocalizations.of(context).genericErrorDialogTitle,
      );
    });
  };

  PlatformDispatcher.instance.onError = (error, stackTrace) {
    _logger.shout('Unhandled error in app.', error, stackTrace);
    final errorString = error is Exception
        ? error.toStringWithCause()
        : error.toString();
    analytics?.trackError(ErrorSource.dart);
    navigatorKey.currentState?.overlay?.context.let((context) {
      if (error is StoredFileUnreadableException) {
        DialogUtils.showSaveError(context, error);
        return;
      }
      if (error is StorageUnreachableException) {
        DialogUtils.showNoConnection(
          context,
          AppLocalizations.of(context).noConnectionText(error.nameOnScreen),
        );
        return;
      }
      String? message = 'Unexpected error: $errorString'; // NON-NLS
      try {
        message = AppLocalizations.of(context).unexpectedError(errorString);
      } catch (e, stackTrace) {
        _logger.fine('Error while localizing error message', e, stackTrace);
      }
      DialogUtils.showErrorDialog(context, null, message, error: error);
    });
    return true;
  };

  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  shrinkUnusedIconFonts();
  if (AuthPassPlatform.isAndroid) {
    await AndroidPopupSession.initialize();
  }
  final deps = Deps(env: env, autofillOnly: AndroidPopupSession.isAutofill);
  if (!AndroidPopupSession.isAutofill) {
    // The main app can be in the middle of an export.
    unawaited(CsvExportFile.deleteTemporaryFiles());
    unawaited(PathUtils().deleteOldTempFiles());
  }
  deps.kdbxBloc.delegate = KdbxBlocDelegateHandler(navigatorKey);
  final appData = await deps.appDataBloc.store.load();
  analytics = deps.analytics;
  final fromAutoFill = AndroidPopupSession.isAutofill;
  unawaited(deps.analytics.start(appData, fromAutoFill: fromAutoFill));
  if (!fromAutoFill && appData.onboardingStep != null) {
    // The start above reports it, once.
    unawaited(
      deps.appDataBloc.update((builder, _) => builder.onboardingStep = null),
    );
  }
  final app = AuthPassApp(
    env: env,
    deps: deps,
    navigatorKey: navigatorKey,
    isFirstRun: appData.isFirstRun,
  );
  runApp(
    SaneViewInsets(
      child: env.featureChromeAutofill
          ? chrome.attach(deps.kdbxBloc, navigatorKey, app)
          : app,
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
  void quickUnlockSetupFailed() {
    final context = navigatorKey.currentContext;
    if (context == null) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).quickUnlockSetupFailed),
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

  @override
  void passwordChangeConfirmed(FileSource fileSource) {
    final context = navigatorKey.currentContext;
    if (context == null) {
      return;
    }
    final loc = AppLocalizations.of(context);
    // Whoever misses this keeps trying the old password.
    DialogUtils.showSimpleAlertDialog(
      context,
      loc.changeMasterPasswordScreenTitle,
      loc.changeMasterPasswordConfirmed(fileSource.displayName),
      barrierDismissible: false,
      routeAppend: 'passwordChangeConfirmed',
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
  });

  final Env env;
  final Deps deps;
  final GlobalKey<NavigatorState> navigatorKey;
  final bool isFirstRun;
  @visibleForTesting
  static GlobalKey<NavigatorState>? currentNavigatorKey;

  @override
  // ignore: no_logic_in_create_state
  _AuthPassAppState createState() {
    currentNavigatorKey = navigatorKey;
    return _AuthPassAppState();
  }
}

class _AuthPassAppState extends State<AuthPassApp> with StreamSubscriberMixin {
  late final Deps _deps = widget.deps;
  AppData? _appData;
  late final FilePickerState _filePickerState = _initFilePickerState();
  final _secureWindow = SecureWindow();
  late final AppLifecycleListener _lifecycleListener;
  AndroidEngineProbe? _engineProbe;
  AndroidPopupSession? _popup;

  /// The language of AuthPass, once it shows something.
  String? _languageTag;
  MacPasskeys? _macPasskeys;
  WindowsPasskeys? _windowsPasskeys;
  late final _waitingPasskeys = WaitingPasskeys(
    _deps.kdbxBloc,
    onProblem: _newPasskeyProblem,
    askForVault: _askForVaultOfPasskey,
  );
  final _vaultLock = GlobalKey<AndroidVaultLockState>();

  /// It stays locked when another text size changes what is around it.
  final _autoLock = GlobalKey();

  GlobalKey<NavigatorState>? get _navigatorKey => widget.navigatorKey;

  /// Shows the page about AutoFill, if Android opened AuthPass for that.
  Future<void> _showAutofillSettings() async {
    if (!AuthPassPlatform.isAndroid ||
        AndroidPopupSession.isAutofill ||
        !await AndroidPopupSession.takeAutofillSettings()) {
      return;
    }
    final navigator = _navigatorKey?.currentState;
    if (navigator == null ||
        (PreferencesScreen.fromSystem?.isCurrent ?? false)) {
      return;
    }
    final navigation = AppNavigation.current;
    if (navigation != null && !navigator.canPop()) {
      navigation.showSection(AppSection.settings);
      navigation.showSettingsPage(SettingsPage.autofill);
      return;
    }
    final page = PreferencesScreen.route(page: SettingsPage.autofill);
    PreferencesScreen.fromSystem = page;
    await navigator.push(page);
  }

  @override
  void dispose() {
    _popup?.dispose();
    _macPasskeys?.dispose();
    _windowsPasskeys?.dispose();
    _waitingPasskeys.dispose();
    _engineProbe?.dispose();
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<bool?> _askForVaultOfPasskey(String website, String vaultName) async {
    final context = _navigatorKey?.currentContext;
    if (context == null) {
      return null;
    }
    final loc = AppLocalizations.of(context);
    return DialogUtils.showConfirmDialogOrNull(
      context: context,
      params: ConfirmDialogParams(
        title: loc.newPasskeyVaultTitle,
        content: loc.newPasskeyVaultBody(website, vaultName),
        positiveButtonText: loc.newPasskeyVaultAdd,
        negativeButtonText: loc.newPasskeyVaultNotNow,
      ),
    );
  }

  void _newPasskeyProblem(WaitingPasskeyProblem problem, String vaultName) {
    final context = _navigatorKey?.currentContext;
    if (context == null) {
      return;
    }
    final loc = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          switch (problem) {
            WaitingPasskeyProblem.notSaved => loc.newPasskeyNotSaved(vaultName),
            WaitingPasskeyProblem.notAllowed => loc.newPasskeyNotAllowed(
              vaultName,
            ),
            WaitingPasskeyProblem.unreadable => loc.newPasskeyUnreadable,
          },
        ),
        duration: const Duration(seconds: 10),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    PathUtils.runAppFinished.complete(true);
    if (AuthPassPlatform.isAndroid) {
      const ping = bool.fromEnvironment('AUTOFILL_ENGINE_PROBE'); // NON-NLS
      if (AndroidPopupSession.isLauncher || AndroidPopupSession.isPicker) {
        _popup = AndroidPopupSession(
          _deps.kdbxBloc,
          readOnly: AndroidPopupSession.isPicker,
          request: AndroidPopupSession.unlockRequest,
          onLock: (token, forFilePicker) async {
            final lock = _vaultLock.currentState;
            if (lock == null) {
              _deps.kdbxBloc.cancelPendingUnlocks();
              return;
            }
            await lock.lock(token, forFilePicker: forFilePicker);
          },
          onSave: _deps.analytics.events.trackAutofillSave,
          onEdit: (entry) => MainAppScaffold.editEntry(
            _navigatorKey?.currentState,
            entry,
          ),
        );
      } else if (kDebugMode && ping) {
        _engineProbe = AndroidEngineProbe(_deps.kdbxBloc);
      }
    }
    if (AuthPassPlatform.isMacOS) {
      final passkeys = _macPasskeys = MacPasskeys(_deps.kdbxBloc);
      unawaited(passkeys.start());
    }
    if (AuthPassPlatform.isWindows) {
      final passkeys = _windowsPasskeys = WindowsPasskeys(_deps.kdbxBloc);
      _deps.kdbxBloc.onAutofillChanged = passkeys.publish;
      unawaited(passkeys.start());
    }
    unawaited(_deps.kdbxBloc.refreshAutofill());
    _waitingPasskeys.start();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_showAutofillSettings()),
    );
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        unawaited(_deps.kdbxBloc.refreshAutofill());
        unawaited(_macPasskeys?.listen());
        unawaited(_windowsPasskeys?.refresh());
        unawaited(_waitingPasskeys.resume());
        unawaited(_showAutofillSettings());
        unawaited(_deps.analytics.collectAutofillOutcomes());
        unawaited(
          _navigatorKey?.currentContext
              ?.read<AuthPassCloudBloc>()
              .checkSignIn(),
        );
        if (!AndroidPopupSession.isAutofill) {
          // Its timer stands still while the app or the device sleeps.
          unawaited(PathUtils().deleteOldTempFiles());
        }
      },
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
    // it for the app switcher. Both default to off. The windows of AutoFill on
    // Android are protected until they know the setting.
    if (AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS) {
      handleSubscription(
        _deps.appDataBloc.store.onValueChangedAndLoad
            .map((event) => event.secureWindowOrDefault)
            .distinct()
            .listen((secureWindowOrDefault) {
              if (AuthPassPlatform.isAndroid) {
                if (secureWindowOrDefault) {
                  FlutterWindowManager.addFlags(
                    FlutterWindowManager.FLAG_SECURE,
                  );
                } else {
                  FlutterWindowManager.clearFlags(
                    FlutterWindowManager.FLAG_SECURE,
                  );
                }
                if (AndroidPopupSession.isLauncher) {
                  unawaited(
                    AndroidPopupSession.allowScreenshots(
                      !secureWindowOrDefault,
                    ),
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

  /// Returns whether it is a link from an email for signing in.
  bool _takeCloudLink(Uri uri) {
    final link = CloudSignInLink.parse(uri);
    if (link != null) {
      unawaited(_openCloudLink(link));
    }
    return link != null;
  }

  /// Somebody said on another device that this one was lost. From now on, only
  /// the master password opens the vaults.
  Future<void> _lockLostDevice() async {
    await _deps.kdbxBloc.closeAllFiles(clearQuickUnlock: true);
    // This can happen before there is anything on the screen.
    unawaited(_tellAboutLostDevice());
  }

  Future<void> _tellAboutLostDevice() async {
    final context = await _firstContext();
    if (context == null || !context.mounted) {
      return;
    }
    unawaited(SelectFileScreen.navigate(context));
    final loc = AppLocalizations.of(context);
    await DialogUtils.showUntilClosed(
      Navigator.of(context),
      title: loc.cloudLostTitle,
      text: loc.cloudLostText,
      routeAppend: 'cloudLost',
    );
  }

  /// Waits a moment for the navigator, as AuthPass can have just started.
  Future<BuildContext?> _firstContext() async {
    for (var i = 0; i < 100; i++) {
      final context = _navigatorKey?.currentContext;
      if (context != null && context.mounted) {
        return context;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return null;
  }

  /// The link can also be what starts AuthPass.
  Future<void> _openCloudLink(CloudSignInLink link) async {
    final context = await _firstContext();
    if (context == null || !context.mounted) {
      _logger.warning('Giving up on a link.');
      return;
    }
    if (!context.read<AuthPassCloudBloc>().handOver(link)) {
      await Navigator.of(context).push(CloudLinkScreen.route(link));
    }
  }

  FilePickerState _initFilePickerState() {
    // file picker writable currently has only ios, android, macos support.
    if (AuthPassPlatform.isIOS ||
        AuthPassPlatform.isAndroid ||
        AuthPassPlatform.isMacOS) {
      _logger.fine('Register FilePickerWritable listeners.');
      if (AuthPassPlatform.isIOS) {
        unawaited(CloudLinks().listen(_takeCloudLink));
      }
      return FilePickerWritable().init()
        ..registerUriHandler((uri) {
          // It can contain the code of a cloud storage sign-in.
          _logger.fine('we have received a uri');
          return _takeCloudLink(uri);
        })
        ..registerFileOpenHandler((fileInfo, file) async {
          _logger.fine('got a new fileInfo: $fileInfo');
          Future<void> openRoute() async {
            var i = 0;
            while (_navigatorKey?.currentState == null) {
              _logger.finest('No navigator yet. waiting. $i');
              await Future<void>.delayed(const Duration(milliseconds: 100));
              if (i++ > 100) {
                _logger.warning('Giving up on the file to open.');
                return;
              }
            }
            await _navigatorKey!.currentState!.push(
              CredentialsScreen.route(
                FileSourceLocal(
                  (const LocalFileSystem()).file(file.path),
                  uuid: AppDataBloc.createUuid(),
                  filePickerIdentifier: fileInfo.toJsonString(),
                  initialCachedContent: FileContent(await file.readAsBytes()),
                ),
              ),
            );
          }

          await openRoute();
          return true;
        })
        ..registerErrorEventHandler((errorEvent) async {
          _logger.severe('Error received from file picker. $errorEvent');
          _deps.analytics.trackError(ErrorSource.app);
          return true;
        });
    } else {
      return FilePickerStateNoop();
    }
  }

  @override
  Widget build(BuildContext context) {
    // TODO generate localizations.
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
        StreamProvider<CloudStorageBloc>(
          create: (_) => _deps.cloudStorageBloc.accountsChanged.map(
            (_) => _deps.cloudStorageBloc,
          ),
          updateShouldNotify: (_, _) => true,
          initialData: _deps.cloudStorageBloc,
        ),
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
              language: () => _languageTag,
              // What AutoFill opens can't change what AuthPass has stored.
              onLost: AndroidPopupSession.isAutofill ? null : _lockLostDevice,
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
        ListenableProvider<WindowsPasskeys?>.value(value: _windowsPasskeys),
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
        locale: _appData?.locale,
        //        themeMode: ThemeMode.light,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          final locale = Localizations.localeOf(context);
          final localizations = AppLocalizations.of(context);
          _languageTag = locale.toLanguageTag();
          _popup
            ?..localizations = localizations
            ..searchFields = _appData?.searchFields;
          final Widget ret = OldMaterialBridge(
            child: MultiProvider(
              providers: [
                Provider.value(value: FormatUtils(locale: locale.toString())),
                Provider<CommonFields>.value(
                  value: CommonFields(localizations),
                ),
              ],
              child: PlatformMenuBarWrapper(
                navigatorKey: _navigatorKey!,
                child: _popup != null && !_popup!.readOnly
                    ? AndroidVaultLock(
                        key: _vaultLock,
                        navigatorKey: widget.navigatorKey,
                        child: child ?? const SizedBox.shrink(),
                      )
                    : AuthPassPlatform.isMacOS
                    ? AutoLock(
                        key: _autoLock,
                        navigatorKey: widget.navigatorKey,
                        timeout: (_appData ?? AppData()).idleTimeout,
                        child: child ?? const SizedBox.shrink(),
                      )
                    : _windowsPasskeys != null
                    ? WindowsPasskeyLayer(
                        passkeys: _windowsPasskeys!,
                        child: child ?? const SizedBox.shrink(),
                      )
                    : child ?? Container(),
              ),
            ),
          );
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
          if (startupStopwatch.isRunning) {
            startupStopwatch.stop();
            _deps.analytics.trackTiming(
              'startup',
              startupStopwatch.elapsedMilliseconds,
            );
          }
          if (AndroidPopupSession.isPicker) {
            return [SelectFileScreen.route()];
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
    );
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
