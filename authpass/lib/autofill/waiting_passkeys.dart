import 'dart:async';

import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_passkey/waiting_passkey.dart';
import 'package:collection/collection.dart';

/// Why a new passkey is not in its vault yet.
enum WaitingPasskeyProblem {
  /// Saving failed, for example without a connection.
  notSaved,

  /// AutoFill is off for the vault, or AuthPass cannot change it.
  notAllowed,

  /// Nobody can open it any more. This has no vault name.
  unreadable,
}

/// Adds the passkeys which the AutoFill extension of iOS created to their
/// vaults, as soon as those are open.
///
/// The extension must not write to a vault. Until the app has saved a passkey
/// it exists only on this device, so this never deletes one which is not in the
/// saved vault. Never log anything that contains an entry.
class WaitingPasskeys {
  WaitingPasskeys(
    this._bloc, {
    required this.onProblem,
    this.pause = const Duration(seconds: 2),
    this.refreshLimit = OpenPasskeys.refreshLimit,
  });

  final KdbxBloc _bloc;

  /// Called with the name of the vault, once for each passkey and visit.
  final void Function(WaitingPasskeyProblem problem, String vaultName)
  onProblem;

  /// Leaves a vault time to finish opening or saving.
  final Duration pause;

  /// A download which never ends must not hold back the other vaults.
  final Duration refreshLimit;

  StreamSubscription<void>? _subscription;
  Timer? _timer;
  Future<void>? _running;
  var _runAgain = false;
  var _isDisposed = false;

  /// Not tried again before the user returns, because each try downloads a
  /// cloud vault.
  final _failed = <String>{};

  /// The user was told once that these cannot be saved.
  final _notAllowed = <String>{};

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
  Future<void> save() {
    if (_running case final running?) {
      // A vault may have been opened since that one started.
      _runAgain = true;
      return running;
    }
    return _running = _saveAll().whenComplete(() {
      _running = null;
    });
  }

  Future<void> _saveAll() async {
    do {
      _runAgain = false;
      try {
        await _save();
      } catch (_) {
        // Without the error, which may contain an entry.
        return;
      }
    } while (_runAgain && !_isDisposed);
  }

  Future<void> _save() async {
    final mirror = _bloc.autofillMirror;
    for (final uuid in await mirror.vaultsWithWaitingPasskeys()) {
      if (_bloc.openedFiles.values.isEmpty) {
        // Nobody is here to read a message.
        return;
      }
      if (await mirror.setAsideUnreadablePasskeys(uuid)) {
        onProblem(WaitingPasskeyProblem.unreadable, ''); // NON-NLS
      }
      for (final passkey in await mirror.waitingPasskeys(uuid)) {
        if (_isDisposed) {
          return;
        }
        if (_failed.contains(passkey.id)) {
          continue;
        }
        final opened = await _vaultOf(uuid, passkey);
        if (opened == null) {
          continue;
        }
        if (!opened.canTakePasskeys) {
          if (_notAllowed.add(passkey.id)) {
            onProblem(
              WaitingPasskeyProblem.notAllowed,
              opened.openedFile.name,
            );
          }
          continue;
        }
        if (!_bloc.canAddSavedEntry(opened.kdbxFile)) {
          // The user is editing, or something is being saved. The next change
          // of the vault tries again.
          continue;
        }
        if (await _add(opened, passkey)) {
          await mirror.removeWaitingPasskey(passkey);
        } else {
          _failed.add(passkey.id);
          onProblem(WaitingPasskeyProblem.notSaved, opened.openedFile.name);
        }
      }
    }
  }

  /// The open vault [passkey] was created for, or null.
  ///
  /// A vault gets another uuid when the user forgets it, or chooses its file
  /// again. The app has no record of the old one then, and the contents tell
  /// which vault it was. While there is a record this has to be that very vault:
  /// a copy can belong to other people.
  Future<KdbxOpenedFile?> _vaultOf(
    String uuid,
    WaitingPasskeyFile passkey,
  ) async {
    final opened = _bloc.openedFiles.values;
    final same = opened.firstWhereOrNull(
      (file) => file.openedFile.uuid == uuid,
    );
    if (same != null) {
      return same;
    }
    final data = await _bloc.appDataBloc.load();
    if (data.recentFileByUuid(uuid) != null) {
      return null;
    }
    return opened.firstWhereOrNull(
      (file) => WaitingPasskey.isFor(file.kdbxFile, passkey.entry),
    );
  }

  Future<bool> _add(KdbxOpenedFile opened, WaitingPasskeyFile passkey) async {
    final file = opened.kdbxFile;
    try {
      // Only this part has a time limit. A write which storage already has
      // could still finish later.
      final isCurrent = await _bloc
          .refreshForSavedEntry(file)
          .timeout(refreshLimit, onTimeout: () => false);
      return isCurrent &&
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
