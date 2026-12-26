import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/text_sort.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:kdbx/kdbx.dart';

/// Finds entries by what somebody typed. All words have to be in an entry, but
/// not in the same field.
class EntrySearch {
  /// Searches only [fields], separated by commas, or all with a `*`. Usually,
  /// without them, it leaves out the hidden ones.
  EntrySearch(this.query, {String? fields})
    : _terms = foldForSorting(query)
          .split(CharConstants.space)
          .map(withoutScheme)
          .where((term) => term.isNotEmpty)
          .toList(growable: false),
      _all = fields == CharConstants.star,
      _fields = fields == null || fields == CharConstants.star
          ? null
          : {
              for (final field in fields.split(CharConstants.comma)) ...[
                KdbxKey(field.trim()),
              ],
            };

  final String query;
  final List<String> _terms;
  final bool _all;
  final Set<KdbxKey>? _fields;

  static final _scheme = RegExp(
    '^https?://', // NON-NLS
    caseSensitive: false,
    multiLine: true,
  );

  /// The website [url] as the rows show it. There can be several, one per line.
  static String withoutScheme(String url) =>
      url.replaceAll(_scheme, CharConstants.empty);

  static String _fold(KdbxKey key, StringValue? value) {
    final text = foldForSorting(value?.getText() ?? CharConstants.empty);
    return key == KdbxKeyCommon.URL ? withoutScheme(text) : text;
  }

  /// Searched even if somebody hides them, because they tell entries apart.
  static final _main = {
    KdbxKeyCommon.TITLE,
    KdbxKeyCommon.USER_NAME,
    KdbxKeyCommon.URL,
  };

  /// What people see in [entry]. The rest is hidden, or only means something
  /// to programs.
  static Map<KdbxKey, String> usualFields(KdbxEntry entry) => {
    for (final MapEntry(:key, :value) in entry.stringEntries) ...{
      if (value is PlainValue &&
          !KdbxPasskey.isField(key) &&
          !KdbxTotp.fields.contains(key) &&
          key != KdbxTotp.settings) ...{
        key: _fold(key, value),
      },
    },
  };

  Iterable<MapEntry<KdbxKey, String>> _searched(EntryViewModel vm) {
    final fields = _fields;
    if (fields == null && !_all) {
      return vm.usualFields.entries.followedBy([
        for (final key in _main) ...[
          // Read each time, to not keep something hidden in memory.
          if (vm.entry.getString(key) case final ProtectedValue value) ...[
            MapEntry(key, _fold(key, value)),
          ],
        ],
      ]);
    }
    return vm.entry.stringEntries
        .where((field) => fields == null || fields.contains(field.key))
        .map((field) => MapEntry(field.key, _fold(field.key, field.value)));
  }

  static const _groupRank = 4;

  static int _rankOf(KdbxKey key, String text, String term) => switch (key) {
    KdbxKeyCommon.TITLE => text.startsWith(term) ? 0 : 1,
    KdbxKeyCommon.USER_NAME => 2,
    KdbxKeyCommon.URL => 3,
    // Below the name of the group, which the row shows.
    _ => 5,
  };

  /// How well [vm] fits, the best with 0. Null if it doesn't.
  int? _rank(EntryViewModel vm) {
    final fields = _searched(vm).toList(growable: false);
    var sum = 0;
    for (final term in _terms) {
      int? best;
      for (final MapEntry(:key, value: text) in fields) {
        if (text.contains(term)) {
          final rank = _rankOf(key, text, term);
          if (best == null || rank < best) {
            best = rank;
          }
        }
      }
      if ((best == null || best > _groupRank) && _isInGroup(vm, term)) {
        best = _groupRank;
      }
      if (best == null) {
        return null;
      }
      sum += best;
    }
    return sum;
  }

  static bool _isInGroup(EntryViewModel vm, String term) =>
      vm.foldedGroupNames.any((name) => name.contains(term));

  /// Those of [entries] which fit, the best first.
  List<EntryViewModel> filter(List<EntryViewModel> entries) {
    final found = [
      for (final vm in entries) ...[
        if (_rank(vm) case final rank?) ...[(rank, vm)],
      ],
    ];
    found.sort((a, b) {
      final byRank = a.$1.compareTo(b.$1);
      return byRank != 0 ? byRank : a.$2.compareTo(b.$2);
    });
    return [
      for (final (_, vm) in found) ...[vm],
    ];
  }

  /// The field which made [vm] fit, unless its title, username or group say so
  /// themselves.
  KdbxKey? reason(EntryViewModel vm) {
    final fields = _searched(vm).toList(growable: false);
    for (final term in _terms) {
      final keys = [
        for (final MapEntry(:key, value: text) in fields) ...[
          if (text.contains(term)) ...[key],
        ],
      ];
      final isVisible =
          keys.any(
            (key) =>
                (key == KdbxKeyCommon.TITLE ||
                    key == KdbxKeyCommon.USER_NAME) &&
                vm.entry.getString(key) is PlainValue,
          ) ||
          _isInGroup(vm, term);
      if (!isVisible && keys.isNotEmpty) {
        return keys.contains(KdbxKeyCommon.URL)
            ? KdbxKeyCommon.URL
            : keys.first;
      }
    }
    return null;
  }

  /// Where the words are in [text], from the start and without overlaps.
  List<(int start, int end)> matchesIn(String text) => findFolded(text, _terms);
}
