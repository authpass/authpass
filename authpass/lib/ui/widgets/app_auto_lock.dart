import 'dart:async';

import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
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
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final IdleTimeout timeout;
  final Duration Function() now;
  final Widget child;

  @override
  State<AppAutoLock> createState() => _AppAutoLockState();
}

class _AppAutoLockState extends State<AppAutoLock> with WidgetsBindingObserver {
  @NonNls
  static const _channel = MethodChannel('app.authpass/auto_lock');
  final _session = VaultLockSession<KdbxFile>();
  late final _idle = InactivityLock(
    now: widget.now,
    onLock: _lock,
    timeout: widget.timeout,
  );
  late final _activity = LockActivity(
    lock: _idle.systemLock,
    userEdit: _idle.interaction,
    allowCommand: () {
      _idle.checkDeadline();
      return !_blocked;
    },
  );
  late final StreamSubscription<bool> _files;
  int _generation = 0;
  bool _closing = false;
  bool get _blocked => _closing || _session.token != null;

  @override
  @NonNls
  void initState() {
    super.initState();
    final bloc = context.read<KdbxBloc>();
    _idle.vaultsChanged(open: bloc.openedFilesKdbx.isNotEmpty);
    _files = bloc.openedFilesChanged
        .map((files) => files.length > 0)
        .distinct()
        .listen((open) => _idle.vaultsChanged(open: open));
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null) {
      didChangeAppLifecycleState(lifecycle);
    }
    FocusManager.instance.addEarlyKeyEventHandler(_key);
    _channel.setMethodCallHandler(_platformEvent);
    unawaited(_channel.invokeMethod<void>('start'));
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
  }

  @NonNls
  Future<bool> _platformEvent(MethodCall call) async {
    switch (call.method) {
      case 'lock':
        _idle.systemLock();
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

  void _lock() {
    final bloc = context.read<KdbxBloc>();
    final token = ++_generation;
    _activity.resetCredentials();
    bloc.cancelPendingUnlocks();
    if (_closing) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final action = _session.lock(
      token,
      hasVault: bloc.openedFilesKdbx.isNotEmpty,
      preserve: bloc.preserveOnLock,
    );
    switch (action) {
      case VaultLockAction.resetPrompt:
        return;
      case VaultLockAction.close:
        unawaited(_close(bloc));
      case VaultLockAction.reauthenticate:
        setState(() {});
    }
  }

  Future<void> _close(KdbxBloc bloc) async {
    setState(() => _closing = true);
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
          pageBuilder: (_, _, _) => LockedScreen(),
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
              child: Offstage(offstage: _blocked, child: widget.child),
            ),
            if (_closing) ...[
              const ColoredBox(color: Colors.black),
            ],
            if (token != null) ...[
              // Keep private messages, dialogs and actions on the hidden tree.
              ScaffoldMessenger(
                child: HeroControllerScope.none(
                  child: Navigator(
                    key: ValueKey(token),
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
          ],
        ),
      ),
    );
  }

  @override
  @NonNls
  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_channel.invokeMethod<void>('stop'));
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_files.cancel());
    _idle.dispose();
    _activity.dispose();
    super.dispose();
  }
}
