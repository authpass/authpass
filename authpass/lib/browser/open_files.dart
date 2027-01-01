import 'dart:async';
import 'dart:convert';

import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:kdbx/kdbx.dart';

import 'database.dart';
import 'desktop_browser.dart';
import 'presence.dart' show browserStrings;
import 'sample_files.dart';

typedef _OpenFile = ({
  Database database,
  DatabaseState state,
  KdbxOpenedFile item,
});

// Borrow only files AuthPass already unlocked. Pairings bind a source AND
// its root UUID, never a row number, display name, path or browser input.
// Choosing a file again gives it a new source, so they also remember a
// fingerprint of its location. A copy stored elsewhere has a different one.
class OpenFiles implements ChromeFiles {
  OpenFiles(this.bloc, {this.samples});

  final KdbxBloc bloc;
  // The automated target additionally restricts access to pinned fixtures.
  final SampleFiles? samples;

  /// What the storage says about which file a cloud source is. Asking for it
  /// can take a moment, see [watch].
  final _identities = Expando<String>();
  void Function()? _onLocated;

  /// Every open file that can be paired, with its plain name.
  List<_OpenFile> get _open {
    final files = <_OpenFile>[];
    for (final item in bloc.openedFiles.values) {
      final file = item.kdbxFile;
      final source = item.fileSource;
      final root = file.body.rootGroup.uuid.uuid;
      final id = _fingerprint([source.uuid, root]);
      final String label;
      if (samples case final pinned?) {
        final sample = pinned.available
            .where((db) => db.name == source.uuid)
            .singleOrNull;
        if (sample == null ||
            !pinned.known(sample, item.kdbxFileContent.content)) {
          continue;
        }
        label = sample.label;
      } else {
        label = _label(source, file);
      }
      files.add((
        database: Database(
          id,
          label,
          location: switch (_place(source)) {
            null => null,
            final place => _fingerprint([...place, root]),
          },
        ),
        // Not isDirty. A failed save leaves the save counter changed, which
        // AuthPass does not offer to save. Logins never depend on it.
        state: !item.openedFile.autofillEnabledOrDefault
            ? DatabaseState.disabled
            // Allowing it now would not remember where it is stored, and the
            // same ID can lead to another file later.
            : source is FileSourceCloudStorage && _identities[source] == null
            ? DatabaseState.unlocated
            : file.hasChangesToSave
            ? DatabaseState.unsaved
            : DatabaseState.ready,
        item: item,
      ));
    }
    return files;
  }

  static String _fingerprint(List<String> parts) =>
      fingerprint(utf8.encode(jsonEncode(parts)));

  /// What stays the same when somebody chooses the same file again.
  List<String>? _place(FileSource source) => switch (source) {
    FileSourceLocal() => ['local', source.file.absolute.path], // NON-NLS
    FileSourceCloudStorage() => switch (_identities[source]) {
      null => null,
      final identity => ['cloud', source.provider.id, identity], // NON-NLS
    },
    _ => null,
  };

  // Never put full paths in here. It is stored with the pairing and shown in
  // the Hello prompt.
  static String _label(FileSource source, KdbxFile file) {
    final title = _short(file.body.meta.databaseName.get());
    final (name, storage) = switch (source) {
      FileSourceLocal() => (source.file.basename, null),
      FileSourceCloudStorage() => (
        source.fileInfo['name']?.split('/').last, // NON-NLS
        source.storageName(browserStrings),
      ),
      _ => (null, null),
    };
    final basename = _short(name);
    return [
      title.isEmpty ? browserStrings.chromeDatabase : title,
      if (basename.isNotEmpty && basename != title) ...[basename],
      ?storage,
    ].join(' · '); // NON-NLS
  }

  static final _invisible = RegExp(r'[\p{C}\s]+', unicode: true);

  /// Names come from the database. One must not be able to add lines to the
  /// prompt or fill it up, nor the small record that Windows allows.
  static String _short(String? text) {
    if (text == null) {
      return ''; // NON-NLS
    }
    final runes = text.replaceAll(_invisible, ' ').trim().runes; // NON-NLS
    return runes.length > 40
        ? '${String.fromCharCodes(runes.take(39))}…' // NON-NLS
        : String.fromCharCodes(runes);
  }

