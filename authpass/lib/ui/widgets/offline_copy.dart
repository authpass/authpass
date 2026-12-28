import 'dart:async';
import 'dart:math';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/widgets/notice.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Loads the current version of vaults which are open with their copy, as soon
/// as that is possible. See [KdbxBloc.offlineCopies].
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
        // On a computer, this is every time the window gets the focus. That can
        // bring back the connection, but it doesn't help a server.
        final canHelp =
            _timer == null ||
            _kdbxBloc.offlineCopies.value.values.any(
              (copy) => copy.reason != OfflineReason.serverTrouble,
            );
        if (!_hasGivenUp && canHelp) {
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

/// Loads the current version of [KdbxBloc.offlineCopies] because the user asked
/// for that, and says if it didn't work.
Future<void> loadOfflineCopies(
  BuildContext context, {
  CloudStorageProvider? regained,
}) async {
  final kdbxBloc = context.read<KdbxBloc>();
  final messenger = ScaffoldMessenger.of(context);
  final loc = AppLocalizations.of(context);
  final message = switch (await kdbxBloc.loadOfflineCopies(
    regained: regained,
  )) {
    OfflineLoadResult.done => null,
    OfflineLoadResult.offline => loc.offlineStill,
    OfflineLoadResult.serverTrouble => loc.offlineServerStill,
    OfflineLoadResult.editing => loc.offlineEditing,
    OfflineLoadResult.needsRepair => loc.offlineNotLoaded,
  };
  if (message != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Tells that [copies] are open with what this device has of them.
class OfflineCopyNotice extends StatefulWidget {
  const OfflineCopyNotice({super.key, required this.copies});

  /// Not empty, see [KdbxBloc.offlineCopies].
  final Map<FileSourceCloudStorage, OfflineCopy> copies;

  @override
  State<OfflineCopyNotice> createState() => _OfflineCopyNoticeState();
}

class _OfflineCopyNoticeState extends State<OfflineCopyNotice> {
  bool _isLoading = false;

  /// One thing at a time, and first what only the user can do. Those which are
  /// left get their turn after that.
  (OfflineReason, List<MapEntry<FileSourceCloudStorage, OfflineCopy>>)
  _first() {
    final copies = widget.copies.entries;
    for (final reason in [
      OfflineReason.noAccess,
      OfflineReason.serverTrouble,
    ]) {
      final first = copies.firstWhereOrNull(
        (copy) => copy.value.reason == reason,
      );
      if (first != null) {
        return (
          reason,
          copies
              .where(
                (copy) =>
                    copy.value.reason == reason &&
                    identical(copy.key.provider, first.key.provider),
              )
              .toList(),
        );
      }
    }
    return (
      copies.every((copy) => copy.value.reason == OfflineReason.notLoaded)
          ? OfflineReason.notLoaded
          : OfflineReason.noConnection,
      copies.toList(),
    );
  }

  /// Signs in to the storage of [source], or has the user choose it there.
  Future<void> _regain(FileSourceCloudStorage source) async {
    final provider = source.provider;
    final hasAccess = provider is CloudStorageFileChooser
        ? await CloudStorageAuthentication.regainAccessTo(context, source)
        : await CloudStorageAuthentication.signIn(context, provider);
    if (hasAccess && mounted) {
      await loadOfflineCopies(context, regained: provider);
    }
  }

  /// One [task] at a time, also one which first asks the storage.
  Future<void> _run(Future<void> Function() task) async {
    if (_isLoading) {
      return;
    }
    setState(() => _isLoading = true);
    try {
      await task();
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  String _copies(
    AppLocalizations loc,
    List<MapEntry<FileSourceCloudStorage, OfflineCopy>> copies,
  ) {
    if (copies.length > 1) {
      return loc.offlineCopies(
        copies.map((copy) => copy.key.displayName).join(Nls.COMMA_SPACE),
      );
    }
    final MapEntry(key: source, value: copy) = copies.single;
    final savedAt = copy.savedAt;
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
    final (reason, copies) = _first();
    final source = copies.first.key;
    final storage = source.provider.displayName;
    final chooses = source.provider is CloudStorageFileChooser;
    final (problem, saving, button) = switch (reason) {
      OfflineReason.noConnection => (
        loc.offlineNotLoaded,
        loc.offlineCopySaving,
        loc.offlineRetry,
      ),
      OfflineReason.notLoaded => (loc.offlineNotLoaded, null, loc.offlineRetry),
      OfflineReason.serverTrouble => (
        loc.offlineServerTrouble(storage),
        loc.offlineTriesAgain,
        loc.offlineRetry,
      ),
      OfflineReason.noAccess when chooses => (
        loc.offlineNotLoaded,
        loc.offlineChooseToSave(storage),
        loc.cloudStorageChooseVault,
      ),
      OfflineReason.noAccess => (
        loc.offlineSignedOut(storage),
        loc.offlineSignInToSave,
        loc.saveSignInButton,
      ),
    };
    // It can appear while somebody already uses the list.
    return Semantics(
      container: true,
      liveRegion: true,
      child: Notice(
        icon: AppIcons.cloudOff,
        text: [
          problem,
          _copies(loc, copies),
          loc.offlineCopyHint,
          ?saving,
        ].join(Nls.SP),
        action: TextButton(
          onPressed: _isLoading
              ? null
              : () => _run(
                  () => reason == OfflineReason.noAccess
                      ? _regain(source)
                      : loadOfflineCopies(context),
                ),
          child: Text(button),
        ),
      ),
    );
  }
}
