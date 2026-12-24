import 'package:authpass/utils/password_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Quick password generation', () {
    test('each ASCII letter and digit has exactly one default slot', () {
      final chars = CharacterSet.forQuickGeneration(const []);
      const expected =
          'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

      expect(
        List.generate(chars.length, (i) => chars[i]),
        unorderedEquals(expected.codeUnits),
      );
    });

    test('a saved digits-only selection replaces the default', () {
      final chars = CharacterSet.forQuickGeneration(const ['numeric']);

      expect(
        List.generate(chars.length, (i) => chars[i]),
        '0123456789'.codeUnits,
      );
    });
  });
}