  bool _unlocated(_OpenFile file) =>
      file.item.fileSource is FileSourceCloudStorage &&
      file.database.location == null;

  /// The open file of each database in [scope]. The source comes first, so
  /// that two paired copies never both lead to the same file.
  Map<Database, _OpenFile> _match(Set<Database> scope) {
    final open = _open;
    final matches = <Database, _OpenFile>{};
    for (final db in scope) {
      for (final file in open) {
        // The saved path of a WebDAV file leads elsewhere after signing in to
        // another server. A local file may have been moved.
        if (file.database == db &&
            !(file.item.fileSource is FileSourceCloudStorage &&
                db.location != null &&
                db.location != file.database.location)) {
          matches[db] = file;
        }
      }
    }
    for (final db in scope) {
      if (db.location == null || matches.containsKey(db)) {
        continue;
      }
      for (final file in open) {
        if (file.database.location == db.location &&
            !matches.values.any((used) => identical(used.item, file.item))) {
          matches[db] = file;
          break;
        }
      }
    }
    // Probably the paired one, but its storage can't confirm that. Its state
    // keeps anybody from using it.
    for (final db in scope) {
      for (final file in open) {
        if (file.database == db && _unlocated(file)) {
          matches.putIfAbsent(db, () => file);
        }
      }
    }
    return matches;
  }

  @override
  Map<Database, ({Database database, DatabaseState state})> find(
    Set<Database> scope,
  ) {
    final matches = _match(scope);
    return {
      for (final db in scope) ...{
        db: switch (matches[db]) {
          null => (database: db, state: DatabaseState.closed),
          // It could be another file, so keep the name of the paired one.
          final open when _unlocated(open) && db.named => (
            database: db,
            state: open.state,
          ),
          final open => (
            database: Database(
              db.name,
              open.database.label,
              location: open.database.location ?? db.location,
            ),
            state: open.state,
          ),
        },
      },
    };
  }

  @override
  Map<Database, DatabaseState> others(Set<Database> scope) {
    final used = _match(scope).values.toList();
    // Also not a second time, when the same file is open twice.
    bool known(_OpenFile file) => used.any(
      (other) =>
          identical(other.item, file.item) ||
          file.database.location != null &&
              other.database.location == file.database.location,
    );
    return {
      for (final file in _open) ...{
        if (!known(file)) ...{
          file.database: file.state,
        },
      },
    };
  }

  /// The open files of those in [scope] that are open.
  Map<Database, KdbxOpenedFile> opened(Set<Database> scope) =>
      _match(scope).map((db, file) => MapEntry(db, file.item));

  /// Reports when files open or close, and separately when one is edited or
  /// saved. [KdbxBloc] announces a save before the file counts as saved.
  void watch({
    required void Function() onFiles,
    required void Function() onContents,
  }) {
    _onLocated = onContents;
    final watched = Map<KdbxFile, StreamSubscription<void>>.identity();
    void follow(OpenedKdbxFiles current) {
      final open = Set<KdbxFile>.identity()
        ..addAll(current.values.map((item) => item.kdbxFile));
      watched.removeWhere((file, subscription) {
        if (open.contains(file)) {
          return false;
        }
        unawaited(subscription.cancel());
        return true;
      });
      for (final file in open) {
        watched.putIfAbsent(
          file,
          () => file.dirtyObjectsChanged.listen((_) => onContents()),
        );
      }
      locate();
    }

    var previous = bloc.openedFiles;
    follow(previous);
    bloc.openedFilesChanged.listen((current) {
      if (!identical(previous, current)) {
        previous = current;
        follow(current);
        onFiles();
      }
    });
  }

  /// Asks the storage of each open cloud file which one it is, unless that is
  /// known. Again whenever it matters, since the person can sign in meanwhile.
  void locate() {
    for (final item in bloc.openedFiles.values) {
      if (item.fileSource case final FileSourceCloudStorage source) {
        unawaited(_identify(source));
      }
    }
  }

  Future<void> _identify(FileSourceCloudStorage source) async {
    if (_identities[source] != null) {
      return;
    }
    try {
      _identities[source] = await source.provider.loadFileIdentity(
        source.fileInfo,
      );
    } catch (_) {
      // For example signed out. Never log it: it could quote credentials.
      return;
    }
    _onLocated?.call();
  }

