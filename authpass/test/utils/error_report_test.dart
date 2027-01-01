import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../util/test_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  final address = Uri.parse('https://secret.example/dav/');

  Map<String, String> reportOf(String? title, String? content) => Uri.parse(
    DialogUtils.errorReportUrl(
      TestEnv(EnvSecrets.nullSecrets),
      loc,
      title: title,
      content: content,
      system: 'OS: synthetic',
    ),
  ).queryParameters;

  // The dialogs which can have an error of a storage, as they write it.
  for (final (description, content, useful) in [
    (
      'signing in',
      loc.cloudStorageAuthErrorMessage(
        'WebDAV',
        http.ClientException('Redirect loop detected', address),
      ),
      'authenticate to WebDAV: ClientException: Redirect loop detected',
    ),
    (
      'an address with a typo',
      loc.cloudStorageAuthErrorMessage(
        'WebDAV',
        FormatException('Invalid port', '$address', 8),
      ),
      'Invalid port',
    ),
    (
      'an address without a host',
      loc.cloudStorageAuthErrorMessage(
        'WebDAV',
        ArgumentError('No host specified in URI https://secret@/dav'),
      ),
      'No host specified',
    ),
    (
      'opening a vault',
      loc.errorLoadFileFromSourceBody(
        '/Secret folder/My secret.kdbx',
        LoadFileNotFoundException('File was not found on webdav server.'),
      ),
      'File was not found on webdav server.',
    ),
    (
      'saving a vault',
      loc.errorWhileSavingBody(
        http.ClientException('Invalid response', address),
      ),
      'Invalid response',
    ),
  ]) {
    test('a public report about $description names nothing private', () {
      final report = reportOf('Error', content);
      expect(report.values.join().toLowerCase(), isNot(contains('secret')));
      expect(report['body'], contains(useful));
      expect(report['body'], contains(loc.forumReportQuestion));
      expect(report['body'], endsWith('\nOS: synthetic'));
      expect(report['title'], 'Error Dialog: Error');
    });
  }

  test('without a title, the post is not named after the server', () {
    final title = reportOf(null, loc.unexpectedError('at $address'))['title'];
    expect(title, startsWith('Error Dialog: Unexpected Error'));
    expect(title, isNot(contains('secret')));
  });
}
