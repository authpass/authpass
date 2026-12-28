import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/login_writer.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Answers the native window that saves a login which somebody typed into an app
/// or website. It has the values and decides what to ask. This side only looks
/// into the open vaults and writes them.
///
/// Every answer has the texts for the window, in the language of the user, and a
/// fixed outcome. Never anything of an exception. Only the question about a known
/// account has something of an entry: its title and username, never a password.
class AndroidLoginSaves {
  AndroidLoginSaves(this._bloc, {this.loadFirst = false, this.onSave});

  @NonNls
  static const _writes = {'loginSave', 'loginUpdate'};

  final KdbxBloc _bloc;

  /// Only whether it worked. A question isn't a result.
  final void Function({required bool success})? onSave;

  /// Whether the vaults were only just unlocked. They can come from a copy on
  /// this device, so nothing may be decided before the current version is here.
  final bool loadFirst;

  /// The last one for each login, by the random id of the save. It knows the
  /// entries which the window shows, and what Undo needs. If it is gone, the user
  /// is asked again, and nothing can be undone.
  final _writers = <String, LoginWriter>{};

  /// Changes when all of them are forgotten. One which is still busy then must
  /// not come back.
  int _forgotten = 0;

  @NonNls
  Future<Map<String, Object>> handle(
    String method,
    Map<String, dynamic> args,
    AppLocalizations loc,
  ) async {
    try {
      final id = args['save'] as String?;
      final forgotten = _forgotten;
      final last = const {'loginUpdate', 'loginUndo'}.contains(method)
          ? _writers.remove(id)
          : null;
      final writer = last ?? LoginWriter(_bloc);
      final answer = switch (method) {
        'loginCheck' => await _check(
          writer,
          _typed(args),
          loc,
          args['vault'] as String?,
          load: loadFirst || args['load'] == true,
        ),
        'loginSave' => _answer(
          await writer.save(_typed(args), vault: args['vault'] as String),
          loc,
        ),
        'loginUpdate' => _answer(
          await writer.update(_typed(args), handle: args['handle'] as String),
          loc,
        ),
        'loginUndo' => _undone(await writer.undo(), loc, writer),
        // Only the texts, when the native side already knows what is wrong.
        _ => const <String, Object>{},
      };
      final outcome = answer['outcome'];
      if (_writes.contains(method) &&
          (outcome == 'saved' || outcome == 'failed')) {
        onSave?.call(success: outcome == 'saved');
      }
      if (id != null &&
          forgotten == _forgotten &&
          (outcome == 'known' ||
              outcome == 'saved' ||
              last != null && outcome == 'failed')) {
        _writers[id] = writer;
      }
      return {...answer, 'texts': texts(loc)};
    } catch (_) {
      if (_writes.contains(method)) {
        onSave?.call(success: false);
      }
      // The exception can contain the login.
      return {..._failed(SavedEntryProblem.failed, loc), 'texts': texts(loc)};
    }
  }

  /// The window for a save closed. Without an [id], all vaults did.
  void forget([String? id]) {
    if (id == null) {
      _forgotten++;
      _writers.clear();
    } else {
      _writers.remove(id);
    }
  }

  /// What the save with this [id] has stored, if its vault is still open.
  KdbxEntry? savedEntry(String? id) => _writers[id]?.savedEntry;

  @NonNls
  static TypedLogin _typed(Map<String, dynamic> args) => TypedLogin(
    request: AndroidAutofillRequest.fromMetadata(args),
    username: args['username'] as String? ?? '',
    password: args['password'] as String,
  );

  @NonNls
  Future<Map<String, Object>> _check(
    LoginWriter writer,
    TypedLogin login,
    AppLocalizations loc,
    String? vault, {
    required bool load,
  }) async {
    if (load) {
      await writer.load();
    }
    var answer = writer.check(login);
    // An open vault can be an offline copy too. Before discarding the typed
    // password, make sure the login still exists in storage.
    if (!load && answer is LoginIsSame) {
      await writer.load();
      answer = writer.check(login);
    }
    if (answer is! LoginIsNew) {
      return _answer(answer, loc);
    }
    final vaults = writer.vaults().toList();
    if (vaults.isEmpty) {
      return _failed(writer.problem ?? SavedEntryProblem.failed, loc);
    }
    return {
      'outcome': 'new',
      'others': writer.hasOthers,
      // Whether the one the login may be in already is open here.
      'open': _bloc.openedFiles.values.any(
        (opened) => opened.openedFile.uuid == vault,
      ),
      'vaults': [
        for (final file in vaults) ...[
          {
            'id': writer.id(file),
            'name': _bloc.fileForKdbxFile(file).fileSource.displayName,
          },
        ],
      ],
    };
  }

