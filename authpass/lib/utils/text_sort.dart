import 'package:authpass/utils/constants.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The plain letters which stand for those with accents in a sorted list.
///
/// Some languages put a few of them elsewhere, for example Swedish the "å"
/// after the "z". One order for everybody is still better than having all of
/// them after the "z".
@NonNls
const _plainLetters = {
  'a': 'àáâãäåāăąạảấầẩẫậắằẳẵặ',
  'ae': 'æ',
  'c': 'çćĉċč',
  'd': 'ďđð',
  'e': 'èéêëēĕėęěẹẻẽếềểễệ',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįıỉị',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľŀł',
  'n': 'ñńņňŉ',
  'o': 'òóôõöøōŏőơọỏốồổỗộớờởỡợ',
  'oe': 'œ',
  'r': 'ŕŗř',
  's': 'śŝşšșſ',
  'ss': 'ß',
  't': 'ţťŧț',
  'u': 'ùúûüũūŭůűųưụủứừửữự',
  'w': 'ŵ',
  'y': 'ýÿŷỳỵỷỹ',
  'z': 'źżž',
  'α': 'ά',
  'ε': 'έ',
  'η': 'ή',
  'ι': 'ίϊΐ',
  'ο': 'ό',
  'υ': 'ύϋΰ',
  'ω': 'ώ',
  'е': 'ёѐ',
};

final _replacements = {
  for (final MapEntry(key: plain, value: accented)
      in _plainLetters.entries) ...{
    for (final rune in accented.runes) ...{rune: plain},
  },
};

/// The combining marks, which some systems write after the plain letter.
bool _isMark(int rune) => rune >= 0x300 && rune <= 0x36f;

/// [text] in lower case and without accents, to compare it with others.
String foldForSorting(String text) {
  final lower = text.trim().toLowerCase();
  if (lower.codeUnits.every((unit) => unit < 0x80)) {
    return lower;
  }
  final result = StringBuffer();
  for (final rune in lower.runes) {
    if (_isMark(rune)) {
      continue;
    }
    result.write(_replacements[rune] ?? String.fromCharCode(rune));
  }
  return result.toString();
}

/// Alphabets with few enough letters to have a heading for each.
final _alphabetLetter = RegExp(
  r'^(?=\p{L})[\p{Script=Latin}\p{Script=Greek}\p{Script=Cyrillic}'
  r'\p{Script=Hebrew}\p{Script=Arabic}\p{Script=Armenian}'
  r'\p{Script=Georgian}]',
  unicode: true,
);

/// The heading for everything which doesn't start with a letter.
@NonNls
const otherSection = '#';

/// The letter under which [folded], of [foldForSorting], is found in a sorted
/// list, or [otherSection]. Empty if there is no text.
String sectionOf(String folded) => folded.isEmpty
    ? CharConstants.empty
    : _alphabetLetter.stringMatch(folded)?.toUpperCase() ?? otherSection;
