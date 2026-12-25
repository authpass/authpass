import 'dart:io';

import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/utils/constants.dart';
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

/// Leaves out what could name a file, a server or something in a database.
///
/// Messages of AuthPass should not contain it in the first place. This is for
/// errors and packages, whose texts AuthPass doesn't control. Nobody can tell
/// where a name with spaces ends, so the rest of its line is left out too.
@visibleForTesting
class PrivateLogFormatter extends LogRecordFormatter {
  const PrivateLogFormatter();

  /// Packages that log names without anything that marks them: groups and
  /// entries, the text of a progress indicator, and the whole app data.
  @NonNls
  static const _loggersWithNames = {
    'kdbx_file',
    'kdbx.format',
    'kdbx_dao',
    'kdbx_xml',
    'future_task_state_mixin',
    'simple_json_persistence',
  };

  /// Its errors can quote the key file, so only their type is written.
  @NonNls
  static const _keyFileLogger = 'keyfile';

  @NonNls
  static const _leftOut = '<private>';

  @NonNls
  @override
  StringBuffer formatToStringBuffer(LogRecord rec, StringBuffer sb) {
    sb.write('${rec.time} ${rec.level.name} ${rec.loggerName} - ');
    sb.write(
      _loggersWithNames.contains(rec.loggerName)
          ? _leftOut
          : _redact(rec.message),
    );
    if (rec.loggerName == _keyFileLogger) {
      sb.write('\n### ${rec.error.runtimeType}\n${rec.stackTrace}');
    } else {
      _writeError(sb, rec.error, rec.stackTrace);
    }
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
    // It quotes only types.
    TypeError() => error.toString(),
    FileSystemException(:final message, :final osError) =>
      '${_redact(message)} ${_describeOsError(osError)}',
    SocketException(:final message, :final osError) =>
      '${_redact(message)} ${_describeOsError(osError)}',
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

  static String _redact(String text) {
    final input = text.indexOf(_quotedInput);
    return (input < 0 ? text : text.substring(0, input))
        .split(CharConstants.newLine)
        .map(_redactLine)
        .join(CharConstants.newLine);
  }

  static String _redactLine(String line) {
    final start = line.indexOf(_privateStart);
    final before = start < 0 ? line : line.substring(0, start);
    if (before.contains(_privateName) ||
        // A bracket can also be in the middle of the name.
        (line.startsWith(nonNls('['), before.length) &&
            line.contains(_privateName))) {
      return _leftOut;
    }
    return start < 0 ? line : before + _leftOut;
  }

  /// A [FormatException] in another text. The input follows on its own lines.
  @NonNls
  static final _quotedInput = RegExp(r'\(at (?:character|line) \d');

  /// Part of a file name or an email address. Any words before it can belong
  /// to it.
  @NonNls
  static final _privateName = RegExp(
    r'\.(?:kdbx?|keyx?)\b|\w@\w',
    caseSensitive: false,
  );

  // Nothing here repeats without a limit, so that long texts stay fast.
  @NonNls
  static final _privateStart = RegExp(
    [
      // Quotes in several languages, the content of a text field in errors of
      // Flutter, and FileSource.toStringDisplay().
      r'["“”„‚«»‹›「『┤\[]',
      // Not the apostrophe in a word.
      r"(?<!\w)['‘]",
      // A path, or an address after its scheme. Not `1/2` or `package:a/b`.
      r'(?<![\w/\\])(?:~|\.{1,2})?[/\\]{1,3}[^\s/\\]',
      // How exceptions and toString() introduce them.
      r'\b(?:host|hostname|address|uri|url|path) ?[:=]',
      r'\bname=',
    ].join('|'),
    caseSensitive: false,
  );
}
