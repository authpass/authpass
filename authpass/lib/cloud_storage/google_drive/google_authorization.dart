import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:flutter/services.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Access the user gave AuthPass. [files] are the IDs of what they chose.
typedef GoogleAccess = ({String token, List<String> files});

/// Asks Google Play services for access to Google Drive, see
/// `GoogleAuthorization.kt`. They know the user's accounts and keep the access,
/// so AuthPass never has anything but tokens which last for an hour.
class GoogleAuthorization {
  const GoogleAuthorization();

  @NonNls
  static const _channel = MethodChannel('app.authpass/google_authorization');

  @NonNls
  static const _ERROR_ACCESS_REQUIRED = 'access_required';

  @NonNls
  static const _ERROR_UNAVAILABLE = 'unavailable';

  @NonNls
  static const _ERROR_OFFLINE = 'offline';

  /// Lets the user choose an account and files. Google only offers [file], if
  /// that is set. Returns null if the user cancelled.
  @NonNls
  Future<GoogleAccess?> choose({String? file}) =>
      _ask('choose', <String, String?>{'file': file});

  /// Like [choose], without files.
  @NonNls
  Future<GoogleAccess?> signIn() => _ask('signIn');

  @NonNls
  Future<GoogleAccess?> _ask(
    String method, [
    Map<String, String?>? arguments,
  ]) async {
    final answer = await _guard(
      () => _channel.invokeMapMethod<String, String?>(method, arguments),
    );
    final token = answer?['token'];
    if (token == null) {
      return null;
    }
    return (
      token: token,
      files: [
        ...?answer?['files']
            ?.split(',')
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty),
      ],
    );
  }

  /// A token for what the user allowed before. Never shows anything. Throws
  /// [StorageSignInRequiredException] if that is no longer enough, but also
  /// without a connection once the last token expired.
  @NonNls
  Future<String> token(String? account) async {
    final token = await _guard<String?>(
      () => _channel.invokeMethod<String>('token', <String, String?>{
        'account': account,
      }),
    );
    if (token == null) {
      throw LoadFileException('Google Play services sent no token.');
    }
    return token;
  }

  /// Forgets a [token] which Google refused.
  @NonNls
  Future<void> clearToken(String token) => _guard(
    () => _channel.invokeMethod<void>('clearToken', <String, String?>{
      'token': token,
    }),
  );

  @NonNls
  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PlatformException catch (e) {
      if (e.code == _ERROR_ACCESS_REQUIRED) {
        throw StorageSignInRequiredException(
          'Please sign in to Google Drive again.',
        );
      }
      if (e.code == _ERROR_OFFLINE) {
        throw const NoConnectionException();
      }
      if (e.code == _ERROR_UNAVAILABLE) {
        throw LoadFileException(
          'Google Drive needs Google Play services. They are missing, turned '
          'off or too old on this device.',
        );
      }
      throw LoadFileException(
        'Unable to get access to Google Drive (${e.message}).',
      );
    } on MissingPluginException {
      throw LoadFileException('Google Drive is not available here.');
    }
  }
}
