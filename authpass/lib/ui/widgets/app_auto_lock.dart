import 'dart:async';

import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/group_edit.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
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
    this.recovery,
    this.pending = const [],
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final IdleTimeout timeout;
  final Duration Function() now;
  final bool nativeSignals;
  final VaultRecovery? recovery;
  final List<RecoveryCopy> pending;
  final Widget child;

  @override
  AppAutoLockState createState() => AppAutoLockState();
}

class AppAutoLockState extends State<AppAutoLock> with WidgetsBindingObserver {
  @NonNls
  static const _channel = MethodChannel('app.authpass/auto_lock');
  var _session = VaultLockSession<KdbxFile>();
  RecoveryAttempt? _attempt;
  bool _fallback = false;
  late final _idle = InactivityLock(
    now: widget.now,
    onLock: _lock,
    timeout: widget.timeout,
  );
  late final _activity = LockActivity(
    recovery: widget.recovery,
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
  bool get _blocked => _closing || _session.token != null || _attempt != null;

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
    if (widget.pending.isNotEmpty) {
      _attempt = RecoveryAttempt(
        widget.recovery!,
        widget.pending,
        startup: true,
      );
      _verificationKey = GlobalKey<NavigatorState>();
    }
    if (widget.recovery?.discoveryFailed == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context).lockRecoveryUnavailable,
              ),
            ),
          );
        }
      });
    }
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
    if (_attempt != null) {
      _attempt!.reset();
      _activity.invalidate();
      setState(() => _verificationKey = GlobalKey<NavigatorState>());
      return;
    }
    final alreadyLocked = _session.token != null;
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
        if (!alreadyLocked && widget.recovery != null) {
          unawaited(_seal(widget.recovery!));
        } else {
          setState(() => _verificationKey = GlobalKey<NavigatorState>());
        }
    }
  }

  Future<void> _seal(VaultRecovery recovery) async {
    setState(() => _closing = true);
    final List<RecoveryCopy> copies;
    try {
      copies = await recovery.seal();
    } on Object {
      // Do not log exceptions that might contain field values or paths.
      if (mounted) {
        setState(() {
          _fallback = true;
          _closing = false;
          _verificationKey = GlobalKey<NavigatorState>();
        });
      }
      return;
    }
    if (!mounted) {
      return;
    }
    _session = VaultLockSession<KdbxFile>();
    if (copies.isEmpty) {
      final notice = _notice!;
      _notice = AutoLockNotice(
        reason: notice.reason,
        timeout: notice.timeout,
        retained: false,
      );
      _showClosed();
      return;
    }
    _attempt = RecoveryAttempt(recovery, copies);
    _clearMessages();
    _replaceEditor(const SizedBox.shrink());
    setState(() {
      _verificationKey = GlobalKey<NavigatorState>();
      _closing = false;
    });
  }

  void _replaceEditor(Widget page) {
    unawaited(
      widget.navigatorKey.currentState!.pushAndRemoveUntil<void>(
        PageRouteBuilder<void>(
          settings: const RouteSettings(name: '/lock'), // NON-NLS
          transitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => page,
        ),
        (_) => false,
      ),
    );
  }

  Widget _recover(BuildContext context, RecoveryAttempt attempt) {
    final loc = AppLocalizations.of(context);
    final token = _generation;
    final copy = attempt.next;
    final notice = _notice;
    return CredentialsScreen(
      key: ObjectKey(copy),
      kdbxFilePath: copy.source,
      verificationError: loc.lockRecoveryError,
      lockNotice: Column(
        children: [
          AutoLockNotice(
            reason: notice?.reason ?? LockReason.manual,
            timeout: notice?.timeout ?? widget.timeout,
            retained: true,
            recoveryMessage: loc.lockRecoveryReady,
          ),
          TextButton(
            onPressed: () {
              if (token != _generation ||
                  _attempt != attempt ||
                  !_idle.interaction()) {
                return;
              }
              if (attempt.deferCurrent()) {
                _generation++;
                _advanceRecovery(attempt);
                return;
              }
              attempt.reset();
              _generation++;
              _replaceEditor(const SelectFileScreen(skipQuickUnlock: true));
              setState(() {
                _attempt = null;
                _notice = null;
                _verificationKey = null;
              });
            },
            child: Text(loc.lockRecoveryLater),
          ),
        ],
      ),
      verifyDraft: (password, keyFile) async {
        final verified = await attempt.unlock(password, keyFile);
        if (!mounted ||
            token != _generation ||
            _attempt != attempt ||
            !verified) {
          return false;
        }
        if (!_idle.interaction()) {
          if (token == _generation) {
            attempt.reset();
            setState(() => _verificationKey = GlobalKey<NavigatorState>());
          }
          return false;
        }
        _advanceRecovery(attempt);
        return true;
      },
    );
  }

  void _advanceRecovery(RecoveryAttempt attempt) {
    if (!attempt.complete) {
      setState(() => _verificationKey = GlobalKey<NavigatorState>());
      return;
    }
    final editors = attempt.install();
    _attempt = null;
    final navigator = widget.navigatorKey.currentState!;
    unawaited(
      navigator.pushAndRemoveUntil(MainAppScaffold.route(), (_) => false),
    );
    for (final editor in editors) {
      final object = editor.object;
      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(
            settings: const RouteSettings(
              name: '/recovered-editor',
            ), // NON-NLS
            builder: (_) => KeyboardHandler(
              systemWideShortcuts: false,
              child: object is KdbxEntry
                  ? EntryDetailsScreen(
                      entry: object,
                      recovered: editor.fields,
                    )
                  : GroupEditScreen(
                      group: object as KdbxGroup,
                      recovered: true,
                    ),
            ),
          ),
        ),
      );
    }
    _afterUnlock();
    setState(() {});
  }

  void _afterUnlock() {
    final notice = _notice;
    _fallback = false;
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

  void _clearMessages() {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..removeCurrentSnackBar()
      ..clearMaterialBanners()
      ..removeCurrentMaterialBanner();
  }

  Future<void> _close(KdbxBloc bloc) async {
    setState(() {});
    await bloc.closeAllFiles(clearQuickUnlock: false);
    if (!mounted) {
      return;
    }
    _showClosed();
  }

  void _showClosed() {
    // A save finishing under the cover can enqueue a vault name.
    _clearMessages();
    final notice = _notice;
    _replaceEditor(
      LockedScreen(
        notice: notice?.reason == LockReason.manual ? null : notice,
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
      lockNotice: _fallback
          ? AutoLockNotice(
              reason: _notice!.reason,
              timeout: _notice!.timeout,
              retained: true,
              recoveryMessage: AppLocalizations.of(
                context,
              ).lockRecoveryFallback,
            )
          : _notice,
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
    final attempt = _attempt;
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
              Material(
                child: Center(
                  child: Text(
                    AppLocalizations.of(context).lockRecoveryProgress,
                  ),
                ),
              ),
            ] else if (token != null || attempt != null) ...[
              // Keep private messages, dialogs and actions on the hidden tree.
              ScaffoldMessenger(
                child: HeroControllerScope.none(
                  child: Navigator(
                    key: _verificationKey,
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => StatefulBuilder(
                        builder: (context, refresh) => attempt != null
                            ? _recover(context, attempt)
                            : _verification(context, refresh, token!),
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
    _attempt?.reset();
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
