import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/env/_base.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'test_util.dart';

class OneDriveEnv extends TestEnv {
  OneDriveEnv()
    : super(
        EnvSecrets.nullSecrets.copyWith(microsoftClientId: 'test-client'),
      );

  @override
  bool get oauthRedirectUriSupported => true;
}

/// OneDrive with one made-up file. It refuses what the documentation of
/// Microsoft doesn't allow:
/// https://learn.microsoft.com/graph/api/driveitem-createuploadsession
///
/// Two things are stricter than the documentation. It only takes the `eTag`
/// for `if-match`, not the `cTag`. And it compares the tag once more when the
/// last part arrives, which Microsoft only promises for the first request.
class MemoryOneDrive {
  static const fileId = 'id:file';

  /// The server which has the files, next to the one of the API.
  static const _filesHost = 'files.example';

  List<int> bytes = [1, 2, 3];

  /// Changes with the content.
  int _content = 1;

  /// Changes with everything, such as the name.
  int _item = 1;

  /// Whether OneDrive touches the file after each upload, as an account from
  /// work might. Nobody has seen that yet.
  bool touchesUploads = false;

  final requests = <http.Request>[];

  /// What was uploaded so far, and for which tag.
  final _received = BytesBuilder();
  String? _expected;

  /// Runs before each answer.
  void Function(http.Request request)? beforeAnswer;

  String get cTag => '"c:{FILE},$_content"';
  String get eTag => '"{FILE},$_item"';

  void rename() => _item++;

  void changeElsewhere(List<int> changed) {
    bytes = changed;
    _content++;
    _item++;
  }

  Future<T> run<T>(Future<T> Function() body) => http.runWithClient(
    body,
    () => MockClient((request) async {
      requests.add(request);
      beforeAnswer?.call(request);
      return _answer(request);
    }),
  );

  http.Response _answer(http.Request request) {
    final isSignedIn = request.headers.containsKey('authorization');
    if (request.url.host == _filesHost) {
      // The address is all it needs.
      return isSignedIn ? http.Response('', 401) : _upload(request);
    }
    if (!isSignedIn) {
      return http.Response('', 401);
    }
    final path = request.url.pathSegments.skip(3).toList();
    return switch ((request.method, path)) {
      ('GET', ['items', fileId]) => _json(_tags),
      // MockClient doesn't follow the redirect. The tags of the other server
      // are not documented, so they are different here.
      ('GET', ['items', fileId, 'content']) => http.Response.bytes(
        bytes,
        200,
        headers: {'etag': '"{FILE},$_item,1"', 'ctag': '{FILE},$_content,1'},
      ),
      ('POST', ['items', fileId, 'createUploadSession']) => _start(request),
      _ => http.Response('', 404),
    };
  }

  http.Response _start(http.Request request) {
    final expected = request.headers['if-match'];
    if (expected != null && expected != eTag) {
      return http.Response('', 412);
    }
    _expected = expected;
    _received.clear();
    return _json({'uploadUrl': 'https://$_filesHost/up/session'});
  }

  http.Response _upload(http.Request request) {
    final range = RegExp(
      r'^bytes (\d+)-(\d+)/(\d+)$',
    ).firstMatch(request.headers['content-range'] ?? '');
    final part = request.bodyBytes;
    if (range == null ||
        part.length >= 60 * 1024 * 1024 ||
        int.parse(range[1]!) != _received.length ||
        int.parse(range[2]!) != _received.length + part.length - 1) {
      return http.Response('', 400);
    }
    _received.add(part);
    if (_received.length < int.parse(range[3]!)) {
      return part.length % (320 * 1024) == 0
          ? _json(const {'nextExpectedRanges': <String>[]}, status: 202)
          : http.Response('', 400);
    }
    if (_expected != null && _expected != eTag) {
      return http.Response('', 412);
    }
    changeElsewhere(_received.takeBytes());
    final answer = _json({
      ..._tags,
      'name': 'vault.kdbx',
      'parentReference': {'path': '/drive/root:'},
    });
    if (touchesUploads) {
      _item++;
    }
    return answer;
  }

  Map<String, Object> get _tags => {'id': fileId, 'eTag': eTag, 'cTag': cTag};

  http.Response _json(Object body, {int status = 200}) => http.Response(
    json.encode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
}
