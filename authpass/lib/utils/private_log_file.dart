import 'dart:io';

import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Writes the log file, which is not encrypted and which support emails
/// attach. It must not tell what somebody keeps in AuthPass or where.
///
/// Packages mention files and addresses in their detailed messages, so only
/// [Level.INFO] and above is written. The console still shows everything.
class PrivateLogFileAppender extends RotatingFileAppender {
  PrivateLogFileAppender._({required super.baseFilePath})
    : super(
        formatter: const PrivateLogFormatter(),
        rotateAtSizeBytes: 10 * 1024 * 1024,
      );

  /// Creates [directory] if necessary, and removes what older versions wrote
  /// there without leaving out names.
  static Future<PrivateLogFileAppender> open(Directory directory) async {
    await directory.create(recursive: true);
    for (final name in _oldFileNames) {
      final old = File(path.join(directory.path, name));
      try {
        if (old.existsSync()) {
          await old.delete();
        }
      } on FileSystemException {
        // Another window can still have it open. The next start tries again.
      }
    }
    return PrivateLogFileAppender._(
      baseFilePath: path.join(directory.path, _fileName),
    );
  }

  @NonNls
  static const _fileName = 'authpass.log.txt';
  @NonNls
  static const _oldFileNames = [
    'app.log.txt',
    'app.log.txt.1',
    'app.log.txt.2',
    'app.log.txt.3',
  ];

  @override
  void handle(LogRecord record) {
    if (record.level >= Level.INFO) {
      super.handle(record);
    }
  }
}

/// Leaves out file names, addresses and quoted text, for example server
/// responses. Messages should not contain them in the first place. This is for
/// errors and packages, whose texts AuthPass doesn't control.
@visibleForTesting
class PrivateLogFormatter extends LogRecordFormatter {
  const PrivateLogFormatter();

  @NonNls
  @override
  StringBuffer formatToStringBuffer(LogRecord rec, StringBuffer sb) {
    sb.write('${rec.time} ${rec.level.name} ${rec.loggerName} - ');
    sb.write(_redact(rec.message));
    _writeError(sb, rec.error, rec.stackTrace);
    return sb;
  }

  @NonNls
  static void _writeError(StringBuffer sb, Object? error, StackTrace? stack) {
    if (error != null) {
      sb.write('\n### ${error.runtimeType}: ${_describe(error)}');
    }
    final trace = stack ?? (error is Error ? error.stackTrace : null);
    if (trace != null) {
      sb.write('\n$trace');
    }
    final cause = error is Exception ? error.getCausedByException() : null;
    if (cause != null) {
      sb.write('\n### Caused by:');
      _writeError(sb, cause.error, cause.stack);
    }
  }

  @NonNls
  static String _describe(Object error) => switch (error) {
    // Its text names the file.
    FileSystemException(:final message, :final osError) =>
      '${_redact(message)} ${_describeOsError(osError)}',
    // Its text names the server.
    SocketException(:final osError) => _describeOsError(osError),
    // Its text quotes the input.
    FormatException(:final message) => _redact(message),
    // The details can be anything the platform has.
    PlatformException(:final code, :final message) =>
      '$code ${_redact(message ?? '')}',
    // The body is what the server sent.
    StorageException(:final type, :final details) =>
      '${type.name} ${_redact(details)}',
    _ => _redact(error.toString()),
  };

  @NonNls
  static String _describeOsError(OSError? error) =>
      error == null ? '' : '(${error.message}, errno ${error.errorCode})';

  static String _redact(String text) =>
      text.replaceAll(_private, nonNls('<private>'));

  @NonNls
  static final _private = RegExp(
    [
      // An address of a website, a server or a file.
      r'\b[a-zA-Z][a-zA-Z0-9+.-]*://\S+',
      // FileSource.toStringDisplay()
      r'\[[^\]\n]*\]\([^)\n]*\)',
      r'"(?:\\.|[^"\\\n])*"',
      '“[^”\n]*”',
      // Network and file errors that are part of another message.
      r"\b(?:Failed host lookup: |path = )'[^'\n]*'",
      r'\baddress = [^\s,]+',
      // A path, up to the first space.
      r'(?<![\w:.])(?:/[^/\s]+){2,}',
      r'\b[a-zA-Z]:\\\S+',
      r'[^\s/\\]+\.kdbx?\b',
    ].join('|'),
  );
}
