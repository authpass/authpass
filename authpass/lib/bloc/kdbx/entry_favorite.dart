import 'package:authpass/utils/constants.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Marks the favorites. Strongbox uses the same tag for its favorites, and
/// KeePassXC sets it for those which it imports, so it must stay as it is and
/// never be translated.
@NonNls
const favoriteTag = 'Favorite';

/// KeePass writes a semicolon, KeePassXC a comma.
final _separators = RegExp('[,;]');

@NonNls
const _separator = ';';

extension EntryFavorite on KdbxEntry {
  List<String> get _tags => [
    for (final tag in (tags.get() ?? CharConstants.empty).split(
      _separators,
    )) ...[
      if (tag.trim() case final name when name.isNotEmpty) ...[name],
    ],
  ];

  /// All tags but the one for favorites.
  List<String> get otherTags => [
    ..._tags.where((tag) => !_isFavoriteTag(tag)),
  ];

  bool get isFavorite =>
      // Most entries have no tags, and the list asks all of them.
      tags.get()?.isNotEmpty == true && _tags.any(_isFavoriteTag);

  /// Adds or removes the tag, and leaves all others as they are. Does nothing
  /// if this wouldn't change.
  void setFavorite(bool favorite) {
    if (favorite == isFavorite) {
      return;
    }
    tags.set(
      [
        ...otherTags,
        if (favorite) ...[favoriteTag],
      ].join(_separator),
    );
  }
}

/// Somebody who typed the tag in another app may have written it differently.
bool _isFavoriteTag(String tag) =>
    tag.toLowerCase() == favoriteTag.toLowerCase();

/// For the import, which adds tags to those which are there.
extension EntryTagNames on KdbxEntry {
  List<String> get tagNames => _tags;
}

String joinTagNames(Iterable<String> names) => names.join(_separator);
