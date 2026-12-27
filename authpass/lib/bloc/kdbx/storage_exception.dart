import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

enum StorageExceptionType {
  conflict,
  unknown,
  authentication,
}

abstract class StorageException implements Exception {
  StorageException._(this.type, this.details, {this.errorBody});
  factory StorageException.conflict(String details, {String? errorBody}) =
      StorageConflictException;
  factory StorageException.unknown(String details, {String? errorBody}) =
      StorageUnknownException;
  factory StorageException.authentication(String details) =
      AuthenticationException;

  final StorageExceptionType type;
  final String details;
  final String? errorBody;

  @NonNls
  @override
  String toString() {
    return 'StorageException{type: $type, details: $details, errorBody: $errorBody}';
  }
}

class StorageConflictException extends StorageException {
  StorageConflictException(String details, {String? errorBody})
    : super._(StorageExceptionType.conflict, details, errorBody: errorBody);
}

class AuthenticationException extends StorageException {
  AuthenticationException(String details)
    : super._(StorageExceptionType.authentication, details);
}

/// AuthPass Cloud did not accept the request, because nobody is signed in, or
/// because the sign in is no longer valid.
class CloudSignInRequiredException extends AuthenticationException {
  CloudSignInRequiredException()
    : super('Not signed in to AuthPass Cloud.'); // NON-NLS

  @NonNls
  @override
  String toString() => details;
}

class StorageUnknownException extends StorageException {
  StorageUnknownException(String details, {String? errorBody})
    : super._(StorageExceptionType.unknown, details, errorBody: errorBody);
}

/// A save found another version of the file which cannot be opened, for example
/// because its master password was changed elsewhere. Nothing was overwritten.
class StoredFileUnreadableException extends StorageException {
  /// Only the type of [cause] is kept, as its text could quote the file.
  StoredFileUnreadableException(this.fileName, Object cause)
    : super._(
        StorageExceptionType.unknown,
        'Cannot read the stored file: ${cause.runtimeType}', // NON-NLS
      );

  final String fileName;
}

/// There is no connection to the storage. Nobody knows whether a write whose
/// response is missing was stored.
class StorageUnreachableException extends StorageException {
  /// Only the type of [cause] is kept, as its text has the address.
  StorageUnreachableException(this.storageName, Object cause)
    : super._(
        StorageExceptionType.unknown,
        'No connection to $storageName: ${cause.runtimeType}', // NON-NLS
      );

  final String storageName;
}
