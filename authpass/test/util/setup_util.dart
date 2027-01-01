import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'kdbx3_fixture.dart';
import 'kdbx4_upgrade_util.dart';
import 'no_accounts_util.dart';
import 'test_util.dart';

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Analytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _Events();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Cloud extends Fake with NoStorageAccounts implements CloudStorageBloc {}

class FakeCloudStorage extends Fake
    with NoStorageAccounts
    implements CloudStorageBloc {
  FakeCloudStorage(this.availableCloudStorage);

  @override
  final Set<CloudStorageProvider> availableCloudStorage;
}

class FakeCloud extends Fake implements CloudStorageProvider {
  FakeCloud(this.displayName, [this.displayIcon = FileSourceIcon.dropbox]);

  @override
  Object? get signInMarker => null;

  @override
  final String displayName;

  @override
  final FileSourceIcon displayIcon;

  @override
  String get id => displayName;

  @override
  String get type => id;
}

class FakeWebDav extends FakeCloud implements WebDavProvider {
  FakeWebDav() : super('WebDAV', FileSourceIcon.webDav);

  @override
  String? accountName;
}

class FakeAuthPassCloud extends FakeCloud implements AuthPassCloudProvider {
  FakeAuthPassCloud() : super('AuthPass Cloud', FileSourceIcon.authPass);
}

class RecordingQuickUnlock extends Fake implements QuickUnlockStorage {
  bool supported = true;
  bool fails = false;
  Map<FileSource, Credentials>? stored;

  @override
  Future<bool> supportsBiometricKeyStore() async => supported;

  @override
  Future<Map<FileSource, Credentials>> loadQuickUnlockFile(
    AppDataBloc appDataBloc,
  ) async => {};

  @override
  Future<void> updateQuickUnlockFile(
    Map<FileSource, Credentials> fileCredentials,
  ) async {
    if (fails) {
      throw PlatformException(code: 'synthetic');
    }
    stored = fileCredentials;
  }
}

/// Creates no real files, and only accepts [password].
class SetupBloc extends KdbxBloc {
  SetupBloc._(
    Env env,
    this.quickUnlock,
    FakeAppDataBloc appDataBloc,
    AutofillMirror? mirror,
  ) : super(
        env: env,
        appDataBloc: appDataBloc,
        analytics: _Analytics(),
        cloudStorageBloc: _Cloud(),
        kdbxFormat: KdbxFormat(),
        quickUnlockStorage: quickUnlock,
        autofillMirror: mirror ?? RecordingMirror(),
      );

  static Future<SetupBloc> create({AutofillMirror? mirror}) async {
    final bloc = SetupBloc._(
      await TestUtil.createEnv(),
      RecordingQuickUnlock(),
      FakeAppDataBloc(),
      mirror,
    );
    final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
    bloc.source = UpgradeFileSource(await file.save());
    return bloc;
  }

  final RecordingQuickUnlock quickUnlock;

  /// What creating a vault returns.
  late FileSource source;

  /// Whether there is a file with every name already.
  bool exists = false;

  final created = <(String name, String password)>[];
  final attempts = <(String password, String? keyFile)>[];

  /// What the last attempt asked for.
  bool? addToQuickUnlock;

  /// Why every attempt fails.
  Object? openError;

  /// Opens the vault, which has to be open already.
  String? password;

  Future<void> openVault() => openFile(source, kdbx3FixtureCredentials()).last;

  /// The vault has to be open already.
  @override
  Future<FileSource> createFile({
    required String password,
    required String databaseName,
    bool openAfterCreate = false,
    CloudStorageSaveTarget? target,
    void Function(KdbxFile file)? fill,
  }) async {
    if (exists) {
      throw FileExistsException(path: databaseName);
    }
    created.add((databaseName, password));
    return source;
  }

  @override
  Stream<OpenFileResult> openFileWithPassword(
    FileSource file, {
    required String password,
    Uint8List? keyFile,
    bool addToQuickUnlock = false,
  }) {
    attempts.add((
      password,
      keyFile == null ? null : String.fromCharCodes(keyFile),
    ));
    this.addToQuickUnlock = addToQuickUnlock;
    if (openError case final error?) {
      return Stream.error(error);
    }
    if (password != this.password) {
      return Stream.error(KdbxInvalidKeyException());
    }
    return Stream.value(
      OpenFileResult(
        kdbxOpenedFile: fileForFileSource(file),
        unlockStopwatch: Stopwatch(),
      ),
    );
  }
}

/// A vault which was opened before.
OpenedFile recentVault(
  String name,
  String sourcePath, {
  DateTime? lastOpenedAt,
  int? colorCode,
}) => OpenedFile(
  (b) => b
    ..uuid = name
    ..name = name
    ..sourceType = OpenedFilesSourceType.Local
    ..sourcePath = sourcePath
    ..lastOpenedAt = lastOpenedAt?.toUtc()
    ..colorCode = colorCode,
);

AppData recentVaults(Iterable<OpenedFile> files) => AppData(
  (b) => b
    ..fetchWebsiteIcons = false
    // The last one is the first to be shown.
    ..previousFiles.addAll(files.toList().reversed),
);
