import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('storage_access');

/// Asks for access to the storage of vaults which are only open with their copy
/// for reading offline. See [KdbxBloc.takeAccessRequired].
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

  /// False once unlocking another file replaces this route, which happens a
  /// while before this is disposed.
  bool get _canAsk => mounted && (ModalRoute.of(context)?.isActive ?? true);

  @override
  void initState() {
    super.initState();
    _subscription = _kdbxBloc.accessRequiredChanged.listen(
      (_) => _scheduleAsk(),
    );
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
    final accessible = await CloudStorageAuthentication.regainAccess(
      context,
      source,
    );
    final opened = _kdbxBloc.fileForFileSource(source);
    if (!identical(accessible, source) || opened == null) {
      // The next save asks again.
      return;
    }
    try {
      await _kdbxBloc.reload(opened).drain<void>();
    } catch (e, stackTrace) {
      // The vault stays as it is, and the next save looks at the storage again.
      _logger.severe('Unable to load the vault again.', e, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
