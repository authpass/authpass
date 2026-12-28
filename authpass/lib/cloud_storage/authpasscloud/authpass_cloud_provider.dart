import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:archive/archive.dart' as archive;
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_vault_accounts.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx/vault_attachments.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:collection/collection.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:openapi_base/openapi_base.dart';
import 'package:pointycastle/export.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

part 'authpass_cloud_provider.g.dart';

final _logger = Logger('authpass_cloud_provider');

class AuthPassCloudAuthPromptData
    extends UserAuthenticationPromptData<DummyUserAuthenticationPromptResult> {
  AuthPassCloudAuthPromptData();

  @override
  PromptType get type => PromptType.authPassCloudAuth;
}

class DummyUserAuthenticationPromptResult
    extends UserAuthenticationPromptResult {
  DummyUserAuthenticationPromptResult(this.authenticated);
  bool authenticated;
}

@JsonSerializable()
class _FileMetadata {
  _FileMetadata({
    required this.name,
    required this.fileToken,
    required this.versionToken,
  });
  factory _FileMetadata.fromJson(Map<String, dynamic> json) =>
      _$FileMetadataFromJson(json);
  Map<String, dynamic> toJson() => _$FileMetadataToJson(this);
  Map<String, String> toJsonSimple() => toJson().cast();

  final String name;
  final String fileToken;
  final String versionToken;

  CloudStorageEntity toCloudStorageEntity() => CloudStorageEntity(
    (b) => b
      ..id = fileToken
      ..type = CloudStorageEntityType.file
      ..name = name,
  );
}

