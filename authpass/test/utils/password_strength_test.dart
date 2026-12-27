import 'package:authpass/utils/password_generator.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:flutter_test/flutter_test.dart';

import '../util/ends_soon.dart';

Iterable<Set<CharacterSet>> _combinations() sync* {
  final all = CharacterSet.selectableCharacterSets.values.toList();
  for (var mask = 1; mask < 1 << all.length; mask++) {
    yield {
      for (final (index, set) in all.indexed) ...{
        if (mask & (1 << index) != 0) ...{set},
      },
    };
  }
}

void main() {
  for (final password in [
    'Anna1990Ben1992',
    '1990-2010',
    // Two which share a digit.
    '2002002',
    '19901990199019901990',
    '48369120752002199920',
  ]) {
    test('Rating $password with two years ends', () async {
      final rating = await endsSoon(() => PasswordRating.of(password));
      expect(rating!.length, password.length);
      expect(await endsSoon(() => isEasyToGuess(password)), isA<bool>());
    });
  }

  test('A year is easy to guess, and named as a date', () {
    for (final year in ['1900', '1987', '2000', '2019', '2026']) {
      final rating = PasswordRating.of('${year}vk')!;
      expect(rating.weaknesses, {PasswordWeakness.dates}, reason: year);
      expect(rating.strength, PasswordStrength.weak);
      expect(isEasyToGuess(year), isTrue);
    }
    expect(PasswordRating.of('q83vk')!.weaknesses, isEmpty);
  });

  test('Every password of the generator can be rated', () async {
    for (final sets in _combinations()) {
      final count = await endsSoon(() {
        var count = 0;
        for (final length in [5, 6, 20, 40, 64, 10000]) {
          for (var i = 0; i < 3; i++) {
            final recipe = PasswordRecipe(length: length, characterSets: sets);
            count += PasswordRating.of(recipe.generate())!.length;
          }
        }
        return count;
      });
      expect(count, 3 * (5 + 6 + 20 + 40 + 64 + 10000));
    }
  });
}
