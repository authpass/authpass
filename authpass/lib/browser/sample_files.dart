import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_totp/fillable_code.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:kdbx/kdbx.dart';
import 'package:path/path.dart' as p;

import 'database.dart';

abstract class ChromeFiles {
  List<Database> get available;
  Database resolve(String name);

  /// What is known about each database in [scope] now, with its current name.
  Map<Database, ({Database database, DatabaseState state})> find(
    Set<Database> scope,
  );

  /// The open databases that are not in [scope], and whether Chrome could use
  /// them.
  Map<Database, DatabaseState> others(Set<Database> scope);
  String identity(Set<Database> scope);
  Future<KdbxFile?> open(Database db);
  bool current(Map<Database, KdbxFile> opened);
  void release(KdbxFile file);

  /// Whether AuthPass can save a small change to [file] right now without
  /// touching anyone else's unsaved edits.
  bool canSave(KdbxFile file);
  Future<bool> addWebsite(KdbxEntry entry, String origin);
  Future<UndoWebsiteLink?> linkWebsite(WebsiteLink link);

  /// Returns the new entry only once it is saved. Asks [isNew] again if this
  /// loaded a newer version of [file].
  Future<KdbxEntry?> createLogin(
    KdbxFile file, {
    required String? clientVersion,
    required String origin,
    required String username,
    required String password,
    required bool Function() isNew,
  });

  /// Whether AuthPass can save a new passkey in [file] right now.
  bool canAddPasskey(KdbxFile file);

  /// Saves a new passkey in [file], see [OpenPasskeys.create]. Looks for the
  /// ones that exist only in the vaults [within].
  Future<(T?, NewPasskeyProblem?)> createPasskey<T extends Object>(
    KdbxFile file,
    NewPasskeyRequest request, {
    required Iterable<KdbxFile> within,
    required String createdAt,
    required bool Function() proceed,
    required Future<T> Function(Passkey passkey) respond,
  });
}

extension DatabaseLabels on ChromeFiles {
  /// The name of [db], which is in [scope] or open. Databases that would look
  /// the same here, such as a copy that is open next to the paired one, get an
  /// identifier.
  String label(Database db, Set<Database> scope) {
    final open = others(scope).keys;
    // On another WebDAV server, an open file can have the ID of a paired one.
    // Only the location tells them apart, and each has its own name.
    final own =
        open
            .where((other) => other == db && other.location == db.location)
            .firstOrNull ??
        find({...scope, db})[db]!.database;
    final same = [
      for (final item in find(scope).values) ...[item.database],
      ...open,
    ].where((other) => other.label == own.label);
    if (same.length < 2) {
      return own.label;
    }
    final id = same.where((other) => other == own).length > 1
        ? own.location ?? own.name
        : own.name;
    return '${own.label} · ${id.substring(0, 6)}'; // NON-NLS
  }
}

// Each signed build pins the exact encrypted bytes of its two resources.
// Neither the launcher nor the browser supplies a path or a digest.
class SampleFiles implements ChromeFiles {
  SampleFiles(this.directory, this.pins);

  factory SampleFiles.bundled() {
    final binary = File(Platform.resolvedExecutable).parent;
    final contents = Platform.isMacOS ? binary.parent : binary;
    final pins = const String.fromEnvironment(
      'DEMO_FILES', // NON-NLS
    ).split(':'); // NON-NLS
    return SampleFiles(
      Directory(p.join(contents.path, 'Resources')), // NON-NLS
      Map.fromIterables(Database.values, pins),
    );
  }

  final Directory directory;
  final Map<Database, String> pins;

  /// Fingerprints of what AuthPass saved itself since it started.
  final saved = <String>{};

  bool known(Database db, Uint8List content) {
    final found = fingerprint(content);
    return found == pins[db] || saved.contains(found);
  }

  @override
  List<Database> get available => Database.values;

  @override
  Database resolve(String name) =>
      available.singleWhere((db) => db.name == name);

  // The pinned files are always there. Opening one checks its contents.
  @override
  Map<Database, ({Database database, DatabaseState state})> find(
    Set<Database> scope,
  ) => {
    for (final db in scope) ...{
      db: (database: db, state: DatabaseState.ready),
    },
  };

  @override
  Map<Database, DatabaseState> others(Set<Database> scope) => {
    for (final db in available) ...{
      if (!scope.contains(db)) ...{db: DatabaseState.ready},
    },
  };

  @override
  void release(KdbxFile file) => file.dispose();

  // A stable extension ID must not extend an existing database grant to
  // freshly generated files in another build.
  @override
  String identity(Set<Database> scope) =>
      scope.map((db) => '${db.name}=${pins[db]!}').join(','); // NON-NLS

  // The build pins these exact bytes, so they can never be saved.
  @override
  bool canSave(KdbxFile file) => false;

  @override
  Future<bool> addWebsite(KdbxEntry entry, String origin) async => false;

  @override
  Future<UndoWebsiteLink?> linkWebsite(WebsiteLink link) async => null;

  @override
  Future<KdbxEntry?> createLogin(
    KdbxFile file, {
    required String? clientVersion,
    required String origin,
    required String username,
    required String password,
    required bool Function() isNew,
  }) async => null;

