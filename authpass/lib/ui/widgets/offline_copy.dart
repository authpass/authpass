import 'dart:async';
import 'dart:math';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/screens/cloud/cloud_other_account.dart';
import 'package:authpass/ui/widgets/notice.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Loads the current version of vaults which are open with their copy, as soon
/// as that is possible. See [KdbxBloc.offlineCopies].
///
/// Nothing tells when a storage can be reached again, so this has to try: when
/// somebody comes back to AuthPass, and less and less often while it is open.
/// If a vault has another master password by now or needs a repair, waiting
/// doesn't help. That one is left out until AuthPass was in the background.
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

  /// Whether the next try includes the vaults with [OfflineCopy.needsUser].
  bool _triesAll = false;

  bool get _hasGivenUp =>
      !_triesAll &&
      _kdbxBloc.offlineCopies.value.values.every((copy) => copy.needsUser);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _isHidden = true;
        _triesAll = true;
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
    _kdbxBloc.offlineCopies.addListener(_schedule);
    _schedule();
  }

  @override
  void dispose() {
    _kdbxBloc.offlineCopies.removeListener(_schedule);
    _lifecycle.dispose();
    _timer?.cancel();
    super.dispose();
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
    final all = _triesAll;
    _triesAll = false;
    try {
      await _kdbxBloc.loadOfflineCopies(all: all);
    } catch (_) {
      // Is in the log. Nobody asked for this, and the notice stays. Most errors
      // can pass, like the page for signing in to a wireless network.
    }
    if (mounted) {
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

  /// Whose account [_account] is.
  CloudStorageProvider? _accountOf;

  /// The one which was signed in last, once it is known.
  String? _account;

  @override
  void initState() {
    super.initState();
    _loadAccount();
  }

  @override
  void didUpdateWidget(OfflineCopyNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadAccount();
  }

  Future<void> _loadAccount() async {
    final (reason, copies) = _first();
    final provider = copies.first.key.provider;
    if (reason != OfflineReason.noAccess) {
      // It can be another one the next time.
      _accountOf = null;
      return;
    }
    if (identical(provider, _accountOf)) {
      return;
    }
    _accountOf = provider;
    _account = null;
    final account = await provider.loadLastAccountName();
    if (mounted && account != null && identical(provider, _accountOf)) {
      setState(() => _account = account);
    }
  }

  /// One thing at a time, and first what only the user can do. Those which are
  /// left get their turn after that.
  (OfflineReason, List<MapEntry<FileSourceCloudStorage, OfflineCopy>>)
  _first() {
    final copies = widget.copies.entries;
    for (final reason in [
      OfflineReason.noAccess,
      OfflineReason.otherAccount,
      OfflineReason.moved,
      OfflineReason.serverTrouble,
    ]) {
      final first = copies.firstWhereOrNull(
        (copy) => copy.value.reason == reason,
      );
      if (first != null) {
        if (reason == OfflineReason.otherAccount ||
            reason == OfflineReason.moved) {
          // Each can belong to somebody else, or be somewhere else.
          return (reason, [first]);
        }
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

  /// Explains why the account doesn't have [source].
  Future<void> _explainAccount(FileSourceCloudStorage source) async {
    if (await CloudOtherAccountScreen.signIn(context, source) && mounted) {
      await loadOfflineCopies(context, regained: source.provider);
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
    final storage = source.provider.nameOnScreen;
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
      OfflineReason.otherAccount => (
        loc.offlineOtherAccount(storage),
        loc.offlineOtherAccountSaving,
        loc.offlineOtherAccountButton,
      ),
      OfflineReason.moved => (
        loc.offlineMoved(storage),
        loc.offlineMovedSaving,
        loc.offlineRetry,
      ),
      OfflineReason.noAccess when chooses => (
        loc.offlineNotLoaded,
        loc.offlineChooseToSave(storage),
        loc.cloudStorageChooseVault,
      ),
      OfflineReason.noAccess => (
        loc.offlineSignedOut(storage),
        switch (_account) {
          final account? => loc.offlineSignInAs(account),
          null => loc.offlineSignInToSave,
        },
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
                  () => switch (reason) {
                    OfflineReason.noAccess => _regain(source),
                    OfflineReason.otherAccount => _explainAccount(source),
                    _ => loadOfflineCopies(context),
                  },
                ),
          child: Text(button),
        ),
      ),
    );
  }
}
