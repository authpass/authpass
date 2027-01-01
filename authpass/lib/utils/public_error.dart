import 'dart:io';

import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/utils/private_log_file.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:googleapis/drive/v3.dart' show DetailedApiRequestError;
import 'package:http/http.dart' as http;
import 'package:logging_appenders/logging_appenders.dart';
import 'package:openapi_base/openapi_base.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// What everybody can know about [error], for a post in the forum.
///
/// The name of a vault can look like any other word, so nothing can find all of
/// them in a text. So only errors whose text is known are described by it, and
/// all others only by their type. Never pass the text of a dialog.
@NonNls
String describeForEverybody(Object error) {
  final text = switch (error) {
    // It quotes only types, but on the web also the value.
    TypeError() => _firstLineOf('$error'),
    StorageException(:final type, :final details) =>
      '${type.name} ${_firstLineOf(details)}',
    ExceptionWithMessage(:final message) ||
    http.ClientException(:final message) ||
    HttpException(:final message) ||
    // Without the input, which has its own field.
    FormatException(:final message) => _firstLineOf(message),
    FileSystemException(:final message, :final osError) ||
    SocketException(:final message, :final osError) ||
    TlsException(:final message, :final osError) => [
      _firstLineOf(message),
      if (osError != null) ...[
        // What is wrong with a certificate comes after a line break.
        withoutPrivateNames(osError.message.trim()),
        'errno ${osError.errorCode}',
      ],
    ].join(', '),
    PlatformException(:final code) => withoutPrivateNames(code),
    UnexpectedResponseException(:final status) ||
    DetailedApiRequestError(:final int status) => 'status $status',
    _ => null,
  };
  final cause = error is Exception ? error.getCausedByException() : null;
  return [
    '${error.runtimeType}${text == null ? '' : ': $text'}',
    if (cause != null) ...[
      'caused by ${describeForEverybody(cause.error)}',
    ],
  ].join('\n');
}

/// Further lines can quote what could not be read.
String _firstLineOf(String message) {
  final text = message.trim();
  final end = text.indexOf('\n'); // NON-NLS
  // After a proxy refused, the rest is what it answered.
  final line = (end < 0 ? text : text.substring(0, end)).replaceFirst(
    RegExp(r'(?<=^Proxy failed to establish tunnel \(\d+) .*'), // NON-NLS
    ')', // NON-NLS
  );
  return withoutPrivateNames(line);
}
