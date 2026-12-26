import 'dart:math';

import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:zxcvbn/zxcvbn.dart';

/// How hard a master password is to guess, in words.
///
/// The steps are higher than those of zxcvbn, which are meant for websites.
/// Somebody who has the file of a vault can try as often as they like.
enum PasswordStrength {
  weak(0),
  fair(9),
  good(12),
  strong(16);

  const PasswordStrength(this._digits);

  /// From how many guesses on, as a power of ten.
  final int _digits;

  static PasswordStrength _of(double digits) =>
      values.lastWhere((strength) => digits >= strength._digits);
}

/// Why a password is easier to guess than its length suggests.
enum PasswordWeakness { commonWords, repeats, rows, dates }

/// What there is to say about a password without repeating it.
class PasswordRating {
  const PasswordRating({
    required this.strength,
    required this.length,
    required this.weaknesses,
  });

  final PasswordStrength strength;
  final int length;
  final Set<PasswordWeakness> weaknesses;

  /// Null for an empty [password]. The [known] words are easy to guess too,
  /// for example the name of the vault.
  static PasswordRating? of(String password, {List<String> known = const []}) {
    if (password.isEmpty) {
      return null;
    }
    final result = _evaluate(password, known);
    return PasswordRating(
      strength: PasswordStrength._of(result.guesses_log10),
      length: password.runes.length,
      weaknesses: {
        for (final match in result.sequence as List<dynamic>) ...{
          ?_weakness(match['pattern'] as String?),
        },
      },
    );
  }

  static PasswordWeakness? _weakness(@NonNls String? pattern) =>
      switch (pattern) {
        'dictionary' => PasswordWeakness.commonWords, // NON-NLS
        'repeat' => PasswordWeakness.repeats, // NON-NLS
        'sequence' || 'spatial' => PasswordWeakness.rows, // NON-NLS
        'regex' || 'date' => PasswordWeakness.dates, // NON-NLS
        _ => null,
      };
}

/// Whether a website doesn't have to be broken into to find this [password].
bool isEasyToGuess(String password) =>
    _evaluate(password, const []).guesses_log10 < 6;

final _zxcvbn = Zxcvbn();

/// More takes long, and even fails from about 300 characters on.
const _maxLength = 100;

Result _evaluate(String password, List<String> known) => _zxcvbn.evaluate(
  password.substring(0, min(password.length, _maxLength)),
  userInputs: known,
);
