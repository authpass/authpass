import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// A login somebody typed into an app or website, and wants to keep. Only the
/// two values, never anything else of the form.
@immutable
class TypedLogin {
  TypedLogin({
    required AndroidAutofillRequest request,
    required String username,
    required this.password,
  }) : username = OpenPasskeys.oneLine(username),
       newLink = request.newLink,
       newTitle = request.newTitle,
       _matches = request.isSavedFor,
       _browser = false,
       _current = null;

  /// The browser supplies an exact origin, including nonstandard ports.
  /// Never expand this to related domains, www aliases or schemeless URLs.
  @NonNls
  TypedLogin.browser({
    required String origin,
    required this.username,
    required this.password,
    String? current,
  }) : newLink = origin,
       newTitle = Uri.parse(origin).host,
       _browser = true,
       _current = current,
       _matches = ((entry) => entry.autofillUrls.any((url) {
         final uri = Uri.tryParse(url);
         return uri != null &&
             uri.scheme == 'https' && // NON-NLS
             uri.host.isNotEmpty &&
             uri.userInfo.isEmpty &&
             uri.origin == origin;
       }));

  final String? newLink;
  final String? newTitle;
  final bool Function(KdbxEntry) _matches;
  final bool _browser;
  final String? _current;
  bool get change => _current != null;

  bool matches(KdbxEntry entry) {
    if (!_matches(entry)) {
      return false;
    }
    final name = OpenPasskeys.plain(entry, KdbxKeyCommon.USER_NAME);
    if (!_browser) {
      return OpenPasskeys.oneLine(name) == username;
    }
    final stored = OpenPasskeys.plain(entry, KdbxKeyCommon.PASSWORD);
    return stored != null &&
        stored.isNotEmpty &&
        (username.isNotEmpty ? name == username : change && stored == _current);
  }

  /// Can be empty, if the form has no username or it wasn't recognized.
  final String username;
  final String password;

  // Never let the values get into a log or an error message.
  @override
  String toString() => nonNls('TypedLogin');
}

/// What has to be decided before a login can be saved, or how that ended.
sealed class LoginAnswer {
  const LoginAnswer();
}

/// Android doesn't say for sure which app or website this is, or the website
/// isn't encrypted. Trying again doesn't help.
class LoginIsRefused extends LoginAnswer {
  const LoginIsRefused();
}

/// Nothing is saved for this account yet.
class LoginIsNew extends LoginAnswer {
  const LoginIsNew();
}

/// The same username and password are saved already.
class LoginIsSame extends LoginAnswer {
  const LoginIsSame();
}

/// This account is saved with another password. More than one if the user has
/// several entries for it. Never choose one for them.
class LoginIsKnown extends LoginAnswer {
  const LoginIsKnown(this.entries);

  final List<KnownLogin> entries;

  /// Why none of them can be changed, so that there is nothing to ask.
  SavedEntryProblem? get problem =>
      entries.any((entry) => entry.problem == null)
      ? null
      : entries.first.problem;
}

/// The vault has the login now. [LoginWriter.undo] can take that back.
class LoginIsSaved extends LoginAnswer {
  const LoginIsSaved(this.entry);

  final KnownLogin entry;
}

class LoginFailed extends LoginAnswer {
  const LoginFailed(this.problem);

  final SavedEntryProblem problem;
}

/// What the window shows about an entry before its password is replaced.
class KnownLogin {
  const KnownLogin({
    required this.handle,
    required this.title,
    required this.username,
    required this.vaultId,
    required this.vault,
    required this.problem,
  });

  final String handle;
  final String title;
  final String username;
  final String vaultId;
  final String vault;

  /// Why it can't be changed. A save that still runs is no reason, because it is
  /// over before somebody has answered.
  final SavedEntryProblem? problem;
}

// AutoFill rule: typed-login (docs/autofill/rules.md)
/// Saves a login from Android or a paired browser into an eligible vault.
///
/// Never log or throw anything that contains a login or an entry.
class LoginWriter {
  LoginWriter(this._bloc, {this.within, this.proceed});

  final KdbxBloc _bloc;

  /// Desktop grants may cover only some of the open vaults.
  final Set<KdbxFile>? within;

  /// Recheck after each download, before changing anything.
  final bool Function()? proceed;