  // Separate copies with the same title and basename need a stable
  // distinction. Otherwise it is only noise next to the pairing code.
  @override
  List<Database> get available {
    final ready = [
      for (final MapEntry(key: db, value: state) in others(
        const {},
      ).entries) ...[
        if (state == DatabaseState.ready) ...[db],
      ],
    ];
    return [
      for (final db in ready) ...[
        if (ready.where((other) => other.label == db.label).length > 1) ...[
          Database(
            db.name,
            '${db.label} · ${db.name.substring(0, 6)}', // NON-NLS
            location: db.location,
          ),
        ] else ...[
          db,
        ],
      ],
    ];
  }

  @override
  Database resolve(String name) {
    if (base64Decode(name).length != 32) {
      throw const FormatException();
    }
    return Database(
      name,
      browserStrings.chromeClosed(name.substring(0, 6)),
      named: false,
    );
  }

  @override
  String identity(Set<Database> scope) =>
      fingerprint(utf8.encode(jsonEncode(scope.map((db) => db.name).toList())));

  KdbxFile? _ready(Map<Database, _OpenFile> matches, Database db) =>
      switch (matches[db]) {
        (:final item, state: DatabaseState.ready, database: _) => item.kdbxFile,
        _ => null,
      };

  @override
  Future<KdbxFile?> open(Database db) async => _ready(_match({db}), db);

  @override
  bool current(Map<Database, KdbxFile> opened) {
    final matches = _match(opened.keys.toSet());
    return opened.entries.every(
      (e) => identical(_ready(matches, e.key), e.value),
    );
  }

  @override
  bool canSave(KdbxFile file) =>
      (samples == null ||
          (DesktopBrowser.firefox.available &&
              _open.any((item) => item.item.kdbxFile == file))) &&
      bloc.canAddAutofillLink(file);

  @override
  Future<bool> addWebsite(KdbxEntry entry, String origin) =>
      bloc.addAutofillWebsite(entry, origin);

  @override
  Future<UndoWebsiteLink?> linkWebsite(WebsiteLink link) => link.save(bloc);

  @override
  Future<KdbxEntry?> createLogin(
    KdbxFile file, {
    required String? clientVersion,
    required String origin,
    required String username,
    required String password,
    required bool Function() isNew,
  }) async {
    KdbxEntry? entry;
    try {
      entry = await bloc.createAutofillLogin(
        file,
        origin: origin,
        username: username,
        password: password,
        isNew: isNew,
      );
      if (entry != null) {
        _rememberSample(file);
      }
      return entry;
    } finally {
      if (samples == null) {
        bloc.analytics.trackIntegration(
          IntegrationAction.chromeSave,
          entry == null ? IntegrationResult.failed : IntegrationResult.saved,
          chromeVersion: clientVersion,
        );
      }
    }
  }

  @override
  bool canAddPasskey(KdbxFile file) => bloc.canAddSavedEntry(file);

  @override
  Future<(T?, NewPasskeyProblem?)> createPasskey<T extends Object>(
    KdbxFile file,
    NewPasskeyRequest request, {
    required Iterable<KdbxFile> within,
    required String createdAt,
    required bool Function() proceed,
    required Future<T> Function(Passkey passkey) respond,
  }) async {
    if (!canAddPasskey(file)) {
      return (null, NewPasskeyProblem.failed);
    }
    final passkeys = OpenPasskeys(bloc);
    final result = await passkeys.create(
      request,
      vault: passkeys.id(file),
      within: within,
      createdAt: createdAt,
      proceed: proceed,
      respond: respond,
    );
    _rememberSample(file);
    return result;
  }

  // Only accept new sample bytes written by AuthPass in this process.
  void _rememberSample(KdbxFile file) {
    if (samples case final pinned?) {
      for (final item in bloc.openedFiles.values) {
        if (item.kdbxFile == file) {
          pinned.saved.add(fingerprint(item.kdbxFileContent.content));
        }
      }
    }
  }

  @override
  void release(KdbxFile file) {
    // KdbxBloc alone owns the file and decides when to dispose it.
  }
}
