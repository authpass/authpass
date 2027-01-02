import 'dart:convert';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oauth2/oauth2.dart' as oauth2;

import 'test_util.dart';

const dropboxType = 'DropboxProvider';

/// With Dropbox and WebDAV.
class DropboxEnv extends TestEnv {
  DropboxEnv()
    : super(
        EnvSecrets.nullSecrets.copyWith(
          dropboxKey: 'test-client',
          dropboxSecret: 'test-secret',
          // Otherwise it takes the plugin of Google, which tests don't have.
          googleDesktopClientId: 'test-client',
        ),
      );
}

class DropboxAccount {
  DropboxAccount(this.email, {required this.identity});

  String email;
  String identity;

  /// The names by the id, which never changes.
  final files = <String, String>{};

  /// Whether the user removed the access of AuthPass.
  bool isRevoked = false;

  /// Whether Dropbox doesn't say whose account it is.
  bool isSilent = false;

  /// Whether something else answers, such as the page of a wireless network.
  bool isGarbled = false;
}

/// Dropbox with made-up accounts. Their tokens have the key of the account.
class MemoryDropbox {
  MemoryDropbox(this.accounts);

  final Map<String, DropboxAccount> accounts;
  final requests = <http.Request>[];

  /// The pages which AuthPass opened.
  final pages = <Uri>[];

  /// The key of the account which the browser is signed in to. Dropbox takes it
  /// without asking, unless AuthPass wants a new sign-in.
  String? browser;

  /// The key of the account which somebody signs in to if Dropbox asks.
  late String choice;

  /// No request gets through.
  bool isOffline = false;

  /// Runs before each answer.
  Future<void> Function(http.Request request)? beforeAnswer;

  /// What AuthPass asked because the account can be another one.
  final asked = <AccountPromptData>[];

  /// What they answer to that.
  Future<bool> Function(AccountPromptData data)? onAsked;

  /// What an earlier version stored about the sign-in to an account.
  String oldSignIn(String key) => oauth2.Credentials(
    '',
    refreshToken: 'refresh-$key',
    tokenEndpoint: Uri.parse('https://api.dropboxapi.com/oauth2/token'),
    expiration: DateTime.utc(1970),
  ).toJson();

  http.Client client() => MockClient((request) async {
    if (isOffline) {
      throw http.ClientException('Connection failed', request.url);
    }
    requests.add(request);
    await beforeAnswer?.call(request);
    return request.url.path == '/oauth2/token'
        ? _token(request)
        : _api(request);
  });

  http.Response _token(http.Request request) {
    final fields = request.bodyFields;
    final key = (fields['code'] ?? fields['refresh_token'])!.split('-').last;
    if (accounts[key]!.isRevoked) {
      return _json({
        'error': 'invalid_grant',
        'error_description': 'secret answer',
      }, status: 400);
    }
    return _json({
      'access_token': 'access-$key',
      if (fields['code'] != null) ...{
        'refresh_token': 'refresh-$key',
        'scope': 'account_info.read files.content.write',
      },
      'token_type': 'bearer',
      'expires_in': 14400,
    });
  }

  http.Response _api(http.Request request) {
    final key = request.headers['authorization']!.split('-').last;
    final account = accounts[key]!;
    if (account.isRevoked) {
      return _json(
        {'error_summary': 'expired_access_token/'},
        status: 401,
        headers: {
          'www-authenticate':
              'Bearer error="invalid_token", error_description="secret answer"',
        },
      );
    }
    switch (request.url.path) {
      case '/2/users/get_current_account':
        // Dropbox refuses another argument, as there is none.
        if (request.body != 'null') {
          return http.Response('', 400);
        }
        if (account.isGarbled) {
          return http.Response('secret page', 200);
        }
        return account.isSilent
            ? _json({'error_summary': 'missing_scope/secret'}, status: 401)
            : _json({'account_id': account.identity, 'email': account.email});
      case '/2/files/list_folder':
        return _json({
          'entries': [
            for (final id in account.files.keys) ...[
              _file(account, id),
            ],
          ],
          'has_more': false,
        });
      case '/2/files/search_v2':
        final query = (json.decode(request.body) as Map)['query'] as String;
        return _json({
          'matches': [
            for (final MapEntry(key: id, value: name)
                in account.files.entries) ...[
              if (name.contains(query)) ...[
                {
                  'metadata': {
                    '.tag': 'metadata',
                    'metadata': _file(account, id),
                  },
                },
              ],
            ],
          ],
          'has_more': false,
        });
      case '/2/files/get_metadata':
        final id = (json.decode(request.body) as Map)['path'] as String;
        return account.files.containsKey(id)
            ? _json(_file(account, id))
            : _json({'error_summary': 'path/not_found/..'}, status: 409);
      default:
        return http.Response('', 404);
    }
  }

  static Map<String, Object?> _file(DropboxAccount account, String id) => {
    '.tag': 'file',
    'id': id,
    'name': account.files[id],
    'path_display': '/${account.files[id]}',
    'rev': '1',
  };

  static http.Response _json(
    Object body, {
    int status = 200,
    Map<String, String> headers = const {},
  }) => http.Response(
    json.encode(body),
    status,
    headers: {'content-type': 'application/json', ...headers},
  );

  /// What somebody does in the browser.
  Future<void> prompt(
    UserAuthenticationPrompt<
      UserAuthenticationPromptResult,
      UserAuthenticationPromptData<UserAuthenticationPromptResult>
    >
    prompt,
  ) async {
    if (prompt
        is UserAuthenticationPrompt<
          OAuthTokenResult,
          OAuthTokenFlowPromptData
        >) {
      final page = Uri.parse(prompt.data.openUri);
      pages.add(page);
      final asks = page.queryParameters['force_reauthentication'] == 'true';
      browser = asks ? choice : browser ?? choice;
      prompt.result(OAuthTokenResult('code-$browser'));
    } else if (prompt
        is UserAuthenticationPrompt<AccountPromptResult, AccountPromptData>) {
      asked.add(prompt.data);
      prompt.result(
        AccountPromptResult(isSame: await onAsked!(prompt.data)),
      );
    } else {
      fail('Unexpected prompt');
    }
  }
}
