import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/export/csv_export.dart';
import 'package:authpass/import/csv_table.dart';
import 'package:authpass/import/import_into_vault.dart';
import 'package:authpass/import/password_export.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../util/fast_argon2.dart';
import '../util/passkey_fixture.dart';

void main() {
  final format = KdbxFormat(FastArgon2());
  final notes = KdbxKey('Notes');

  KdbxFile createFile([String name = 'Vault']) => format.create(
    Credentials(ProtectedValue.fromString('synthetic')),
    name,
  );

  KdbxEntry add(
    KdbxFile file, {
    String title = 'Example',
    String password = 'secret',
    KdbxGroup? group,
    Map<String, String> fields = const {},
  }) {
    final parent = group ?? file.body.rootGroup;
    final entry = KdbxEntry.create(file, parent)
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(password));
    for (final MapEntry(:key, :value) in fields.entries) {
      entry.setString(KdbxKey(key), ProtectedValue.fromString(value));
    }
    parent.addEntry(entry);
    return entry;
  }

  CsvTable tableOf(KdbxFile file) => CsvTable.decode(CsvExport.of(file).bytes);

  /// What another vault has after importing the export of [file].
  KdbxFile roundTrip(KdbxFile file) {
    final export = PasswordExport.of(tableOf(file));
    expect(export.source, ExportSource.bitwarden);
    final imported = createFile('Imported');
    importIntoVault(export, imported);
    return imported;
  }

  List<KdbxEntry> entriesOf(KdbxFile file) =>
      const AllEntries().entries([file]).toList();

  Map<String, String?> fieldsOf(KdbxEntry entry) => {
    for (final MapEntry(:key, :value) in entry.stringEntries) ...{
      key.key: value?.getText(),
    },
  };

  test('comes back from the import the way it was', () {
    final expected = [
      for (final login
          in jsonDecode(
                File('test/import/exports/expected.json').readAsStringSync(),
              )
              as List<dynamic>) ...[
        (login as Map<String, dynamic>).cast<String, String>(),
      ],
    ];
    final file = createFile();
    for (final login in expected) {
      add(file, title: login['title']!, password: login['password']!)
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue(login['user']))
        ..setString(KdbxKeyCommon.URL, PlainValue(login['url']))
        ..setString(notes, PlainValue(login['notes']));
    }

    expect(
      [
        for (final entry in entriesOf(roundTrip(file))) ...[
          {
            'title': entry.label,
            'user': entry.getString(KdbxKeyCommon.USER_NAME)?.getText(),
            'password': entry.getString(KdbxKeyCommon.PASSWORD)?.getText(),
            'url': entry.getString(KdbxKeyCommon.URL)?.getText(),
            'notes': entry.getString(notes)?.getText() ?? '',
          },
        ],
      ],
      expected,
    );
  });

  test('never changes a password', () {
    const passwords = [
      '=HYPERLINK("https://example.com")',
      '+1',
      '-1',
      '@SUM(1)',
      "'=1+1",
      '\t=1',
      '000123',
      '1e5',
      ' ',
      ' "quoted" ',
      '"',
      '""',
      r'\"',
      r'\\',
      ',',
      ';',
      'a\nb',
      'a\r\nb\r',
      '\n',
      'a\ufeffb',
      '👩‍👩‍👧 é e\u0301',
      '\u0001',
      '{REF:P@I:0123456789ABCDEF0123456789ABCDEF}',
    ];
    final file = createFile();
    for (final password in passwords) {
      add(file, password: password);
    }
    expect(
      [
        for (final entry in entriesOf(roundTrip(file))) ...[
          entry.getString(KdbxKeyCommon.PASSWORD)?.getText(),
        ],
      ],
      passwords,
    );
  });

  test('has the columns of Bitwarden, and quotes every value', () {
    final file = createFile();
    add(file, password: 'a"b')
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('ann'))
      ..setString(KdbxKeyCommon.URL, PlainValue('https://example.com'))
      ..setFavorite(true);
    final KdbxEntry note = add(file, title: 'Note', password: '')
      ..setString(notes, PlainValue('text'));
    expect(note.isFavorite, isFalse);
    expect(
      utf8.decode(CsvExport.of(file).bytes),
      'folder,favorite,type,name,notes,fields,reprompt,'
      'login_uri,login_username,login_password,login_totp\r\n'
      '"","1","login","Example","","","0",'
      '"https://example.com","ann","a""b",""\r\n'
      '"","","note","Note","text","","0","","","",""\r\n',
    );
  });

  test('keeps folders, but not what was deleted', () {
    final file = createFile();
    final root = file.body.rootGroup;
    final work = file.createGroup(parent: root, name: 'Work');
    final mail = file.createGroup(parent: work, name: 'E-Mail, 日本');
    add(file, title: 'Root');
    add(file, title: 'In work', group: work);
    add(file, title: 'In mail', group: mail);
    file.deleteEntry(add(file, title: 'Deleted'));

    final export = CsvExport.of(file);
    expect(export.count, 3);
    expect(export.leftOut, isEmpty);
    expect(utf8.decode(export.bytes), isNot(contains('Deleted')));
    expect(
      {
        for (final entry in PasswordExport.of(tableOf(file)).entries) ...{
          entry.title: entry.folder,
        },
      },
      {
        'Root': <String>[],
        'In work': ['Work'],
        'In mail': ['Work', 'E-Mail, 日本'],
      },
    );
  });

  group('a one-time code', () {
    for (final (name, fields) in [
      (
        'address',
        {
          'otp':
              'otpauth://totp/Example:ann?secret=GEZDGNBVGY3TQOJQ&issuer=Example'
              '&algorithm=SHA256&digits=8&period=60',
        },
      ),
      (
        'secret with settings',
        {'TOTP Seed': 'GEZD GNBV GY3T QOJQ', 'TOTP Settings': '60;8'},
      ),
      ('short secret', {'TOTP Seed': 'GEZDGNBV'}),
      (
        'KeeOTP value',
        {'otp': 'key=GEZDGNBVGY3TQOJQ&step=60&size=8&otpHashMode=Sha512'},
      ),
    ]) {
      test('stays the same if it is a $name', () {
        final file = createFile();
        final entry = add(file, fields: fields);
        final before = KdbxTotp.read(entry)!;
        final imported = entriesOf(roundTrip(file)).single;
        final after = KdbxTotp.read(imported)!;
        expect(after.secret, before.secret);
        expect(after.algorithm, before.algorithm);
        expect(after.digits, before.digits);
        expect(after.period, before.period);
        expect(
          fieldsOf(imported).keys,
          unorderedEquals(['Title', 'Password', 'otp']),
        );
      });
    }

    test('which AuthPass cannot generate stays a field', () {
      const steam =
          'otpauth://totp/Steam?secret=GEZDGNBVGY3TQOJQ&encoder=steam';
      final file = createFile();
      add(file, fields: {'otp': steam});
      final imported = entriesOf(roundTrip(file)).single;
      expect(KdbxTotp.preferredField(imported.getString), isNull);
      expect(fieldsOf(imported).values, contains(steam));
    });

    test('does not hide a second one', () {
      final file = createFile();
      add(
        file,
        fields: {
          'otp': 'otpauth://totp/Example?secret=GEZDGNBVGY3TQOJQ',
          'TOTP Seed': 'MZXW6YTBOI======',
        },
      );
      expect(
        fieldsOf(entriesOf(roundTrip(file)).single).values,
        containsAll([
          'otpauth://totp/Example?secret=GEZDGNBVGY3TQOJQ',
          'MZXW6YTBOI======',
        ]),
      );
    });
  });

  test('keeps custom fields', () {
    const fields = {
      'PIN': '0042',
      'With colon': 'a: b: c',
      'Ends with:': ' spaces ',
      'Name: with colon': 'value',
      'Key': '-----BEGIN-----\nProc-Type: 4\n\nabc\r\n-----END-----\n',
      'Folder': 'one\ntwo',
      'folder 2': 'three\nfour',
      'Login_Password': 'five\nsix',
      'Collections': 'seven\neight',
      'Quote "x", y': 'nine\nten',
    };
    final file = createFile();
    add(file, title: 'First', password: 'one', fields: fields);
    add(file, title: 'Second', password: 'two', fields: {'key': 'a\nb'});

    final [first, second] = entriesOf(roundTrip(file));
    expect(first.getString(KdbxKeyCommon.PASSWORD)?.getText(), 'one');
    expect(second.getString(KdbxKeyCommon.PASSWORD)?.getText(), 'two');
    final imported = fieldsOf(first)
      ..remove('Title')
      ..remove('Password');
    // Some have another name, but nothing is lost or mixed up.
    expect(imported.values, unorderedEquals(fields.values));
    for (final name in ['PIN', 'With colon', 'Ends with:', 'Key']) {
      expect(imported[name], fields[name]);
    }
    expect(fieldsOf(second)['Key'], 'a\nb');
  });

  test('keeps all addresses', () {
    const addresses = [
      'https://example.com/a?x=1,2&y=3',
      'androidapp://com.example.app',
      'https://example.net',
      'example.org',
    ];
    final file = createFile();
    add(
      file,
      fields: {
        for (final (index, address) in addresses.skip(1).indexed) ...{
          'KP2A_URL_$index': address,
        },
      },
    ).setString(KdbxKeyCommon.URL, PlainValue(addresses.first));
    // This looks like two of them.
    add(file).setString(KdbxKeyCommon.URL, PlainValue('one,two'));
    // The second looks like a part of the first.
    add(
      file,
      fields: {'KP2A_URL': 'example.org'},
    ).setString(KdbxKeyCommon.URL, PlainValue(addresses.first));

    final [first, second, third] = PasswordExport.of(
      tableOf(file),
    ).entries;
    expect(first.addresses, addresses);
    expect(first.fields, isEmpty);
    expect(second.addresses, isEmpty);
    expect(second.fields, [(name: 'KP2A_URL', value: 'one,two')]);
    expect(third.addresses, [addresses.first]);
    expect(third.fields, [(name: 'KP2A_URL', value: 'example.org')]);
  });

  test('keeps tags as a field, and favorites', () {
    final file = createFile();
    add(file)
      ..tags.set('Home;Work')
      ..setFavorite(true);
    final entry = PasswordExport.of(tableOf(file)).entries.single;
    expect(entry.tags, ['Favorite']);
    expect(entry.fields, [(name: 'Tags', value: 'Home, Work')]);
  });

  test('leaves out passkeys, attachments and earlier versions', () {
    final file = createFile();
    final entry = add(file, title: 'Example', password: 'before');
    KdbxPasskey.write(entry, generatePasskey());
    entry
      ..createBinary(
        isProtected: false,
        name: 'attached.txt',
        bytes: Uint8List.fromList(utf8.encode('attached text')),
      )
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('after'));
    final text = utf8.decode(CsvExport.of(file).bytes);
    expect(text, contains('after'));
    for (final other in ['PASSKEY', 'PRIVATE KEY', 'attached', 'before']) {
      expect(text, isNot(contains(other)));
    }
  });

  test('names the entries which cannot be in the file', () {
    final file = createFile();
    add(file, title: 'Good');
    add(file, title: 'Zero', password: 'a\u0000b');
    add(file, title: 'Damaged').setString(
      KdbxKey('field'),
      ProtectedValue.fromBinary(Uint8List.fromList([0xFF, 0xFE, 0x41])),
    );
    add(file, password: 'a\u0000b').setString(
      KdbxKeyCommon.TITLE,
      ProtectedValue.fromString('Protected title'),
    );
    final export = CsvExport.of(file);
    expect(export.count, 1);
    expect(export.leftOut, ['Zero', 'Damaged', 'Protected title']);
    expect(PasswordExport.of(tableOf(file)).entries.single.title, 'Good');
  });

  test('an empty vault has only the names of the columns', () {
    final export = CsvExport.of(createFile());
    expect(export.count, 0);
    expect(export.leftOut, isEmpty);
    expect(
      const LineSplitter().convert(utf8.decode(export.bytes)),
      hasLength(1),
    );
  });
}