class AuthPassCloudProvider extends CloudStorageProvider
    with AuthPassCloudClientConsumer {
  AuthPassCloudProvider({required super.helper});

  /// will be injected later - pretty bad workaround..
  /// have to change it one day to be properly injected upfront.
  set authPassCloudBloc(AuthPassCloudBloc value) {
    _logger.info('Setting AuthPassCloudBloc to $value');
    _authPassCloudBloc = value;
  }

  late AuthPassCloudBloc _authPassCloudBloc;

  @NonNls
  @override
  final String id = 'AuthPassCloudProvider';

  @protected
  @override
  AuthPassCloudBloc getAuthPassCloudBloc() => _authPassCloudBloc;

  /// Tells apart a request which failed only because of the sign in.
  Future<T> _requireSignIn<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on UnexpectedResponseException catch (e, stackTrace) {
      final signInRequired = switch (e.status) {
        OpenApiHttpStatus.unauthorized => true,
        // Shared files can be downloaded without a sign in. So the server does
        // not tell that it is missing, only that there is no such file.
        OpenApiHttpStatus.notFound => !await _isSignInValid(),
        _ => false,
      };
      if (!signInRequired) {
        rethrow;
      }
      Error.throwWithStackTrace(CloudSignInRequiredException(), stackTrace);
    }
  }

  /// Like [_requireSignIn], for a request which needs the vault [fileId].
  /// Throws a [FileNotInAccountException] if the account doesn't have it.
  Future<T> _requireVault<T>(
    String fileId,
    Future<T> Function() request,
  ) async {
    try {
      return await _requireSignIn(request);
    } on UnexpectedResponseException catch (e, stackTrace) {
      if (e.status != OpenApiHttpStatus.notFound) {
        rethrow;
      }
      final owner = await _authPassCloudBloc.vaultAccounts.find(fileId);
      if (owner != null && owner.isShared) {
        // No other account would help.
        rethrow;
      }
      Error.throwWithStackTrace(FileNotInAccountException(), stackTrace);
    }
  }

  /// Remembers whose vault this is, for when somebody else is signed in. Never
  /// throws, as it only helps later.
  ///
  /// [signIn] is the [signInMarker] from before the request for the vault, as
  /// somebody can sign in to another account until it is answered.
  Future<void> _rememberAccount(
    String fileId, {
    required Object? signIn,
    bool isOwn = false,
  }) async {
    if (signIn == null || !identical(signIn, signInMarker)) {
      return;
    }
    try {
      final accounts = _authPassCloudBloc.vaultAccounts;
      final owner = await accounts.find(fileId);
      if (owner != null && owner.isShared) {
        return;
      }
      final account = await _authPassCloudBloc.loadAccount();
      final accountId = account?.id;
      if (account == null ||
          accountId == null ||
          accountId == owner?.accountId) {
        return;
      }
      // The server also gives a vault to whoever has its share code.
      final isInAccount = isOwn || await _isInAccount(fileId);
      if (!identical(signIn, signInMarker)) {
        return;
      }
      if (isInAccount) {
        await accounts.remember(fileId, accountId, account.addresses.first);
      } else if (owner == null) {
        await accounts.rememberShared(fileId);
      }
    } catch (e) {
      // Only log the type, the message can contain the response.
      _logger.info('Unable to remember an account. (${e.runtimeType})');
    }
  }

  Future<bool> _isInAccount(String fileId) async {
    final client = await getClient();
    final list = await client.filecloudFileGet().requireSuccess();
    return list.files.any((file) => file.fileToken == fileId);
  }

  @override
  Future<FileAccount> loadFileAccount(Map<String, String?> fileInfo) async {
    final fileId = CloudStorageEntity.fromSimpleFileInfo(fileInfo).id;
    final owner = await _authPassCloudBloc.vaultAccounts.find(fileId);
    CloudAccount? account;
    try {
      account = await _authPassCloudBloc.loadAccount().timeout(listTimeout);
    } catch (e) {
      // Only log the type, the message can contain the response.
      _logger.info('Unable to load the account. (${e.runtimeType})');
    }
    final ownerId = owner?.accountId;
    final accountId = account?.id;
    // Without both it can also be a deleted vault. The same address can be a new
    // account, and signing in to it again wouldn't help.
    final isOther =
        ownerId != null &&
        accountId != null &&
        ownerId != accountId &&
        !account!.addresses.contains(owner!.email);
    return FileAccount(
      owner: isOther ? owner.email : null,
      current: account?.email,
      isGone: ownerId != null && ownerId == accountId,
    );
  }

  @override
  Future<void> forgetFile(Map<String, String?> fileInfo) => _authPassCloudBloc
      .vaultAccounts
      .forget(CloudStorageEntity.fromSimpleFileInfo(fileInfo).id);

  /// Asks the server too, as it can stop accepting the stored sign in. If it
  /// cannot be asked, the sign in counts as valid.
  Future<bool> _isSignInValid() async {
    if (!isAuthenticated) {
      return false;
    }
    try {
      final c = await getClient();
      await c.emailStatusGet();
      return true;
    } on UnexpectedResponseException catch (e) {
      return e.status != OpenApiHttpStatus.unauthorized;
    } catch (e) {
      // Only log the type, the message can contain the response.
      _logger.info('Unable to check the sign in. (${e.runtimeType})');
      return true;
    }
  }

  @override
  Future<FileSource> createEntity(
    CloudStorageSelectorSaveResult saveAs,
    Uint8List bytes,
  ) async {
    final signIn = signInMarker;
    final c = await getClient();
    final saved = await _requireSignIn(
      () => c
          .filecloudFilePost(bytes, fileName: saveAs.fileName)
          .requireSuccess(),
    );
    final metadata = _FileMetadata(
      name: saveAs.fileName,
      fileToken: saved.fileToken,
      versionToken: saved.versionToken,
    );
    unawaited(_rememberAccount(saved.fileToken, signIn: signIn, isOwn: true));
    final metadataJson = metadata.toJsonSimple();
    //c.checkStatusPost()
    return toFileSource(
      metadata.toCloudStorageEntity(),
      uuid: AppDataBloc.createUuid(),
      initialCachedContent: FileContent(bytes, metadataJson),
    );
  }

  @override
  final FileSourceIcon displayIcon = FileSourceIcon.authPass;

  @override
  String get displayName => AppConstants.authPassCloud;

  @override
  Future<String?> loadAccountName() => _authPassCloudBloc.loadAccountEmail();

  @override
  bool get isAuthenticated =>
      _authPassCloudBloc.tokenStatus == TokenStatus.confirmed;

  @override
  Future<String?> loadLastAccountName() => _authPassCloudBloc.loadLastEmail();

  @override
  Object? get signInMarker =>
      isAuthenticated ? _authPassCloudBloc.signInMarker : null;

  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async {
    final c = await getClient();
    final fileList = await c.filecloudFileGet().requireSuccess();
    return SearchResponse(
      (b) => b
        ..hasMore = false
        ..results.addAll(
          fileList.files.map((e) => e.toCloudStorageEntity()),
        ),
    );
  }

  /// A connection can die while AuthPass is in the background, for example
  /// while somebody opens the link in the email, and then never answers.
  @visibleForTesting
  Duration listTimeout = const Duration(seconds: 20);

  /// The devices which are signed in to the account, the one used last first.
  Future<List<UserDevice>> listDevices() => reach(() async {
    final client = await getClient();
    final list = await _requireSignIn(
      () => client.userDeviceGet().requireSuccess(),
    ).timeout(listTimeout);
    return list.devices;
  });

  /// Signs out the devices with these [ids], which must not have this one. If
  /// [isLost], they forget Quick Unlock as soon as they are online. That only
  /// works if this device signed in with a code, see [UserDevice.withCode].
  Future<void> signOutDevices(
    Iterable<ApiUuid> ids, {
    bool isLost = false,
  }) => reach(() async {
    final client = await getClient();
    await _requireSignIn(
      () => client
          .userDeviceSignoutPost(
            DeviceSignOutRequest(
              deviceIds: ids.toList(),
              isLost: isLost ? true : null,
            ),
          )
          .requireSuccess(),
    ).timeout(listTimeout);
  });

  /// The vaults of this account. The one which was changed last comes first.
  Future<List<FileInfo>> listVaults() => reach(() async {
    final c = await getClient();
    final list = await _requireSignIn(
      () => c.filecloudFileGet().requireSuccess(),
    ).timeout(listTimeout);
    return list.files.sorted((a, b) => b.updatedAt.compareTo(a.updatedAt));
  });

  @override
  Future<FileContent> loadEntity(CloudStorageEntity file) async {
    final signIn = signInMarker;
    final c = await getClient();
    final response = await _requireVault(
      file.id,
      () => c.filecloudFileRetrievePost(FileId(fileToken: file.id)),
    );
    final fileContent = response.requireSuccess();
    // FIXME there must be a better solution than to hard code `etag` here.
    const etagHeader = 'etag'; // NON-NLS
    final versionToken = response.headers[etagHeader]?.firstOrNull;
    if (versionToken == null) {
      _logger.warning('response did not contain $etagHeader header.');
      throw StateError(
        'Missing $etagHeader in response. (${response.status})',
      );
    }
    final metadata = _FileMetadata(
      name: file.pathOrBaseName,
      fileToken: file.id,
      versionToken: versionToken,
    );
    unawaited(_rememberAccount(file.id, signIn: signIn));
    return FileContent(fileContent, metadata.toJsonSimple());
  }

  @override
  Future<String?> loadVersion(Map<String, String?> fileInfo) async {
    final entity = CloudStorageEntity.fromSimpleFileInfo(fileInfo);
    final c = await getClient();
    final info = await _requireVault(
      entity.id,
      () => c
          .filecloudFileMetadataPost(FileId(fileToken: entity.id))
          .requireSuccess(),
    );
    return info.versionToken;
  }

  @override
  String? versionOf(FileContent content) => switch (content.metadata) {
    final metadata? when metadata.isNotEmpty => _FileMetadata.fromJson(
      metadata,
    ).versionToken,
    _ => null,
  };

  @override
  Future<bool> loadSavedAuth() async {
    return _authPassCloudBloc.tokenStatus == TokenStatus.confirmed;
  }

  @override
  Future<void> logout() async {
    await _authPassCloudBloc.clearToken();
  }

  @override
  Future<Map<String, dynamic>> saveEntity(
    CloudStorageEntity file,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    if (previousMetadata == null) {
      throw StateError('Expected previousMetadata.');
    }
    final c = await getClient();
    final metadata = _FileMetadata.fromJson(previousMetadata);
    final response = await _requireVault(
      file.id,
      () => c.filecloudFilePut(
        bytes,
        fileToken: file.id,
        versionToken: metadata.versionToken,
      ),
    );
    final ret = response.map(
      on200: (r) => _FileMetadata(
        name: metadata.name,
        fileToken: file.id,
        versionToken: r.body.versionToken,
      ).toJsonSimple(),
      on409: (error) {
        throw StorageConflictException('Conflict while trying to save file.');
      },
    );
    return ret;
  }

  @override
  Future<bool> startAuth<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(PromptUserForCode<RESULT, DATA> prompt) async {
    final p =
        prompt
            as PromptUserForCode<
              DummyUserAuthenticationPromptResult,
              AuthPassCloudAuthPromptData
            >;
    if (isAuthenticated && !await _isSignInValid()) {
      // The screen for signing in would only close.
      await logout();
    }
    final completer = Completer<bool>();
    await p(
      UserAuthenticationPrompt(AuthPassCloudAuthPromptData(), (
        DummyUserAuthenticationPromptResult? data,
      ) {
        // Also called if somebody only closed the screen.
        completer.complete(isAuthenticated);
      }),
    );
    return completer.future;
  }

  Future<bool> delete(CloudStorageEntity file) async {
    final client = await _authPassCloudBloc.client;
    await client
        .filecloudFileDeletePost(FileId(fileToken: file.id))
        .requireSuccess();
    return true;
  }

  Future<List<FileTokenInfo>> listShareTokens(CloudStorageEntity file) async {
    final client = await _authPassCloudBloc.client;
    final list = await client
        .filecloudFileTokenListPost(FileId(fileToken: file.id))
        .requireSuccess();
    return list.tokens;
  }

  Future<FileId> createShareToken(
    CloudStorageEntity file, {
    required String label,
    required bool readOnly,
  }) async {
    final client = await _client;
    final response = await client
        .filecloudFileTokenCreatePost(
          FilecloudFileTokenCreatePostSchema(
            fileToken: file.id,
            label: label,
            readOnly: readOnly,
          ),
        )
        .requireSuccess();
    return response;
  }

  Future<LoadedShareToken> loadFromShareToken({required String token}) async {
    final client = await _client;
    final result = await client
        .filecloudFileMetadataPost(FileId(fileToken: token))
        .requireSuccess();
    final entity = result.toCloudStorageEntity();
    await _authPassCloudBloc.vaultAccounts.rememberShared(entity.id);
    return LoadedShareToken(
      fileInfo: result,
      fileSource: toFileSource(
        entity,
        uuid: AppDataBloc.createUuid(),
        initialCachedContent: null,
      ),
    );
  }

  Future<AuthPassExternalAttachment> createAttachment({
    required FileSourceCloudStorage fileSource,
    required Uint8List bytes,
  }) async {
    final client = await _client;
    final entity = CloudStorageEntity.fromSimpleFileInfo(fileSource.fileInfo);
    final fileToken = entity.id;

    /// 32 bytes key plus 12 bytes nonce.
    final key = ByteUtils.randomBytes(32 + 12);
    final cipherKey = key.sublist(0, 32);
    final cipherNonce = key.sublist(32);
    final gzipped = _gzipEncode(bytes);
    _logger.finer(
      'compressed attachment ${gzipped.length} (was ${bytes.length})',
    );
    final chaCha = ChaCha7539Engine()
      ..init(true, ParametersWithIV(KeyParameter(cipherKey), cipherNonce));
    final encrypted = chaCha.process(gzipped);
    _logger.finer('encrypted attachment ${encrypted.length} - uploading…');

    final response = await _requireSignIn(
      () => client
          .filecloudAttachmentPost(
            encrypted,
            fileToken: fileToken,
            // Until [tellAttachments] knows of a saved version with it.
            unsaved: true,
          )
          .requireSuccess(),
    );
    _logger.fine('Successfully uploaded file.');
    return AuthPassExternalAttachment(
      attachmentId: response.attachmentToken,
      secret: base64.encode(key),
      format: AttachmentFormat.gzipChaCha7539,
      size: bytes.length,
      sha256: AuthPassExternalAttachment.checksum(encrypted),
    );
  }

  /// Throws [AttachmentUnavailableException] if it can't be opened, and
  /// [CloudSignInRequiredException] if nobody is signed in.
  Future<Uint8List> loadAttachment(AuthPassExternalAttachment info) async {
    if (info.format != AttachmentFormat.gzipChaCha7539) {
      throw AttachmentUnavailableException(AttachmentProblem.unknownFormat);
    }
    final Uint8List data;
    try {
      final client = await _client;
      data = await _requireSignIn(
        () => client
            .filecloudAttachmentRetrievePost(
              AttachmentId(attachmentToken: info.attachmentId),
            )
            .requireSuccess(),
      );
    } on UnexpectedResponseException catch (e) {
      if (e.status != OpenApiHttpStatus.notFound) {
        rethrow;
      }
      throw AttachmentUnavailableException(AttachmentProblem.missing);
    }
    if (info.sha256 case final expected?
        when expected != AuthPassExternalAttachment.checksum(data)) {
      throw AttachmentUnavailableException(AttachmentProblem.changed);
    }
    final Uint8List content;
    try {
      content = _decrypt(data, base64.decode(info.secret));
    } on FormatException {
      // Its message can quote the key.
      throw AttachmentUnavailableException(AttachmentProblem.changed);
    }
    // Attachments without a checksum can still be cut off.
    if (content.length != info.size) {
      throw AttachmentUnavailableException(AttachmentProblem.changed);
    }
    _logger.fine('decompressed attachment. ${content.length}');
    return content;
  }

  Uint8List _decrypt(Uint8List data, Uint8List key) {
    if (key.length != 32 + 12) {
      throw FormatException(
        'Expected secret to be 44 bytes. was: ${key.length}',
      );
    }
    final cipherKey = key.sublist(0, 32);
    final cipherNonce = key.sublist(32);
    final chaCha = ChaCha7539Engine()
      ..init(false, ParametersWithIV(KeyParameter(cipherKey), cipherNonce));
    final compressed = chaCha.process(data);
    _logger.fine('decrypted attachment. ${compressed.length}');
    return _gzipDecode(compressed);
  }

  /// Tells which attachments [content] has, the version of a vault which was
  /// just loaded or saved. Returns the ids of those which no longer exist, and
  /// the names of others the vault once had, by their id. The server only has
  /// these from older versions of AuthPass, and removes them once the stored
  /// vault remembers them.
  Future<({List<String> gone, Map<String, String> names})> tellAttachments(
    FileSourceCloudStorage vault,
    FileContent content,
    VaultAttachments attachments,
  ) async {
    final client = await _client;
    final result = await client
        .filecloudAttachmentUsagePost(
          AttachmentUsage(
            file: FileId(fileToken: fileTokenOf(vault)),
            versionToken: _FileMetadata.fromJson(
              content.metadata!,
            ).versionToken,
            inUse: attachments.inUse.keys.toList(),
            earlierVersions: attachments.earlier.keys.toList(),
            remembered: attachments.remembered.keys.toList(),
          ),
        )
        .requireSuccess();
    return (
      gone: result.missingTokens,
      names: {
        for (final stored in result.storedNames) ...{
          stored.attachmentToken: stored.name,
        },
      },
    );
  }

  /// All attachments of the user. The names of vaults which others have shared
  /// are only known for [fileTokens].
  Future<List<AttachmentInfo>> listAttachments(
    List<String> fileTokens,
  ) async {
    final client = await _client;
    final result = await _requireSignIn(
      () => client
          .filecloudAttachmentListPost(
            FilecloudAttachmentListPostSchema(fileTokens: fileTokens),
          )
          .requireSuccess(),
    );
    return result.attachments;
  }

  /// Returns those which are deleted. A vault can still need the others.
  Future<Set<String>> deleteAttachments(Iterable<String> ids) async {
    final client = await _client;
    final result = await _requireSignIn(
      () => client
          .filecloudAttachmentDeletePost(
            AttachmentTokens(attachmentTokens: ids.toList()),
          )
          .requireSuccess(),
    );
    return result.attachmentTokens.toSet();
  }

  /// Brings back what [deleteAttachments] has deleted.
  Future<void> restoreAttachments(Iterable<String> ids) async {
    final client = await _client;
    await _requireSignIn(
      () => client
          .filecloudAttachmentRestorePost(
            AttachmentTokens(attachmentTokens: ids.toList()),
          )
          .requireSuccess(),
    );
  }

  static String fileTokenOf(FileSourceCloudStorage vault) =>
      CloudStorageEntity.fromSimpleFileInfo(vault.fileInfo).id;

  Future<AuthPassCloudClient> get _client => _authPassCloudBloc.client;
}