  Iterable<KdbxFile> get _eligible => AndroidAutofillRequest.eligibleVaults(
    _bloc,
  ).where((file) => within?.contains(file) ?? true);

  // An entry is only named by its ids, so that nothing here keeps a closed vault
  // in memory.
  final _handles = <String, _KnownEntry>{};

  _SavedLogin? _saved;

  /// Vaults of which maybe only an older copy is open, and why.
  final _old = <String, SavedEntryProblem>{};

  /// The open vaults which can take a new login.
  Iterable<KdbxFile> vaults() => _eligible.where(_bloc.canAddSavedEntry);

  String id(KdbxFile file) => _bloc.fileForKdbxFile(file).openedFile.uuid;

  /// Why [vaults] is empty. Null if no vault is open at all.
  SavedEntryProblem? get problem {
    final problems = _bloc.openedFiles.values
        .map((opened) => _bloc.savedEntryProblem(opened.kdbxFile))
        .nonNulls
        .toSet();
    // An excluded vault is only the answer if there is no other one.
    return problems
            .where((problem) => problem != SavedEntryProblem.excluded)
            .firstOrNull ??
        problems.firstOrNull;
  }

  /// Loads the current version of all open vaults. [check] doesn't trust what it
  /// finds in a vault for which that wasn't possible.
  Future<void> load() async {
    _old.clear();
    await Future.wait([
      for (final file in _eligible) ...[
        _load(file),
      ],
    ]);
  }

  Future<void> _load(KdbxFile file) async {
    final vault = id(file);
    final problem = await _prepare(file);
    // A read-only one is never loaded again, and still counts.
    if (problem != null && problem != SavedEntryProblem.readOnly) {
      _old[vault] = problem;
    }
  }

  /// Looks for [login] in all open vaults, also in those which can't be written.
  /// It would otherwise be saved a second time in another vault.
  LoginAnswer check(TypedLogin login) {
    if (login.newLink == null) {
      return const LoginIsRefused();
    }
    final found = _find(login).toList();
    final known = found
        .where((entry) => !_old.containsKey(id(entry.file)))
        .toList();
    if (known.isEmpty && found.isNotEmpty) {
      return LoginFailed(_old[id(found.first.file)]!);
    }
    final same = known.where(
      (entry) =>
          OpenPasskeys.plain(entry, KdbxKeyCommon.PASSWORD) == login.password,
    );
    if (same.isNotEmpty) {
      final unsure = same.map((entry) => _unsure(entry.file)).toList();
      return unsure.contains(null)
          ? const LoginIsSame()
          : LoginFailed(unsure.first!);
    }
    return known.isEmpty
        ? const LoginIsNew()
        : LoginIsKnown([
            for (final entry in known) ...[
              _known(
                entry,
                id(entry.file),
                _name(entry.file),
                problem: switch (_bloc.savedEntryProblem(entry.file)) {
                  SavedEntryProblem.busy => null,
                  final problem => problem,
                },
              ),
            ],
          ]);
  }

  /// Saves [login] in a new entry of [vault].
  ///
  /// First loads the current file and looks for the login again. An earlier
  /// attempt can have reached the storage although it seemed to fail. Two entries
  /// for one account hide each other in the suggestions. If the file changes once
  /// more before the write, it starts over instead of merging.
  Future<LoginAnswer> save(TypedLogin login, {required String vault}) async {
    final link = login.newLink;
    final title = login.newTitle;
    if (link == null || title == null || login.change) {
      return const LoginIsRefused();
    }
    final file = _vault(vault);
    if (file == null || login.password.isEmpty) {
      return const LoginFailed(SavedEntryProblem.failed);
    }
    // The vault can be closed once it is written.
    final name = _name(file);
    for (var attempt = 0; attempt < 2; attempt++) {
      if (await _prepare(file) case final problem?) {
        return LoginFailed(problem);
      }
      final now = check(login);
      if (now is! LoginIsNew) {
        return now;
      }
      late final KdbxEntry created;
      if (proceed?.call() == false) {
        return const LoginIsRefused();
      }
      final problem = await _bloc.addSavedLogin(file, (entry) {
        created = entry
          ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
          ..setString(KdbxKeyCommon.URL, PlainValue(link))
          ..setString(KdbxKeyCommon.USER_NAME, PlainValue(login.username))
          ..setString(
            KdbxKeyCommon.PASSWORD,
            ProtectedValue.fromString(login.password),
          );
      });
      if (problem == null) {
        _saved = _SavedLogin(vault, created);
        return LoginIsSaved(_known(created, vault, name));
      }
      if (problem != SavedEntryProblem.changed) {
        return LoginFailed(problem);
      }
    }
    return const LoginFailed(SavedEntryProblem.failed);
  }

