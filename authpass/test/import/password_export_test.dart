import 'package:authpass/import/csv_table.dart';
import 'package:authpass/import/import_into_vault.dart';
import 'package:authpass/import/password_export.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:authpass_totp/totp.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

/// The first line of each export is what the app itself writes, see
/// docs/import.md. Everything below it is made up.
void main() {
  const seed = 'JBSWY3DPEHPK3PXP';
  const uri =
      'otpauth://totp/Example:ann?secret=$seed&issuer=Example&period=30';

  PasswordExport read(String text) => PasswordExport.of(CsvTable.parse(text));

  /// Goes through an encrypted file, because only that shows whether the vault
  /// can be opened again.
  Future<KdbxFile> import(String text) async {
    final credentials = Credentials(ProtectedValue.fromString('synthetic'));
    final format = KdbxFormat();
    final file = format.create(credentials, 'Synthetic');
    importIntoVault(read(text), file);
    return format.read(await file.save(), credentials);
  }

  /// Without empty fields, and with the names of the groups.
  List<Map<String, String>> contentOf(KdbxFile file) => [
    for (final entry in file.body.rootGroup.getAllEntries()) ...[
      {
        for (final MapEntry(:key, :value) in entry.stringEntries) ...{
          key.key: value!.getText()!,
        },
        if (entry.tags.get() case final tags? when tags.isNotEmpty) ...{
          '#tags': tags,
        },
        '#group': [
          for (var group = entry.parent!; group.parent != null;) ...[
            () {
              final name = group.name.get()!;
              group = group.parent!;
              return name;
            }(),
          ],
        ].reversed.join(' > '),
      },
    ],
  ];

  test('Bitwarden', () async {
    const text =
        'folder,favorite,type,name,notes,fields,reprompt,archivedDate,login_uri,login_username,login_password,login_totp\r\n'
        'Work/Mail,1,login,Example,"one\r\ntwo","PIN: 0042\r\nHint: a: b\r\nmore",0,,"https://a.example/x?q=1,2,https://b.example,androidapp://com.example",ann, 007 ,$seed\r\n'
        ',,note,Note,text,,0,,,,,\r\n'
        ',,login,Old,,,0,2026-01-01T00:00:00.000Z,b.example,ann,1e5,steam://ABC\r\n';
    expect(read(text).source, ExportSource.bitwarden);
    expect(read(text).unreadableCodes, 1);
    final file = await import(text);
    final entries = contentOf(file);
    final example = entries.singleWhere((e) => e['Title'] == 'Example');
    expect(example.remove('otp'), startsWith('otpauth://totp/Example?'));
    expect(
      entries,
      unorderedEquals([
        {
          'Title': 'Example',
          'UserName': 'ann',
          'Password': ' 007 ',
          'Notes': 'one\ntwo',
          'URL': 'https://a.example/x?q=1,2',
          'KP2A_URL': 'https://b.example',
          'KP2A_URL_1': 'androidapp://com.example',
          'PIN': '0042',
          'Hint': 'a: b\nmore',
          '#tags': 'Favorite',
          '#group': 'Work > Mail',
        },
        {'Title': 'Note', 'Notes': 'text', '#group': ''},
        {
          'Title': 'Old',
          'UserName': 'ann',
          'Password': '1e5',
          'URL': 'b.example',
          'login_totp': 'steam://ABC',
          '#group': 'Archive',
        },
      ]),
    );
  });

  test('Bitwarden with a folder and collections', () {
    final entry = read(
      'folder,collections,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n'
      'Mine,"Team,Ops",login,A,,,0,,ann,p,\n',
    ).entries.single;
    expect(entry.folder, ['Mine']);
    expect(entry.tags, ['Team', 'Ops']);
  });

  test('Bitwarden organization', () async {
    final file = await import(
      'collections,type,name,notes,fields,reprompt,archivedDate,login_uri,login_username,login_password,login_totp\r\n'
      '"Team/Web,Ops",login,Example,,,0,,https://a.example,ann,p,\r\n',
    );
    expect(contentOf(file), [
      {
        'Title': 'Example',
        'UserName': 'ann',
        'Password': 'p',
        'URL': 'https://a.example',
        '#tags': 'Ops',
        '#group': 'Team > Web',
      },
    ]);
  });

  test('LastPass', () async {
    const text =
        'url,username,password,totp,extra,name,grouping,fav\r\r\n'
        'https://a.example,ann,007123,$seed,note,Example,Work\\Mail,1\r\r\n'
        'http://sn,,,,"NoteType:Credit Card\nNumber:0000",Card,,0\r\r\n';
    expect(read(text).source, ExportSource.lastPass);
    final file = await import(text);
    final [login, card] = file.body.rootGroup.getAllEntries().toList();
    expect(KdbxTotp.read(login), isNotNull);
    expect(card.getString(KdbxKey('Notes')), isA<ProtectedValue>());
    expect(login.getString(KdbxKey('Notes')), isA<PlainValue>());
    expect(contentOf(file).map((entry) => entry..remove('otp')), [
      {
        'Title': 'Example',
        'UserName': 'ann',
        'Password': '007123',
        'URL': 'https://a.example',
        'Notes': 'note',
        '#tags': 'Favorite',
        '#group': 'Work > Mail',
      },
      {
        'Title': 'Card',
        'Notes': 'NoteType:Credit Card\nNumber:0000',
        '#group': '',
      },
    ]);
  });

  test('1Password', () async {
    const text =
        'Title,Url,Username,Password,OTPAuth,Favorite,Archived,Tags,Notes\n'
        'Example,https://a.example,ann,p,$uri,true,false,Work;Mail,note\n'
        'Old,https://b.example,ann,q,,false,true,,\n';
    expect(read(text).source, ExportSource.onePassword);
    expect(
      contentOf(await import(text)),
      unorderedEquals([
        {
          'Title': 'Example',
          'UserName': 'ann',
          'Password': 'p',
          'URL': 'https://a.example',
          'otp': uri,
          'Notes': 'note',
          '#tags': 'Favorite;Work;Mail',
          '#group': '',
        },
        {
          'Title': 'Old',
          'UserName': 'ann',
          'Password': 'q',
          'URL': 'https://b.example',
          '#group': 'Archive',
        },
      ]),
    );
  });

  test('Chrome', () async {
    const text =
        'name,url,username,password,note\n'
        'a.example,https://a.example/,ann,0042,n\n'
        'a.example,https://a.example/,ann,other,\n'
        'App,android://c2lnbmF0dXJl==@com.example.app/,ann,p,\n';
    expect(read(text).source, ExportSource.chrome);
    final file = await import(text);
    expect(contentOf(file), [
      {
        'Title': 'a.example',
        'UserName': 'ann',
        'Password': '0042',
        'URL': 'https://a.example/',
        'Notes': 'n',
        '#group': '',
      },
      // The same login with another password is never dropped.
      {
        'Title': 'a.example',
        'UserName': 'ann',
        'Password': 'other',
        'URL': 'https://a.example/',
        '#group': '',
      },
      {
        'Title': 'App',
        'UserName': 'ann',
        'Password': 'p',
        'KP2A_URL': 'androidapp://com.example.app',
        '#group': '',
      },
    ]);
    expect(file.body.rootGroup.getAllEntries().last.autofillUrls, [
      'androidapp://com.example.app',
    ]);
  });

  test('Firefox', () async {
    const text =
        '"url","username","password","httpRealm","formActionOrigin","guid","timeCreated","timeLastUsed","timePasswordChanged"\r\n'
        '"https://a.example","ann","0042",,"","{x}","1","1","1"\r\n'
        '"chrome://FirefoxAccounts","uid","{""version"":1}","r",,"{y}","1","1","1"';
    expect(read(text).source, ExportSource.firefox);
    expect(contentOf(await import(text)), [
      {
        'Title': 'a.example',
        'UserName': 'ann',
        'Password': '0042',
        'URL': 'https://a.example',
        '#group': '',
      },
    ]);
  });

  test('Apple Passwords', () async {
    const text =
        'Title,URL,Username,Password,Notes,OTPAuth\n'
        'Example,https://a.example/,ann,p,note,$uri\n';
    expect(read(text).source, ExportSource.applePasswords);
    expect(contentOf(await import(text)), [
      {
        'Title': 'Example',
        'UserName': 'ann',
        'Password': 'p',
        'URL': 'https://a.example/',
        'otp': uri,
        'Notes': 'note',
        '#group': '',
      },
    ]);
  });

  group('Proton Pass', () {
    test('with all addresses', () async {
      const text =
          'type,name,url,autofillUrls,email,username,password,note,totp,createTime,modifyTime,vault\r\n'
          'login,Example,https://a.example,"[{""url"":""https://a.example"",""mode"":0},{""url"":""https://b.example"",""mode"":1}]",ann@example.org,ann,p,n,$uri,1,1,Personal\r\n'
          'login,Mail,,[],bob@example.org,,q,,,1,1,Work\r\n'
          'creditCard,Card,,,,,,"{""number"":""0000""}",,1,1,Work\r\n';
      expect(read(text).source, ExportSource.protonPass);
      final file = await import(text);
      expect(
        file.body.rootGroup.getAllEntries().last.getString(KdbxKey('Notes')),
        isA<ProtectedValue>(),
      );
      expect(contentOf(file), [
        {
          'Title': 'Example',
          'UserName': 'ann',
          'Password': 'p',
          'URL': 'https://a.example',
          'KP2A_URL': 'https://b.example',
          'otp': uri,
          'Notes': 'n',
          'Email': 'ann@example.org',
          '#group': 'Personal',
        },
        {
          'Title': 'Mail',
          'UserName': 'bob@example.org',
          'Password': 'q',
          '#group': 'Work',
        },
        {'Title': 'Card', 'Notes': '{"number":"0000"}', '#group': 'Work'},
      ]);
    });

    test('from before it had the column autofillUrls', () async {
      final export = read(
        'type,name,url,email,username,password,note,totp,createTime,modifyTime,vault\r\n'
        'login,Example,"https://a.example, https://b.example",,ann,p,,,1,1,Personal\r\n',
      );
      expect(export.source, ExportSource.protonPass);
      expect(export.entries.single.addresses, [
        'https://a.example',
        'https://b.example',
      ]);
    });
  });

  test('KeePassXC', () async {
    const text =
        '"Group","Title","Username","Password","URL","Notes","TOTP","Icon","Last Modified","Created"\n'
        '"Root/Work/Mail","Example","ann","0042","https://a.example","note","$uri","0","2026-01-01T00:00:00Z","2026-01-01T00:00:00Z"\n'
        '"Root","Top","ann","p","","","","0","2026-01-01T00:00:00Z","2026-01-01T00:00:00Z"\n';
    expect(read(text).source, ExportSource.keePassXc);
    expect(
      contentOf(await import(text)),
      unorderedEquals([
        {'Title': 'Top', 'UserName': 'ann', 'Password': 'p', '#group': ''},
        {
          'Title': 'Example',
          'UserName': 'ann',
          'Password': '0042',
          'URL': 'https://a.example',
          'Notes': 'note',
          'otp': uri,
          '#group': 'Work > Mail',
        },
      ]),
    );
  });

  group('any other file', () {
    test('keeps columns which are not known', () async {
      const text =
          'Website;Login name;Password;PIN;Title;otp;pin;TOTP Seed\n'
          'https://a.example;ann;p;0042;Example;broken!;1;x\n';
      expect(read(text).source, ExportSource.other);
      final file = await import(text);
      final entry = file.body.rootGroup.getAllEntries().single;
      expect(contentOf(file), [
        {
          'Title': 'Example',
          'UserName': 'ann',
          'Password': 'p',
          'URL': 'https://a.example',
          'PIN': '0042',
          'pin 2': '1',
          // These names are taken for one-time codes.
          'TOTP Seed 2': 'x',
          'otp 2': 'broken!',
          '#group': '',
        },
      ]);
      expect(entry.getString(KdbxKey('PIN')), isA<ProtectedValue>());
      expect(KdbxTotp.read(entry), isNull);
    });

    test('needs a column for passwords', () {
      expect(
        () => read('ann,hunter\nbob,secret\n'),
        throwsA(isA<UnknownColumnsException>()),
      );
    });
  });

  test('a one-time code stays the same', () async {
    final file = await import(
      'name,password,totp\nURI,p,$uri\nSeed,p,jbsw y3dp ehpk 3pxp\n',
    );
    final now = DateTime.utc(2026);
    final codes = [
      for (final entry in file.body.rootGroup.getAllEntries()) ...[
        Totp.at(KdbxTotp.read(entry)!, now).code,
      ],
    ];
    expect(codes, hasLength(2));
    expect(codes.toSet(), hasLength(1));
  });

  test('codes which would be wrong are only kept as fields', () {
    for (final code in [
      'otpauth://hotp/x?secret=$seed&counter=1',
      'otpauth://totp/Steam:ann?secret=$seed&digits=5&encoder=steam',
      'steam://$seed',
      'otpauth://totp/x?secret=$seed&algorithm=MD5',
    ]) {
      final export = read('name,password,totp\nA,p,$code\n');
      expect(export.unreadableCodes, 1, reason: code);
      expect(export.entries.single.oneTimeCode, isNull);
      expect(export.entries.single.fields.single.value, code);
    }
  });

  group('columns which the app does not have are kept', () {
    for (final (source, columns, values) in [
      (
        ExportSource.bitwarden,
        'name,login_uri,login_username,login_password',
        'A,https://a.example,ann,p',
      ),
      (
        ExportSource.lastPass,
        'url,username,password,extra,name,grouping',
        'https://a.example,ann,p,,A,',
      ),
      (
        ExportSource.onePassword,
        'Title,Url,Username,Password,Archived,Tags',
        'A,https://a.example,ann,p,,',
      ),
      (
        ExportSource.firefox,
        'url,username,password,httpRealm,guid',
        'https://a.example,ann,p,,1',
      ),
      (
        ExportSource.protonPass,
        'type,name,url,password,note,createTime',
        'login,A,https://a.example,p,,1',
      ),
      (
        ExportSource.keePassXc,
        'Group,Title,Username,Password,URL,Notes',
        'Root,A,ann,p,https://a.example,',
      ),
    ]) {
      test(source.name, () {
        final export = read('$columns,Recovery\n$values,0042\n');
        expect(export.source, source);
        expect(export.entries.single.fields, [
          (name: 'Recovery', value: '0042'),
        ]);
      });
    }

    test('and the second one with the same name', () {
      final export = read('name,url,username,password,password\nA,,,p,q\n');
      expect(export.entries.single.password, 'p');
      expect(export.entries.single.fields, [(name: 'password', value: 'q')]);
    });

    test('and tells logins of Firefox apart', () {
      final export = read(
        'url,username,password,httpRealm,guid\n'
        'https://a.example,ann,p,Router,1\n',
      );
      expect(export.entries.single.fields, [
        (name: 'httpRealm', value: 'Router'),
      ]);
    });
  });

  test('a first folder which is not the root group is kept', () {
    final export = read(
      'Group,Title,Username,Password,URL,Notes\n'
      'Work,A,ann,p,,\n'
      'Home/Router,B,bob,p,,\n',
    );
    expect(
      export.entries.map((entry) => entry.folder),
      [
        ['Work'],
        ['Home', 'Router'],
      ],
    );
  });

  test('a note which was not quoted is no new entry', () {
    expect(
      () => read(
        'url,username,password,totp,extra,name,grouping,fav\n'
        'https://a.example,ann,p,,first line\n'
        'second line\n',
      ),
      throwsA(
        isA<CsvException>()
            .having((e) => e.problem, 'problem', CsvProblem.malformed)
            .having((e) => e.line, 'line', 3),
      ),
    );
  });

  test('LastPass without an address', () {
    final export = read(
      'url,username,password,totp,extra,name,grouping,fav\n'
      'http://,ann,p,,,A,,0\n',
    );
    expect(export.entries.single.addresses, isEmpty);
  });

  test('Proton Pass with addresses which cannot be read', () {
    for (final addresses in ['["https://b.example"]', '[]', '{', '']) {
      final export = read(
        'type,name,url,autofillUrls,password,note,createTime\n'
        'login,A,https://a.example,"${addresses.replaceAll('"', '""')}",p,,1\n',
      );
      expect(
        export.entries.single.addresses,
        ['https://a.example'],
        reason: addresses,
      );
    }
  });

  test('NordPass', () {
    final entry = read(
      'name,url,username,password,note,folder,type\n'
      'Work,,,,,,folder\n'
      'A,https://a.example,ann,p,n,Work,password\n',
    ).entries.single;
    expect(entry.title, 'A');
    expect(entry.folder, ['Work']);
    expect(entry.fields, isEmpty);
  });

  test('KeePass', () {
    // It is the only one with backslashes before quotes and backslashes.
    final entries = read(
      '"Account","Login Name","Password","Web Site","Comments"\r\n'
      r'"Say \"hi\"","DOMAIN\\ann","a\\b\\\\c\\\"d\"\"","https://a.example","C:\\"'
      '\r\n'
      r'"","","ends\\","","\"'
      '\n'
      r'\""'
      '\r\n',
    ).entries;
    expect(entries.first.title, 'Say "hi"');
    expect(entries.first.username, r'DOMAIN\ann');
    expect(entries.first.password, r'a\b\\c\"d""');
    expect(entries.first.notes, r'C:\');
    expect(entries.last.password, r'ends\');
    expect(entries.last.notes, '"\n"');
  });

  test('KeePass with fewer columns, after an empty line', () {
    final entry = read(
      '\r\n"Account","Login Name","Password"\r\n'
      r'"A","ann","p\\q"',
    ).entries.single;
    expect(entry.password, r'p\q');
  });

  test('a backslash is only special for KeePass', () {
    final entry = read(
      '"name","username","password"\n'
      r'"A","DOMAIN\\ann","ends\"'
      '\n',
    ).entries.single;
    expect(entry.username, r'DOMAIN\\ann');
    expect(entry.password, r'ends\');
  });

  test('Buttercup', () {
    final entries = read(
      '!type,!group_id,!group_name,!group_parent,title,username,password,URL,id\n'
      'group,g1,Work,0,,,,,\n'
      'entry,g2,,,A,ann,p,https://a.example,e1\n'
      'group,g2,Web/Mail,g1,,,,,\n'
      'group,g3,Loop,g3,,,,,\n'
      'entry,g3,,,B,bob,q,,e2\n'
      'entry,gone,,,C,cat,r,,\n',
    ).entries;
    expect(entries.map((entry) => entry.folder), [
      ['Work', 'Web/Mail'],
      ['Loop'],
      isEmpty,
    ]);
    expect(entries.map((entry) => entry.fields), [
      isEmpty,
      isEmpty,
      [(name: '!group_id', value: 'gone')],
    ]);
  });

  test('a type is kept', () {
    final entry = read(
      'Title,Type,Address,Username,Password\nA,Bank,1 Main St,ann,p\n',
    ).entries.single;
    expect(entry.addresses, isEmpty);
    expect(entry.fields, [
      (name: 'Type', value: 'Bank'),
      (name: 'Address', value: '1 Main St'),
    ]);
  });

  test('rows with nothing but spaces are skipped', () {
    final export = read(
      'name,url,username,password\nA,,ann,p\n \n,\n , ,,\n',
    );
    expect(export.entries.single.title, 'A');
  });

  test('a word is no one-time code', () {
    final export = read(
      'name,password,otp\nA,p,none\nB,p,22334455\nC,p,$seed\n',
    );
    expect(export.unreadableCodes, 2);
    expect(export.entries.map((entry) => entry.oneTimeCode), [
      isNull,
      isNull,
      contains(seed),
    ]);
    expect(export.entries.first.fields, [(name: 'otp', value: 'none')]);
  });

  test('Dashlane', () {
    final export = read(
      'username,username2,username3,title,password,note,url,category,otpUrl\n'
      'ann,ann2,,A,p,n,https://a.example,Work,$uri\n',
    );
    final entry = export.entries.single;
    expect(entry.title, 'A');
    expect(entry.username, 'ann');
    expect(entry.oneTimeCode, uri);
    expect(entry.folder, ['Work']);
    expect(entry.fields, [(name: 'username2', value: 'ann2')]);
  });

  test('control characters do not make the vault unreadable', () async {
    final file = await import(
      'name,password,notes,folder,x\u0002\nA\u0001,p\u0001,n\u000Bn,F\u0001,v\n',
    );
    expect(contentOf(file), [
      {
        'Title': 'A',
        'Password': 'p\u0001',
        'Notes': 'nn',
        'x': 'v',
        '#group': 'F',
      },
    ]);
  });

  test('a large file', () async {
    final text = StringBuffer('name,url,username,password,note\n');
    for (var i = 0; i < 1000; i++) {
      text.write('Site $i,https://$i.example,user$i,000$i,\n');
    }
    final file = await import(text.toString());
    final entries = file.body.rootGroup.getAllEntries().toList();
    expect(entries, hasLength(1000));
    expect(
      entries[42].getString(KdbxKeyCommon.PASSWORD)!.getText(),
      '00042',
    );
  });
}
