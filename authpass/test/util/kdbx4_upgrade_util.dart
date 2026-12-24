import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:autofill_shared/autofill_manifest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'kdbx3_fixture.dart';
import 'test_util.dart';

/// A storage which knows revisions, like most cloud storages.
class UpgradeFileSource extends FileSource {
  UpgradeFileSource(this.stored)
    : super(databaseName: 'Synthetic', uuid: 'upgrade-source');

  Uint8List stored;
  int revision = 1;
  bool offline = false;
  bool failWrite = false;
  bool readOnly = false;
  bool conflictOnWrite = false;
  final written = <Uint8List>[];

  /// Called while the file is written, before storage acknowledges it.
  FutureOr<void> Function()? duringWrite;

  void changeElsewhere(Uint8List bytes) {
    stored = bytes;
    revision++;
  }

  @override
  Stream<FileContent> load() async* {
    if (offline) {
      throw StateError('offline');
    }
    yield FileContent(stored, <String, dynamic>{'revision': revision});
  }

  @override
  Future<Map<String, dynamic>?> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    if (failWrite) {
      throw StateError('offline');
    }
    if (conflictOnWrite || previousMetadata?['revision'] != revision) {
      throw StorageConflictException('synthetic');
    }
    await duringWrite?.call();
    written.add(bytes);
    changeElsewhere(bytes);
    return <String, dynamic>{'revision': revision};
  }

  @override
  bool get supportsWrite => !readOnly;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.webDav;

  @override
  String get displayNameFromPath => 'vault';

  @override
  String get displayPath => '/synthetic/vault.kdbx';

  @override
  FileSource copyWithDatabaseName(String databaseName) => this;
}

class FakeAppDataBloc extends Fake implements AppDataBloc {
  var appData = AppData();

  @override
  Future<AppData> load() async => appData;

  @override
  Future<T> update<T>(
    T Function(AppDataBuilder builder, AppData data) updater,
  ) async {
    late T ret;
    appData = appData.rebuild((b) => ret = updater(b, appData));
    return ret;
  }

  @override
  Future<OpenedFile> openedFile(
    FileSource file, {
    required String? name,
    OpenedFile? oldFile,
    Color? defaultColor,
  }) async => OpenedFile(
    (b) => b
      ..lastOpenedAt = DateTime.utc(2026)
      ..uuid = file.uuid
      ..sourceType = OpenedFilesSourceType.Url
      ..sourcePath = file.displayPath
      ..name = name
      ..autofillEnabled = true,
  );
}

class _FakeEvents extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeAnalytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _FakeEvents();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeCloudStorageBloc extends Fake implements CloudStorageBloc {}

/// Remembers the vaults AutoFill can open with the key it was given.
class RecordingMirror extends Fake implements AutofillMirror {
  final opened = <KdbxFile>[];

  @override
  MacAutofill? macAutofill;

  @override
  Future<bool> syncFile({
    required String fileUuid,
    required String name,
    required TransformedKeyCredentials? credentials,
    required Uint8List bytes,
  }) async {
    if (credentials == null) {
      return false;
    }
    opened.add(await KdbxFormat().read(bytes, credentials));
    return true;
  }

  @override
  Future<void> markLocked() async {}

  @override
  Future<AutofillManifest> readManifest() async =>
      AutofillManifest(entries: []);
}

/// Quick unlock is not used here, but must not be touched either.
class UntouchedQuickUnlock extends Fake implements QuickUnlockStorage {}

class UpgradeHarness {
  UpgradeHarness._(this.source, this.bloc, this.mirror);

  static Future<UpgradeHarness> open(
    Uint8List bytes, {
    KdbxFormat? format,
  }) async {
    final mirror = RecordingMirror();
    final bloc = KdbxBloc(
      env: await TestUtil.createEnv(),
      appDataBloc: FakeAppDataBloc(),
      analytics: _FakeAnalytics(),
      cloudStorageBloc: _FakeCloudStorageBloc(),
      kdbxFormat: format ?? KdbxFormat(),
      quickUnlockStorage: UntouchedQuickUnlock(),
      autofillMirror: mirror,
    );
    final source = UpgradeFileSource(bytes);
    await bloc.openFile(source, kdbx3FixtureCredentials()).last;
    return UpgradeHarness._(source, bloc, mirror);
  }

  final UpgradeFileSource source;
  final KdbxBloc bloc;
  final RecordingMirror mirror;

  KdbxOpenedFile get opened => bloc.fileForFileSource(source)!;
  KdbxFile get file => opened.kdbxFile;

  KdbxEntry entry([String title = 'Login']) =>
      file.body.rootGroup.getAllEntries().singleWhere(
        (entry) => entry.getString(KdbxKeyCommon.TITLE)?.getText() == title,
      );

  Future<KdbxFile> readStored() =>
      KdbxFormat().read(source.stored, kdbx3FixtureCredentials());
}
