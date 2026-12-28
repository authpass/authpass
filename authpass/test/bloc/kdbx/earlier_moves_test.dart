import 'package:authpass/bloc/kdbx/earlier_moves.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx/vault_history.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../../util/kdbx3_fixture.dart';

void main() {
  final start = DateTime.utc(2026, 5, 11, 9);

  late KdbxFile file;
  late KdbxGroup work;
  late KdbxGroup museum;
  late KdbxGroup attic;

  void move(int day, KdbxObject object, KdbxGroup to) => withClock(
    Clock.fixed(start.add(Duration(days: day))),
    () => TreeChange.move([object], to),
  );

  Future<KdbxFile> reopen(KdbxFile file) async => KdbxFormat().read(
    await file.save(),
    kdbx3FixtureCredentials(),
  );

  KdbxGroup named(KdbxFile file, String name) => file.body.rootGroup
      .getAllGroups()
      .singleWhere((group) => group.name.get() == name);

  List<int> daysOf(KdbxObject object) => [
    for (final move in VaultHistory.movesOf(object)) ...[
      move.time.difference(start).inDays,
    ],
  ];

  setUp(() {
    withClock(Clock.fixed(start), () {
      file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      KdbxGroup create(String name) =>
          file.createGroup(parent: file.body.rootGroup, name: name);
      work = create('Work');
      museum = create('Harbour Museum');
      attic = create('Attic');
    });
  });

  test('a saved vault still has the earlier moves of a group', () async {
    final root = file.body.rootGroup;
    move(1, work, museum);
    expect(file.body.meta.customData.entries, isEmpty);
    move(2, work, attic);
    move(3, work, root);
    final saved = await reopen(file);
    final group = named(saved, 'Work');
    expect(VaultHistory.movesOf(group), [
      (time: start.add(const Duration(days: 1)), from: root.uuid),
      (time: start.add(const Duration(days: 2)), from: museum.uuid),
      (time: start.add(const Duration(days: 3)), from: attic.uuid),
    ]);
    expect(
      [
        for (final event in VaultHistory.of(saved).events) ...[
          if (event case ObjectsMoved(:final from?, :final to)) ...[
            (from.uuid, to.uuid),
          ],
        ],
      ],
      [
        (attic.uuid, root.uuid),
        (museum.uuid, attic.uuid),
        (root.uuid, museum.uuid),
      ],
    );
  });

  test('keeps the first and the last ones', () {
    for (var day = 1; day <= 15; day++) {
      move(day, work, day.isOdd ? museum : attic);
    }
    expect(EarlierMoves.of(work), hasLength(EarlierMoves.max));
    expect(daysOf(work), [1, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]);
  });

  test('notes nothing in a vault which keeps no older versions', () {
    file.body.meta.historyMaxItems.set(0);
    move(1, work, museum);
    move(2, work, attic);
    expect(file.body.meta.customData.entries, isEmpty);
    expect(daysOf(work), [2]);
  });

  test('doesn’t change the version of the format', () async {
    move(1, work, museum);
    move(2, work, attic);
    final saved = await reopen(file);
    expect((saved.header.version.major, saved.header.version.minor), (4, 0));
    expect(daysOf(named(saved, 'Work')), [1, 2]);
    expect(
      saved.body.meta.customData.lastModificationTime(
        earlierMovesKeyPrefix + work.uuid.uuid,
      ),
      isNull,
    );
  });

  test('newer notes win by their date in KDBX 4.1', () async {
    // Something with a date makes it 4.1.
    file.body.meta.customData['synthetic'] = 'value';
    file = await reopen(file);
    expect((file.header.version.major, file.header.version.minor), (4, 1));
    work = named(file, 'Work');
    museum = named(file, 'Harbour Museum');
    attic = named(file, 'Attic');
    move(1, work, museum);
    move(2, work, attic);
    final other = await reopen(file);
    move(3, work, museum);
    move(4, work, attic);
    // Without a date, the notes of this one would count.
    other.body.meta.settingsChanged.set(start.add(const Duration(days: 9)));
    file.merge(await reopen(other));
    expect(daysOf(work), [1, 2, 3, 4]);
  });

  test('another device gets them, and the newer ones win', () async {
    move(1, work, museum);
    final other = await reopen(file);
    move(2, work, attic);
    move(3, work, museum);
    final group = named(other, 'Work');
    move(4, group, other.body.rootGroup);
    move(5, group, named(other, 'Attic'));

    final incoming = await reopen(other);
    file.merge(incoming);
    other.merge(await reopen(file));
    expect(work.parent, attic);
    expect(daysOf(work), [1, 4, 5]);
    expect(daysOf(group), [1, 4, 5]);
  });

  test('ignores what it can’t read', () {
    move(1, work, museum);
    for (final notes in [
      '',
      '{}',
      '[1]',
      '[["a"]]',
      '[[1,2]]',
      '[[1,"a",3]]',
    ]) {
      file.body.meta.customData[earlierMovesKeyPrefix + work.uuid.uuid] = notes;
      expect(daysOf(work), [1], reason: notes);
    }
  });
}
