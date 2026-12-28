import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Notices that an open vault was changed elsewhere, for example on another
/// device, and shows the new version. See [KdbxBloc.loadChange].
///
/// Looks when somebody comes back to AuthPass, and now and then while it is
/// visible, but never in the background. A problem isn't worth a message, as
/// nobody asked for this.
class VaultChangesWatcher extends StatefulWidget {
  const VaultChangesWatcher({super.key, required this.child});

  /// Between two checks while AuthPass is visible.
  @visibleForTesting
  static const interval = Duration(minutes: 5);

  /// On a computer, coming back is every time the window gets the focus.
  @visibleForTesting
  static const shortestPause = Duration(minutes: 1);

  /// As long as somebody edits something. That doesn't ask the storage.
  @visibleForTesting
  static const whileWaiting = Duration(seconds: 30);

  /// Each failure doubles the time until the next check, up to this.
  @visibleForTesting
  static const longestWait = Duration(minutes: 30);

  final Widget child;

  @override
  State<VaultChangesWatcher> createState() => _VaultChangesWatcherState();
}

/// When to look at one vault.
class _Schedule {
  _Schedule(this.last) : next = last.add(VaultChangesWatcher.interval);

  /// When the storage was last asked. Opening a vault does that, too.
  DateTime last;
  DateTime next;
  Duration wait = VaultChangesWatcher.interval;
  bool isRunning = false;
}

class _VaultChangesWatcherState extends State<VaultChangesWatcher> {
  late final KdbxBloc _kdbxBloc = context.read<KdbxBloc>();
  late final StreamSubscription<void> _openedFiles;
  late final AppLifecycleListener _lifecycle;
  final _schedules = <FileSource, _Schedule>{};
  Timer? _timer;

  /// Chrome can lead to unlocking while the window is hidden.
  bool _isHidden = switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden || AppLifecycleState.paused => true,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _isHidden = true;
        _timer?.cancel();
      },
      onShow: _cameBack,
      onResume: _cameBack,
    );
    _openedFiles = _kdbxBloc.openedFilesChanged.listen((_) => _follow());
  }

  @override
  void dispose() {
    _openedFiles.cancel();
    _lifecycle.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _follow() {
    final open = {
      for (final MapEntry(key: source) in _kdbxBloc.openedFiles.entries) ...{
        if (source.changeCheck != ChangeCheck.none) ...{source},
      },
    };
    _schedules.removeWhere((source, _) => !open.contains(source));
    for (final source in open) {
      _schedules.putIfAbsent(source, () => _Schedule(clock.now()));
    }
    _plan();
  }

  void _cameBack() {
    _isHidden = false;
    final now = clock.now();
    for (final MapEntry(key: source, value: schedule)
        in _schedules.entries.toList()) {
      final pause = source.changeCheck == ChangeCheck.reading
          ? VaultChangesWatcher.interval
          : VaultChangesWatcher.shortestPause;
      // The clock can go back.
      if (now.difference(schedule.last).abs() >= pause) {
        unawaited(_check(source, schedule));
      }
    }
    _plan();
  }

  /// Vaults which have to be read as a whole only get checked when somebody
  /// comes back, or if that had to wait.
  bool _hasTimer(FileSource source, _Schedule schedule) =>
      !schedule.isRunning &&
      (source.changeCheck == ChangeCheck.version ||
          schedule.wait == VaultChangesWatcher.whileWaiting);

  /// Sets the timer for the vault which is next.
  void _plan() {
    _timer?.cancel();
    if (_isHidden) {
      return;
    }
    DateTime? next;
    for (final MapEntry(key: source, value: schedule) in _schedules.entries) {
      if (_hasTimer(source, schedule) &&
          (next == null || schedule.next.isBefore(next))) {
        next = schedule.next;
      }
    }
    if (next == null) {
      return;
    }
    final wait = next.difference(clock.now());
    _timer = Timer(wait.isNegative ? Duration.zero : wait, _checkDue);
  }

  void _checkDue() {
    final now = clock.now();
    for (final MapEntry(key: source, value: schedule)
        in _schedules.entries.toList()) {
      if (_hasTimer(source, schedule) && !schedule.next.isAfter(now)) {
        unawaited(_check(source, schedule));
      }
    }
    _plan();
  }

  /// Each vault on its own, so that a storage which doesn't answer doesn't keep
  /// the others waiting.
  Future<void> _check(FileSource source, _Schedule schedule) async {
    if (schedule.isRunning) {
      return;
    }
    schedule.isRunning = true;
    final LoadedChange change;
    try {
      change = await _kdbxBloc.loadChange(source);
    } finally {
      schedule.isRunning = false;
    }
    final now = clock.now();
    if (change == LoadedChange.waiting) {
      schedule.wait = VaultChangesWatcher.whileWaiting;
    } else {
      schedule.last = now;
      final isFailure = change == LoadedChange.unavailable;
      final doubled = schedule.wait * 2;
      schedule.wait = !isFailure || schedule.wait < VaultChangesWatcher.interval
          ? VaultChangesWatcher.interval
          : doubled > VaultChangesWatcher.longestWait
          ? VaultChangesWatcher.longestWait
          : doubled;
    }
    schedule.next = now.add(schedule.wait);
    if (!mounted) {
      return;
    }
    _plan();
    if (_schedules[source] == schedule) {
      _tell(source, change);
    }
  }

  void _tell(FileSource source, LoadedChange change) {
    final loc = AppLocalizations.of(context);
    final name = source.displayName;
    final message = switch (change) {
      LoadedChange.replaced => loc.vaultChangedElsewhere(name),
      LoadedChange.merged => loc.vaultChangedElsewhereUnsaved(name),
      LoadedChange.none ||
      LoadedChange.waiting ||
      LoadedChange.unavailable => null,
    };
    if (message != null) {
      // After the current one, which can have a button to undo something.
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
