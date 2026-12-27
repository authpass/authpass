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
  'σ': 'ς',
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

/// Where any of [terms], from [foldForSorting], is in [text]. From the start
/// and without overlaps.
List<(int start, int end)> findFolded(String text, Iterable<String> terms) {
  // Folding can make a letter longer or shorter, so this remembers for every
  // unit of the result where it came from.
  final folded = StringBuffer();
  final starts = <int>[];
  final ends = <int>[];
  var offset = 0;
  for (final rune in text.runes) {
    final letter = String.fromCharCode(rune);
    final end = offset + letter.length;
    if (_isMark(rune)) {
      // It belongs to the letter before it.
      if (ends.isNotEmpty) {
        ends.last = end;
      }
    } else {
      for (final lower in letter.toLowerCase().runes) {
        if (_isMark(lower)) {
          continue;
        }
        final plain = _replacements[lower] ?? String.fromCharCode(lower);
        folded.write(plain);
        for (var i = 0; i < plain.length; i++) {
          starts.add(offset);
          ends.add(end);
        }
      }
    }
    offset = end;
  }
  final haystack = folded.toString();
  final found = [
    for (final term in terms) ...[
      if (term.isNotEmpty) ...[
        for (final match in term.allMatches(haystack)) ...[
          (starts[match.start], ends[match.end - 1]),
        ],
      ],
    ],
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final merged = <(int, int)>[];
  for (final (start, end) in found) {
    if (merged.isNotEmpty && start <= merged.last.$2) {
      final (from, to) = merged.last;
      merged.last = (from, end > to ? end : to);
    } else {
      merged.add((start, end));
    }
  }
  return merged;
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
