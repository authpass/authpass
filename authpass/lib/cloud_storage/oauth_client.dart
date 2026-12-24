import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The token endpoint returned a response which could not be used.
class OAuthTokenException extends ExceptionWithMessage {
  OAuthTokenException(super.message);

  @NonNls
  @override
  String toString() => 'OAuthTokenException{message: $message}';
}

/// OAuth client which keeps token endpoint responses out of its exceptions.
///
/// `package:oauth2` appends the complete response body to the
/// [FormatException] for an invalid response, and that body can contain valid
/// tokens. Use [OAuthClient.login] instead of
/// [oauth2.AuthorizationCodeGrant.handleAuthorizationCode] for the same reason.
class OAuthClient extends oauth2.Client {
  OAuthClient(
    super.credentials, {
    super.identifier,
    super.secret,
    super.onCredentialsRefreshed,
  });

  /// Exchanges [code] for credentials and closes [grant].
  static Future<oauth2.Credentials> login(
    oauth2.AuthorizationCodeGrant grant,
    String code,
  ) async {
    try {
      final client = await _hideResponse(
        () => grant.handleAuthorizationCode(code),
      );
      return client.credentials;
    } finally {
      grant.close();
    }
  }

  /// Also called by [send] when the credentials have expired.
  @override
  Future<oauth2.Client> refreshCredentials([List<String>? newScopes]) =>
      _hideResponse(() => super.refreshCredentials(newScopes));

  static Future<T> _hideResponse<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on FormatException catch (e, stackTrace) {
      // Neither rethrow `e` nor attach it as a cause, both would be logged.
      Error.throwWithStackTrace(
        OAuthTokenException(
          'Invalid response from the login server${_status(e.message)}.',
        ),
        stackTrace,
      );
    }
  }

  /// Matches only the text in front of the response body.
  @NonNls
  static final _statusPattern = RegExp(
    r'^Invalid OAuth response for "[^"]*": '
    r'OAuth request for "[^"]*" failed with status (\d{3})\b',
  );

  @NonNls
  static String _status(String message) {
    final status = _statusPattern.firstMatch(message)?.group(1);
    return status == null ? '' : ' (status $status)';
  }
}
