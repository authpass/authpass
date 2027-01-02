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
import 'package:flutter/foundation.dart' show listEquals;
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
    implements CloudStorageOnServer {
  WebDavProvider({required super.helper, this.id = _type});

  @NonNls
  static const _type = 'WebDavProvider';

  @override
  final String id;

  @override
  String? accountName;

  @override
  bool isOneOfSeveral = false;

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
    ).withMoves(known?.moves);
    if (known != null && credentials.account?.identity != known.identity) {
      // The vaults of this account would look for their files there.
      throw StateError('This is another account.');
    }
    return await _signIn(credentials, signOuts);
  }

  /// Returns null if somebody signed out since [signOuts].
  Future<WebDavClient?> _signIn(
    UserNamePasswordCredentials credentials,
    int signOuts,
  ) async {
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
  Future<bool> changeAddress(
    PromptUserForCode<UrlUsernamePasswordResult, UrlUsernamePasswordPromptData>
    prompt, {
    required void Function(StorageAccount account) check,
  }) async {
    final known = await loadAccount() ?? await helper.loadAccount(id);
    final address = known?.address;
    if (known == null || address == null) {
      throw StateError('Nobody knows the address.');
    }
    final signOuts = this.signOuts;
    final result = await promptUser(
      prompt,
      UrlUsernamePasswordPromptData(account: known),
    );
    if (result == null) {
      return false;
    }
    final entered = UserNamePasswordCredentials(
      baseUrl: result.url,
      username: known.user,
      password: result.password,
    );
    final isSame = entered.account?.identity == known.identity;
    final credentials = entered.withMoves(
      isSame
          ? known.moves
          : known.movesWith(
              StorageMove(id: AppDataBloc.createUuid(), from: address),
            ),
    );
    if (credentials.account case final account?) {
      check(account);
    }
    final client = await _signIn(credentials, signOuts);
    if (client == null) {
      return false;
    }
    useClient(client);
    return true;
  }

  @override
  String useSignIn(String stored, {StorageAccount? known}) {
    final credentials = UserNamePasswordCredentials.fromJson(
      json.decode(stored) as Map<String, dynamic>,
    );
    return super.useSignIn(
      json.encode(credentials.withMoves(known?.moves)),
      known: known,
    );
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
        await _refetchEtagFromHead(client, uri);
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

  /// With the [client] which just saved. Another one can have the password for
  /// another address by now.
  Future<String?> _refetchEtagFromHead(WebDavClient client, Uri uri) async {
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

  /// The sign-in always has the address and the user name.
  @override
  Future<StorageAccount?> learnAccount() => loadAccount();

  /// Each server can have a file at the same path.
  @override
  Future<bool> hasFile(Map<String, String?> fileInfo) async => false;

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

  /// Throws a [FileMovedException] if the [entity] is not on the server of the
  /// [client]. So its password never goes to another one.
  Uri _uriForEntity(WebDavClient client, CloudStorageEntity? entity) {
    final base = Uri.parse(client.credentials.baseUrl);
    if (entity == null) {
      return base;
    }
    if (_pendingMove(client, entity.move) != null) {
      throw FileMovedException();
    }
    final uri = base.resolve(
      entity.type == CloudStorageEntityType.directory
          ? entity.id + Nls.SLASH
          : entity.id,
    );
    if (uri.host != base.host) {
      throw FileMovedException();
    }
    if (uri.scheme == base.scheme && uri.port == base.port) {
      return uri;
    }
    // Behind a proxy, a server can take itself for another one. The address which
    // somebody entered is the one which works, and can be the only one with
    // encryption.
    return uri.replace(
      scheme: base.scheme,
      port: base.port,
      userInfo: base.userInfo,
    );
  }

  /// The first move of the server which a file with this [CloudStorageEntity.move]
  /// didn't see. Null if there is none.
  static StorageMove? _pendingMove(WebDavClient client, String? move) {
    final moves = client.credentials.moves ?? const [];
    // Nobody knows a move from before the record was lost. So the file was seen
    // at the first address in this one, like without any move.
    return moves
        .skip(moves.indexWhere((other) => other.id == move) + 1)
        .firstOrNull;
  }

  @override
  Future<Map<String, String?>?> findMovedFile(
    Map<String, String?> fileInfo,
  ) async {
    if (!await loadSavedAuth()) {
      return null;
    }
    final client = await requireAuthenticatedClient();
    final file = CloudStorageEntity.fromSimpleFileInfo(fileInfo);
    final now = Uri.parse(client.credentials.baseUrl);
    final move = _pendingMove(client, file.move);
    // Without a move, the server can call itself something else, or the file is
    // from a time when AuthPass only knew one server.
    if (move == null && now.resolve(file.id).host == now.host) {
      return null;
    }
    final before = move == null ? now : Uri.parse(move.from);
    final folder = _names(before);
    final names = _names(before.resolve(file.id));
    if (names.length <= folder.length ||
        !listEquals(names.sublist(0, folder.length), folder)) {
      throw FileMovedException();
    }
    return _toCloudStorageEntity(
      client,
      // Only the path, which fits whatever the server calls itself.
      [
        Nls.BLANK,
        ..._names(now),
        ...names.skip(folder.length),
      ].join(Nls.SLASH),
      CloudStorageEntityType.file,
    ).toSimpleFileInfo();
  }

  /// The folders in the path of [uri] and the name at the end, as they are in
  /// there.
  static List<String> _names(Uri uri) => uri
      .normalizePath()
      .path
      .split(Nls.SLASH)
      .where((name) => name.isNotEmpty)
      .toList();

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
    final base = Uri.parse(client.credentials.baseUrl);
    final basePath = path.joinAll(base.pathSegments);
    final pathSegments = hrefUri.pathSegments.where((val) => val.isNotEmpty);
    return CloudStorageEntity(
      (b) => b
        // A server can call itself by another name, for example an internal one.
        // It answered at this address, so its files are here as well.
        ..id = hrefUri.host.isEmpty || hrefUri.host == base.host
            ? href
            : hrefUri.path
        ..move = client.credentials.moves?.lastOrNull?.id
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
        await _refetchEtagFromHead(client, uri);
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
