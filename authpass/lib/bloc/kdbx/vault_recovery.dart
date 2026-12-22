part of '../kdbx_bloc.dart';

/// Contains only the encrypted bytes and existing source descriptors.
class RecoveryCopy {
  RecoveryCopy(this.source, this.record, this.bytes, this.store);

  final FileSource source;
  final OpenedFile record;
  final Uint8List bytes;
  final RecoveryStore store;

  Future<bool> remove() async {
    final current = await store.read(record.uuid);
    if (current != null) {
      if (!ByteUtils.eq(current, bytes)) {
        return false;
      }
      await store.remove(record.uuid);
    }
    return true;
  }
}

typedef EditorSnapshot = ({KdbxObject object, List<dynamic> fields});
typedef _Restored = ({KdbxOpenedFile opened, List<EditorSnapshot> editors});

/// Deliberately abort the library's write callback. Returning success would
/// tell KDBX that the user's changes had reached the original database.
class _Captured implements Exception {
  _Captured(this.bytes);
  final Uint8List bytes;
}

class VaultRecovery {
  VaultRecovery(this.bloc, this.store);

  final KdbxBloc bloc;
  final RecoveryStore store;
  final _editors = <EditorSnapshot Function()>{};
  bool discoveryFailed = false;

  VoidCallback register(EditorSnapshot Function() capture) {
    _editors.add(capture);
    return () => _editors.remove(capture);
  }

  /// Only the last explicitly discarded draft can retire a form-only copy.
  Future<void> discardForm(KdbxFile file) async {
    if (bloc._openedFileFor(file) != null &&
        !file.isDirty &&
        bloc._pendingForms[file]?.isNotEmpty != true) {
      await bloc._retireRecovery(file);
    }
  }

  /// A modal prompt has a live result callback on the old navigator.
  /// Keep it behind reauthentication until it is submitted or cancelled.
  VoidCallback? holdPrompt() {
    final file = bloc.openedFilesKdbx.firstOrNull;
    return file == null ? null : bloc.holdBackgroundRefresh(file);
  }

  @NonNls
  static const _marker = 'app.authpass.lock.v1';

  /// Discover only copies belonging to known sources. Never take a write
  /// destination or a cloud provider from the recovery file.
  Future<List<RecoveryCopy>> pending(AppData data) async {
    final found = <RecoveryCopy>[];
    discoveryFailed = false;
    final records = <String, OpenedFile>{};
    for (final record in data.previousFiles.followedBy(data.recoveryFiles)) {
      records[record.uuid] = record;
    }
    for (final saved in records.values) {
      try {
        final bytes = await store.read(saved.uuid);
        if (bytes != null) {
          // A later opt-out wins, even if Browse assigned a new UUID.
          final recent = data.previousFiles.where(saved.isSameFileAs);
          final record =
              recent.isEmpty ||
                  recent.any((item) => !item.autofillEnabledOrDefault)
              ? saved.rebuild((b) => b.autofillEnabled = false)
              : saved;
          found.add(
            RecoveryCopy(
              record.toFileSource(bloc.cloudStorageBloc),
              record,
              bytes,
              store,
            ),
          );
        }
      } on Object {
        // A missing provider or unavailable browser storage must not
        // prevent recovering the rest or opening the app.
        discoveryFailed = true;
      }
    }
    return found;
  }

  String _forms(KdbxFile file) {
    final forms = <Object>[];
    for (final capture in _editors) {
      final draft = capture();
      if (identical(draft.object.file, file)) {
        final id = draft.object.uuid;
        final target = file.body.rootGroup
            .getAllGroupsAndEntries()
            .where((object) => object.uuid == id)
            .single;
        if (!identical(target, draft.object)) {
          throw const FormatException();
        }
        forms.add([id.uuid, draft.object is KdbxEntry, draft.fields]);
      }
    }
    if (forms.length != (bloc._pendingForms[file]?.length ?? 0)) {
      // An unknown editor must stay mounted behind verification.
      throw const FormatException();
    }
    return jsonEncode(forms);
  }

