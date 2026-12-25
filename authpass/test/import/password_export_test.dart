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

  test('counters are no one-time codes AuthPass can use', () {
    final export = read(
      'name,password,totp\nA,p,otpauth://hotp/x?secret=$seed&counter=1\n',
    );
    expect(export.unreadableCodes, 1);
    expect(export.entries.single.oneTimeCode, isNull);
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
    for (var i = 0; i < 5000; i++) {
      text.write('Site $i,https://$i.example,user$i,000$i,\n');
    }
    final file = await import(text.toString());
    final entries = file.body.rootGroup.getAllEntries().toList();
    expect(entries, hasLength(5000));
    expect(
      entries[42].getString(KdbxKeyCommon.PASSWORD)!.getText(),
      '00042',
    );
  });
}
