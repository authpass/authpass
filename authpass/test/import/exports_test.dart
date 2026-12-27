import 'dart:convert';
import 'dart:io';

import 'package:authpass/import/csv_table.dart';
import 'package:authpass/import/password_export.dart';
import 'package:flutter_test/flutter_test.dart';

/// The files were written by the apps themselves, from the made-up logins in
/// `expected.json`. See docs/import.md.
void main() {
  const directory = 'test/import/exports';
  final expected = [
    for (final login
        in jsonDecode(File('$directory/expected.json').readAsStringSync())
            as List<dynamic>) ...[
      (login as Map<String, dynamic>).cast<String, String>(),
    ],
  ];

  PasswordExport read(String name) => PasswordExport.of(
    CsvTable.decode(File('$directory/$name').readAsBytesSync()),
  );

  for (final (name, source) in [
    ('keepassxc.csv', ExportSource.keePassXc),
    ('keepass.csv', ExportSource.other),
  ]) {
    test(name, () {
      final export = read(name);
      expect(export.source, source);
      expect(export.unreadableCodes, 0);
      expect(
        [
          for (final entry in export.entries) ...[
            {
              'title': entry.title,
              'user': entry.username,
              'password': entry.password,
              'url': entry.addresses.single,
              'notes': entry.notes.replaceAll('\r\n', '\n'),
            },
          ],
        ],
        unorderedEquals(expected),
      );
    });
  }

  test('keepassxc.csv has folders and one-time codes', () {
    final entries = {
      for (final entry in read('keepassxc.csv').entries) ...{
        entry.title: entry,
      },
    };
    expect(entries['Leading zeros']!.folder, isEmpty);
    expect(entries['Separators']!.folder, ['Work']);
    expect(entries['Ends with backslash']!.folder, ['Work', 'Mail']);
    expect(
      entries['Spaces around']!.oneTimeCode,
      allOf(contains('digits=8'), contains('algorithm=SHA256')),
    );
  });

  test('firefox.csv', () {
    final export = read('firefox.csv');
    expect(export.source, ExportSource.firefox);
    // It has no titles and no notes.
    expect(
      [
        for (final entry in export.entries) ...[
          (entry.addresses.single, entry.username, entry.password),
        ],
      ],
      unorderedEquals([
        for (final login in expected) ...[
          (Uri.parse(login['url']!).origin, login['user'], login['password']),
        ],
        ('https://router.example.com', 'admin', 'realm-password'),
      ]),
    );
    expect(export.entries.last.fields, [(name: 'httpRealm', value: 'Router')]);
  });
}