  @NonNls
  static Map<String, Object> _answer(
    LoginAnswer answer,
    AppLocalizations loc,
  ) => switch (answer) {
    LoginIsSaved(:final entry) => {
      'outcome': 'saved',
      'account': _account(entry),
    },
    LoginIsSame() => {'outcome': 'same', 'message': loc.saveLoginSame},
    // Without a username it can be another account, so this is still known.
    LoginIsKnown(:final problem?) => {
      'outcome': 'known',
      'message': '${loc.saveLoginKnown} ${_failed(problem, loc)['message']}',
    },
    LoginIsKnown(:final entries) => {
      'outcome': 'known',
      'accounts': [
        // The others can't be changed now.
        for (final entry in entries.where((e) => e.problem == null)) ...[
          _account(entry),
        ],
      ],
    },
    LoginIsRefused() => {
      'outcome': 'refused',
      'message': loc.saveLoginRefused,
    },
    LoginFailed(:final problem) => _failed(problem, loc),
    // The entry to update was deleted. The window checks again, see [_check].
    LoginIsNew() => {'outcome': 'new'},
  };

  @NonNls
  static Map<String, Object> _account(KnownLogin entry) => {
    'handle': entry.handle,
    'title': entry.title,
    'username': entry.username,
    'vault': {'id': entry.vaultId, 'name': entry.vault},
  };

  /// The window has its own text if there is no message.
  @NonNls
  static Map<String, Object> _undone(
    SavedEntryProblem? problem,
    AppLocalizations loc,
    LoginWriter writer,
  ) => switch (problem) {
    null => {'outcome': 'undone'},
    // Then the window may not show the entry any more, and can't try again.
    _ when !writer.canUndo => {'outcome': 'closed'},
    SavedEntryProblem.failed => {'outcome': 'failed'},
    SavedEntryProblem.changed => {
      'outcome': 'changed',
      'message': loc.saveLoginUndoChanged,
    },
    // The reason alone would sound as if saving had failed.
    _ => switch (_failed(problem, loc)) {
      final failed => {
        ...failed,
        'message': '${loc.saveLoginUndoFailed}\n\n${failed['message']}',
      },
    },
  };

  @NonNls
  static Map<String, Object> _failed(
    SavedEntryProblem problem,
    AppLocalizations loc,
  ) => {
    'outcome': 'failed',
    'message': switch (problem) {
      SavedEntryProblem.excluded => loc.saveLoginExcluded,
      SavedEntryProblem.readOnly => loc.saveLoginReadOnly,
      SavedEntryProblem.unsavedEdits => loc.saveLoginUnsavedEdits,
      SavedEntryProblem.unreachable => loc.saveLoginUnreachable,
      SavedEntryProblem.busy => loc.saveLoginBusy,
      SavedEntryProblem.changed ||
      SavedEntryProblem.failed => loc.saveLoginError,
    },
  };

  /// By the names of the resources in `build.gradle`, which the native side uses
  /// if AuthPass isn't open. It fills in the vault and the time.
  @NonNls
  static Map<String, String> texts(AppLocalizations loc) => {
    'title': loc.saveLoginTitle,
    'saving': loc.saveLoginSaving,
    'saved': loc.saveLoginSaved('{vault}'),
    'no_username': loc.saveLoginNoUsername,
    'username': loc.saveLoginUsername,
    'store': loc.saveLoginStore,
    'without': loc.saveLoginWithout,
    'vault': loc.saveLoginVault,
    'failed': loc.saveLoginFailed,
    'retry': loc.saveLoginRetry,
    'other_vault': loc.saveLoginOtherVault,
    'copy': loc.saveLoginCopy,
    'copy_unavailable': loc.saveLoginCopyUnavailable,
    'confirm_discard': loc.saveLoginConfirmDiscard,
    'discard': loc.saveLoginDiscard,
    'unreadable': loc.saveLoginUnreadable,
    'different': loc.saveLoginDifferent,
    'closed': loc.saveLoginClosed,
    'locked': loc.saveLoginLocked,
    'unlock': loc.saveLoginUnlock,
    'error': loc.saveLoginError,
    'lost': loc.saveLoginLost('{time}'),
    'late': loc.saveLoginLate('{time}'),
    'known': loc.saveLoginKnown,
    'several': loc.saveLoginKnownSeveral,
    'changed': loc.saveLoginChanged,
    'update': loc.saveLoginUpdate,
    'undo': loc.undoButtonLabel,
    'edit': loc.editAction,
    'undone': loc.saveLoginUndone,
    'undo_failed': loc.saveLoginUndoFailed,
    'entry': loc.fieldTitle,
    'place': loc.entryVault,
    'website': loc.fieldWebsite,
    'app': loc.autofillRequester,
    'close': loc.close,
    'cancel': loc.cancel,
  };
}
