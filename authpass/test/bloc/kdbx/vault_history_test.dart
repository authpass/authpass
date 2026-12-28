import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx/vault_history.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../../util/kdbx3_fixture.dart';

void main() {
  final start = DateTime.utc(2026, 5, 11, 9);
  DateTime day(int day) => start.add(Duration(days: day));

  late KdbxFile file;
  late KdbxGroup work;
  late KdbxGroup museum;

  T at<T>(int onDay, T Function() change) =>
      withClock(Clock.fixed(day(onDay)), () {
        final result = change();
        file.markClean(file.dirtyObjects);
        return result;
      });

  KdbxEntry add(String title, [KdbxGroup? group]) {
    final parent = group ?? work;
    final entry = KdbxEntry.create(file, parent);
    parent.addEntry(entry);
    return entry..setString(KdbxKeyCommon.TITLE, PlainValue(title));
  }

  void setPassword(KdbxEntry entry, String value) => entry.setString(
    KdbxKeyCommon.PASSWORD,
    ProtectedValue.fromString(value),
  );

  List<VaultEvent> events() => VaultHistory.of(file).events;

  setUp(() {
    withClock(Clock.fixed(start), () {
      file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final root = file.body.rootGroup;
      work = file.createGroup(parent: root, name: 'Work');
      museum = file.createGroup(parent: root, name: 'Harbour Museum');
      file
        ..getRecycleBinOrCreate()
        ..markClean(file.dirtyObjects);
    });
  });

  test('a new vault has no history', () => expect(events(), isEmpty));

  test('keeps the order of what happened in the same second', () {
    final entry = at(1, () => add('Bank')..let(setPassword, 'first'));
    at(2, () => setPassword(entry, 'second'));
    at(
      2,
      () => TreeChange.useAgain(entry, entry.versions.first, [
        const FieldPart(KdbxKeyCommon.PASSWORD),
      ]),
    );
    final changes = events().whereType<EntryChanged>().toList();
    expect(changes, hasLength(2));
    expect(changes.first.after, entry);
    expect(changes.first.id, isNot(changes.last.id));
  });

  test('has what happened, the last one first', () {
    final entry = at(1, () => add('Bank')..let(setPassword, 'first'));
    at(2, () => setPassword(entry, 'second'));
    at(3, () => TreeChange.move([entry], museum));
    at(4, () => TreeChange.trash([entry]));

    final [trashed, moved, changed, added] = events();
    expect(added, isA<EntriesAdded>());
    expect(added.time, day(1));
    changed as EntryChanged;
    expect(changed.time, day(2));
    expect(changed.parts, const [FieldPart(KdbxKeyCommon.PASSWORD)]);
    expect(
      changed.before.getString(KdbxKeyCommon.PASSWORD)?.getText(),
      'first',
    );
    moved as ObjectsMoved;
    expect((moved.from, moved.to), (work, museum));
    expect(moved.time, day(3));
    trashed as ObjectsMoved;
    expect(trashed.isTrashed, isTrue);
    expect(trashed.from, museum);
    expect(trashed.time, day(4));
  });

  test('knows what came out of the trash', () {
    final entry = at(1, () => add('Bank'));
    at(2, () => TreeChange.trash([entry]));
    at(3, () => TreeChange.restore([entry]));
    final event = events().first as ObjectsMoved;
    expect(event.isRestored, isTrue);
    expect(event.isTrashed, isFalse);
    expect(event.to, work);
  });

  test('puts together what was added, moved or deleted at once', () async {
    final entries = at(
      1,
      () => [
        for (final title in 'abc'.split('')) ...[add(title)],
      ],
    );
    final other = at(2, () => add('d'));
    at(3, () => TreeChange.move(entries, museum));
    expect((events().first as ObjectsMoved).objects, entries);
    expect(events().whereType<EntriesAdded>().map((e) => e.objects), [
      [other],
      entries,
    ]);

    at(4, () => TreeChange.trash([museum]));
    // Only what was in a saved vault leaves something behind.
    file = await KdbxFormat().read(
      await file.save(),
      kdbx3FixtureCredentials(),
    );
    at(5, () => file.deletePermanently(file.recycleBin!.groups.single));
    // There is nothing left of them but their number.
    expect((events().first as DeletedForGood).count, 4);
    expect(events().skip(1).single.objects.single.uuid, other.uuid);
  });

  test('says nothing about a star, but about tags and icons', () {
    final entry = at(1, () => add('Bank'));
    at(2, () => entry.setFavorite(true));
    expect(events(), hasLength(1));
    at(3, () => entry.tags.set('Favorite;Home'));
    at(4, () => entry.icon.set(KdbxIcon.Book));
    final [icon, tags, _] = events();
    expect((icon as EntryChanged).parts, const [IconPart()]);
    expect((tags as EntryChanged).parts, const [TagsPart()]);

    const TagsPart().copy(tags.before, entry);
    expect(entry.otherTags, isEmpty);
    expect(entry.isFavorite, isTrue);
  });

  test('has the events of one entry, also with its group', () {
    final (bank, _) = at(1, () => (add('Bank'), add('Shop', museum)));
    at(2, () => TreeChange.trash([work]));
    final about = VaultHistory.of(file).about(bank);
    expect(about.first.objects, [work]);
    expect(about, hasLength(2));
  });

  test('finds an event again after something else happened', () {
    final entry = at(1, () => add('Bank')..let(setPassword, 'first'));
    at(2, () => setPassword(entry, 'second'));
    final id = events().first.id;
    at(3, () => setPassword(entry, 'third'));
    expect(events().map((event) => event.id).toList().indexOf(id), 1);
  });

  test('is fast for a large vault', () {
    at(1, () {
      for (var i = 0; i < 1500; i++) {
        setPassword(add('Entry $i'), 'first');
      }
    });
    final entries = file.body.rootGroup.getAllEntries();
    for (var i = 2; i < 12; i++) {
      at(i, () {
        for (final entry in entries) {
          setPassword(entry, 'password $i');
        }
      });
    }
    final watch = Stopwatch()..start();
    final count = events().length;
    expect(count, 1500 * 10 + 1);
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });
}

extension on KdbxEntry {
  void let(void Function(KdbxEntry, String) set, String value) =>
      set(this, value);
}
