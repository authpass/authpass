import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

enum StorageExceptionType {
  conflict,
  unknown,
  authentication,
}

abstract class StorageException implements Exception {
  StorageException._(this.type, this.details);
  factory StorageException.conflict(String details) = StorageConflictException;
  factory StorageException.unknown(String details) = StorageUnknownException;
  factory StorageException.authentication(String details) =
      AuthenticationException;

  final StorageExceptionType type;

  /// Without addresses, names of files, and what the server sent. An error
  /// dialog shows this, and offers to post it in the forum.
  final String details;

  @NonNls
  @override
  String toString() {
    return 'StorageException{type: $type, details: $details}';
  }
}

class StorageConflictException extends StorageException {
  StorageConflictException(String details)
    : super._(StorageExceptionType.conflict, details);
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
  StorageUnknownException(String details)
    : super._(StorageExceptionType.unknown, details);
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
  StorageUnreachableException(
    this.storageName,
    Object cause, {
    String? nameOnScreen,
  }) : nameOnScreen = nameOnScreen ?? storageName,
       super._(
         StorageExceptionType.unknown,
         'No connection to $storageName: ${cause.runtimeType}', // NON-NLS
       );

  final String storageName;

  /// Says which of several accounts it is. Personal data and only for the
  /// screen, so it must never get into [details].
  final String nameOnScreen;
}
