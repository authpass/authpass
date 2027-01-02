import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A made-up WebDAV server with one folder. All of them use the same versions,
/// so nothing but the address tells them apart.
class MemoryDav {
  MemoryDav({
    this.user = 'somebody',
    this.password = 'synthetic',
    this.folder = '/dav/',
    this.calledItself = '',
  });

  final String folder;

  /// What its answers have before each path. WebDAV allows a whole address like
  /// `https://server.example`, or nothing.
  final String calledItself;

  final String user;
  String password;

  /// Whether it has the new `ETag` in its answer to a save. Not every server
  /// does.
  bool tellsVersionOfSave = true;

  /// By their path.
  final files = <String, Uint8List>{};
  final _revisions = <String, int>{};

  /// Each request with the right password, like `GET /dav/vault.kdbx`.
  final requests = <String>[];

  /// How often somebody came with a wrong password.
  int refused = 0;

  void put(String path, Uint8List bytes) {
    files[path] = bytes;
    _revisions.update(path, (old) => old + 1, ifAbsent: () => 1);
  }

  String _etag(String path) => '"${_revisions[path]}"';

  http.Response answer(
    String method,
    String path,
    Map<String, String> headers,
    Uint8List body,
  ) {
    final authorization = headers['authorization'];
    final expected = base64.encode(utf8.encode('$user:$password'));
    if (authorization != 'Basic $expected') {
      if (authorization != null) {
        refused++;
      }
      return http.Response(
        '',
        HttpStatus.unauthorized,
        headers: {'www-authenticate': 'Basic realm="synthetic"'},
      );
    }
    requests.add('$method $path');
    if (method == 'PROPFIND') {
      return http.Response(
        '<d:multistatus xmlns:d="DAV:">'
        '<d:response><d:href>$calledItself$folder</d:href>'
        '<d:resourcetype><d:collection/></d:resourcetype></d:response>'
        '${[
          for (final file in files.keys) ...['<d:response><d:href>$calledItself$file</d:href><d:resourcetype/></d:response>'],
        ].join()}'
        '</d:multistatus>',
        HttpStatus.multiStatus,
      );
    }
    if (method == 'PUT') {
      final ifMatch = headers['if-match'];
      if ((headers['if-none-match'] == '*' && files.containsKey(path)) ||
          (ifMatch != null && ifMatch != _etag(path))) {
        return http.Response('', HttpStatus.preconditionFailed);
      }
      put(path, body);
      return http.Response(
        '',
        HttpStatus.created,
        headers: {
          if (tellsVersionOfSave) ...{
            'etag': _etag(path),
          },
        },
      );
    }
    final file = files[path];
    if (file == null) {
      return http.Response('', HttpStatus.notFound);
    }
    return http.Response.bytes(
      method == 'HEAD' ? [] : file,
      HttpStatus.ok,
      headers: {'etag': _etag(path)},
    );
  }

  /// Makes this a real server on this computer. Returns its address.
  Future<String> listen() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final body = BytesBuilder();
      await request.forEach(body.add);
      final headers = <String, String>{};
      request.headers.forEach(
        (name, values) => headers[name] = values.join(','),
      );
      final answered = answer(
        request.method,
        request.uri.path,
        headers,
        body.takeBytes(),
      );
      request.response.statusCode = answered.statusCode;
      answered.headers.forEach(request.response.headers.set);
      request.response.add(answered.bodyBytes);
      await request.response.close();
    });
    return 'http://${server.address.address}:${server.port}$folder';
  }
}

/// Answers for [servers] by their host, without any connection. Runs [before]
/// each answer.
http.Client davClient(
  Map<String, MemoryDav> servers, {
  Future<void> Function(http.Request request)? before,
}) => MockClient((request) async {
  await before?.call(request);
  final server = servers[request.url.host];
  if (server == null) {
    throw http.ClientException('Failed host lookup: synthetic');
  }
  return server.answer(request.method, request.url.path, {
    for (final MapEntry(:key, :value) in request.headers.entries) ...{
      key.toLowerCase(): value,
    },
  }, request.bodyBytes);
});

/// Signs in to [provider] without a dialog. Returns what it already knew about
/// the account.
Future<UrlUsernamePasswordPromptData> signInToDav(
  CloudStorageProvider provider,
  String address,
  MemoryDav server,
) async {
  late UrlUsernamePasswordPromptData data;
  await provider
      .startAuth<UrlUsernamePasswordResult, UrlUsernamePasswordPromptData>((
        prompt,
      ) async {
        data = prompt.data;
        prompt.result(
          UrlUsernamePasswordResult(address, server.user, server.password),
        );
      });
  return data;
}
