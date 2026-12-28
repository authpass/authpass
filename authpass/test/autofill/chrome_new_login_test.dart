import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/browser/new_login.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

void main() {
  group('the description of a form', () {
    NewLoginForm? parse(Object? options) =>
        NewLoginForm.parse(jsonEncode(options));

    test('says what the page has', () {
      final empty = parse({'username': ''})!;
      expect(empty.username, isNull);
      expect(empty.fillsUsername, isTrue);
      expect(empty.takes('a' * 1000), isTrue);
      expect(parse({'maxLength': 6}), isNotNull);

      final known = parse({
        'username': 'me@example.org',
        'minLength': 8,
        'maxLength': 12,
      })!;
      expect(known.username, 'me@example.org');
      expect(known.takes('a' * 7), isFalse);
      expect(known.takes('a' * 8), isTrue);
      expect(known.fillsUsername, isFalse);
      expect(known.takes('a' * 12), isTrue);
      expect(known.takes('a' * 13), isFalse);
      // Two characters for the website, as for its maxlength.
      expect(known.takes('${'a' * 11}😀'), isFalse);

      final none = parse(<String, Object?>{})!;
      expect(none.username, isNull);
      expect(none.fillsUsername, isFalse);
    });

    test('keeps the username exactly as the website has it', () {
      expect(parse({'username': ' me '})!.username, ' me ');
      expect(parse({'username': ' me '})!.fillsUsername, isFalse);
    });

    test('is refused if the name could look like another one', () {
      for (final options in [
        null,
        'text',
        ['username'],
        {'username': 1},
        {'maxLength': '12'},
        {'maxLength': 5},
        {'maxLength': 0},
        {'maxLength': -1},
        {'maxLength': 1.5},
        {'minLength': '8'},
        {'minLength': 0},
        {'minLength': 129},
        {'minLength': 13, 'maxLength': 12},
        {'username': 'me', 'title': 'Bank'},
        {'username': '   '},
        {'username': 'two\nlines'},
        {'username': 'two\u2028lines'},
        {'username': 'moc.elpmaxe@\u202eem'},
        {'username': 'zero\u200bwidth'},
        {'username': 'zero\u200djoiner'},
        {'username': 'soft\u00adhyphen'},
        {'username': 'invisible\u2062times'},
        {'username': 'tag\u{e0041}'},
        {'username': '{REF:U@I:abc}'},
        {'username': 'a' * 101},
      ]) {
        expect(parse(options), isNull, reason: '$options');
      }
      expect(NewLoginForm.parse('{'), isNull);
      expect(parse({'username': 'a' * 100}), isNotNull);
      expect(parse({'username': 'Jürgen Müller'})!.username, 'Jürgen Müller');
    });
  });

  group('a saved login', () {
    const origin = 'https://login.example.com';
    late KdbxFile file;

    setUp(() {
      file = KdbxFormat().create(
        Credentials(ProtectedValue.fromString('asdf')),
        'Test',
      );
    });
    tearDown(() => file.dispose());

    KdbxEntry add(
      String username, {
      String url = origin,
      String? password = 'demo',
      KdbxGroup? group,
    }) {
      final parent = group ?? file.body.rootGroup;
      final entry = KdbxEntry.create(file, parent)
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue(username))
        ..setString(KdbxKeyCommon.URL, PlainValue(url));
      if (password != null) {
        entry.setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString(password),
        );
      }
      parent.addEntry(entry);
      return entry;
    }

    Iterable<KdbxEntry> find(String username, {String site = origin}) =>
        savedLogins([file], origin: site, username: username);

    test('belongs to the same website and username', () {
      final entry = add('me', url: '$origin/sign-in?user=secret');
      add('other');
      add('me', url: 'https://www.example.com');
      add('me', url: 'https://login.example.com:8443');
      expect(find('me'), [same(entry)]);
      expect(find(' me '), [same(entry)]);
      expect(find('Me'), isEmpty);
      expect(find('me', site: 'https://login.example.org'), isEmpty);
    });

    test('can have the website as another address', () {
      final entry = add('me', url: 'https://unrelated.example.org')
        ..setString(KdbxKey('KP2A_URL_1'), PlainValue('$origin/new'));
      expect(find('me'), [same(entry)]);
    });

    test('is neither deleted nor only for a passkey', () {
      add('me', password: null);
      add('me', password: '');
      expect(find('me'), isEmpty);
      final entry = add('me');
      expect(find('me'), [same(entry)]);
      file.deleteEntry(entry);
      expect(find('me'), isEmpty);
    });

    test('counts a protected password without decoding its bytes', () {
      final entry = add('me', password: null)
        ..setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromBinary(Uint8List.fromList([0xff])),
        );
      expect(find('me'), [same(entry)]);
    });

    test('also counts where Chrome never looks', () {
      final group = file.createGroup(
        parent: file.body.rootGroup,
        name: 'Hidden',
      )..enableSearching.set(false);
      final entry = add('me', group: group);
      expect(find('me'), [same(entry)]);
    });
  });
}