class LoadedShareToken {
  LoadedShareToken({
    required this.fileInfo,
    required this.fileSource,
  });

  final FileInfo fileInfo;
  final FileSource fileSource;
}

extension FileInfoCloudStorage on FileInfo {
  CloudStorageEntity toCloudStorageEntity() => CloudStorageEntity(
    (cse) => cse
      ..id = fileToken
      ..name = name
      ..type = CloudStorageEntityType.file,
  );
}

@JsonSerializable()
class AuthPassExternalAttachment {
  AuthPassExternalAttachment({
    required this.attachmentId,
    required this.secret,
    required this.format,
    required this.size,
    this.sha256,
  });
  factory AuthPassExternalAttachment.fromJson(Map<String, dynamic> json) =>
      _$AuthPassExternalAttachmentFromJson(json);
  Map<String, dynamic> toJson() => _$AuthPassExternalAttachmentToJson(this);

  /// Returns null if the content of the attachment is in the vault.
  static AuthPassExternalAttachment? of(KdbxBinary binary) {
    final bytes = binary.value;
    final start = prefixIdentifierBytes.length;
    if (bytes.length < start ||
        !ByteUtils.eq(bytes.sublist(0, start), prefixIdentifierBytes)) {
      return null;
    }
    try {
      return AuthPassExternalAttachment.fromJson(
        json.decode(utf8.decode(bytes.sublist(start))) as Map<String, dynamic>,
      );
    } catch (e) {
      // Another file which only starts the same. Without the message, as it can
      // quote the key.
      _logger.warning('Not a valid cloud attachment. (${e.runtimeType})');
      return null;
    }
  }

