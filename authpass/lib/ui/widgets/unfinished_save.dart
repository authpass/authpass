import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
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

  /// False once unlocking another file replaces this route, which happens a
  /// while before this is disposed.
  bool get _canAsk => mounted && (ModalRoute.of(context)?.isActive ?? true);

  @override
  void initState() {
    super.initState();
    _subscription = _kdbxBloc.unfinishedSavesChanged.listen(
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
        final next = _kdbxBloc.takeUnfinishedSave();
        if (next == null) {
          return;
        }
        final (source, copy) = next;
        await _ask(source, copy);
      }
    } finally {
      _asking = false;
    }
  }

  Future<void> _ask(FileSource source, RecoveryCopy copy) async {
    final loc = AppLocalizations.of(context);
    final confirmed = await DialogUtils.showConfirmDialogOrNull(
      context: context,
      // Without an answer, the copy could never be offered again: it cannot be
      // read any more once the master password was changed.
      mustAnswer: true,
      params: ConfirmDialogParams(
        title: loc.interruptedSaveTitle,
        content: loc.unfinishedSaveBody(
          source.displayName,
          context.read<FormatUtils>().formatDateFull(copy.savedAt),
        ),
        positiveButtonText: loc.interruptedSaveRestore,
        negativeButtonText: loc.unfinishedSaveDiscard,
      ),
    );
    if (confirmed == null) {
      // The dialog was closed together with this route, not by the user.
      _kdbxBloc.returnUnfinishedSave(source, copy);
      return;
    }
    if (!confirmed) {
      _kdbxBloc.declineUnfinishedSave(source, copy);
      return;
    }
    try {
      await _kdbxBloc.restoreUnfinishedSave(source, copy);
    } catch (e, stackTrace) {
      _logger.severe('Unable to restore the unfinished save.', e, stackTrace);
      if (mounted) {
        await DialogUtils.showSaveError(context, e);
      }
      // Still not answered.
      _kdbxBloc.returnUnfinishedSave(source, copy);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
