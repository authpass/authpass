import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpHeaders, ContentType, HttpStatus;
import 'dart:typed_data';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/account_sign_in.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_models.dart';
import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/constants.dart';
import 'package:http/http.dart' show Client, Response;
import 'package:logging/logging.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.dropbox_provider');

@NonNls
const _METADATA_KEY_DROPBOX_DATA = 'dropbox.file_metadata';

/// header name used by dropbox to return metadata during file download.
@NonNls
const _HEADER_DOWNLOAD_METADATA = 'Dropbox-API-Result';

class DropboxProvider extends CloudStorageProviderClientBase<OAuthClient>
    with OAuthSignedIn, AccountSignIn<OAuthClient> {
  DropboxProvider({
    required this.env,
    required super.helper,
    this.id = _firstId,
  });

  static const _firstId = 'DropboxProvider'; // NON-NLS

  @override
  final String id;

  @override
  DropboxProvider providerOfAccount(
    String id, {
    CloudStorageHelperBase? helper,
  }) => DropboxProvider(env: env, helper: helper ?? this.helper, id: id);

  static const _oauthEndpoint =
      'https://www.dropbox.com/oauth2/authorize'; // NON-NLS
  static const _oauthToken =
      'https://api.dropboxapi.com/oauth2/token'; // NON-NLS
  static const _dropboxApiUrlSearch =
      'https://api.dropboxapi.com/2/files/search_v2'; // NON-NLS
  static const _dropboxApiUrlList =
      'https://api.dropboxapi.com/2/files/list_folder'; // NON-NLS
  static const _dropboxApiUrlMetadata =
      'https://api.dropboxapi.com/2/files/get_metadata'; // NON-NLS
  static const _dropboxApiUrlAccount =
      'https://api.dropboxapi.com/2/users/get_current_account'; // NON-NLS
  static const _dropboxApiUrlDownload =
      'https://content.dropboxapi.com/2/files/download'; // NON-NLS
  static const _dropboxApiUrlUpload =
      'https://content.dropboxapi.com/2/files/upload'; // NON-NLS

  final Env env;

  /// Whether somebody just signed in to another account than they had to. The
  /// browser stays signed in there, and would take that one again.
  bool _wasOtherAccount = false;

  @override
  OAuthClient createClient(
    oauth2.Credentials credentials,
    oauth2.CredentialsRefreshedCallback onCredentialsRefreshed,
  ) => OAuthClient(
    credentials,
    identifier: env.secrets!.dropboxKey,
    secret: env.secrets!.dropboxSecret,
    onCredentialsRefreshed: onCredentialsRefreshed,
  );

  @override
  Future<OAuthClient?> clientFromAuthenticationFlow<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(PromptUserForCode<TF, UF> prompt) async {
    final known = await knownAccount();
    final signOuts = this.signOuts;
    final grant = oauth2.AuthorizationCodeGrant(
      env.secrets!.dropboxKey!,
      Uri.parse(_oauthEndpoint),
      Uri.parse(_oauthToken),
      secret: env.secrets!.dropboxSecret,
    );
    //    final authUrl = grant.getAuthorizationUrl(null);
    final authUrl = grant.getAuthorizationUrl(
      env.oauthRedirectUri != null ? Uri.parse(env.oauthRedirectUri!) : null,
    );
    @NonNls
    final params = <String, String>{
      ...authUrl.queryParameters,
      'token_access_type': 'offline',
      // Otherwise Dropbox takes the account the browser is signed in to. But it
      // signs out of that one, so not if there is just one account.
      if (isOneOfSeveral || _wasOtherAccount) ...{
        'force_reauthentication': 'true',
      },
    }; //..remove('redirect_uri');
    final url = authUrl.replace(queryParameters: params);
    final code = await oAuthTokenPrompt(
      prompt as PromptUserForCode,
      url.toString(),
    );
    if (code == null) {
      _logger.warning('User cancelled authorization. (did not provide code)');
      return null;
    }
    final client = newClient(await OAuthClient.login(grant, code));
    var isUsed = false;
    try {
      final isSame = await isForThisAccount(prompt, client, known: known);
      _wasOtherAccount = !isSame;
      // Somebody can have removed the account in the meantime.
      isUsed = isSame && signOuts == this.signOuts;
    } finally {
      if (!isUsed) {
        client.close();
      }
    }
    return isUsed ? await useNewSignIn(client) : null;
  }

  @override
  Future<Response> signedIn(
    Future<Response> Function(Client client) request,
  ) async {
    final response = await super.signedIn(request);
    if (response.statusCode ~/ 100 == 2) {
      learnAccountSoon();
    }
    return response;
  }

  /// Needs the permission `account_info.read`, which every app has that signs in
  /// users. Dropbox promises that the `account_id` never changes.
  @NonNls
  @override
  Future<StorageAccount> accountOf(Client client) async {
    final response = await _ask(client, _dropboxApiUrlAccount, null);
    if (isServerErrorStatus(response.statusCode)) {
      throw StorageServerException(response.statusCode);
    }
    if (response.statusCode ~/ 100 == 2) {
      try {
        if (json.decode(response.body) case {
          'account_id': final String identity,
          'email': final String name,
        }) {
          return StorageAccount(identity: identity, name: name);
        }
      } on FormatException {
        // Has the answer in its text.
      }
    }
    throw LoadFileException(
      'Dropbox did not say whose account it is (${response.statusCode}).',
    );
  }

  @override
  Future<bool> hasFileWith(
    Client client,
    Map<String, String?> fileInfo,
  ) async {
    final response = await _ask(client, _dropboxApiUrlMetadata, {
      _apiArgPath: CloudStorageEntity.fromSimpleFileInfo(fileInfo).id,
    });
    if (isServerErrorStatus(response.statusCode)) {
      throw StorageServerException(response.statusCode);
    }
    return switch (response.statusCode) {
      HttpStatus.ok => true,
      // What Dropbox answers if there is no such file.
      HttpStatus.conflict => false,
      final status => throw LoadFileException(
        'Unable to look for a file on Dropbox. ' // NON-NLS
        'Unexpected error code $status',
      ),
    };
  }

  /// Like [_post], outside of [signedIn]: the [client] can be one which isn't in
  /// use yet.
  static Future<Response> _ask(
    Client client,
    String url,
    Object? argument,
  ) async {
    try {
      return await _post(client, url, argument);
    } on oauth2.AuthorizationException {
      // Has the text of the server.
      throw LoadFileException('Dropbox refused the sign-in.'); // NON-NLS
    }
  }

  static Future<Response> _post(Client client, String url, Object? argument) =>
      client.post(
        Uri.parse(url),
        headers: {
          HttpHeaders.contentTypeHeader: ContentType.json.toString(),
        },
        body: json.encode(argument),
      );

  @override
  bool get supportSearch => true;

  @override
  Future<SearchResponse> search({String name = Env.KeePassExtension}) async {
    final searchUri = Uri.parse(_dropboxApiUrlSearch);
    final response = await signedIn(
      (client) => client.post(
        searchUri,
        headers: {
          HttpHeaders.contentTypeHeader: ContentType.json.toString(),
        },
        body: json.encode(nonNls(<String, String>{'query': name})),
      ),
    );
    if (response.statusCode >= 300 || response.statusCode < 200) {
      _logger.severe(
        'Error during call to dropbox endpoint. '
        '${response.statusCode} ${response.reasonPhrase} ($response)',
      );
      throw Exception(
        'Error during request. (${response.statusCode} ${response.reasonPhrase})',
      );
    }
    final jsonData = json.decode(response.body) as Map<String, dynamic>;
    _logger.finest('response: $jsonData');
    final jsonResponse = FileSearchResponse.fromJson(jsonData);
    _logger.finest('Got response: $jsonResponse');
    return SearchResponse(
      (srb) => srb
        ..results.addAll(
          jsonResponse.matches!.map((responseEntity) {
            final metadata = responseEntity.metadata!.metadata!;
            return metadata.toCloudStorageEntity();
          }),
        )
        ..hasMore = jsonResponse.hasMore,
    );
  }

  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async {
    final listUri = Uri.parse(_dropboxApiUrlList);
    final response = await signedIn(
      (client) => client.post(
        listUri,
        headers: {
          HttpHeaders.contentTypeHeader: ContentType.json.toString(),
        },
        body: json.encode(
          nonNls(<String, String>{
            'path': parent?.id ?? '',
          }),
        ),
      ),
    );
    _logger.fine('request: ${response.request}');
    if (response.statusCode >= 300 || response.statusCode < 200) {
      _logger.severe(
        'Error during call to dropbox endpoint. '
        '${response.statusCode} ${response.reasonPhrase} ($response)',
      );
      throw Exception(
        'Error during request. (${response.statusCode} ${response.reasonPhrase})',
      );
    }
    final jsonData = json.decode(response.body) as Map<String, dynamic>;
    _logger.finest('response: $jsonData');
    final jsonResponse = FileListResponse.fromJson(jsonData);
    _logger.finest('Got response: $jsonResponse');
    return SearchResponse(
      (srb) => srb
        ..results.addAll(
          jsonResponse.entries!.map((metadata) {
            return metadata.toCloudStorageEntity();
          }),
        )
        ..hasMore = jsonResponse.hasMore,
    );
  }

  @NonNls
  @override
  String get displayName => 'Dropbox';

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.dropbox;

  static const _apiArgPath = 'path'; // NON-NLS
  static const _apiResponseErrorSummary = 'error_summary'; // NON-NLS

  /// What Dropbox says about an error, if it is one of its codes, such as
  /// `path/conflict/file/..`. Never another text, as somebody can post this
  /// error in the forum.
  @NonNls
  static String _errorOf(int status, Map<String, dynamic> answer) {
    final summary = answer[_apiResponseErrorSummary];
    return summary is String && RegExp(r'^[a-z_/.]+$').hasMatch(summary)
        ? summary
        : 'Error during request. ($status)';
  }

  @override
  Future<FileContent> loadEntity(CloudStorageEntity file) async {
    final downloadUrl = Uri.parse(_dropboxApiUrlDownload);
    final apiArg = json.encode(<String, String>{_apiArgPath: file.id});
    _logger.finer('Downloading file with id ${file.id}');
    final response = await signedIn(
      (client) => client.post(
        downloadUrl,
        headers: nonNls({'Dropbox-API-Arg': apiArg}),
      ),
    );
    _logger.finer(
      'downloaded file. status:${response.statusCode} byte length: ${response.bodyBytes.lengthInBytes} --- headers: ${response.headers}',
    );
    if (isServerErrorStatus(response.statusCode)) {
      throw StorageServerException(response.statusCode);
    }
    if (response.statusCode ~/ 100 != 2) {
      _logger.warning('Got error code ${response.statusCode}');
      final contentType = ContentType.parse(
        response.headers[HttpHeaders.contentTypeHeader]!,
      );
      if (contentType.subType == ContentType.json.subType) {
        final jsonBody = json.decode(response.body) as Map<String, dynamic>;
        if (jsonBody[_apiResponseErrorSummary] != null) {
          throw LoadFileException(_errorOf(response.statusCode, jsonBody));
        }
        _logger.severe('got a json response?!');
        _logger.info('Got content type: $contentType');
      }
    }
    // we store the whole metadata, but just make sure it is a correct json.
    final apiResultJson =
        response.headers[_HEADER_DOWNLOAD_METADATA.toLowerCase()];
    if (apiResultJson == null) {
      throw StateError(
        'Invalid respose from dropbox. missing header $_HEADER_DOWNLOAD_METADATA',
      );
    }
    final fileMetadataJson = json.decode(apiResultJson) as Map<String, dynamic>;
    final metadata = FileMetadata.fromJson(fileMetadataJson);
    _logger.fine('Loaded rev ${metadata.rev}');
    return FileContent(response.bodyBytes, <String, dynamic>{
      _METADATA_KEY_DROPBOX_DATA: fileMetadataJson,
    });
  }

  @override
  Future<String?> loadVersion(Map<String, String?> fileInfo) async {
    final entity = CloudStorageEntity.fromSimpleFileInfo(fileInfo);
    final response = await signedIn(
      (client) => _post(client, _dropboxApiUrlMetadata, {
        _apiArgPath: entity.id,
      }),
    );
    if (isServerErrorStatus(response.statusCode)) {
      throw StorageServerException(response.statusCode);
    }
    if (response.statusCode ~/ 100 != 2) {
      throw LoadFileException(
        'Unable to load the version from Dropbox. '
        'Unexpected error code ${response.statusCode}',
      );
    }
    return FileMetadata.fromJson(
      json.decode(response.body) as Map<String, dynamic>,
    ).rev;
  }

  @override
  String? versionOf(FileContent content) =>
      switch (content.metadata?[_METADATA_KEY_DROPBOX_DATA]) {
        final Map<String, dynamic> metadata => FileMetadata.fromJson(
          metadata,
        ).rev,
        _ => null,
      };

  @override
  Future<Map<String, dynamic>> saveEntity(
    CloudStorageEntity file,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    return await _upload(file.id, bytes, previousMetadata: previousMetadata);
  }

  static const _apiModeOverwrite = 'overwrite'; // NON-NLS
  static const _apiModeAdd = 'add'; // NON-NLS

  Future<Map<String, dynamic>> _upload(
    String? path,
    Uint8List bytes, {
    Map<String, dynamic>? previousMetadata,
    bool update = true,
  }) async {
    dynamic mode;
    if (update) {
      mode = _apiModeOverwrite;
      if (previousMetadata != null &&
          previousMetadata[_METADATA_KEY_DROPBOX_DATA] != null) {
        final fileMetadata = FileMetadata.fromJson(
          previousMetadata[_METADATA_KEY_DROPBOX_DATA] as Map<String, dynamic>,
        );
        mode = nonNls(<String, dynamic>{
          '.tag': 'update',
          'update': fileMetadata.rev,
        });
        _logger.fine('Updating rev ${fileMetadata.rev}');
      }
    } else {
      mode = _apiModeAdd;
    }
    final uploadUrl = Uri.parse(_dropboxApiUrlUpload);
    final apiArg = json.encode(
      nonNls(<String, dynamic>{
        'path': path,
        'mode': mode,
        'autorename': false,
      }),
    );
    _logger.fine('sending apiArg: $apiArg');
    final response = await signedIn(
      (client) => client.post(
        uploadUrl,
        headers: nonNls({
          HttpHeaders.contentTypeHeader: ContentType.binary.toString(),
          'Dropbox-API-Arg': apiArg,
        }),
        body: bytes,
      ),
    );
    _logger.fine('Got response ${response.statusCode}: ${response.body}');
    if (response.statusCode ~/ 100 != 2) {
      @NonNls
      final info = json.decode(response.body) as Map<String, dynamic>;
      if (response.statusCode == HttpStatus.conflict) {
        // @NonNls
        // final dynamic error = info['error'];
        throw StorageException.conflict(_errorOf(response.statusCode, info));
      }
      throw StorageException.unknown(_errorOf(response.statusCode, info));
    }
    final metadataJson = json.decode(response.body) as Map<String, dynamic>;
    final metadata = FileMetadata.fromJson(metadataJson);
    _logger.fine('new rev: ${metadata.rev}');
    return <String, dynamic>{_METADATA_KEY_DROPBOX_DATA: metadataJson};
  }

  @override
  Future<FileSource> createEntity(
    CloudStorageSelectorSaveResult saveAs,
    Uint8List bytes,
  ) async {
    final parent = saveAs.parent;
    final filePath = parent == null
        ? [CharConstants.slash, saveAs.fileName].join()
        : path.join(parent.id, saveAs.fileName);
    final metadataJson = await _upload(filePath, bytes, update: false);
    final metadata = FileMetadata.fromJson(metadataJson);
    return toFileSource(
      metadata.toCloudStorageEntity(),
      uuid: AppDataBloc.createUuid(),
      initialCachedContent: FileContent(bytes, metadataJson),
    );
  }
}
