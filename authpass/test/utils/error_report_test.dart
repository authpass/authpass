import 'dart:io';

import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' show DetailedApiRequestError;
import 'package:http/http.dart' as http;
import 'package:logging_appenders/logging_appenders.dart';

import '../util/test_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  final address = Uri.parse('https://secret.example/dav/');

  Map<String, String> reportOf(String? title, Object? error) => Uri.parse(
    DialogUtils.errorReportUrl(
      TestEnv(EnvSecrets.nullSecrets),
      loc,
      title: title,
      error: error,
      system: 'OS: synthetic',
    ),
  ).queryParameters;

  for (final (error, useful) in <(Object, String)>[
    (
      http.ClientException('Redirect loop detected', address),
      'ClientException: Redirect loop detected',
    ),
    (
      FormatException('Invalid port', '$address', 8),
      'FormatException: Invalid port',
    ),
    (
      ArgumentError('No host specified in URI https://secret@/dav'),
      'ArgumentError',
    ),
    (
      StorageException.unknown('Error during request. (409)'),
      'StorageUnknownException: unknown Error during request. (409)',
    ),
    (
      LoadFileException('Error while loading. [Secret](/Secret)').causedBy(
        LoadFileNotFoundException('File was not found on webdav server.'),
        StackTrace.empty,
      ),
      'caused by LoadFileNotFoundException: File was not found on webdav',
    ),
    (
      const FileSystemException(
        'Cannot open file',
        '/home/me/Secret',
        OSError('Permission denied', 13),
      ),
      'Cannot open file, Permission denied, errno 13',
    ),
    (
      const HandshakeException(
        'Handshake error in client',
        OSError('CERTIFICATE_VERIFY_FAILED: self signed certificate', 1),
      ),
      'CERTIFICATE_VERIFY_FAILED: self signed certificate',
    ),
    (
      PlatformException(
        code: 'not_found',
        message: 'Unable to open Secret Payroll',
        details: 'Secret',
      ),
      'PlatformException: not_found',
    ),
    (
      HttpException(
        'Proxy failed to establish tunnel (407 Secret Company)',
        uri: address,
      ),
      'Proxy failed to establish tunnel (407)',
    ),
    (
      LoadFileException('Error while loading.\nSecret Payroll'),
      'LoadFileException: Error while loading.',
    ),
    (
      DetailedApiRequestError(403, 'No access to Secret Payroll'),
      'DetailedApiRequestError: status 403',
    ),
    // Nobody knows what is in these.
    (StateError('Secret Payroll is gone'), 'StateError'),
    (Exception('Unable to open Secret Payroll'), 'Exception'),
    (StoredFileUnreadableException('Secret Payroll', 1), 'int'),
  ]) {
    test('a public report about ${error.runtimeType} names no vault', () {
      for (final title in ['Error', null]) {
        final report = reportOf(title, error);
        expect(report.values.join().toLowerCase(), isNot(contains('secret')));
        expect(report['body'], contains(useful));
        expect(report['body'], contains(loc.forumReportQuestion));
        expect(report['body'], endsWith('\nOS: synthetic'));
        expect(report['title'], 'Error Dialog: ${title ?? error.runtimeType}');
      }
    });
  }

  test('a report works without an error', () {
    final report = reportOf(loc.otpUnsupportedMigrationTitle, null);
    expect(report['title'], contains(loc.otpUnsupportedMigrationTitle));
    expect(report['body'], contains('error: none\n'));
  });
}
