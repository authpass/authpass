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
      ('Έλληνας', 'ελληνασ'),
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

  test('found parts are those of the original text', () {
    for (final (text, terms, marked) in [
      ('GitHub', ['hub'], 'Git[Hub]'),
      ('Öffi', ['offi'], '[Öffi]'),
      // Written as "O" and a mark.
      ('My O\u0308ffi', ['o'], 'My [O\u0308]ffi'),
      // One letter which counts as two, and the other way round.
      ('Straße 1', ['strass'], '[Straß]e 1'),
      ('Æon b', ['on'], 'Æ[on] b'),
      ('İstanbul', ['stan'], 'İ[stan]bul'),
      ('🏦 Bank', ['bank'], '🏦 [Bank]'),
      ('banana', ['ana', 'nan'], 'b[anan]a'),
      ('ΟΔΟΣ', ['οδος'], '[ΟΔΟΣ]'),
      ('Bank', <String>[], 'Bank'),
      ('Bank', ['x', ''], 'Bank'),
    ]) {
      final result = StringBuffer();
      var end = 0;
      for (final (from, to) in findFolded(
        text,
        terms.map(foldForSorting),
      )) {
        result.write(
          '${text.substring(end, from)}[${text.substring(from, to)}]',
        );
        end = to;
      }
      result.write(text.substring(end));
      expect('$result', marked, reason: text);
    }
  });
}
