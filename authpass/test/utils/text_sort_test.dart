import 'package:authpass/utils/text_sort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('accents and case make no difference', () {
    for (final (text, folded) in [
      ('GitHub', 'github'),
      ('  Öffi ', 'offi'),
      // The same, written as "O" and a mark.
      ('O\u0308ffi', 'offi'),
      ('Łódź', 'lodz'),
      ('Straße', 'strasse'),
      ('İstanbul', 'istanbul'),
      ('Яндекс', 'яндекс'),
      ('Ёлка', 'елка'),
      ('Έλληνας', 'ελληνας'),
      ('Điện', 'dien'),
      ('日本', '日本'),
      ('', ''),
    ]) {
      expect(foldForSorting(text), folded, reason: text);
    }
  });

  test('every alphabet has headings, and the rest has one', () {
    for (final (text, section) in [
      ('Amazon', 'A'),
      ('Öffi', 'O'),
      ('Яндекс', 'Я'),
      ('Ελλάδα', 'Ε'),
      ('שלום', 'ש'),
      ('1Password', '#'),
      ('(old) Bank', '#'),
      ('🏦 Bank', '#'),
      // There would be a heading for almost every entry.
      ('日本', '#'),
      ('  ', ''),
    ]) {
      expect(sectionOf(foldForSorting(text)), section, reason: text);
    }
  });
}
