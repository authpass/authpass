import 'dart:async';
import 'dart:math';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/widgets/notice.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Loads the current version of vaults which were opened without a connection,
/// as soon as there is one. See [KdbxBloc.offlineCopies].
///
/// Nothing tells when a storage can be reached again, so this has to try: when
/// somebody comes back to AuthPass, and less and less often while it is open.
/// If a vault has another master password by now or needs a repair, waiting
/// doesn't help. That ends it until AuthPass was in the background.
class OfflineCopyWatcher extends StatefulWidget {
  const OfflineCopyWatcher({super.key, required this.child});

  @visibleForTesting
  static const firstWait = Duration(seconds: 30);

  @visibleForTesting
  static const longestWait = Duration(minutes: 5);

  final Widget child;

  @override
  State<OfflineCopyWatcher> createState() => _OfflineCopyWatcherState();
}

class _OfflineCopyWatcherState extends State<OfflineCopyWatcher> {
  late final KdbxBloc _kdbxBloc = context.read<KdbxBloc>();
  late final AppLifecycleListener _lifecycle;
  Duration _wait = OfflineCopyWatcher.firstWait;
  Timer? _timer;
  bool _isHidden = false;

  /// Trying again would only decrypt the vault for nothing.
  bool _hasGivenUp = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _isHidden = true;
        _hasGivenUp = false;
        _timer?.cancel();
        _timer = null;
      },
      onResume: () {
        _isHidden = false;
        // On a computer, this is every time the window gets the focus.
        if (!_hasGivenUp) {
          _wait = OfflineCopyWatcher.firstWait;
          unawaited(_load());
        }
      },
    );
    _kdbxBloc.offlineCopies.addListener(_copiesChanged);
    _schedule();
  }

  @override
  void dispose() {
    _kdbxBloc.offlineCopies.removeListener(_copiesChanged);
    _lifecycle.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _copiesChanged() {
    _hasGivenUp = false;
    _schedule();
  }

  void _schedule() {
    if (_kdbxBloc.offlineCopies.value.isEmpty || _hasGivenUp) {
      _timer?.cancel();
      _timer = null;
      _wait = OfflineCopyWatcher.firstWait;
    } else if (!_isHidden && _timer == null) {
      _timer = Timer(_wait, _load);
      _wait = Duration(
        microseconds: min(
          _wait.inMicroseconds * 2,
          OfflineCopyWatcher.longestWait.inMicroseconds,
        ),
      );
    }
  }

  Future<void> _load() async {
    _timer?.cancel();
    _timer = null;
    if (_kdbxBloc.offlineCopies.value.isEmpty) {
      return;
    }
    var hasGivenUp = false;
    try {
      hasGivenUp =
          await _kdbxBloc.loadOfflineCopies() == OfflineLoadResult.needsRepair;
    } catch (e) {
      // Is in the log. Nobody asked for this, and the notice stays. Other
      // errors can pass, like the page for signing in to a wireless network.
      hasGivenUp = e is KdbxInvalidKeyException;
    }
    if (mounted) {
      // AuthPass can be in the background by now, which starts over.
      _hasGivenUp = hasGivenUp && !_isHidden;
      _schedule();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Tells that [copies] are open with what this device has of them.
class OfflineCopyNotice extends StatefulWidget {
  const OfflineCopyNotice({super.key, required this.copies});

  /// Not empty, see [KdbxBloc.offlineCopies].
  final Map<FileSourceCloudStorage, DateTime?> copies;

  @override
  State<OfflineCopyNotice> createState() => _OfflineCopyNoticeState();
}

class _OfflineCopyNoticeState extends State<OfflineCopyNotice> {
  bool _isLoading = false;

  Future<void> _load() async {
    final kdbxBloc = context.read<KdbxBloc>();
    final messenger = ScaffoldMessenger.of(context);
    final loc = AppLocalizations.of(context);
    setState(() => _isLoading = true);
    try {
      final message = switch (await kdbxBloc.loadOfflineCopies()) {
        OfflineLoadResult.done => null,
        OfflineLoadResult.offline => loc.offlineStill,
        OfflineLoadResult.editing => loc.offlineEditing,
        OfflineLoadResult.needsRepair => loc.offlineNotLoaded,
      };
      if (message != null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  String _copies(AppLocalizations loc) {
    final copies = widget.copies.entries.toList();
    if (copies.length > 1) {
      return loc.offlineCopies(
        copies.map((copy) => copy.key.displayName).join(Nls.COMMA_SPACE),
      );
    }
    final MapEntry(key: source, value: savedAt) = copies.single;
    final name = source.displayName;
    if (savedAt == null) {
      return loc.offlineCopyUndated(name);
    }
    final time = formatTime(context, savedAt);
    return switch (daysAgo(savedAt)) {
      // The clock can have been wrong.
      <= 0 => loc.offlineCopyToday(name, time),
      1 => loc.offlineCopyYesterday(name, time),
      _ => loc.offlineCopyOn(
        name,
        MaterialLocalizations.of(context).formatShortDate(savedAt.toLocal()),
        time,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    // It can appear while somebody already uses the list.
    return Semantics(
      container: true,
      liveRegion: true,
      child: Notice(
        icon: AppIcons.cloudOff,
        text: [
          loc.offlineNotLoaded,
          _copies(loc),
          loc.offlineCopyHint,
          loc.offlineCopySaving,
        ].join(Nls.SP),
        action: TextButton(
          onPressed: _isLoading ? null : _load,
          child: Text(loc.offlineRetry),
        ),
      ),
    );
  }
}
