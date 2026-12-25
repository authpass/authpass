import 'dart:io';

import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/utils/private_log_file.dart';
import 'package:file/local.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:path/path.dart' as path;

String _format(String message, [Object? error, StackTrace? stackTrace]) =>
    const PrivateLogFormatter().format(
      LogRecord(Level.WARNING, message, 'test', error, stackTrace),
    );

void main() {
  group('the text of an error', () {
    // Every one of them names the vault or the server in its own text.
    final errors = <Object, String>{
      const FileSystemException(
        'Cannot open file',
        '/Users/sample/My Secret Vault.kdbx',
        OSError('Permission denied', 13),
      ): 'Cannot open file (Permission denied, errno 13)',
      const SocketException(
        "Failed host lookup: 'secret.example.com'",
        osError: OSError('No address', 8),
      ): '(No address, errno 8)',
      const FormatException('Unexpected character', 'secret input', 3):
          'Unexpected character',
      PlatformException(
        code: 'failed',
        message: 'No access to file:///sample/Secret.kdbx',
        details: 'secret details',
      ): 'failed No access to <private>',
      StorageException.unknown('Error 500', errorBody: 'secret body'):
          'unknown Error 500',
      LoadFileException(
        'Error while loading from cloud storage. '
        '[My Secret Vault](/Secret folder/My Secret Vault.kdbx) ',
      ): 'Error while loading from cloud storage. <private>',
      ArgumentError.value(r'a "secret" value', 'name'): '(name): <private>',
      Exception(
        "Failed host lookup: 'secret.example.com', "
        'address = secret.example.com, port = 443, '
        'uri=https://secret.example.com/dav/',
      ): 'Exception: <private>, <private>, port = 443, uri=<private>',
    };
    for (final MapEntry(key: error, value: expected) in errors.entries) {
      test('of ${error.runtimeType} has no names', () {
        final text = _format('Unable to load.', error);

        expect(text, contains('Unable to load.'));
        expect(text, contains(expected));
        expect(text.toLowerCase(), isNot(contains('secret')));
      });
    }
  });

  test('a cause is written, without names', () {
    final cause = const FileSystemException('Not found', '/a/secret.kdbx');
    final error = LoadFileException('Unable to load.').causedBy(
      cause,
      StackTrace.fromString('#0 where_it_failed'),
    );

    final text = _format('Failed.', error);

    expect(text, contains('Caused by:'));
    expect(text, contains('Not found'));
    expect(text, contains('#0 where_it_failed'));
    expect(text, isNot(contains('secret')));
  });

  test('an ordinary message stays as it is', () {
    const message = 'load:1/2 took 12:30, 50% in package:authpass/main.dart';

    expect(_format(message), endsWith('WARNING test - $message'));
  });

  group('a file source is written without its name and location', () {
    for (final (description, identifier, type) in [
      (
        'from the file picker',
        '{"identifier": "secret", "persistable": "true", '
            '"uri": "content://sample.documents/Secret/My%20Secret.kdbx"}',
        'content:sample.documents',
      ),
      ('with a damaged identifier', '{"identifier": "secret"}', 'unreadable'),
      ('without an identifier', null, 'internal'),
    ]) {
      test(description, () {
        final source = FileSourceLocal(
          const LocalFileSystem().file('/sample/My Secret Vault.kdbx'),
          uuid: 'sample-uuid',
          databaseName: 'My Secret Vault',
          filePickerIdentifier: identifier,
        );

        expect(
          source.toString(),
          'FileSourceLocal:$type{uuid: sample-uuid}',
        );
      });
    }
  });

  group('the file', () {
    late Directory parent;
    late Directory logs;

    setUp(() {
      parent = Directory.systemTemp.createTempSync('private_log_file_test');
      logs = Directory(path.join(parent.path, 'logs'));
    });
    tearDown(() => parent.deleteSync(recursive: true));

    test('contains info and above, but no detailed messages', () async {
      final appender = await PrivateLogFileAppender.open(logs);
      appender
        ..handle(LogRecord(Level.FINE, 'a detailed message', 'test'))
        ..handle(LogRecord(Level.INFO, 'an info message', 'test'))
        ..handle(LogRecord(Level.SEVERE, 'a severe message', 'test'));
      await appender.dispose();

      final text = appender.getAllLogFiles().single.readAsStringSync();
      expect(text, contains('an info message'));
      expect(text, contains('a severe message'));
      expect(text, isNot(contains('a detailed message')));
    });

    test('replaces the files of older versions, but nothing else', () async {
      logs.createSync();
      for (final name in ['app.log.txt', 'app.log.txt.1', 'app.log.txt.2']) {
        File(path.join(logs.path, name)).writeAsStringSync('secret');
      }
      File(path.join(logs.path, 'other.txt')).writeAsStringSync('other');

      final appender = await PrivateLogFileAppender.open(logs);
      await appender.dispose();

      expect(
        logs.listSync().map((it) => path.basename(it.path)),
        everyElement(isIn(['other.txt', 'authpass.log.txt'])),
      );
      expect(File(path.join(logs.path, 'other.txt')).existsSync(), isTrue);
    });
  });
}
