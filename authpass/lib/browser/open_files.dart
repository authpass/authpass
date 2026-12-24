import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:kdbx/kdbx.dart';

import 'database.dart';
import 'presence.dart' show browserStrings;
import 'sample_files.dart';

// Borrow only files AuthPass already unlocked. Pairings bind a source AND
// its root UUID, never a row number, display name, path or browser input.
class OpenFiles implements ChromeFiles {
  OpenFiles(this.bloc, {this.samples});

  final KdbxBloc bloc;
  // The automated target additionally restricts access to pinned fixtures.
  final SampleFiles? samples;

  Map<Database, KdbxFile> get _current {
    final files = <({String id, String label, KdbxFile file})>[];
    for (final item in bloc.openedFiles.values) {
      final file = item.kdbxFile;
      if (file.isDirty || !item.openedFile.autofillEnabledOrDefault) {
        continue;
      }
      final uuid = item.fileSource.uuid;
      final id = fingerprint(
        utf8.encode(jsonEncode([uuid, file.body.rootGroup.uuid.uuid])),
      );
      final String label;
      if (samples case final pinned?) {
        final sample = pinned.available
            .where((db) => db.name == uuid)
            .singleOrNull;
        if (sample == null ||
            fingerprint(item.kdbxFileContent.content) != pinned.pins[sample]) {
          continue;
        }
        label = sample.label;
      } else {
        final source = item.fileSource;
        final title =
            file.body.meta.databaseName.get()?.trim() ?? ''; // NON-NLS
        final basename = source is FileSourceLocal
            ? source.file.basename
            : ''; // NON-NLS
        // Never put full paths in the Hello prompt.
        label = [
          title.isEmpty ? browserStrings.chromeDatabase : title,
          if (basename.isNotEmpty && basename != title) ...[basename],
        ].join(' · '); // NON-NLS
      }
      files.add((id: id, label: label, file: file));
    }
    // Separate copies with the same title and basename need a stable
    // distinction. Otherwise it is only noise next to the pairing code.
    return {
      for (final (:id, :label, :file) in files) ...{
        Database(
          id,
          files.where((other) => other.label == label).length > 1
              ? '$label · ${id.substring(0, 6)}' // NON-NLS
              : label,
        ): file,
      },
    };
  }

  /// Reports when files open or close, and separately when one is edited or
  /// saved. [KdbxBloc] announces a save before the file counts as saved.
  void watch({
    required void Function() onFiles,
    required void Function() onContents,
  }) {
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

  @override
  List<Database> get available => _current.keys.toList();

  @override
  Database resolve(String name) {
    if (base64Decode(name).length != 32) {
      throw const FormatException();
    }
    return available.where((db) => db.name == name).singleOrNull ??
        Database(name, browserStrings.chromeClosed(name.substring(0, 6)));
  }

  @override
  String identity(Set<Database> scope) =>
      fingerprint(utf8.encode(jsonEncode(scope.map((db) => db.name).toList())));

  @override
  Future<KdbxFile?> open(Database db) async => _current[db];

  @override
  bool current(Map<Database, KdbxFile> opened) {
    final files = _current;
    return opened.entries.every((e) => identical(files[e.key], e.value));
  }

  @override
  bool canSave(KdbxFile file) =>
      samples == null && bloc.canAddAutofillLink(file);

  @override
  Future<bool> addWebsite(KdbxEntry entry, String origin) =>
      bloc.addAutofillWebsite(entry, origin);

  @override
  Future<KdbxEntry?> createLogin(
    KdbxFile file, {
    required String origin,
    required String username,
    required String password,
  }) => bloc.createAutofillLogin(
    file,
    origin: origin,
    username: username,
    password: password,
  );

  @override
  void release(KdbxFile file) {
    // KdbxBloc alone owns the file and decides when to dispose it.
  }
}