  /// Replaces the password of the entry which the user chose from a
  /// [LoginIsKnown]. If that entry is not the same any more, this changes nothing
  /// and returns what there is to decide now.
  Future<LoginAnswer> update(TypedLogin login, {required String handle}) async {
    final chosen = _handles[handle];
    if (login.password.isEmpty) {
      return const LoginFailed(SavedEntryProblem.failed);
    }
    final file = chosen == null ? null : _vault(chosen.vault);
    if (chosen == null || file == null) {
      return check(login);
    }
    if (chosen.entry == null) {
      // A damaged file. Nothing tells its entries apart later.
      return const LoginFailed(SavedEntryProblem.failed);
    }
    if (await _prepare(file) case final problem?) {
      return LoginFailed(problem);
    }
    final now = check(login);
    final entry = _find(login)
        .where((entry) => _KnownEntry(id(entry.file), entry) == chosen)
        .firstOrNull;
    if (entry == null || now is LoginIsSame) {
      return now;
    }
    final name = _name(file);
    final password = entry.getString(KdbxKeyCommon.PASSWORD);
    if (proceed?.call() == false) {
      return const LoginIsRefused();
    }
    final problem = await _bloc.updateSavedPassword(
      entry,
      login.password,
      loadLimit: OpenPasskeys.refreshLimit,
    );
    if (problem == null) {
      _saved = _SavedLogin(
        chosen.vault,
        entry,
        before: chosen,
        password: password,
      );
      return LoginIsSaved(_known(entry, chosen.vault, name));
    }
    return problem == SavedEntryProblem.changed
        ? check(login)
        : LoginFailed(problem);
  }

  /// Takes back what [save] or [update] did, with a second save. Null once
  /// storage has acknowledged that, or if it is done already.
  ///
  /// [SavedEntryProblem.changed] if somebody has changed the entry since. It
  /// stays as it is then, and trying again doesn't help.
  Future<SavedEntryProblem?> undo() async {
    final saved = _saved;
    final file = saved == null ? null : _vault(saved.vault);
    if (saved == null || file == null) {
      return SavedEntryProblem.failed;
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      if (await _prepare(file) case final problem?) {
        return problem;
      }
      final entry = _entry(saved);
      if (saved.isUndone(entry)) {
        return null;
      }
      if (entry == null || !saved.isUnchanged(entry)) {
        return SavedEntryProblem.changed;
      }
      if (proceed?.call() == false) {
        return SavedEntryProblem.failed;
      }
      final problem = saved.before == null
          ? await _bloc.removeSavedEntry(entry)
          : await _bloc.replaceSavedPassword(
              entry,
              saved.password,
              loadLimit: OpenPasskeys.refreshLimit,
            );
      if (problem != SavedEntryProblem.changed) {
        return problem;
      }
    }
    return SavedEntryProblem.failed;
  }

  /// Whether something was saved and its vault is still open.
  bool get canUndo => switch (_saved) {
    final saved? => _vault(saved.vault) != null,
    null => false,
  };

  /// The entry which was saved, if its vault is still open.
  KdbxEntry? get savedEntry => switch (_saved) {
    final saved? => _entry(saved),
    null => null,
  };

  /// Null if it was deleted.
  KdbxEntry? _entry(_SavedLogin saved) => _vault(saved.vault)?.body.rootGroup
      .getAllEntries()
      .where(
        (entry) =>
            !entry.isInRecycleBin() &&
            entry.uuidOrNull?.uuid == saved.after.entry,
      )
      .firstOrNull;

  /// Why what is in the open [file] may not be stored, or null. While a save
  /// runs, the entry can still go away again if that fails. And somebody can
  /// have typed it there without saving, even into a read-only vault.
  SavedEntryProblem? _unsure(KdbxFile file) {
    final problem = _bloc.savedEntryProblem(file);
    return _onlyForNow.contains(problem) || file.hasChangesToSave
        ? problem
        : null;
  }

