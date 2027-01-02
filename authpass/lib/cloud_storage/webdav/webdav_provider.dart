import 'dart:convert';
import 'dart:io' show HttpHeaders, HttpStatus;
import 'dart:typed_data';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/webdav/webdav_models.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:http/http.dart';
import 'package:http_auth/http_auth.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:xml/xml.dart' as xml;

final _logger = Logger('authpass.webdav_provider');

class WebDavClient extends NegotiateAuthClient {
  WebDavClient(this.credentials)
    : super(credentials.username!, credentials.password!);

  UserNamePasswordCredentials credentials;
}

class WebDavProvider extends CloudStorageProviderClientBase<WebDavClient>
    implements CloudStorageWithAccounts {
  WebDavProvider({required super.helper, this.id = _type});

  @NonNls
  static const _type = 'WebDavProvider';

  @override
  final String id;

  @override
  String? accountName;

  @override
  WebDavProvider providerOfAccount(
    String id, {
    CloudStorageHelperBase? helper,
  }) => WebDavProvider(helper: helper ?? this.helper, id: id);

  static const METHOD_HEAD = 'HEAD'; // NON-NLS
  static const METHOD_PUT = 'PUT'; // NON-NLS
  static const METHOD_PROPFIND = 'PROPFIND'; // NON-NLS
  static const contentTypeXml = 'application/xml'; // NON-NLS

  xml.XmlNode _propfindRequest() {
    return nonNls(() {
      final builder = xml.XmlBuilder();
      builder.processing('xml', 'version="1.0"');
      builder.element(
        'd:propfind',
        namespaceUris: {'d': 'DAV:'},
        nest: () {
          builder.element(
            'd:prop',
            nest: () {
              builder.element('d:getlastmodified');
              builder.element('d:getetag');
              builder.element('d:getcontenttype');
              builder.element('d:resourcetype');
            },
          );
        },
      );
      return builder.buildDocument();
    })();
  }

  @override
  Future<WebDavClient?> clientFromAuthenticationFlow<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(prompt) async {
    assert(
      prompt
          is PromptUserForCode<
            UrlUsernamePasswordResult,
            UrlUsernamePasswordPromptData
          >,
    );
    final urlPrompt =
        prompt
            as PromptUserForCode<
              UrlUsernamePasswordResult,
              UrlUsernamePasswordPromptData
            >;
    final known = await loadAccount() ?? await helper.loadAccount(id);
    final signOuts = this.signOuts;
    final result =
        await promptUser<
          UrlUsernamePasswordResult,
          UrlUsernamePasswordPromptData
        >(urlPrompt, UrlUsernamePasswordPromptData(account: known));
    if (result == null) {
      _logger.finer('prompt was canceled by user.');
      return null;
    }
    final credentials = UserNamePasswordCredentials(
      baseUrl: result.url,
      username: result.username,
      password: result.password,
    );
    if (known != null && credentials.account?.identity != known.identity) {
      // The vaults of this account would look for their files there.
      throw StateError('This is another account.');
    }
    final client = WebDavClient(credentials);

    // fetch root, to validate credentials.
    await propFind(client, null);
    if (signOuts != this.signOuts) {
      _logger.info('The account was removed while somebody signed in.');
      client.close();
      return null;
    }

    await helper.saveSignIn(
      id,
      json.encode(credentials),
      // Without a host, it couldn't have answered.
      account: credentials.account!,
    );
    if (signOuts != this.signOuts) {
      // Signing out came after that, so it also deleted what was just stored.
      client.close();
      return null;
    }
    return client;
  }

  @override
  WebDavClient clientWithStoredCredentials(String stored) {
    final credentials = UserNamePasswordCredentials.fromJson(
      json.decode(stored) as Map<String, dynamic>,
    );
    // if (credentials != null) {
    return WebDavClient(credentials);
    // }
    // return null;
  }

  @override
  Future<FileSource> createEntity(
    CloudStorageSelectorSaveResult saveAs,
    Uint8List bytes,
  ) async {
    final client = await requireAuthenticatedClient();
    final uri = _uriForEntity(client, saveAs.parent).resolve(saveAs.fileName);
    _logger.finer('Creating a file.');
    final request = Request(METHOD_PUT, uri);
    request.headers[HttpHeaders.ifNoneMatchHeader] = Nls.STAR;
    request.bodyBytes = bytes;
    final response = await client.send(request);
    await _expectSuccessResponse(response);
    final etag =
        response.headers[HttpHeaders.etagHeader] ??
        await _refetchEtagFromHead(uri);
    final newMetadata = WebDavFileMetadata(etag: etag);
    _logger.finer(
      'Successfully created entity. new metadata: ${newMetadata.toJson()}',
    );
    return toFileSource(
      _toCloudStorageEntity(
        client,
        uri.path,
        CloudStorageEntityType.file,
      ),
      uuid: AppDataBloc.createUuid(),
      initialCachedContent: FileContent(bytes, newMetadata.toJson()),
    );
  }

  Future<String?> _refetchEtagFromHead(Uri uri) async {
    final client = await requireAuthenticatedClient();
    _logger.info('No etag on PUT, fetch HEAD.');
    final headResponse = await client.send(Request(METHOD_HEAD, uri));
    await _expectSuccessResponse(headResponse);
    final etag = headResponse.headers[HttpHeaders.etagHeader];
    if (etag == null) {
      _logger.warning('No etag in HEAD response.');
    }
    return etag;
  }

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.webDav;

  @override
  String get displayName => 'WebDAV'; // NON-NLS

  @override
  Future<String?> loadAccountName() async {
    final client = await requireAuthenticatedClient();
    return client.credentials.username;
  }

  @override
  Future<StorageAccount?> loadAccount() async {
    if (!await loadSavedAuth()) {
      return null;
    }
    return (await requireAuthenticatedClient()).credentials.account;
  }

  /// The ID is only a path. The same one can lead to another file on another
  /// server, and on some servers also for another user.
  @override
  Future<String> loadFileIdentity(Map<String, String?> fileInfo) async {
    final client = await requireAuthenticatedClient();
    final uri = _uriForEntity(
      client,
      CloudStorageEntity.fromSimpleFileInfo(fileInfo),
    );
    return json.encode([uri.toString(), client.credentials.username]);
  }

  Uri _uriForEntity(WebDavClient client, CloudStorageEntity? entity) {
    final uri = Uri.parse(client.credentials.baseUrl);
    if (entity != null) {
      if (entity.type == CloudStorageEntityType.directory) {
        return uri.resolve(entity.id + Nls.SLASH);
      }
      return uri.resolve(entity.id);
    }
    return uri;
  }

  Future<SearchResponse> propFind(
    WebDavClient client,
    CloudStorageEntity? parent,
  ) async {
    final parentUri = _uriForEntity(client, parent);
    final request = Request(METHOD_PROPFIND, parentUri);
    request.headers['Depth'] = '1'; // NON-NLS
    // RFC 4918 section 8.2: an XML body is sent as application/xml. Without
    // this the http package labels a string body text/plain, which strict
    // servers (lighttpd mod_webdav) refuse with 415.
    request.headers[HttpHeaders.contentTypeHeader] = contentTypeXml;
    final body = _propfindRequest();
    //    _logger.finest('Requesting: ${body.toXmlString(pretty: true)}');
    request.body = body.toXmlString();
    final response = await client.send(request);

    await _expectSuccessResponse(response);

    final bytes = await response.stream.toBytes();
    final doc = xml.XmlDocument.parse(utf8.decode(bytes));
    //    _logger.finer('Got propfind result: ${doc.toXmlString(pretty: true)}');
    @NonNls
    final entities = doc.findAllElements(
      'response',
      namespaceUri: 'DAV:',
    );
    _logger.finer('entities: ${entities.length}');
    final cloudStorageEntities = nonNls(
      entities
          .map((entity) {
            final hrefEls = entity.findAllElements(
              'href',
              namespaceUri: 'DAV:',
            );
            final href = hrefEls.isEmpty ? null : hrefEls.first.innerText;
            final resourcetype = entity
                .findAllElements('resourcetype', namespaceUri: 'DAV:')
                .first;
            final isFolder = resourcetype
                .findElements('collection', namespaceUri: 'DAV:')
                .isNotEmpty;
            final isFile = resourcetype.children.isEmpty;
            //          _logger.fine('Got entity: $href ($isFolder,$isFile) (${entity.toXmlString(pretty: true)})');
            final type = isFolder
                ? CloudStorageEntityType.directory
                : isFile
                ? CloudStorageEntityType.file
                : null;
            if (type == null) {
              return null;
            }

            final cse = _toCloudStorageEntity(client, href!, type);
            final uri = _uriForEntity(client, cse);
            if (uri == parentUri) {
              return null;
            }
            return cse;
          })
          .where((el) => el != null)
          .toList(),
    );

    return SearchResponse(
      (b) => b
        ..results.addAll(cloudStorageEntities)
        ..hasMore = false,
    );
  }

  static final _removeTrailingSlash = RegExp(r'/+$');

  CloudStorageEntity _toCloudStorageEntity(
    WebDavClient client,
    String href,
    CloudStorageEntityType type,
  ) {
    href = href.replaceFirst(_removeTrailingSlash, Nls.BLANK);
    final hrefUri = Uri.parse(href);
    final basePath = path.joinAll(
      Uri.parse(client.credentials.baseUrl).pathSegments,
    );
    final pathSegments = hrefUri.pathSegments.where((val) => val.isNotEmpty);
    return CloudStorageEntity(
      (b) => b
        ..id = href
        ..type = type
        ..path =
            Nls.SLASH +
            path.relative(path.joinAll(hrefUri.pathSegments), from: basePath)
        ..name = pathSegments.isEmpty ? Nls.SLASH : pathSegments.last,
    );
  }

  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async {
    final client = await requireAuthenticatedClient();
    try {
      return await propFind(client, parent);
    } on AuthenticationException {
      throw _signInRequired();
    }
  }

  StorageSignInRequiredException _signInRequired() =>
      StorageSignInRequiredException('Please sign in to WebDAV again.');

  @override
  Future<FileContent> loadEntity(CloudStorageEntity file) async {
    final client = await requireAuthenticatedClient();
    final uri = _uriForEntity(client, file);
    final response = await client.get(uri);
    if (response.statusCode == HttpStatus.unauthorized) {
      throw _signInRequired();
    }
    if (response.statusCode == HttpStatus.notFound) {
      // Without the address, as somebody can post this error in the forum.
      throw LoadFileNotFoundException('File was not found on webdav server.');
    }
    if (isServerErrorStatus(response.statusCode)) {
      throw StorageServerException(response.statusCode);
    }
    if (response.statusCode ~/ 100 != 2) {
      throw LoadFileException(
        'Error while loading file from webdav server. '
        'Unexpected error code ${response.statusCode}',
      );
    }
    final metadata = WebDavFileMetadata(
      etag: response.headers[HttpHeaders.etagHeader],
    );
    _logger.finer(
      'Successfully loaded entity with metadata: ${metadata.toJson()}',
    );
    return FileContent(response.bodyBytes, metadata.toJson());
  }

  @override
  Future<String?> loadVersion(Map<String, String?> fileInfo) async {
    final client = await requireAuthenticatedClient();
    final response = await client.head(
      _uriForEntity(client, CloudStorageEntity.fromSimpleFileInfo(fileInfo)),
    );
    switch (response.statusCode) {
      case HttpStatus.unauthorized:
        throw _signInRequired();
      case HttpStatus.notFound:
        throw LoadFileNotFoundException(
          'File was not found on webdav server.',
        );
      case HttpStatus.methodNotAllowed || HttpStatus.notImplemented:
        return null;
      case final status when isServerErrorStatus(status):
        throw StorageServerException(status);
      case final status when status ~/ 100 != 2:
        throw LoadFileException(
          'Unable to load the version from the webdav server. '
          'Unexpected error code $status',
        );
    }
    return _comparableEtag(response.headers[HttpHeaders.etagHeader]);
  }

  @override
  String? versionOf(FileContent content) => switch (content.metadata) {
    null => null,
    final metadata => _comparableEtag(
      WebDavFileMetadata.fromJson(metadata).etag,
    ),
  };

  /// Some servers call the same version weak in only one of their answers.
  static String? _comparableEtag(String? etag) =>
      etag?.replaceFirst('W/', ''); // NON-NLS

  @override
  bool refusesOutdatedWrite(Map<String, dynamic>? previousMetadata) =>
      previousMetadata != null &&
      WebDavFileMetadata.fromJson(previousMetadata).etag != null;

  @override
  Future<Map<String, dynamic>> saveEntity(
    CloudStorageEntity file,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    final client = await requireAuthenticatedClient();
    final uri = _uriForEntity(client, file);
    final request = Request(METHOD_PUT, uri);
    if (previousMetadata == null) {
      _logger.severe(
        'There was no previous metadata set?! Overwriting blindly.',
      );
    } else {
      final metadata = WebDavFileMetadata.fromJson(previousMetadata);
      if (metadata.etag != null) {
        // remove weak (W/) prefix from etag
        request.headers[HttpHeaders.ifMatchHeader] = metadata.etag!
            .replaceFirst('W/', ''); // NON-NLS
      } else {
        _logger.severe('No etag set for content. Overwriting blindly!');
      }
    }
    request.bodyBytes = bytes;
    final response = await client.send(request);
    if (response.statusCode == HttpStatus.unauthorized) {
      throw _signInRequired();
    }
    await _expectSuccessResponse(response);
    final etag =
        response.headers[HttpHeaders.etagHeader] ??
        await _refetchEtagFromHead(uri);
    final newMetadata = WebDavFileMetadata(etag: etag);
    _logger.finer(
      'Successfully saved entity. new metadata: ${newMetadata.toJson()}',
    );
    return newMetadata.toJson();
  }

  Future<void> _expectSuccessResponse(StreamedResponse response) async {
    if (response.statusCode == 401) {
      _logger.severe('Authentication error. ${response.statusCode}');
      throw AuthenticationException(
        'Provided credentials were invalid. (Server Response ${response.statusCode}',
      );
    } else if (response.statusCode >= 300 || response.statusCode < 200) {
      if (response.statusCode == HttpStatus.preconditionFailed) {
        throw StorageException.conflict('Precondition failed.');
      }
      // So that the connection can be used again.
      await response.stream.drain<void>();
      _logger.severe(
        'Error during call to webdav endpoint. '
        '${response.request?.method} ${response.statusCode}',
      );
      // Never with the answer of the server, also not its text for the status.
      // It can have addresses and cookies, and somebody can post this error in
      // the forum.
      throw StorageException.unknown(
        'Error during request. (${response.statusCode})',
      );
    }
  }
}
