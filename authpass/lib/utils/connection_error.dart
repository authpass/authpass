import 'dart:async';
import 'dart:io';

import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/utils/platform.dart';
import 'package:googleapis/drive/v3.dart' show DetailedApiRequestError;
import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';
import 'package:openapi_base/openapi_base.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// For what has its own way to tell that there is no connection, like Google
/// Play services.
class NoConnectionException implements Exception {
  const NoConnectionException();

  @NonNls
  @override
  String toString() => 'NoConnectionException';
}

/// Whether [error] means that no server answered. Whatever a server did answer
/// is another error, and so is a certificate which isn't valid.
@NonNls
bool isConnectionError(Object error, {@visibleForTesting bool? isWeb}) =>
    switch (error) {
      NoConnectionException() || TimeoutException() => true,
      // Also what the http package throws if there is no connection at all.
      SocketException() => true,
      // The connection was lost. With a bad certificate there is an [OSError].
      HandshakeException(osError: null) => true,
      http.RequestAbortedException() => false,
      // A browser never tells why a request failed. Everywhere else, a lost
      // connection only has the text of the operating system.
      http.ClientException(:final message) =>
        (isWeb ?? AuthPassPlatform.isWeb) ||
            !_otherErrors.any(message.startsWith),
      _ => false,
    };

/// Whether [error] means that a storage answered, but has a problem itself. The
/// user can only wait then.
bool isServerTrouble(Object error) => switch (error) {
  StorageServerException() => true,
  UnexpectedResponseException(:final status) ||
  OAuthTokenException(:final int status) ||
  DetailedApiRequestError(:final int status) => isServerErrorStatus(status),
  _ => false,
};

bool isServerErrorStatus(int status) => status >= 500 && status < 600;

/// How the messages start which `dart:io` and the http package have for
/// everything but the connection.
@NonNls
const _otherErrors = [
  'Redirect ',
  'Server response has no Location ',
  'Invalid ',
  'Unexpected ',
  'Failed to parse ',
  'Content size ',
  'No content ',
  'HTTP request failed. Client is already closed',
  'Request to ',
];

extension ReachCloudStorage on CloudStorageProvider {
  /// Runs a [request] to this storage. Throws [StorageUnreachableException] if
  /// there is no connection, whatever the storage has for that.
  Future<T> reach<T>(Future<T> Function() request) async {
    try {
      return await request();
    } catch (e, stackTrace) {
      if (!isConnectionError(e)) {
        rethrow;
      }
      Error.throwWithStackTrace(
        StorageUnreachableException(displayName, e, nameOnScreen: nameOnScreen),
        stackTrace,
      );
    }
  }
}
