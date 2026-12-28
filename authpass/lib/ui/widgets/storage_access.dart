import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('storage_access');

/// Asks to choose vaults in their storage which are only open with their copy
/// for reading offline. See [KdbxBloc.takeAccessRequired]. If only the sign-in
/// is missing, the `OfflineCopyNotice` is enough.
///
/// This has to be inside of the route every way of unlocking leads to, for the
/// same reason as the `DuplicateUuidWatcher`.
class StorageAccessWatcher extends StatefulWidget {
  const StorageAccessWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<StorageAccessWatcher> createState() => _StorageAccessWatcherState();
}

class _StorageAccessWatcherState extends State<StorageAccessWatcher> {
  late final KdbxBloc _kdbxBloc = context.read<KdbxBloc>();
  late final StreamSubscription<void> _subscription;
  bool _asking = false;

  /// False while another page or dialog covers this one, for example the
  /// `PractiseScreen`. Also once unlocking another file replaces this route,
  /// which happens a while before this is disposed.
  bool get _canAsk => mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void initState() {
    super.initState();
    _subscription = _kdbxBloc.accessRequiredChanged.listen(
      (_) => _scheduleAsk(),
    );
  }

  /// Also called once nothing covers this route anymore.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ModalRoute.of(context);
    _scheduleAsk();
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  void _scheduleAsk() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => unawaited(_askAboutAll()))
      ..scheduleFrame();
  }

  Future<void> _askAboutAll() async {
    if (_asking) {
      return;
    }
    _asking = true;
    try {
      while (_canAsk) {
        final source = _kdbxBloc.takeAccessRequired();
        if (source == null) {
          return;
        }
        await _ask(source);
      }
    } finally {
      _asking = false;
    }
  }

  Future<void> _ask(FileSourceCloudStorage source) async {
    // The user can have signed in since, for another vault or to save.
    if (source.provider.isAuthenticated && await _load(source)) {
      return;
    }
    if (!mounted || !_canAsk) {
      _kdbxBloc.requireAccess(source);
      return;
    }
    if (await CloudStorageAuthentication.regainAccessTo(context, source)) {
      await _load(source);
    }
  }

  /// Returns false if there is still no access. The `OfflineCopyNotice` stays
  /// then, and the next save asks again.
  Future<bool> _load(FileSourceCloudStorage source) async {
    final opened = _kdbxBloc.fileForFileSource(source);
    if (opened == null) {
      return true;
    }
    try {
      await _kdbxBloc.reload(opened).drain<void>();
    } catch (e, stackTrace) {
      if (OfflineReason.of(e) case final reason?) {
        await _kdbxBloc.addOfflineCopy(source, reason);
        return reason != OfflineReason.noAccess;
      }
      // The vault stays as it is, and the next save looks at the storage again.
      _logger.severe('Unable to load the vault again.', e, stackTrace);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
