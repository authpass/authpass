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
      const PathAccessException(
        '/Users/sample',
        OSError('Permission denied', 13),
        "Cannot rename file to '/My Documents/Bob's Secret Vault.kdbx.tmp'",
      ): 'Cannot rename file to <private> (Permission denied, errno 13)',
      const SocketException(
        "Failed host lookup: 'secret.example.com'",
        osError: OSError('No address', 8),
      ): 'Failed host lookup: <private> (No address, errno 8)',
      const FormatException('Unexpected character', 'secret input', 3):
          'Unexpected character',
      PlatformException(
        code: 'failed',
        message:
            'Error Domain=NSCocoaErrorDomain Code=260 '
            '„Secret Vault.kdbx“ UserInfo={NSFilePath=/Mobile Documents/Secret}',
        details: 'secret details',
      ): 'failed Error Domain=NSCocoaErrorDomain Code=260 <private>',
      StorageException.unknown('Error 500', errorBody: 'secret body'):
          'unknown Error 500',
      LoadFileException(
        'Error while loading from cloud storage. '
        '[My Secret Vault](/Secret folder/My Secret Vault.kdbx) ',
      ): 'LoadFileException: <private>',
      ArgumentError.value(r'a "secret" value', 'name'): '(name): <private>',
      Exception(
        'Failed FormatException: Invalid port (at character 25)\nsecret',
      ): 'Exception: Failed FormatException: Invalid port',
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

  test('names, files and servers are left out of any text', () {
    for (final secret in [
      '[Secret (old)](/Secrets (2024)/Secret (old).kdbx)',
      'My Secret [old].kdbx',
      'My Secret Vault.KDBX: open failed',
      'The secret file.keyx',
      '„Secret Vault“',
      '« Secret Vault »',
      '‚Secret Vault‘',
      '「Secret Vault」',
      'TextEditingValue(text: ┤my secret├)',
      "'Secret Vault",
      '"unterminated secret',
      r'C:\Users\Secret Name\AppData\Local\AuthPass\authpass.exe',
      'C:/Users/secret/Bank Vaults/key',
      r'\\secret-nas\finance vaults\key',
      '/storage/emulated/0/My Secret Docs/key',
      '~/Secret Documents/key',
      './secret folder/key',
      'file:/Users/secret/key',
      'https://secret.example.com/my secret path',
      'host: secret.example.com, port: 8443',
      'address = secret.example.com, port = 443',
      'uri=secret.example.com',
      'KdbxEntry{uuid=sample,name=My Secret Bank}',
      'secret@example.com',
    ]) {
      final text = _format('Failed for $secret\nNext line');

      expect(text.toLowerCase(), isNot(contains('secret')), reason: secret);
      expect(text, contains('<private>'), reason: secret);
      expect(text, endsWith('\nNext line'), reason: secret);
    }
  });

  test('messages of packages that log names are left out', () {
    final text = const PrivateLogFormatter().format(
      LogRecord(
        Level.WARNING,
        'All Groups: sample: My Secret Group',
        'kdbx_file',
        const FormatException('Invalid group'),
      ),
    );

    expect(text, contains('WARNING kdbx_file - <private>'));
    expect(text, contains('Invalid group'));
    expect(text, isNot(contains('Secret')));
  });

  test('of an error with a key file only the type is written', () {
    final text = const PrivateLogFormatter().format(
      LogRecord(
        Level.WARNING,
        'Unable to parse key file.',
        'keyfile',
        ArgumentError('secret'),
        StackTrace.fromString('#0 where_it_failed'),
      ),
    );

    expect(text, contains('Unable to parse key file.\n### ArgumentError'));
    expect(text, contains('#0 where_it_failed'));
    expect(text, isNot(contains('secret')));
  });

  test('long texts are fast', () {
    final stopwatch = Stopwatch()..start();
    for (final part in ['a', '[', "'", '/', '.', 'a.', 'a@', r'\', '~']) {
      _format(part * 100000);
    }
    expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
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

  test('ordinary messages stay as they are', () {
    for (final message in [
      'load:1/2 took 12:30, 50% in package:authpass/main.dart',
      "Can't open 2 / 3 files, KDBX 4.1 isn't supported.",
      'Error while loading from FileSourceLocal:internal{uuid: sample}',
      'DeviceInfo: {model: SM-A546B, version: {sdkInt: 36, release: 16}}',
      'Error during call to webdav endpoint. PUT 500 Internal Server Error',
    ]) {
      expect(_format(message), endsWith('WARNING test - $message'));
    }
  });

  test('a type error is written completely', () {
    Object? error;
    try {
      (1 as dynamic) as String;
    } on TypeError catch (e) {
      error = e;
    }

    expect(_format('Failed.', error), contains("'int' is not a subtype of"));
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
      for (final name in [
        'app.log.txt',
        'app.log.txt.1',
        'app.log.txt.2',
        'app.log.txt.3',
      ]) {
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
