import 'dart:convert';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/oauth_redirect.dart';
import 'package:authpass/env/_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'test_util.dart';

const googleType = 'GoogleDriveProvider';

/// With Google Drive in the browser, and WebDAV.
class GoogleEnv extends TestEnv {
  GoogleEnv()
    : super(
        EnvSecrets.nullSecrets.copyWith(
          googleDesktopClientId: 'test-client',
          googleDesktopClientSecret: 'test-secret',
        ),
      );
}

class GoogleAccount {
  GoogleAccount(this.email, {required this.identity});

  String email;
  String identity;

  /// What AuthPass has access to: the names by the id.
  final files = <String, String>{};

  /// Whether the user removed the access of AuthPass.
  bool isRevoked = false;
}

/// Google with made-up accounts. Their tokens have the key of the account.
class MemoryGoogle {
  MemoryGoogle(this.accounts);

  final Map<String, GoogleAccount> accounts;
  final requests = <http.Request>[];

  /// The pages which AuthPass opened.
  final pages = <Uri>[];

  /// The key of the account which somebody chooses on the next page.
  late String choice;

  /// The id of the file which they choose there as well.
  String? chosenFile;

  /// No request gets through.
  bool isOffline = false;

  /// Whether each renewal gives out another refresh token.
  bool changesTokens = false;

  /// Runs before each answer.
  Future<void> Function(http.Request request)? beforeAnswer;

  /// What AuthPass asked because the account can be another one.
  final asked = <AccountPromptData>[];

  /// What they answer to that.
  Future<bool> Function(AccountPromptData data)? onAsked;

  /// What an earlier version stored about the sign-in to an account.
  String oldSignIn(String key) => json.encode({
    'clientId': 'test-client',
    'refreshToken': 'refresh-$key',
  });

  http.Client client() => MockClient((request) async {
    if (isOffline) {
      throw http.ClientException('Connection failed', request.url);
    }
    requests.add(request);
    await beforeAnswer?.call(request);
    return request.url.path == '/token' ? _token(request) : _drive(request);
  });

  http.Response _token(http.Request request) {
    final fields = request.bodyFields;
    final key = (fields['code'] ?? fields['refresh_token'])!.split('-').last;
    if (accounts[key]!.isRevoked) {
      return _json({'error': 'invalid_grant'}, status: 400);
    }
    return _json({
      'access_token': 'access-$key',
      if (fields['code'] != null) ...{
        'refresh_token': 'refresh-$key',
      } else if (changesTokens) ...{
        'refresh_token': 'refresh-changed-$key',
      },
      'token_type': 'Bearer',
      'expires_in': 3600,
    });
  }

  http.Response _drive(http.Request request) {
    final key = request.headers['authorization']!.split('-').last;
    final account = accounts[key]!;
    if (account.isRevoked) {
      return http.Response('', 401);
    }
    final path = request.url.pathSegments.skip(2).toList();
    return switch (path) {
      ['about'] => _json({
        'user': {
          'permissionId': account.identity,
          'emailAddress': account.email,
        },
      }),
      ['files'] => _json({
        'files': [
          for (final MapEntry(key: id, value: name)
              in account.files.entries) ...[
            {'id': id, 'name': name},
          ],
        ],
      }),
      ['files', final id] when account.files.containsKey(id) =>
        request.url.queryParameters['alt'] == 'media'
            ? http.Response.bytes(
                [0x03, 0xD9, 0xA2, 0x9A, 0x67, 0xFB, 0x4B, 0xB5],
                206,
              )
            : _json({'id': id, 'name': account.files[id], 'size': '1000'}),
      _ => http.Response('', 404),
    };
  }

  static http.Response _json(Object body, {int status = 200}) => http.Response(
    json.encode(body),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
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
          OAuthBrowserResult,
          OAuthBrowserPromptData
        >) {
      pages.add(Uri.parse(prompt.data.openUri));
      prompt.result(
        OAuthBrowserResult(OAuthAnswer('code-$choice', files: [?chosenFile])),
      );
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