  @JsonKey(name: 'id')
  final String attachmentId;

  /// for ChaCha7539 contains secret and nonce.
  final String secret;

  @JsonKey(unknownEnumValue: AttachmentFormat.unsupported)
  final AttachmentFormat format;

  final int size;

  /// Of what is stored in AuthPass Cloud. The encryption alone doesn't notice
  /// if somebody changes that. Attachments from before 2.0.0 have none.
  @JsonKey(includeIfNull: false)
  final String? sha256;

  static String checksum(Uint8List encrypted) =>
      base64.encode(SHA256Digest().process(encrypted));

  @NonNls
  String get identifier => prefixIdentifier;

  @NonNls
  static const prefixIdentifier = 'https://authpass.app/filecloud ';

  static final prefixIdentifierBytes = utf8.encode(prefixIdentifier);
}

enum AttachmentProblem {
  /// It is no longer in AuthPass Cloud.
  missing,

  /// It is not what AuthPass has uploaded.
  changed,

  /// A newer version of AuthPass has uploaded it.
  unknownFormat,
}

/// An attachment in AuthPass Cloud which can't be opened. Trying again doesn't
/// help.
class AttachmentUnavailableException implements Exception {
  AttachmentUnavailableException(this.problem);

  final AttachmentProblem problem;

  @NonNls
  @override
  String toString() => 'Attachment unavailable: ${problem.name}';
}

enum AttachmentFormat {
  gzipChaCha7539,
  unsupported,
}

Uint8List _gzipEncode(Uint8List bytes) {
  if (AuthPassPlatform.isWeb) {
    return archive.GZipEncoder().encode(bytes) as Uint8List;
  }
  return io.GZipCodec().encode(bytes) as Uint8List;
}

Uint8List _gzipDecode(Uint8List bytes) {
  if (AuthPassPlatform.isWeb) {
    return archive.GZipDecoder().decodeBytes(bytes, verify: true);
  }
  return io.GZipCodec().decode(bytes) as Uint8List;
}