  @override
  bool canAddPasskey(KdbxFile file) => false;

  @override
  Future<(T?, NewPasskeyProblem?)> createPasskey<T extends Object>(
    KdbxFile file,
    NewPasskeyRequest request, {
    required Iterable<KdbxFile> within,
    required String createdAt,
    required bool Function() proceed,
    required Future<T> Function(Passkey passkey) respond,
  }) async => (null, NewPasskeyProblem.failed);

  // Synchronous so the last check and the socket write share one event turn.
  // The generated files are under 2 KiB. Bound reads even after replacement.
  Uint8List? _read(Database db) {
    final path = p.join(directory.path, db.filename);
    try {
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      final handle = File(path).openSync();
      try {
        final bytes = handle.readSync(8192);
        return bytes.length < 8192 && fingerprint(bytes) == pins[db]
            ? bytes
            : null;
      } finally {
        handle.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  @override
  bool current(Map<Database, KdbxFile> opened) => opened.entries.every(
    (item) => !item.value.isDirty && _read(item.key) != null,
  );

  @override
  Future<KdbxFile?> open(Database db) async {
    final bytes = _read(db);
    if (bytes == null) {
      return null;
    }
    // Same reader as an ordinary AuthPass open, without registering recent
    // files, quick unlock, cloud storage or credential provider mirrors.
    final result = await KdbxBloc.readKdbxFile(
      KdbxFormat(),
      KdbxReadArgs(bytes, db.credentials),
    );
    return result.file;
  }
}

/// The logins that can be filled, or the entries with a usable one-time [code].
Iterable<KdbxEntry> searchableEntries(
  KdbxGroup group, {
  bool code = false,
}) sync* {
  if (group == group.file.recycleBin || group.enableSearching.get() == false) {
    return;
  }
  for (final entry in group.entries) {
    // This prototype has no reference resolver. Never show or release a
    // literal KeePass field reference or assume a field exists.
    // AutoFill rule: protected-names (docs/autofill/rules.md)
    final field = entry.getString(KdbxKeyCommon.USER_NAME);
    final username = field is PlainValue ? field.getText() : null;
    if (code) {
      // Some people keep codes apart from their logins, without a user name.
      if ((field.isNullOrEmpty() ||
              (username != null && isFillable(username))) &&
          fillableToken(entry) != null) {
        yield entry;
      }
      continue;
    }
    if (!entry.getString(KdbxKeyCommon.PASSWORD).isNullOrEmpty() &&
        username != null &&
        isFillable(username)) {
      yield entry;
    }
  }
  for (final child in group.groups) {
    yield* searchableEntries(child, code: code);
  }
}

final _reference = RegExp('{REF:', caseSensitive: false);

bool isFillable(String value) =>
    value.isNotEmpty && !_reference.hasMatch(value);

// Only at the start: a bare host can carry another address in its query.
final _scheme = RegExp('^[a-z][a-z0-9+.-]*://', caseSensitive: false);

const _webSchemes = {'https', 'http'}; // NON-NLS

// Uri takes almost any text for a host. Allow names people really save,
// including international ones and those of a home network.
final _host = RegExp(r'^[\p{L}\p{M}\p{N}._:-]+$', unicode: true);

/// The host and port of a saved web address, without its path, query or any
/// embedded user name. Null for other text somebody kept in a URL field.
String? siteLabel(String url) {
  final saved = url.trim();
  if (_reference.hasMatch(saved)) {
    return null;
  }
  final bare = !_scheme.hasMatch(saved);
  final uri = Uri.tryParse(bare ? 'https://$saved' : saved); // NON-NLS
  if (uri == null || !_webSchemes.contains(uri.scheme)) {
    return null;
  }
  final String host;
  try {
    host = Uri.decodeComponent(uri.host);
  } on Exception {
    return null;
  }
  // A single word without a scheme is as likely to be a note.
  const dot = '.'; // NON-NLS
  if (!_host.hasMatch(host) || (bare && !host.contains(dot))) {
    return null;
  }
  return uri.hasPort ? '$host:${uri.port}' : host; // NON-NLS
}

Iterable<String> savedSites(KdbxEntry entry) =>
    entry.unprotectedAutofillUrls.map(siteLabel).nonNulls.toSet();

// Show the URL that actually matched, including KP2A_URL-only logins.
// Never display a protected field or a URL's query string in the chooser.
String? matchingUrl(HumanAutofillMatcher matcher, KdbxEntry entry) {
  String? related;
  for (final url in entry.unprotectedAutofillUrls) {
    if (_reference.hasMatch(url)) {
      continue;
    }
    switch (matcher.matchUrl(url)) {
      case CredentialMatchQuality.host:
        return url;
      case CredentialMatchQuality.registrableDomain:
        related ??= url;
      default:
        break;
    }
  }
  return related;
}

// Only reveal the chosen password after approval and only when requested.
String? samplePasswordForFill(KdbxEntry entry) {
  final value = entry.getString(KdbxKeyCommon.PASSWORD)?.getText();
  return value == null || value.isEmpty || _reference.hasMatch(value)
      ? null
      : value;
}
