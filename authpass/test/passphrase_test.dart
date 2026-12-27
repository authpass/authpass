import 'dart:math';

import 'package:authpass/utils/passphrase.dart';
import 'package:authpass/utils/passphrase_words.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every word of the list is worth 11 bits', () {
    expect(passphraseWords, hasLength(2048));
    expect(passphraseWords.toSet(), hasLength(2048));
    expect(
      passphraseWords,
      everyElement(matches(RegExp(r'^[a-z]{3,8}$'))),
    );
  });

  test('five different words are drawn, and others the next time', () {
    final drawn = {
      for (var i = 0; i < 50; i++) ...{Passphrase.draw().password},
    };
    expect(drawn, hasLength(50));
    for (final password in drawn) {
      final words = password.split(' ');
      expect(words.toSet(), hasLength(5));
      expect(passphraseWords, containsAll(words));
    }
  });

  test('drawn words are rated as strong', () {
    final random = Random(1);
    for (var i = 0; i < 300; i++) {
      final password = Passphrase.draw(random).password;
      expect(
        PasswordRating.of(password, known: ['Personal'])!.strength,
        PasswordStrength.strong,
        reason: password,
      );
    }
  });

  group('typing', () {
    final phrase = Passphrase(['olive', 'oasis', 'kitten', 'balcony', 'ant']);

    test('nothing is neither right nor wrong', () {
      for (final typed in ['', '  ']) {
        final check = phrase.check(typed);
        expect(check.right, isEmpty);
        expect(check.wrong, isNull);
        expect(check.isComplete, isFalse);
      }
    });

    for (final (typed, right, wrong) in [
      ('oli', <int>{}, null),
      ('olive', {0}, null),
      ('olive ', {0}, null),
      ('olive oa', {0}, null),
      ('olive ob', {0}, 1),
      ('olives', <int>{}, 0),
      ('oliv oasis', {1}, 0),
      ('olive wrong kitten', {0, 2}, 1),
      ('oasis olive', <int>{}, 0),
      ('olive oasis kitten balcony ant and', {0, 1, 2, 3, 4}, 5),
    ]) {
      test('"$typed"', () {
        final check = phrase.check(typed);
        expect(check.right, right);
        expect(check.wrong, wrong);
        expect(check.isInexact, isFalse);
        expect(check.isComplete, isFalse);
      });
    }

    test('only the exact password is complete', () {
      final check = phrase.check(phrase.password);
      expect(check.right, hasLength(5));
      expect(check.wrong, isNull);
      expect(check.isInexact, isFalse);
      expect(check.isComplete, isTrue);
    });

    // The vault wouldn't open with them.
    for (final typed in [
      'OLIVE OASIS KITTEN BALCONY ANT',
      'olive oasis kitten  balcony ant',
      'olive oasis kitten balcony ant ',
      ' olive oasis kitten balcony ant',
    ]) {
      test('"$typed" has the right words, but is not the password', () {
        final check = phrase.check(typed);
        expect(check.right, hasLength(5));
        expect(check.wrong, isNull);
        expect(check.isInexact, isTrue);
        expect(check.isComplete, isFalse);
      });
    }
  });
}
