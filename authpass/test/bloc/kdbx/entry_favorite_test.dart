import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../../util/kdbx3_fixture.dart';

void main() {
  KdbxEntry entry({String? tags}) {
    final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    file.body.rootGroup.addEntry(entry);
    if (tags != null) {
      entry.tags.set(tags);
    }
    return entry;
  }

  test('a new entry is no favorite', () {
    expect(entry().isFavorite, isFalse);
    expect(entry(tags: '').isFavorite, isFalse);
  });

  test('the tag of other apps makes a favorite', () {
    for (final tags in [
      'Favorite',
      'favorite',
      'Work;Favorite',
      'Favorite,Work',
      'Work; Favorite ;Home',
    ]) {
      expect(entry(tags: tags).isFavorite, isTrue, reason: tags);
    }
    for (final tags in ['Favorites', 'My Favorite', 'Work']) {
      expect(entry(tags: tags).isFavorite, isFalse, reason: tags);
    }
  });

  test('marking keeps all other tags', () {
    final marked = entry(tags: 'Work,Two words')..setFavorite(true);
    expect(marked.tags.get(), 'Work;Two words;Favorite');
    marked.setFavorite(false);
    expect(marked.tags.get(), 'Work;Two words');
  });

  test('marking without other tags', () {
    final marked = entry()..setFavorite(true);
    expect(marked.tags.get(), 'Favorite');
    marked.setFavorite(false);
    expect(marked.isFavorite, isFalse);
    expect(marked.tags.get() ?? '', isEmpty);
  });

  test('removing finds every spelling', () {
    final marked = entry(tags: 'favorite;Work;Favorite')..setFavorite(false);
    expect(marked.tags.get(), 'Work');
  });

  test('nothing is written without a change', () {
    final marked = entry(tags: 'Work, favorite')..setFavorite(true);
    expect(marked.tags.get(), 'Work, favorite');
    final other = entry(tags: 'Work, Home')..setFavorite(false);
    expect(other.tags.get(), 'Work, Home');
  });

  test('the mark is saved with the vault', () async {
    final file = (entry()..setFavorite(true)).file;
    final opened = await KdbxFormat().read(
      await file.save(),
      kdbx3FixtureCredentials(),
    );
    expect(opened.body.rootGroup.entries.single.isFavorite, isTrue);
  });
}
