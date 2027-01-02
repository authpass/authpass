import 'dart:async';

import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/widgets/vault_lock_cover.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Locks AuthPass on a Mac after a while without input, when the Mac sleeps,
/// when its screen locks, and when somebody else signs in to it.
///
/// `WindowAutoLock` in `MainFlutterWindow.swift` is the other side. It covers
/// the window until the lock can be seen. See `docs/auto-lock.md`.
class AutoLock extends StatefulWidget {
  const AutoLock({
    super.key,
    required this.navigatorKey,
    required this.timeout,
    required this.child,
  });

  @NonNls
  static const channel = MethodChannel('app.authpass/auto_lock');

  final GlobalKey<NavigatorState> navigatorKey;
  final IdleTimeout timeout;
  final Widget child;

  @override
  State<AutoLock> createState() => _AutoLockState();
}

class _AutoLockState extends State<AutoLock> {
  late final _bloc = context.read<KdbxBloc>();
  late final IdleWatch _idle = IdleWatch(
    idle: _idleTime,
    onIdle: () => _lock(idleMinutes: _idle.timeout.storedMinutes),
    timeout: widget.timeout,
  );
  late final StreamSubscription<bool> _files;
  late final VoidCallback _releaseChanges;
  int _locks = 0;
  int? _token;

  /// The vaults are closing. Another signal has nothing to add.
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _releaseChanges = _bloc.holdChangesWhile(() => _token != null);
    AutoLock.channel.setMethodCallHandler(_event);
    _files = _bloc.openedFilesChanged
        .map((files) => files.values.isNotEmpty)
        .distinct()
        .listen(_follow);
  }

  @override
  void didUpdateWidget(AutoLock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _idle.timeout = widget.timeout;
  }

  @override
  void dispose() {
    AutoLock.channel.setMethodCallHandler(null);
    unawaited(_files.cancel());
    _idle.stop();
    _releaseChanges();
    super.dispose();
  }

  @NonNls
  Future<Duration> _idleTime() async => Duration(
    milliseconds:
        ((await AutoLock.channel.invokeMethod<double>('idle') ?? 0) * 1000)
            .round(),
  );

  /// There is only something to lock while a vault is [open].
  @NonNls
  void _follow(bool open) {
    if (open) {
      _idle.start();
    } else {
      _idle.stop();
      if (_token != null) {
        _unlocked();
      }
    }
    unawaited(AutoLock.channel.invokeMethod<void>('watch', open));
  }

  @NonNls
  Future<void> _event(MethodCall call) async {
    if (call.method == 'lock') {
      _lock();
    }
    // macOS shows the window again after the answer.
    await WidgetsBinding.instance.endOfFrame;
  }

  void _lock({int? idleMinutes}) {
    if (_closing || _bloc.openedFilesKdbx.isEmpty) {
      return;
    }
    _idle.stop();
    FocusManager.instance.primaryFocus?.unfocus();
    if (_token != null || _bloc.preserveOnLock) {
      // Closing would lose an edit or interrupt a save.
      _bloc.cancelPendingUnlocks();
      setState(() => _token = ++_locks);
      _bloc.lockedWithOpenVaults.value = true;
      return;
    }
    unawaited(_close(idleMinutes));
  }

  Future<void> _close(int? idleMinutes) async {
    _closing = true;
    try {
      await closeAndShowLocked(
        context,
        widget.navigatorKey,
        idleMinutes: idleMinutes,
      );
    } finally {
      _closing = false;
    }
  }

  void _unlocked() {
    setState(() => _token = null);
    _bloc.lockedWithOpenVaults.value = false;
  }

  @override
  Widget build(BuildContext context) => VaultLockCover(
    token: _token,
    onResume: (token) {
      if (mounted && _token == token) {
        _unlocked();
        _idle.start();
      }
    },
    child: widget.child,
  );
}
