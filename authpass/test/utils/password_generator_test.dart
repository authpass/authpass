import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/utils/passphrase_words.dart';
import 'package:authpass/utils/password_generator.dart';
import 'package:flutter_test/flutter_test.dart';

import '../util/ends_soon.dart';

void main() {
  test('each ASCII letter and digit has exactly one slot', () {
    const chars = CharacterSet.alphaNumeric;
    const expected =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    expect(
      List.generate(chars.length, (i) => chars[i]),
      unorderedEquals(expected.codeUnits),
    );
  });

  group('a new password', () {
    test('has everything which was chosen, and nothing else', () {
      for (final sets in [
        PasswordRecipe.standardCharacterSets,
        {CharacterSet.numeric},
        CharacterSet.selectableCharacterSets.values.toSet(),
      ]) {
        for (var i = 0; i < 100; i++) {
          for (final length in [5, 20]) {
            final codes = PasswordRecipe(
              length: length,
              characterSets: sets,
            ).generate().codeUnits;
            expect(codes, hasLength(length));
            for (final set in sets) {
              expect(codes.any(set.contains), isTrue);
            }
            expect(
              codes.every((code) => sets.any((set) => set.contains(code))),
              isTrue,
            );
          }
        }
      }
    });

    test('end even if a set can never appear', () async {
      final password = await endsSoon(
        () => PasswordGenerator.singleton().generatePassword(
          const CharacterSetCollection([
            CharacterSet.numeric,
            CharacterString(''),
          ]),
          8,
        ),
      );
      expect(password, matches(RegExp(r'^\d{8}$')));
    });

    test('can be shorter than the number of its sets', () {
      expect(
        PasswordGenerator.singleton().generatePassword(
          CharacterSet.alphaNumeric,
          2,
        ),
        hasLength(2),
      );
    });

    test('can be five words', () {
      final words = const PasswordRecipe(isWords: true).generate().split('-');
      expect(words, hasLength(5));
      expect(passphraseWords, containsAll(words));
    });
  });

  group('a password for a website', () {
    test('has only symbols that almost every website takes', () {
      const recipe = PasswordRecipe(
        length: 200,
        characterSets: {
          CharacterSet.numeric,
          CharacterSet.alphabetUmlauts,
          CharacterSet.specialCharacters,
        },
      );
      expect(
        recipe.generateForWebsite(),
        allOf(hasLength(200), matches(RegExp(r'^[0-9!@#$%*?_.-]+$'))),
      );
      expect(
        const PasswordRecipe(
          characterSets: {CharacterSet.alphabetUmlauts},
        ).generateForWebsite(),
        matches(RegExp(r'^[A-Za-z0-9]{20}$')),
      );
    });

    test('is never longer than the website takes', () {
      expect(const PasswordRecipe().generateForWebsite(), hasLength(20));
      expect(
        const PasswordRecipe().generateForWebsite(maxLength: 64),
        hasLength(20),
      );
      expect(
        const PasswordRecipe().generateForWebsite(maxLength: 8),
        hasLength(8),
      );
      const words = PasswordRecipe(isWords: true);
      expect(words.generateForWebsite().split('-'), hasLength(5));
      // Fewer words would be easy to guess.
      expect(words.generateForWebsite(maxLength: 12), hasLength(12));
    });

    test('is never shorter than the website takes', () {
      const pin = PasswordRecipe(length: 5);
      expect(pin.generateForWebsite(), hasLength(5));
      expect(pin.generateForWebsite(minLength: 12), hasLength(12));
      expect(
        pin.generateForWebsite(minLength: 12, maxLength: 12),
        hasLength(12),
      );
      expect(
        const PasswordRecipe().generateForWebsite(minLength: 8),
        hasLength(20),
      );
      expect(
        const PasswordRecipe(isWords: true).generateForWebsite(minLength: 128),
        hasLength(128),
      );
    });

    test('a short field in word mode does not reuse an old PIN recipe', () {
      const words = PasswordRecipe(
        isWords: true,
        length: 5,
        characterSets: {CharacterSet.numeric},
      );
      final password = words.generateForWebsite(maxLength: 12);
      expect(password, hasLength(12));
      expect(password, matches(RegExp('[A-Z]')));
      expect(password, matches(RegExp('[a-z]')));
      expect(password, matches(RegExp('[0-9]')));
      expect(password, matches(RegExp('[^a-zA-Z0-9]')));
    });
  });

  group('the stored settings', () {
    PasswordRecipe of(void Function(AppDataBuilder b) updates) =>
        AppData(updates).passwordRecipe;

    test('start with letters, digits and symbols', () {
      expect(of((b) {}), const PasswordRecipe());
    });

    test('of older versions stay', () {
      expect(
        of(
          (b) => b
            ..passwordGeneratorLength = 12
            ..passwordGeneratorCharacterSets.add('numeric'),
        ),
        const PasswordRecipe(length: 12, characterSets: {CharacterSet.numeric}),
      );
    });

    test('always make a password', () {
      expect(
        of(
          (b) => b
            ..passwordGeneratorLength = 0
            ..passwordGeneratorCharacterSets.add('from a later version'),
        ),
        const PasswordRecipe(length: PasswordRecipe.minLength),
      );
    });
  });
}
