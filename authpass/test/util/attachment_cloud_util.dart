import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'fast_argon2.dart';
import 'kdbx3_fixture.dart';
import 'kdbx4_upgrade_util.dart';
import 'main_app_util.dart';
import 'no_accounts_util.dart';
import 'test_util.dart';

/// Stores one vault and attachments, and remembers what it was told.
class AttachmentServer extends Fake implements AuthPassCloudClient {
  AttachmentServer(this.vault);

  Uint8List vault;
  int version = 1;
  bool offline = false;

  final usages = <AttachmentUsage>[];
  final restored = <String>[];
  final unsaved = <String>{};
  final gone = <String>{};

  /// Of attachments from before AuthPass kept their names to itself.
  final names = <String, String>{};
  List<String>? knownFiles;

  /// What the page lists.
  final attachments = <String, AttachmentInfo>{};

  void _checkOnline() {
    if (offline) {
      throw const SocketException('synthetic');
    }
  }

  void add(
    String id, {
    String? name,
    int size = 1000,
    bool deletable = false,
    List<AttachmentFile> files = const [],
    DateTime? deletedUntil,
  }) => attachments[id] = AttachmentInfo(
    attachmentToken: id,
    name: name,
    createdAt: DateTime.utc(2026, 11, 12),
    size: size,
    seenAt: DateTime.utc(2026, 12),
    deletedUntil: deletedUntil,
    deletable: deletable,
    files: files,
  );

  void _setDeleted(String id, DateTime? until) {
    final info = attachments[id]!;
    add(
      id,
      name: info.name,
      size: info.size,
      deletable: until == null,
      files: info.files,
      deletedUntil: until,
    );
  }

  @override
  Future<FilecloudFilePutResponse> filecloudFilePut(
    Uint8List body, {
    required String fileToken,
    required String versionToken,
  }) async {
    _checkOnline();
    if (versionToken != '$version') {
      throw StorageConflictException('synthetic');
    }
    vault = body;
    version++;
    return FilecloudFilePutResponse.response200(
      FilecloudFilePutResponseBody200(versionToken: '$version'),
    );
  }

  @override
  Future<FilecloudAttachmentPostResponse> filecloudAttachmentPost(
    Uint8List body, {
    bool? unsaved,
    required String fileToken,
  }) async {
    final id = 'upload${this.unsaved.length}';
    if (unsaved ?? false) {
      this.unsaved.add(id);
    }
    return FilecloudAttachmentPostResponse.response200(
      FilecloudAttachmentPostResponseBody200(attachmentToken: id),
    );
  }

  @override
  Future<FilecloudAttachmentUsagePostResponse> filecloudAttachmentUsagePost(
    AttachmentUsage body,
  ) async {
    _checkOnline();
    usages.add(body);
    final known = {
      ...body.inUse,
      ...body.earlierVersions,
      ...body.remembered,
    };
    names.removeWhere((id, _) => known.contains(id));
    return FilecloudAttachmentUsagePostResponse.response200(
      FilecloudAttachmentUsagePostResponseBody200(
        missingTokens: body.remembered.where(gone.contains).toList(),
        storedNames: [
          for (final MapEntry(:key, :value) in names.entries) ...[
            AttachmentName(attachmentToken: key, name: value),
          ],
        ],
      ),
    );
  }

  @override
  Future<FilecloudAttachmentListPostResponse> filecloudAttachmentListPost(
    FilecloudAttachmentListPostSchema body,
  ) async {
    _checkOnline();
    knownFiles = body.fileTokens;
    return FilecloudAttachmentListPostResponse.response200(
      FilecloudAttachmentListPostResponseBody200(
        attachments: attachments.values.toList(),
      ),
    );
  }

  @override
  Future<FilecloudAttachmentDeletePostResponse> filecloudAttachmentDeletePost(
    AttachmentTokens body,
  ) async {
    _checkOnline();
    final deleted = body.attachmentTokens
        .where((id) => attachments[id]?.deletable ?? false)
        .toList();
    for (final id in deleted) {
      _setDeleted(id, clock.now().toUtc().add(const Duration(days: 30)));
    }
    return FilecloudAttachmentDeletePostResponse.response200(
      AttachmentTokens(attachmentTokens: deleted),
    );
  }