  /// Drain writes first, including preflight and Save As bookkeeping. If a
  /// write stalls the caller can still fall back to in-memory verification.
  Future<List<RecoveryCopy>> seal() async {
    for (final file in bloc.openedFilesKdbx) {
      final drained = bloc._saveDrained[file];
      if (drained != null) {
        await drained.future.timeout(const Duration(seconds: 15));
      }
      if (file.saveLock.locked) {
        await file.saveLock
            .synchronized(() {})
            .timeout(const Duration(seconds: 15));
      }
    }
    // Let already queued metadata notifications reach dirtyObjectsChanged
    // before watching for edits made during serialization.
    await Future<void>.delayed(Duration.zero);
    if (!bloc.preserveOnLock) {
      // The pending save succeeded and there are no outstanding drafts.
      await bloc.closeAllFiles(clearQuickUnlock: false);
      return [];
    }
    final opened = bloc.openedFiles;
    final copies = <RecoveryCopy>[];
    final snapshots = <KdbxFile, String>{};
    final subscriptions = <StreamSubscription<Set<KdbxObject>>>[];
    var changed = false;
    bool stable() =>
        !changed &&
        identical(opened, bloc.openedFiles) &&
        snapshots.entries.every(
          (e) =>
              !e.key.saveLock.locked &&
              bloc._saveDrained[e.key] == null &&
              _forms(e.key) == e.value,
        );
    try {
      for (final item in opened.values) {
        final file = item.kdbxFile;
        bloc._markSaveAttempted(file);
        subscriptions.add(
          file.dirtyObjectsChanged.listen((_) => changed = true),
        );
        snapshots[file] = _forms(file);
      }
      for (final item in opened.values) {
        if (!stable()) {
          throw const FormatException();
        }
        final file = item.kdbxFile;
        final bytes = await _encode(item, snapshots[file]!);
        final copy = RecoveryCopy(
          item.fileSource,
          item.openedFile,
          bytes,
          store,
        );
        final check = await _decode(copy, file.credentials);
        check.opened.kdbxFile.dispose();
        copies.add(copy);
      }
      for (final copy in copies) {
        if (!stable()) {
          throw const FormatException();
        }
        final file = opened[copy.source]!.kdbxFile;
        if (!file.isDirty && bloc._pendingForms[file]?.isNotEmpty != true) {
          // A clean peer is needed only for this session's unlock challenge.
          continue;
        }
        final previous = await store.read(copy.record.uuid);
        final owner = bloc._recovered[file];
        if (previous != null &&
            (owner == null || !ByteUtils.eq(previous, owner.bytes))) {
          throw const FormatException();
        }
        await store.put(copy.record.uuid, copy.bytes);
        final stored = await store.read(copy.record.uuid);
        if (stored == null || !ByteUtils.eq(stored, copy.bytes)) {
          throw const FormatException();
        }
        bloc._recovered[file] = copy;
        // A later Browse can give this path a new UUID and evict its
        // previousFiles entry. Keep the original descriptor until retirement.
        await bloc.appDataBloc.update<void>((builder, _) {
          builder.recoveryFiles
            ..removeWhere((item) => item.uuid == copy.record.uuid)
            ..add(copy.record);
        });
      }
      if (copies.isEmpty || !stable()) {
        throw const FormatException();
      }
      // No await between the final check and detaching the entire live set.
      _editors.clear();
      await bloc.closeAllFiles(clearQuickUnlock: false);
      return copies;
    } finally {
      for (final subscription in subscriptions) {
        unawaited(subscription.cancel());
      }
    }
  }

  @NonNls
  Future<Uint8List> _encode(KdbxOpenedFile item, String forms) async {
    final file = item.kdbxFile;
    final origin = item._acceptedOrigin;
    final dirty = file.isDirty;
    final Uint8List bytes;
    try {
      await file.saveTo<Never>((bytes) async => throw _Captured(bytes));
    } on _Captured catch (captured) {
      bytes = captured.bytes;
    }
    // Only the isolated copy ever receives the draft and revision metadata.
    final clone = await bloc.kdbxFormat.read(bytes, file.credentials);
    try {
      final data = clone.body.meta.customData;
      if (data.containsKey(_marker)) {
        throw const FormatException();
      }
      data[_marker] = jsonEncode({
        'id': item.openedFile.uuid,
        'dirty': dirty,
        'forms': forms,
        'origin': base64Encode(origin.content),
        'metadata': origin.metadata,
      });
      return await clone.save();
    } finally {
      clone.dispose();
    }
  }