  static const _onlyForNow = {
    SavedEntryProblem.busy,
    SavedEntryProblem.unsavedEdits,
  };

  /// Whether a vault is left out of [vaults] only for now. The user may want the
  /// login there, so another one must not be taken without asking.
  bool get hasOthers => _eligible.any(
    (file) => _onlyForNow.contains(_bloc.savedEntryProblem(file)),
  );

  /// Only this part has a time limit, see [OpenPasskeys.refreshLimit].
  Future<SavedEntryProblem?> _prepare(KdbxFile file) => _bloc
      .prepareSavedEntry(file)
      .timeout(
        OpenPasskeys.refreshLimit,
        onTimeout: () => SavedEntryProblem.unreachable,
      );

  KdbxFile? _vault(String vault) =>
      _eligible.where((file) => id(file) == vault).firstOrNull;

  Iterable<KdbxEntry> _find(TypedLogin login) => _eligible
      .expand((file) => file.body.rootGroup.getAllEntries())
      .where(
        (entry) =>
            !entry.isRemovedByMerge &&
            !entry.isInRecycleBin() &&
            login.matches(entry),
      );

  String _name(KdbxFile file) =>
      _bloc.fileForKdbxFile(file).fileSource.displayName;

  KnownLogin _known(
    KdbxEntry entry,
    String vault,
    String name, {
    SavedEntryProblem? problem,
  }) => KnownLogin(
    handle: _handle(vault, entry),
    title: _shown(entry, KdbxKeyCommon.TITLE),
    username: _shown(entry, KdbxKeyCommon.USER_NAME),
    vaultId: vault,
    vault: name,
    problem: problem,
  );

  String _handle(String vault, KdbxEntry entry) {
    final handle = AppDataBloc.createUuid();
    _handles[handle] = _KnownEntry(vault, entry);
    return handle;
  }

  /// Whoever protected a title or username doesn't want to see it everywhere.
  // AutoFill rule: protected-names (docs/autofill/rules.md)
  @NonNls
  static String _shown(KdbxEntry entry, KdbxKey key) =>
      entry.getString(key) is ProtectedValue
      ? ''
      : OpenPasskeys.clean(OpenPasskeys.plain(entry, key));
}

/// What is needed to take a save back. [before] is null for a new login.
class _SavedLogin {
  _SavedLogin(this.vault, KdbxEntry entry, {this.before, this.password})
    : after = _KnownEntry(vault, entry),
      _parent = entry.parent?.uuidOrNull?.uuid,
      _modified = _seconds(entry);

  final String vault;
  final _KnownEntry after;
  final _KnownEntry? before;

  /// The old one. A vault can be set to keep no history.
  final StringValue? password;
  // Moving an entry changes neither its fields nor its modification time.
  final String? _parent;
  final int? _modified;

  bool isUndone(KdbxEntry? entry) => switch (before) {
    null => entry == null,
    final before => entry != null && _KnownEntry(vault, entry) == before,
  };

  /// A new login gets deleted with everything in it, so nothing at all may have
  /// changed there.
  bool isUnchanged(KdbxEntry entry) =>
      _KnownEntry(vault, entry) == after &&
      (before != null ||
          entry.history.isEmpty &&
              entry.parent?.uuidOrNull?.uuid == _parent &&
              _seconds(entry) == _modified);

  /// Files have no fractions.
  static int? _seconds(KdbxEntry entry) {
    final time = entry.times.lastModificationTime.get();
    return time == null
        ? null
        : time.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond;
  }
}

/// An entry with the fields which the user has seen.
@immutable
class _KnownEntry {
  _KnownEntry(this.vault, KdbxEntry entry)
    : entry = entry.uuidOrNull?.uuid,
      _fields = Object.hashAllUnordered([
        for (final field in entry.stringEntries) ...[
          Object.hash(field.key, OpenPasskeys.plain(entry, field.key)),
        ],
      ]);

  final String vault;
  final String? entry;

  /// The modification time isn't enough, because it only has seconds. Only a
  /// hash, because this stays in memory after the vault is closed.
  final int _fields;

  @override
  bool operator ==(Object other) =>
      other is _KnownEntry &&
      other.vault == vault &&
      other.entry == entry &&
      other._fields == _fields;

  @override
  int get hashCode => Object.hash(vault, entry, _fields);
}
