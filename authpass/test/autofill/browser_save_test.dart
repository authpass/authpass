import 'dart:convert';

import 'package:authpass/browser/typed_login.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const site = 'https://shop.example.net:8443';
  const login = {'username': 'sam', 'password': 'synthetic', 'replace': true};
  late SaveChannel channel;
  setUp(() => channel = SaveChannel());

  Future<String> seal(Map<String, Object> values) async {
    final key = SecretKey(base64Decode(await channel.offer()));
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(jsonEncode(values)),
      secretKey: key,
      aad: utf8.encode(site),
    );
    return base64Encode(box.concatenation());
  }

  test('only one save on the original origin, including the port', () async {
    final first = await seal(login);
    final opened = await channel.open(site, first);
    expect(opened?.login.username, 'sam');
    expect(opened?.replace, isTrue);
    expect(await channel.open(site, first), isNull);
    final second = await seal(login);
    expect(await channel.open('https://shop.example.net', second), isNull);
    expect(await channel.open(site, second), isNull);
    final third = await seal(login);
    await channel.offer();
    expect(await channel.open(site, third), isNull);
  });

  test(
    'reject malformed forms and never replace fields on password changes',
    () async {
      for (final change in [
        {'password': ''},
        {'username': ''},
        {'username': 'sam\u202e'},
        {'current': 'prior'},
        {'extra': true},
        {'password': 'x' * 1025},
      ]) {
        expect(
          await channel.open(site, await seal({...login, ...change})),
          isNull,
        );
      }
      final change = await seal({
        ...login,
        'username': '',
        'current': 'prior',
        'replace': false,
      });
      expect((await channel.open(site, change))?.login.change, isTrue);
    },
  );
}