  @NonNls
  Future<_Restored> _decode(RecoveryCopy copy, Credentials credentials) async {
    final file = await bloc.kdbxFormat.read(copy.bytes, credentials);
    try {
      final custom = file.body.meta.customData;
      final data = jsonDecode(custom[_marker]!) as Map<String, dynamic>;
      if (data['id'] != copy.record.uuid) {
        throw const FormatException();
      }
      final original = KdbxCustomData.create();
      for (final e in custom.entries) {
        if (e.key != _marker) {
          original[e.key] = e.value;
        }
      }
      custom.overwriteFrom(original);
      if (data['dirty'] == true) {
        // A recovery snapshot has never been saved to the original source.
        file.body.meta.modify(() {});
      }
      final origin = FileContent(
        base64Decode(data['origin'] as String),
        data['metadata'] as Map<String, dynamic>?,
      );
      final editors = <EditorSnapshot>[];
      for (final row in jsonDecode(data['forms'] as String) as List<dynamic>) {
        final values = row as List<dynamic>;
        final target = file.body.rootGroup
            .getAllGroupsAndEntries()
            .where((e) => e.uuid.uuid == values[0])
            .single;
        if ((target is KdbxEntry) != values[1]) {
          throw const FormatException();
        }
        editors.add((object: target, fields: values[2] as List<dynamic>));
      }
      return (
        opened: KdbxOpenedFile(
          fileSource: copy.source,
          openedFile: copy.record,
          kdbxFile: file,
          kdbxFileContent: origin,
        ),
        editors: editors,
      );
    } on Object {
      file.dispose();
      rethrow;
    }
  }
}

/// Nothing is published until every vault has been decrypted in this attempt.
class RecoveryAttempt {
  RecoveryAttempt(
    this.recovery,
    List<RecoveryCopy> copies, {
    this.startup = false,
  }) : copies = List.of(copies);

  final VaultRecovery recovery;
  final bool startup;
  final List<RecoveryCopy> copies;
  final _ready = <_Restored>[];
  int _epoch = 0;
  bool get complete => _ready.length == copies.length;
  RecoveryCopy get next => copies[_ready.length];

  /// Stored copies may be from unrelated sessions. A live lock always
  /// requires all of its vaults, even after interrupting verification.
  bool deferCurrent() {
    if (!startup || complete || copies.length == 1) {
      return false;
    }
    _epoch++;
    copies.removeAt(_ready.length);
    return true;
  }

  void reset() {
    _epoch++;
    for (final item in _ready) {
      item.opened.kdbxFile.dispose();
    }
    _ready.clear();
  }

  Future<bool> unlock(String password, Uint8List? keyFile) async {
    final epoch = _epoch;
    final copy = next;
    for (final credentials in KdbxBloc._passwordAttempts(password, keyFile)) {
      try {
        final result = await recovery._decode(copy, credentials);
        if (epoch != _epoch || complete || next != copy) {
          result.opened.kdbxFile.dispose();
          return false;
        }
        _ready.add(result);
        return true;
      } on KdbxInvalidKeyException {
        continue;
      } on Object {
        return false;
      }
    }
    return false;
  }

  List<EditorSnapshot> install() {
    final bloc = recovery.bloc;
    if (!complete || bloc.openedFilesKdbx.isNotEmpty) {
      throw const FormatException();
    }
    final opened = <FileSource, KdbxOpenedFile>{};
    for (final item in _ready) {
      final file = item.opened;
      opened[file.fileSource] = file;
      // The original may have changed while locked. Force the ordinary
      // conflict preflight on first write. Never mirror the recovery bytes.
      bloc._needsReconciliation[file._acceptedOrigin] = true;
      if (file.kdbxFile.isDirty || item.editors.isNotEmpty) {
        bloc._recovered[file.kdbxFile] = copies[opened.length - 1];
      }
    }
    if (opened.length != copies.length) {
      throw const FormatException();
    }
    final editors = _ready.expand((item) => item.editors).toList();
    _ready.clear();
    bloc.clearEntryByUuidLookup();
    bloc._openedFiles.add(OpenedKdbxFiles(opened));
    for (final item in opened.values) {
      bloc._reportDuplicateUuids(item.fileSource, item.kdbxFile);
    }
    return editors;
  }
}
