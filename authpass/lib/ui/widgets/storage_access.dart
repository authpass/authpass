import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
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
    final declined = <CloudStorageProvider>{};
    try {
      while (_canAsk) {
        final source = _kdbxBloc.takeAccessRequired();
        if (source == null) {
          return;
        }
        await _ask(source, declined);
      }
    } finally {
      _asking = false;
    }
  }

  /// One sign-in is enough for all vaults in the same storage, and so is one
  /// refusal. Those which are chosen one by one are asked about one by one.
  Future<void> _ask(
    FileSourceCloudStorage source,
    Set<CloudStorageProvider> declined,
  ) async {
    final provider = source.provider;
    if (declined.contains(provider)) {
      return;
    }
    // The user can have signed in since, for another vault or to save.
    if (provider.isAuthenticated && await _load(source)) {
      return;
    }
    if (!mounted || !_canAsk) {
      _kdbxBloc.requireAccess(source);
      return;
    }
    if (await CloudStorageAuthentication.regainAccessTo(context, source)) {
      await _load(source);
    } else if (provider is! CloudStorageFileChooser) {
      declined.add(provider);
    }
  }

  /// Returns false if there is still no access. The next save asks again then.
  Future<bool> _load(FileSourceCloudStorage source) async {
    final opened = _kdbxBloc.fileForFileSource(source);
    if (opened == null) {
      return true;
    }
    try {
      await _kdbxBloc.reload(opened).drain<void>();
    } on StorageAccessRequiredException {
      return false;
    } on StorageUnreachableException {
      await _kdbxBloc.addOfflineCopy(source);
    } catch (e, stackTrace) {
      // The vault stays as it is, and the next save looks at the storage again.
      _logger.severe('Unable to load the vault again.', e, stackTrace);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
