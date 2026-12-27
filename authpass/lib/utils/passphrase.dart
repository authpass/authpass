import 'dart:math';

import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/passphrase_words.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Words drawn at random, which are a password together.
class Passphrase {
  Passphrase(Iterable<String> words) : words = List.unmodifiable(words);

  /// Five words are worth 55 bits: as much as people have learned by typing
  /// them now and then, and too much to try with the slow Argon2 of a vault.
  factory Passphrase.draw([Random? random]) {
    final source = random ?? Random.secure();
    final words = <String>{};
    while (words.length < length) {
      words.add(passphraseWords[source.nextInt(passphraseWords.length)]);
    }
    return Passphrase(words);
  }

  static const length = 5;

  final List<String> words;

  String get password => words.join(CharConstants.space);

  /// Compares what was typed so far. Capital letters and more spaces don't make
  /// a word wrong. But the vault only opens with exactly the [password], so
  /// that is needed in the end, or somebody would learn something which doesn't
  /// work.
  PassphraseCheck check(String typed) {
    final parts = typed.trim().toLowerCase().split(_spaces);
    final right = <int>{};
    int? wrong;
    for (final (index, part) in parts.indexed) {
      if (part.isEmpty) {
        continue;
      }
      final word = index < words.length ? words[index] : null;
      if (part == word) {
        right.add(index);
      } else if (word == null ||
          index < parts.length - 1 ||
          !word.startsWith(part)) {
        wrong ??= index;
      }
    }
    return PassphraseCheck._(
      right: right,
      wrong: wrong,
      isInexact: wrong == null && !password.startsWith(typed),
      isComplete: typed == password,
    );
  }

  @NonNls
  static final _spaces = RegExp(r'\s+');
}

class PassphraseCheck {
  const PassphraseCheck._({
    required this.right,
    required this.wrong,
    required this.isInexact,
    required this.isComplete,
  });

  /// The positions of the words which were typed right.
  final Set<int> right;

  /// The first position which can't become right by typing on. The number of
  /// words if there are too many.
  final int? wrong;

  /// Whether the words are right so far, but written in another way.
  final bool isInexact;

  /// Whether it is exactly the password.
  final bool isComplete;
}
