import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/login_writer.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Answers the native window that saves a login which somebody typed into an app
/// or website. It has the values and decides what to ask. This side only looks
/// into the open vaults and writes them.
///
/// Every answer has the texts for the window, in the language of the user, and a
/// fixed outcome. Never anything of an entry or an exception.
class AndroidLoginSaves {
  AndroidLoginSaves(this._bloc, {this.loadFirst = false});

  final KdbxBloc _bloc;

  /// Whether the vaults were only just unlocked. They can come from a copy on
  /// this device, so nothing may be decided before the current version is here.
  final bool loadFirst;

  @NonNls
  Future<Map<String, Object>> handle(
    String method,
    Map<String, dynamic> args,
    AppLocalizations loc,
  ) async {
    try {
      final writer = LoginWriter(_bloc);
      final answer = switch (method) {
        'loginCheck' => await _check(
          writer,
          _typed(args),
          loc,
          args['vault'] as String?,
        ),
        'loginSave' => _answer(
          await writer.save(_typed(args), vault: args['vault'] as String),
          loc,
        ),
        // Only the texts, when the native side already knows what is wrong.
        _ => const <String, Object>{},
      };
      return {...answer, 'texts': texts(loc)};
    } catch (_) {
      // The exception can contain the login.
      return {..._failed(SavedEntryProblem.failed, loc), 'texts': texts(loc)};
    }
  }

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
    String? vault,
  ) async {
    if (loadFirst) {
      await writer.load();
    }
    final answer = writer.check(login);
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
    LoginIsSaved() => {'outcome': 'saved'},
    LoginIsSame() => {'outcome': 'same', 'message': loc.saveLoginSame},
    LoginIsKnown() => {'outcome': 'known', 'message': loc.saveLoginKnown},
    LoginIsRefused() => {
      'outcome': 'refused',
      'message': loc.saveLoginRefused,
    },
    LoginFailed(:final problem) => _failed(problem, loc),
    // Only a check says so, see [_check].
    LoginIsNew() => _failed(SavedEntryProblem.failed, loc),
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
    'discard': loc.saveLoginDiscard,
    'unreadable': loc.saveLoginUnreadable,
    'different': loc.saveLoginDifferent,
    'closed': loc.saveLoginClosed,
    'locked': loc.saveLoginLocked,
    'unlock': loc.saveLoginUnlock,
    'error': loc.saveLoginError,
    'lost': loc.saveLoginLost('{time}'),
    'late': loc.saveLoginLate('{time}'),
    'website': loc.fieldWebsite,
    'app': loc.autofillRequester,
    'close': loc.close,
    'cancel': loc.cancel,
  };
}
