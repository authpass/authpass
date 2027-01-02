import 'dart:convert';
import 'dart:io' show HttpHeaders, HttpStatus, ContentType;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_models.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/uuid_util.dart';
import 'package:http/http.dart';
import 'package:logging/logging.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('onedrive_provider');

class OneDriveProvider extends CloudStorageProviderClientBase<OAuthClient>
    with OAuthSignedIn {
  OneDriveProvider({required this.env, required super.helper});

  @NonNls
  @override
  final String id = 'OneDriveProvider';

  final Env env;

  @NonNls
  static const String _oauthEndpoint =
      'https://login.microsoftonline.com/common/oauth2/v2.0/authorize';
  @NonNls
  static const String _oauthToken =
      'https://login.microsoftonline.com/common/oauth2/v2.0/token';
  @NonNls
  static const _baseUriString = 'https://graph.microsoft.com/v1.0/me/drive';
  static final _baseUri = Uri.parse(_baseUriString);

  /// The most bytes of one request. Microsoft allows less than 60 MiB, and only
  /// multiples of 320 KiB.
  static const _maxUploadPart = 160 * 320 * 1024;

  static const _headerIfMatch = 'if-match'; // NON-NLS

  @NonNls
  static const _METADATA_ETAG = 'etag';
  @NonNls
  static const _METADATA_CTAG = 'ctag';
  @NonNls
  static const _oauthScopes = ['offline_access', 'Files.ReadWrite'];

  @override
  bool isSupported() => env.oauthRedirectUriSupported;

  @override
  Future<OAuthClient?> clientFromAuthenticationFlow<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(prompt) async {
    final grant = oauth2.AuthorizationCodeGrant(
      env.secrets!.microsoftClientId!,
      Uri.parse(_oauthEndpoint),
      Uri.parse(_oauthToken),
      //      secret: env.secrets.microsoftClientSecret,
    );
    final authUrl = grant.getAuthorizationUrl(
      Uri.parse(env.oauthRedirectUri!),
      scopes: _oauthScopes,
    );
    final params = Map<String, String>.from(
      authUrl.queryParameters,
    ); //..remove('redirect_uri');
    final url = authUrl.replace(queryParameters: params);
    final code = await oAuthTokenPrompt(
      prompt as PromptUserForCode,
      url.toString(),
    );
    if (code == null) {
      _logger.warning('User cancelled authorization. (did not provide code)');
      return null;
    }
    return await useNewSignIn(newClient(await OAuthClient.login(grant, code)));
  }

  @override
  OAuthClient createClient(
    oauth2.Credentials credentials,
    oauth2.CredentialsRefreshedCallback onCredentialsRefreshed,
  ) => OAuthClient(
    credentials,
    identifier: env.secrets!.microsoftClientId,
    //      secret: env.secrets.dropboxSecret,
    onCredentialsRefreshed: onCredentialsRefreshed,
  );

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.oneDrive;

  @NonNls
  @override
  String get displayName => 'One Drive';

  Uri _uri(@NonNls List<String> subPath) {
    return _baseUri.replace(pathSegments: _baseUri.pathSegments + subPath);
  }

  void _assertSuccessResponse(Response response) {
    // Not the request, its address has the file id or gives access to the file.
    _logger.fine('response (${response.statusCode})');
    if (response.statusCode >= 300 || response.statusCode < 200) {
      _logger.severe(
        'Error during call to onedrive endpoint. '
        '${response.statusCode} ${response.reasonPhrase}',
      );
      throw Exception(
        'Error during request. (${response.statusCode} ${response.reasonPhrase})',
      );
    }
  }

  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async {
    final listUri = _uri(
      parent == null ? ['root', 'children'] : ['items', parent.id, 'children'],
    );
    final response = await signedIn((client) => client.get(listUri));
    _assertSuccessResponse(response);
    final jsonData = json.decode(response.body) as Map<String, dynamic>;
    final jsonResponse = ListChildrenResponse.fromJson(jsonData);
    return SearchResponse(
      (srb) => srb
        ..results.addAll(
          jsonResponse.value.map((metadata) {
            return metadata.toCloudStorageEntity();
          }),
        )
        ..hasMore = false,
    );
  }

  @override
  Future<FileContent> loadEntity(CloudStorageEntity file) async {
    // Before the content, so that saving notices a change in between. Not from
    // the headers of the download: it comes from another server, and Microsoft
    // only documents the tags of the API.
    final tags = await _loadTags(file.id);
    final response = await _loadFrom(_uri(['items', file.id, 'content']));
    return FileContent(response.bodyBytes, tags);
  }

  /// The `cTag` only changes with the content, the `eTag` also with the name and
  /// everything else.
  Future<Map<String, dynamic>> _loadTags(String id) async {
    final response = await _loadFrom(
      _uri(['items', id]).replace(
        queryParameters: nonNls({r'$select': 'id,eTag,cTag'}),
      ),
    );
    final item = json.decode(response.body) as Map<String, dynamic>;
    return <String, dynamic>{
      _METADATA_ETAG: item[nonNls('eTag')] as String?,
      _METADATA_CTAG: item[nonNls('cTag')] as String?,
    };
  }

  Future<Response> _loadFrom(Uri uri) async {
    final response = await signedIn((client) => client.get(uri));
    if (response.statusCode == HttpStatus.notFound) {
      throw LoadFileNotFoundException('File was not found on OneDrive.');
    }
    if (isServerErrorStatus(response.statusCode)) {
      throw StorageServerException(response.statusCode);
    }
    if (response.statusCode ~/ 100 != 2) {
      throw LoadFileException(
        'Error while loading file from OneDrive. '
        'Unexpected error code ${response.statusCode}',
      );
    }
    return response;
  }

  @override
  Future<String?> loadVersion(Map<String, String?> fileInfo) async {
    final entity = CloudStorageEntity.fromSimpleFileInfo(fileInfo);
    final tags = await _loadTags(entity.id);
    return tags[_METADATA_CTAG] as String?;
  }

  @override
  String? versionOf(FileContent content) =>
      content.metadata?[_METADATA_CTAG] as String?;

  @override
  bool refusesOutdatedWrite(Map<String, dynamic>? previousMetadata) =>
      previousMetadata?[_METADATA_CTAG] != null;

  @override
  Future<Map<String, dynamic>> saveEntity(
    CloudStorageEntity file,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    final cTag = previousMetadata![_METADATA_CTAG] as String?;
    final eTag = previousMetadata[_METADATA_ETAG] as String?;
    Future<Map<String, dynamic>> upload(String? expectedTag) async {
      final item = await _upload(
        locationId: file.id,
        expectedTag: expectedTag,
        bytes: bytes,
      );
      return <String, dynamic>{
        _METADATA_ETAG: item.eTag,
        _METADATA_CTAG: item.cTag,
      };
    }

    try {
      return await upload(eTag ?? cTag);
    } on StorageConflictException {
      final tags = await _loadTags(file.id);
      if (cTag == null || tags[_METADATA_CTAG] != cTag) {
        rethrow;
      }
      // Only something else about the file has changed, such as its name.
      return await upload(tags[_METADATA_ETAG] as String? ?? cTag);
    }
  }

  /// Throws a [StorageConflictException] if the file no longer has the
  /// [expectedTag].
  Future<OneDriveItem> _upload({
    required String locationId,
    String? fileName,
    String? expectedTag,
    required Uint8List bytes,
  }) async {
    final uri = fileName == null
        ? _uri(['items', locationId, 'createUploadSession'])
        : _uri(['items', '$locationId:', '$fileName:', 'createUploadSession']);
    final createResponse = await signedIn(
      (client) => client.post(
        uri,
        headers: {
          HttpHeaders.contentTypeHeader: ContentType.json.toString(),
          _headerIfMatch: ?expectedTag,
        },
        body: json.encode(
          nonNls({
            'item': fileName == null
                ? {
                    '@microsoft.graph.conflictBehavior': 'replace',
                  }
                : {
                    '@microsoft.graph.conflictBehavior': 'fail',
                    'name': fileName,
                  },
          }),
        ),
      ),
    );

    _assertUploadAccepted(createResponse);
    final createJson = json.decode(createResponse.body) as Map<String, dynamic>;
    final uploadUrl = createJson[nonNls('uploadUrl')] as String;
    final uploadResponse = await _uploadTo(Uri.parse(uploadUrl), bytes);
    return OneDriveItem.fromJson(
      json.decode(uploadResponse.body) as Map<String, dynamic>,
    );
  }

  /// Returns the answer to the last part, which has the file.
  Future<Response> _uploadTo(Uri uploadUrl, Uint8List bytes) async {
    // Without the sign-in, as Microsoft can refuse an upload which has it. The
    // address is enough.
    final client = Client();
    try {
      for (var start = 0; ; start += _maxUploadPart) {
        final end = math.min(start + _maxUploadPart, bytes.length);
        final response = await client.put(
          uploadUrl,
          headers: nonNls({
            'content-range': 'bytes $start-${end - 1}/${bytes.length}',
          }),
          body: Uint8List.sublistView(bytes, start, end),
        );
        _assertUploadAccepted(response);
        if (end == bytes.length) {
          return response;
        }
      }
    } on ClientException catch (e, stackTrace) {
      if (isConnectionError(e)) {
        rethrow;
      }
      // Without the address, which gives access to the file.
      Error.throwWithStackTrace(ClientException(e.message), stackTrace);
    } finally {
      client.close();
    }
  }

  void _assertUploadAccepted(Response response) {
    if (response.statusCode == HttpStatus.preconditionFailed) {
      _logger.fine('The file has changed on OneDrive.');
      throw StorageException.conflict('Conflict while uploading to One Drive.');
    }
    _assertSuccessResponse(response);
  }

  @override
  Future<FileSource> createEntity(
    CloudStorageSelectorSaveResult saveAs,
    Uint8List bytes,
  ) async {
    final driveItem = await _upload(
      locationId: saveAs.parent!.id,
      fileName: saveAs.fileName,
      bytes: bytes,
    );
    return toFileSource(
      driveItem.toCloudStorageEntity(),
      uuid: UuidUtil.createUuid(),
      initialCachedContent: FileContent(bytes, <String, dynamic>{
        _METADATA_ETAG: driveItem.eTag,
        _METADATA_CTAG: driveItem.cTag,
      }),
    );
  }
}
