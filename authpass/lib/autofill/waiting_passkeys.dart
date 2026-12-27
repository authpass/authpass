import 'dart:async';

import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_passkey/waiting_passkey.dart';

/// Adds the passkeys which the AutoFill extension of iOS created to their
/// vaults, as soon as those are open.
///
/// The extension must not write to a vault. Until the app has saved a passkey
/// it exists only on this device, so this never deletes one which is not in the
/// saved vault. Never log anything that contains an entry.
class WaitingPasskeys {
  WaitingPasskeys(
    this._bloc, {
    required this.onNotSaved,
    this.pause = const Duration(seconds: 2),
  });

  final KdbxBloc _bloc;

  /// Called with the name of the vault, once for each passkey and visit.
  final void Function(String vaultName) onNotSaved;

  /// Leaves a vault time to finish opening or saving.
  final Duration pause;

  StreamSubscription<void>? _subscription;
  Timer? _timer;
  Future<void>? _running;
  var _isDisposed = false;

  /// Not tried again before the user returns, because each try downloads a
  /// cloud vault.
  final _failed = <String>{};

  void start() {
    if (!AuthPassPlatform.isIOS) {
      return;
    }
    _subscription = _bloc.openedFilesChanged.listen((_) {
      _timer?.cancel();
      _timer = Timer(pause, () => unawaited(save()));
    });
  }

  void dispose() {
    _isDisposed = true;
    _timer?.cancel();
    unawaited(_subscription?.cancel());
  }

  /// When the user returns to the app, perhaps after creating a passkey.
  Future<void> resume() async {
    if (_subscription == null) {
      return;
    }
    await _running;
    _failed.clear();
    await save();
  }

  /// Saves what waits for the open vaults. Never throws.
  Future<void> save() => _running ??= _save().whenComplete(() {
    _running = null;
  });

  Future<void> _save() async {
    for (final opened in _bloc.openedFiles.values.toList()) {
      final waiting = await _bloc.autofillMirror.waitingPasskeys(
        opened.openedFile.uuid,
      );
      for (final passkey in waiting) {
        if (_isDisposed) {
          return;
        }
        if (_failed.contains(passkey.id)) {
          continue;
        }
        if (opened.canTakePasskeys &&
            !_bloc.canAddSavedEntry(opened.kdbxFile)) {
          // The user is editing, or something is being saved. The next change
          // of the vault tries again.
          break;
        }
        if (await _add(opened, passkey)) {
          await _bloc.autofillMirror.removeWaitingPasskey(passkey);
        } else {
          _failed.add(passkey.id);
          onNotSaved(opened.openedFile.name);
        }
      }
    }
  }

  Future<bool> _add(KdbxOpenedFile opened, WaitingPasskeyFile passkey) async {
    final file = opened.kdbxFile;
    try {
      return await _bloc.refreshForSavedEntry(file) &&
          (WaitingPasskey.isIn(file, passkey.entry) ||
              await _bloc.addSavedEntry(
                file,
                (entry) => WaitingPasskey.copy(passkey.entry, entry),
              ));
    } catch (_) {
      // Without the error, which may contain the entry.
      return false;
    }
  }
}