  @override
  Future<FilecloudAttachmentRestorePostResponse> filecloudAttachmentRestorePost(
    AttachmentTokens body,
  ) async {
    _checkOnline();
    restored.addAll(body.attachmentTokens);
    for (final id in body.attachmentTokens) {
      if (attachments.containsKey(id)) {
        _setDeleted(id, null);
      }
    }
    return FilecloudAttachmentRestorePostResponse.response200(body);
  }
}

class SignedInCloud extends FakeMailCloud {
  SignedInCloud(this.server) : super(available: true, signedIn: true);

  final AttachmentServer server;

  @override
  Future<AuthPassCloudClient> get client async => server;
}

/// Without the copy on the device.
class _CloudVault extends FileSourceCloudStorage {
  _CloudVault(AuthPassCloudProvider cloud, this.server)
    : super(
        provider: cloud,
        fileInfo: const {'id': 'token', 'name': 'Personal.kdbx'},
        uuid: 'cloud-vault',
        databaseName: 'Personal',
      );

  final AttachmentServer server;

  @override
  Stream<FileContent> load() async* {
    yield FileContent(server.vault, _metadata);
  }

  Map<String, dynamic> get _metadata => <String, dynamic>{
    'name': 'Personal.kdbx',
    'fileToken': 'token',
    'versionToken': '${server.version}',
  };

  @override
  Future<Map<String, dynamic>> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    await server.filecloudFilePut(
      bytes,
      fileToken: 'token',
      versionToken: previousMetadata!['versionToken'] as String,
    );
    return _metadata;
  }
}

class _Clouds extends Fake with NoStorageAccounts implements CloudStorageBloc {
  _Clouds(this.availableCloudStorage);

  @override
  final Set<CloudStorageProvider> availableCloudStorage;
}

class _Helper extends Fake implements CloudStorageHelperBase {}

/// A vault which is open, in AuthPass Cloud or [elsewhere].
class AttachmentHarness {
  AttachmentHarness._(this.server, this.cloud, this.bloc, this.source);

  static Future<AttachmentHarness> open({
    bool elsewhere = false,
    void Function(KdbxEntry entry)? change,
  }) async {
    final format = KdbxFormat(FastArgon2());
    final file = format.create(kdbx3FixtureCredentials(), 'Personal');
    final entry = KdbxEntry.create(file, file.body.rootGroup)
      ..setString(KdbxKeyCommon.TITLE, PlainValue('Passport'));
    file.body.rootGroup.addEntry(entry);
    change?.call(entry);
    final bytes = await file.save();
    final server = AttachmentServer(bytes);
    final cloud = SignedInCloud(server);
    final provider = AuthPassCloudProvider(helper: _Helper())
      ..authPassCloudBloc = cloud;
    final bloc = KdbxBloc(
      env: await TestUtil.createEnv(),
      appDataBloc: FakeAppDataBloc(),
      analytics: FakeAnalytics(),
      cloudStorageBloc: _Clouds({provider}),
      kdbxFormat: format,
      quickUnlockStorage: UntouchedQuickUnlock(),
      autofillMirror: RecordingMirror(),
    );
    final FileSource source = elsewhere
        ? UpgradeFileSource(bytes)
        : _CloudVault(provider, server);
    await bloc.openFile(source, kdbx3FixtureCredentials()).last;
    return AttachmentHarness._(server, cloud, bloc, source);
  }

  final AttachmentServer server;
  final SignedInCloud cloud;
  final KdbxBloc bloc;
  final FileSource source;

  KdbxOpenedFile get opened => bloc.fileForFileSource(source)!;
  KdbxFile get file => opened.kdbxFile;
  KdbxEntry get entry => file.body.rootGroup.getAllEntries().first;

  Future<void> save() async {
    await bloc.saveFile(file);
    await pumpEventQueue();
  }
}

/// Like after uploading it.
void attachFromCloud(KdbxEntry entry, String id, String name, {int size = 1}) {
  final info = AuthPassExternalAttachment(
    attachmentId: id,
    secret: 'synthetic-secret',
    format: AttachmentFormat.gzipChaCha7539,
    size: size,
  );
  entry.createBinary(
    isProtected: false,
    name: name,
    bytes: utf8.encode('${info.identifier}${json.encode(info)}'),
  );
}
