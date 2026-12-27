import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/import/csv_table.dart';
import 'package:authpass/import/import_comparison.dart';
import 'package:authpass/import/import_into_vault.dart';
import 'package:authpass/import/password_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';

const _columns = 'name,url,username,password,note\n';
const _uri = 'otpauth://totp/a?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
const _otherUri = 'otpauth://totp/a?secret=MFRGGZDFMZTWQ2LKMFRGGZDFMZTWQ2LK';

void main() {
  late KdbxFile file;

  setUp(() {
    file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Synthetic',
    );
  });

  PasswordExport export(String rows) =>
      PasswordExport.of(CsvTable.parse('$_columns$rows'));

  PasswordExport single(ExportedEntry entry) => PasswordExport(
    source: ExportSource.values.first,
    entries: [entry],
    unreadableCodes: 0,
  );

  KdbxEntry add(
    String title, {
    String username = 'ann',
    String password = 'old',
    String? url = 'https://a.example',
    Map<String, StringValue> fields = const {},
    KdbxGroup? group,
  }) {
    final parent = group ?? file.body.rootGroup;
    final entry = KdbxEntry.create(file, parent);
    parent.addEntry(entry);
    entry
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue(username))
      ..setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString(password),
      );
    if (url != null) {
      entry.setString(KdbxKeyCommon.URL, PlainValue(url));
    }
    for (final MapEntry(:key, :value) in fields.entries) {
      entry.setString(KdbxKey(key), value);
    }
    return entry;
  }

  List<KdbxEntry> entries() => file.body.rootGroup.getAllEntries();

  String? text(KdbxEntry entry, String key) =>
      entry.getString(KdbxKey(key))?.getText();

  /// Imports everything, and checks that doing it again changes nothing.
  ImportComparison importAll(PasswordExport export) {
    final comparison = ImportComparison.of(export, file)
      ..apply(ImportComparison.of(export, file).items);
    final again = ImportComparison.of(export, file);
    expect(again.items, isEmpty);
    expect(again.unchanged, export.entries.length);
    return comparison;
  }

  test('a comparison changes nothing', () {
    add('Example');
    final xml = file.body.toXml().toXmlString();
    ImportComparison.of(
      export(
        'Example,https://a.example,ann,new,\nSecond,https://b.example,bob,x,\n',
      ),
      file,
    );
    expect(file.body.toXml().toXmlString(), xml);
  });

  test('knows an entry by its website and username', () {
    final entry = add('My own title', url: 'https://www.a.example/start');
    final comparison = ImportComparison.of(
      export('a.example,https://a.example/login,Ann,old,\n'),
      file,
    );
    expect(comparison.items, isEmpty);
    expect(comparison.unchanged, 1);
    expect(entry.label, 'My own title');
  });

  test('another username, website or port is a new entry', () {
    add('Example');
    final comparison = importAll(
      export(
        'Example,https://a.example,bob,old,\n'
        'Example,https://b.example,ann,old,\n'
        'Example,https://a.example:8443,ann,old,\n',
      ),
    );
    expect(comparison.items.map((item) => item.difference.kind), [
      DifferenceKind.added,
      DifferenceKind.added,
      DifferenceKind.added,
    ]);
    expect(entries(), hasLength(4));
  });

  test('another password would replace the one in the vault', () {
    final entry = add('Example');
    final data = export('Example,https://a.example,ann,new,\n');
    final item = ImportComparison.of(data, file).items.single;
    expect(item.replaces, isTrue);
    expect(item.difference.kind, DifferenceKind.changed);
    expect(item.difference.object, same(entry));
    final value = item.difference.values.single;
    expect(value.before, isA<ProtectedValue>());
    expect(value.after, isA<ProtectedValue>());
    expect('$item', isNot(contains('new')));

    importAll(data);
    expect(entries().single, same(entry));
    expect(text(entry, 'Password'), 'new');
  });

  test('details which are missing are only added', () {
    final entry = add(
      'Example',
      fields: {'Notes': PlainValue('mine')},
    );
    entry.tags.set('Work');
    const data = ExportedEntry(
      title: 'Other title',
      username: 'ann',
      password: 'old',
      addresses: [
        'https://a.example/login',
        'https://b.example',
        'androidapp://example.app',
      ],
      notes: 'imported',
      oneTimeCode: _uri,
      tags: ['work', 'Private'],
      fields: [(name: 'PIN', value: '1234')],
    );
    final comparison = importAll(single(data));
    expect(comparison.items.single.replaces, isFalse);
    expect(entry.label, 'Example');
    expect(text(entry, 'URL'), 'https://a.example');
    expect(text(entry, 'KP2A_URL'), 'https://b.example');
    expect(text(entry, 'KP2A_URL_1'), 'androidapp://example.app');
    expect(text(entry, 'Notes'), 'mine\n\nimported');
    expect(text(entry, 'otp'), _uri);
    expect(entry.getString(KdbxKey('PIN')), isA<ProtectedValue>());
    expect(entry.tags.get(), 'Work;Private');
  });

  test('a note is only there already as a whole line', () {
    final entry = add(
      'Example',
      fields: {'Notes': PlainValue('PIN 123456 for the door')},
    );
    importAll(export('Example,https://a.example,ann,old,PIN 12\n'));
    expect(text(entry, 'Notes'), 'PIN 123456 for the door\n\nPIN 12');
  });

  test('a note with spaces and several lines is added only once', () {
    add('Example', fields: {'Notes': PlainValue('mine')});
    importAll(
      export(
        'Example,https://a.example,ann,old,"  one \r\n\r\n  two "\n',
      ),
    );
  });

  test('tells what the file calls another login of the same website', () {
    add('Intranet one', url: 'https://in.example/one');
    final data = export('Intranet two,https://in.example/two,ann,new,\n');
    expect(
      ImportComparison.of(data, file).items.single.otherName,
      'Intranet two, https://in.example/two',
    );
  });

  test('the same row twice is imported once', () {
    add('Example');
    const row = 'Example,https://a.example,ann,new,\n';
    final comparison = ImportComparison.of(export('$row$row'), file);
    expect(comparison.items.single.replaces, isTrue);
  });

  test('an address which is not valid text is no problem', () {
    add('Other', url: null).setString(
      KdbxKeyCommon.URL,
      ProtectedValue.fromBinary(Uint8List.fromList([0xff, 0xfe])),
    );
    add('Example');
    expect(
      ImportComparison.of(
        export('Example,https://a.example,ann,old,\n'),
        file,
      ).unchanged,
      1,
    );
  });

  test('knows whether the vault keeps previous versions', () {
    final data = export('Example,https://a.example,ann,new,\n');
    expect(ImportComparison.of(data, file).keepsHistory, isTrue);
    file.body.meta.historyMaxItems.set(0);
    expect(ImportComparison.of(data, file).keepsHistory, isFalse);
  });

  test('protected notes stay protected', () {
    final entry = add(
      'Example',
      fields: {'Notes': ProtectedValue.fromString('mine')},
    );
    importAll(export('Example,https://a.example,ann,old,imported\n'));
    expect(entry.getString(KdbxKey('Notes')), isA<ProtectedValue>());
  });

  test('nothing is removed if the file does not have it', () {
    add(
      'Example',
      fields: {
        'Notes': PlainValue('mine'),
        'otp': ProtectedValue.fromString(_uri),
      },
    );
    expect(
      ImportComparison.of(
        export('Example,https://a.example,ann,,\n'),
        file,
      ).items,
      isEmpty,
    );
  });

  group('one-time code', () {
    const data = ExportedEntry(
      title: 'Example',
      username: 'ann',
      password: 'old',
      addresses: ['https://a.example'],
      oneTimeCode: _uri,
    );

    test('is the same if only the way to write it differs', () {
      add(
        'Example',
        fields: {
          'TOTP Seed': ProtectedValue.fromString(
            'GEZD GNBV GY3T QOJQ GEZD GNBV GY3T QOJQ',
          ),
          'TOTP Settings': PlainValue('30;6'),
        },
      );
      expect(ImportComparison.of(single(data), file).items, isEmpty);
    });

    test('replaces another one completely', () {
      final entry = add(
        'Example',
        fields: {
          'TOTP Seed': ProtectedValue.fromString(
            Uri.parse(_otherUri).queryParameters['secret']!,
          ),
          'TOTP Settings': PlainValue('30;6'),
        },
      );
      final comparison = importAll(single(data));
      expect(comparison.items.single.replaces, isTrue);
      // Whatever is removed is listed.
      expect(
        comparison.items.single.difference.values.map((value) => value.name),
        ['otp', 'TOTP Settings'],
      );
      expect(text(entry, 'otp'), _uri);
      expect(entry.getString(KdbxKey('TOTP Seed')), isNull);
      expect(entry.getString(KdbxKey('TOTP Settings')), isNull);
    });
  });

  group('several entries for the same login', () {
    test('the one with the same password or title is changed', () {
      final first = add('First', password: 'one');
      final second = add('Second', password: 'two');
      final third = add('Third', password: 'three');
      importAll(
        export(
          'Second,https://a.example,ann,changed,\n'
          'Anything,https://a.example,ann,one,note\n',
        ),
      );
      expect(entries(), hasLength(3));
      expect(text(first, 'Notes'), 'note');
      expect(text(second, 'Password'), 'changed');
      expect(text(third, 'Password'), 'three');
    });

    test('nothing is guessed', () {
      add('First', password: 'one');
      add('Second', password: 'two');
      final comparison = importAll(
        export('Third,https://a.example,ann,three,\n'),
      );
      expect(comparison.items.single.difference.kind, DifferenceKind.added);
      expect(entries(), hasLength(3));
    });

    test('two rows never change the same entry', () {
      final entry = add('Example');
      importAll(
        export(
          'One,https://a.example,ann,new,\nTwo,https://a.example,ann,newer,\n',
        ),
      );
      expect(entries(), hasLength(2));
      expect(text(entry, 'Password'), 'new');
    });
  });

  test('an entry in the recycle bin is not used', () {
    final entry = add('Example');
    file.deleteEntry(entry);
    final comparison = importAll(
      export('Example,https://a.example,ann,old,\n'),
    );
    expect(comparison.items.single.difference.kind, DifferenceKind.added);
    expect(entry.isInRecycleBin(), isTrue);
    expect(entries(), hasLength(2));
  });

  test('without an address, the title has to be the same', () {
    add('Door', url: null);
    final comparison = ImportComparison.of(
      export('door,,ann,old,\nWindow,,ann,old,\n'),
      file,
    );
    expect(comparison.unchanged, 1);
    expect(comparison.items.single.difference.label, 'Window');
  });

  test('uses the groups which are there', () {
    final work = file.createGroup(parent: file.body.rootGroup, name: 'Work');
    // The recycle bin is not a folder of the user.
    file.deleteEntry(add('Deleted'));
    final bin = file.recycleBin!;
    final data = PasswordExport(
      source: ExportSource.values.first,
      entries: [
        const ExportedEntry(title: 'A', folder: ['Work']),
        const ExportedEntry(title: 'B', folder: ['Work', 'Mail']),
        ExportedEntry(title: 'C', folder: [bin.name.get()!]),
      ],
      unreadableCodes: 0,
    );
    importAll(data);
    expect(work.entries.single.label, 'A');
    expect(work.groups.single.entries.single.label, 'B');
    expect(bin.entries.single.label, 'Deleted');
  });

  test('only the selected entries are imported', () {
    final data = export(
      'One,https://b.example,ann,x,\nTwo,https://c.example,ann,y,\n',
    );
    final comparison = ImportComparison.of(data, file);
    comparison.apply([comparison.items.last]);
    expect(entries().single.label, 'Two');
    expect(ImportComparison.of(data, file).unchanged, 1);
  });

  test('notices that an entry was changed since', () {
    final entry = add('Example');
    final comparison = ImportComparison.of(
      export('Example,https://a.example,ann,new,\n'),
      file,
    );
    expect(comparison.isCurrent(comparison.items), isTrue);
    entry.setString(
      KdbxKeyCommon.PASSWORD,
      ProtectedValue.fromString('from elsewhere'),
    );
    expect(comparison.isCurrent(comparison.items), isFalse);
    expect(comparison.isCurrent([]), isTrue);
  });

  test('a password which is not valid text can be replaced', () {
    final entry = add('Example')
      ..removeString(KdbxKeyCommon.PASSWORD)
      ..setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromBinary(Uint8List.fromList([0xff, 0xfe, 0x41])),
      );
    final comparison = ImportComparison.of(
      export('Example,https://a.example,ann,new,\n'),
      file,
    );
    expect(comparison.items.single.replaces, isTrue);
    expect(comparison.isCurrent(comparison.items), isTrue);
    comparison.apply(comparison.items);
    expect(text(entry, 'Password'), 'new');
  });

  test('real exports are complete after an import, also into a vault', () {
    final files = io.Directory('test/import/exports')
        .listSync()
        .whereType<io.File>()
        .where((file) => file.path.endsWith('.csv'));
    expect(files, isNotEmpty);
    for (final csv in files) {
      final data = PasswordExport.of(CsvTable.decode(csv.readAsBytesSync()));
      file = KdbxFormat().create(
        Credentials(ProtectedValue.fromString('synthetic')),
        'Synthetic',
      );
      // A new vault with the same file has nothing to import again.
      importIntoVault(data, file);
      final count = entries().length;
      expect(
        ImportComparison.of(data, file).items,
        isEmpty,
        reason: csv.path,
      );
      expect(entries(), hasLength(count));
    }
  });

  test('the previous password is in the history after saving', () async {
    final harness = await UpgradeHarness.open(
      await createKdbx3Fixture(),
    );
    addTearDown(harness.bloc.dispose);
    final entry = harness.entry()
      ..setString(KdbxKeyCommon.URL, PlainValue('https://a.example'))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('ann'));
    await harness.bloc.saveFile(harness.file);
    final comparison = ImportComparison.of(
      PasswordExport.of(
        CsvTable.decode(
          utf8.encode('${_columns}Login,https://a.example,ann,imported,\n'),
        ),
      ),
      harness.file,
    );
    final versions = entry.history.length;
    harness.bloc.changeEntries(
      harness.file,
      () => comparison.apply(comparison.items),
    );
    await harness.bloc.saveFile(harness.file);

    final stored = (await harness.readStored()).body.rootGroup
        .getAllEntries()
        .singleWhere((entry) => entry.label == 'Login');
    expect(text(stored, 'Password'), 'imported');
    expect(stored.history, hasLength(versions + 1));
    expect(text(stored.history.last, 'Password'), 'new password');
  });
}
