import 'dart:async';

import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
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
    required this.askForVault,
    this.pause = const Duration(seconds: 2),
    this.refreshLimit = OpenPasskeys.refreshLimit,
  });

  final KdbxBloc _bloc;

  /// Called with the name of the vault, once for each passkey and visit.
  final void Function(WaitingPasskeyProblem problem, String vaultName)
  onProblem;

  /// Asks whether the new passkey for a website belongs into this vault. Null if
  /// the user did not answer.
  final Future<bool?> Function(String website, String vaultName) askForVault;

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

  /// What the user said about a passkey and the uuid of a vault.
  final _answers = <(String, String), bool>{};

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
    final unclear = <(String, WaitingPasskeyFile)>[];
    for (final uuid in await mirror.vaultsWithWaitingPasskeys()) {
      if (_bloc.openedFiles.values.isEmpty) {
        // Nobody is here to read a message.
        return;
      }
      if (await mirror.setAsideUnreadablePasskeys(uuid)) {
        onProblem(WaitingPasskeyProblem.unreadable, ''); // NON-NLS
      }
      for (final passkey in await mirror.waitingPasskeys(uuid)) {
        final opened = _openVault(uuid);
        if (opened == null) {
          unclear.add((uuid, passkey));
        } else {
          await _addTo(opened, passkey);
        }
      }
    }
    // Last, because the user may take a while to answer.
    for (final (uuid, passkey) in unclear) {
      final opened = await _ask(uuid, passkey);
      if (opened != null) {
        await _addTo(opened, passkey);
      }
    }
  }

  KdbxOpenedFile? _openVault(String uuid) => _bloc.openedFiles.values
      .firstWhereOrNull((file) => file.openedFile.uuid == uuid);

  Future<void> _addTo(KdbxOpenedFile opened, WaitingPasskeyFile passkey) async {
    if (_isDisposed || _failed.contains(passkey.id)) {
      return;
    }
    if (!opened.canTakePasskeys) {
      if (_notAllowed.add(passkey.id)) {
        onProblem(WaitingPasskeyProblem.notAllowed, opened.openedFile.name);
      }
      return;
    }
    if (!_bloc.canAddSavedEntry(opened.kdbxFile)) {
      // The user is editing, or something is being saved. The next change of the
      // vault tries again.
      return;
    }
    if (await _add(opened, passkey)) {
      await _bloc.autofillMirror.removeWaitingPasskey(passkey);
    } else {
      _failed.add(passkey.id);
      onProblem(WaitingPasskeyProblem.notSaved, opened.openedFile.name);
    }
  }

  /// The open vault which the user says [passkey] belongs to, or null.
  ///
  /// The vault it was created for is gone: the user forgot it, or saved it in
  /// another place just then. Its contents tell which open vault it could be.
  /// But that can be a copy which other people have, so this never guesses.
  Future<KdbxOpenedFile?> _ask(String uuid, WaitingPasskeyFile passkey) async {
    KdbxOpenedFile? candidate() => _bloc.openedFiles.values.firstWhereOrNull(
      (file) => WaitingPasskey.isFor(file.kdbxFile, passkey.entry),
    );
    final opened = candidate();
    if (opened == null || _isDisposed || _failed.contains(passkey.id)) {
      return null;
    }
    final manifest = await _bloc.autofillMirror.readManifest();
    final data = await _bloc.appDataBloc.load();
    if (data.recentFileByUuid(uuid) != null &&
        manifest.byFileUuid(uuid) != null) {
      // Only locked.
      return null;
    }
    final question = (passkey.id, opened.openedFile.uuid);
    if (_answers[question] == null) {
      final answer = await askForVault(
        KdbxPasskey.read(passkey.entry)?.relyingParty ?? '', // NON-NLS
        opened.openedFile.name,
      );
      if (answer == null) {
        // Asks again when the user returns.
        _failed.add(passkey.id);
        return null;
      }
      _answers[question] = answer;
    }
    // It can have been closed in the meantime.
    final now = candidate();
    return _answers[question]! && now?.openedFile.uuid == question.$2
        ? now
        : null;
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
