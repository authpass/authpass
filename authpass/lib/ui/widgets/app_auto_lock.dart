import 'dart:async';

import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/lock_activity.dart';
// Match the app's navigator and scaffold messenger.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Owns the main navigator's inactivity timer, including time away from the app.
class AppAutoLock extends StatefulWidget {
  const AppAutoLock({
    super.key,
    required this.navigatorKey,
    required this.timeout,
    required this.now,
    this.nativeSignals = false,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final IdleTimeout timeout;
  final Duration Function() now;
  final bool nativeSignals;
  final Widget child;

  @override
  AppAutoLockState createState() => AppAutoLockState();
}

class AppAutoLockState extends State<AppAutoLock> with WidgetsBindingObserver {
  @NonNls
  static const _channel = MethodChannel('app.authpass/auto_lock');
  final _session = VaultLockSession<KdbxFile>();
  late final _idle = InactivityLock(
    now: widget.now,
    onLock: _lock,
    timeout: widget.timeout,
  );
  late final _activity = LockActivity(
    lock: _idle.manualLock,
    userEdit: _idle.interaction,
    allowCommand: () => !blocksNavigation,
    canAutofill: () =>
        mounted &&
        !blocksNavigation &&
        context.read<KdbxBloc>().openedFilesKdbx.isNotEmpty,
  );
  late final StreamSubscription<bool> _files;
  GlobalKey<NavigatorState>? _verificationKey;
  AutoLockNotice? _notice;
  int _generation = 0;
  bool _hidden = false;
  bool _closing = false;
  bool get _blocked => _closing || _session.token != null;

  bool get blocksNavigation {
    _idle.checkDeadline();
    return _blocked || _hidden;
  }

  bool handleBack() {
    if (!blocksNavigation) {
      return false;
    }
    final navigator = _verificationKey?.currentState;
    if (navigator != null && navigator.canPop()) {
      unawaited(navigator.maybePop());
    }
    return true;
  }

  @override
  @NonNls
  void initState() {
    super.initState();
    final bloc = context.read<KdbxBloc>();
    var wasOpen = bloc.openedFilesKdbx.isNotEmpty;
    _idle.vaultsChanged(open: wasOpen);
    _files = bloc.openedFilesChanged
        .map((files) => files.length > 0)
        .distinct()
        .listen((open) {
          if (open == wasOpen) {
            return;
          }
          wasOpen = open;
          _idle.vaultsChanged(open: open);
          if (open && !_blocked) {
            _afterUnlock();
          } else if (!open && !_closing) {
            _activity.invalidate();
          }
        });
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null) {
      didChangeAppLifecycleState(lifecycle);
    }
    FocusManager.instance.addEarlyKeyEventHandler(_key);
    if (widget.nativeSignals) {
      _channel.setMethodCallHandler(_platformEvent);
      unawaited(_channel.invokeMethod<void>('start'));
    }
  }

  @override
  void didUpdateWidget(AppAutoLock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.timeout != oldWidget.timeout) {
      // Changing the deadline can lock synchronously and navigate.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _idle.setTimeout(widget.timeout);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _idle.setForeground(state == AppLifecycleState.resumed);
    // Keep visible desktop windows readable on ordinary focus loss.
    final hidden =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    if (_hidden != hidden) {
      setState(() => _hidden = hidden);
    }
  }

  @NonNls
  Future<bool> _platformEvent(MethodCall call) async {
    switch (call.method) {
      case 'lock':
        _idle.systemLock();
      case 'sleep':
        _idle.sleep();
      case 'check':
        _idle.checkDeadline();
      default:
        throw MissingPluginException();
    }
    // Keep the native shield until the protected navigator has painted.
    await WidgetsBinding.instance.endOfFrame;
    return mounted;
  }

  KeyEventResult _key(KeyEvent event) {
    if (event is KeyDownEvent && !_idle.interaction()) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _lock(LockReason reason) {
    final bloc = context.read<KdbxBloc>();
    final token = ++_generation;
    bloc.cancelPendingUnlocks();
    if (_closing) {
      _activity.invalidate();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final action = _session.lock(
      token,
      hasVault: bloc.openedFilesKdbx.isNotEmpty,
      preserve: bloc.preserveOnLock,
    );
    if (action == VaultLockAction.close) {
      _closing = true;
    }
    _activity.invalidate();
    if (action != VaultLockAction.resetPrompt) {
      _notice ??= AutoLockNotice(
        reason: reason,
        timeout: _idle.timeout,
        retained: action == VaultLockAction.reauthenticate,
      );
    }
    switch (action) {
      case VaultLockAction.resetPrompt:
        return;
      case VaultLockAction.close:
        unawaited(_close(bloc));
      case VaultLockAction.reauthenticate:
        setState(() => _verificationKey = GlobalKey<NavigatorState>());
    }
  }

  void _afterUnlock() {
    final notice = _notice;
    _notice = null;
    _verificationKey = null;
    if (notice == null || notice.reason != LockReason.inactivity) {
      return;
    }
    final token = _generation;
    bool current() =>
        mounted &&
        !blocksNavigation &&
        token == _generation &&
        context.read<KdbxBloc>().openedFilesKdbx.isNotEmpty;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!current()) {
        return;
      }
      final loc = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(loc.autoLockedIdle(notice.timeout.storedMinutes)),
          action: SnackBarAction(
            label: loc.changeLockTimeout,
            onPressed: () {
              if (current()) {
                unawaited(
                  widget.navigatorKey.currentState?.push(
                    PreferencesScreen.route(),
                  ),
                );
              }
            },
          ),
        ),
      );
    });
    // Reopening a clean vault may emit between frames without a rebuild.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _close(KdbxBloc bloc) async {
    setState(() {});
    final notice = _notice;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..removeCurrentSnackBar()
      ..clearMaterialBanners()
      ..removeCurrentMaterialBanner();
    await bloc.closeAllFiles(clearQuickUnlock: false);
    if (!mounted) {
      return;
    }
    unawaited(
      widget.navigatorKey.currentState!.pushAndRemoveUntil<void>(
        PageRouteBuilder<void>(
          settings: const RouteSettings(name: '/lock'), // NON-NLS
          transitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => LockedScreen(
            notice: notice?.reason == LockReason.manual ? null : notice,
          ),
        ),
        (_) => false,
      ),
    );
    setState(() => _closing = false);
  }

  Widget _verification(BuildContext context, StateSetter refresh, int token) {
    final bloc = context.watch<KdbxBloc>();
    final next = bloc.openedFiles.values
        .where((vault) => !_session.isVerified(vault.kdbxFile))
        .firstOrNull;
    if (next == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final file = next.kdbxFile;
    return CredentialsScreen(
      key: ObjectKey(file),
      kdbxFilePath: next.fileSource,
      lockNotice: _notice,
      verifyDraft: (password, keyFile) {
        if (token != _session.token ||
            !bloc.verifyForResume(file, password, keyFile)) {
          return false;
        }
        refresh(() => _session.verify(token, file));
        if (bloc.openedFilesKdbx.every(_session.isVerified)) {
          final resumed = _idle.resumeDrafts(
            () => _session.resume(token, bloc.openedFilesKdbx),
          );
          if (resumed) {
            _afterUnlock();
            setState(() {});
          } else {
            _session.restart(token);
          }
        }
        return true;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final token = _session.token;
    return Listener(
      onPointerDown: (event) {
        // The hit test can still refer to the previous unlocked frame.
        if (!_idle.interaction()) {
          WidgetsBinding.instance.cancelPointer(event.pointer);
        }
      },
      onPointerSignal: (_) => _idle.interaction(),
      onPointerPanZoomStart: (_) => _idle.interaction(),
      onPointerMove: (event) {
        if (event.down) {
          _idle.interaction();
        }
      },
      child: ListenableProvider.value(
        value: _activity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: _blocked,
              child: Offstage(
                offstage: _blocked || _hidden,
                child: widget.child,
              ),
            ),
            if (_closing) ...[
              const ColoredBox(color: Colors.black),
            ],
            if (token != null) ...[
              // Keep private messages, dialogs and actions on the hidden tree.
              ScaffoldMessenger(
                child: HeroControllerScope.none(
                  child: Navigator(
                    key: _verificationKey,
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => StatefulBuilder(
                        builder: (context, refresh) =>
                            _verification(context, refresh, token),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (_hidden) ...[
              const ModalBarrier(dismissible: false, color: Colors.black),
            ],
          ],
        ),
      ),
    );
  }

  @override
  @NonNls
  void dispose() {
    if (widget.nativeSignals) {
      _channel.setMethodCallHandler(null);
      unawaited(_channel.invokeMethod<void>('stop'));
    }
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_files.cancel());
    _idle.dispose();
    _activity.dispose();
    super.dispose();
  }
}
