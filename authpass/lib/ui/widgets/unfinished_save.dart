import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/unfinished_save.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/widgets/unfinished_save_dialog.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('unfinished_save');

/// Asks about saves which were interrupted before they changed the file, so it
/// opened without the last changes. See [KdbxBloc.restoreUnfinishedSave].
///
/// This has to be inside of the route every way of unlocking leads to, for the
/// same reason as the `DuplicateUuidWatcher`.
class UnfinishedSaveWatcher extends StatefulWidget {
  const UnfinishedSaveWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<UnfinishedSaveWatcher> createState() => _UnfinishedSaveWatcherState();
}

class _UnfinishedSaveWatcherState extends State<UnfinishedSaveWatcher> {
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
    _subscription = _kdbxBloc.unfinishedSavesChanged.listen(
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
        final next = _kdbxBloc.takeUnfinishedSave();
        if (next == null) {
          return;
        }
        final (source, save) = next;
        await _ask(source, save);
      }
    } finally {
      _asking = false;
    }
  }

  Future<void> _ask(FileSource source, UnfinishedSave save) async {
    final confirmed = await UnfinishedSaveDialog.show(
      context,
      fileName: source.displayName,
      save: save,
    );
    if (confirmed == null) {
      // The dialog was closed together with this route, not by the user.
      _kdbxBloc.returnUnfinishedSave(source, save);
      return;
    }
    if (!confirmed) {
      _kdbxBloc.declineUnfinishedSave(source, save);
      return;
    }
    try {
      await _kdbxBloc.restoreUnfinishedSave(source, save);
    } catch (e, stackTrace) {
      _logger.severe('Unable to restore the unfinished save.', e, stackTrace);
      if (mounted) {
        await DialogUtils.showSaveError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
