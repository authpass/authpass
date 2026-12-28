import 'dart:math';

import 'package:authpass/utils/passphrase.dart';
import 'package:charcode/ascii.dart';
import 'package:charcode/html_entity.dart';
import 'package:collection/collection.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// What a new password is made of.
class PasswordRecipe {
  const PasswordRecipe({
    this.isWords = false,
    this.length = 20,
    this.characterSets = standardCharacterSets,
  });

  static const minLength = 5;

  /// Much more would take too long to show.
  static const maxLength = 10000;

  static const standardCharacterSets = {
    CharacterSet.alphabetAsciiLowerCase,
    CharacterSet.alphabetAsciiUpperCase,
    CharacterSet.numeric,
    CharacterSet.specialCharacters,
  };

  /// Whether it is a few words. Then the rest is only for later.
  final bool isWords;
  final int length;

  /// Never empty.
  final Set<CharacterSet> characterSets;

  PasswordRecipe copyWith({
    bool? isWords,
    int? length,
    Set<CharacterSet>? characterSets,
  }) => PasswordRecipe(
    isWords: isWords ?? this.isWords,
    length: length ?? this.length,
    characterSets: characterSets ?? this.characterSets,
  );

  String generate() => isWords
      // Some websites don't take a space.
      ? Passphrase.draw().words.join('-') // NON-NLS
      : PasswordGenerator.singleton().generatePassword(
          CharacterSetCollection(characterSets.toList()),
          length,
        );

  /// For a login that is saved before its website has accepted the password.
  /// Many websites refuse some symbols and letters, and some a long password.
  String generateForWebsite({int? minLength, int? maxLength}) {
    if (isWords) {
      final words = generate();
      if (words.length >= (minLength ?? 0) &&
          words.length <= (maxLength ?? words.length)) {
        return words;
      }
      // The character settings are inactive in word mode. They might still
      // describe a short PIN from before the person switched to words.
      return const PasswordRecipe().generateForWebsite(
        minLength: minLength,
        maxLength: maxLength,
      );
    }
    final sets = [
      for (final set in characterSets) ...[
        if (set == CharacterSet.specialCharacters) ...[
          CharacterSet.websiteSymbols,
        ] else if (set != CharacterSet.alphabetUmlauts) ...[
          set,
        ],
      ],
    ];
    final least = max(length, minLength ?? length);
    return PasswordGenerator.singleton().generatePassword(
      sets.isEmpty ? CharacterSet.alphaNumeric : CharacterSetCollection(sets),
      min(least, maxLength ?? least),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PasswordRecipe &&
      isWords == other.isWords &&
      length == other.length &&
      const SetEquality<CharacterSet>().equals(
        characterSets,
        other.characterSets,
      );

  @override
  int get hashCode => Object.hash(
    isWords,
    length,
    const SetEquality<CharacterSet>().hash(characterSets),
  );
}

class PasswordGenerator {
  factory PasswordGenerator.singleton() => _instance;
  PasswordGenerator._();

  static final _instance = PasswordGenerator._();
  final _random = Random.secure();

  /// Every set of a [CharacterSetCollection] appears if the [length] allows it,
  /// because many websites ask for a digit or a symbol. Drawing all of it again
  /// keeps the remaining passwords equally likely.
  String generatePassword(CharacterSet characterSet, int length) {
    final max = characterSet.length;
    final sets = characterSet is CharacterSetCollection
        // Nothing of an empty one can ever appear.
        ? characterSet.sets.where((set) => set.length > 0).toList()
        : const <CharacterSet>[];
    while (true) {
      final codes = List.generate(
        length,
        (i) => characterSet[_random.nextInt(max)],
      );
      if (length < sets.length ||
          sets.every((set) => codes.any(set.contains))) {
        return String.fromCharCodes(codes);
      }
    }
  }
}

abstract class CharacterSet {
  const CharacterSet();

  static const alphabetAsciiLowerCase = CharacterRange($a, $z);
  static const alphabetAsciiUpperCase = CharacterRange($A, $Z);
  static const numeric = CharacterRange($0, $9);
  static const alphabetUmlauts = CharacterRange($Agrave, $yuml);
  // CharacterString('äüößÄÜÖ');
  @NonNls
  static const specialCharacters = CharacterString(
    r'''@%+\/$'!#^?:,.(){}[]~-_''',
  );

  /// The part of [specialCharacters] that almost every website takes.
  @NonNls
  static const websiteSymbols = CharacterString(r'!@#$%*?-_.');

  /// keys used for persisting user selection for default password generator.
  @NonNls
  static const selectableCharacterSets = {
    'alphabetAsciiLowerCase': alphabetAsciiLowerCase,
    'alphabetAsciiUpperCase': alphabetAsciiUpperCase,
    'numeric': numeric,
    'alphabetUmlauts': alphabetUmlauts,
    'specialCharacters': specialCharacters,
  };

  static const alphaNumeric = CharacterSetCollection([
    alphabetAsciiLowerCase,
    alphabetAsciiUpperCase,
    numeric,
  ]);

  int operator [](int pos);

  int get length;

  bool contains(int charCode) {
    for (var i = 0; i < length; i++) {
      if (this[i] == charCode) {
        return true;
      }
    }
    return false;
  }

  CharacterSet operator +(CharacterSet other) =>
      CharacterSetCollection([this, other]);

  static String characterSetIdFor(CharacterSet set) => selectableCharacterSets
      .entries
      .firstWhere((entry) => entry.value == set)
      .key;

  /// Leaves out ids which this version doesn't know.
  static Set<CharacterSet> characterSetFromIds(Iterable<String> ids) => {
    for (final id in ids) ...{?selectableCharacterSets[id]},
  };
}

class CharacterSetCollection extends CharacterSet {
  const CharacterSetCollection(this.sets);

  final List<CharacterSet> sets;

  @override
  int operator [](int pos) {
    var i = pos;
    for (final set in sets) {
      if (i < set.length) {
        return set[i];
      }
      i -= set.length;
    }
    throw RangeError('Unable to find $pos ($i items after last index).');
  }

  @override
  int get length => sets.fold(0, (prev, set) => prev + set.length);
}

class CharacterRange extends CharacterSet {
  const CharacterRange(this.charCodeStart, this.charCodeEnd);

  final int charCodeStart;
  final int charCodeEnd;

  @override
  int operator [](int pos) {
    final ret = charCodeStart + pos;
    if (ret > charCodeEnd) {
      throw RangeError(
        'Out of range. $pos (vs. $charCodeStart to $charCodeEnd)',
      );
    }
    return ret;
  }

  @override
  int get length => charCodeEnd - charCodeStart + 1;
}

class CharacterString extends CharacterSet {
  const CharacterString(this._string);

  final String _string;

  @override
  int operator [](int pos) => _string.codeUnitAt(pos);

  @override
  int get length => _string.length;
}
