import 'dart:math';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx/vault_rollback.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;

import '../../util/kdbx3_fixture.dart';

void main() {
  final start = DateTime.utc(2026, 5, 11, 9);
  DateTime day(int day) => start.add(Duration(days: day));

  late KdbxFile file;
  late KdbxGroup root;
  late KdbxGroup work;
  late KdbxGroup museum;

  T at<T>(int onDay, T Function() change) =>
      withClock(Clock.fixed(day(onDay)), () {
        final result = change();
        file.markClean(file.dirtyObjects);
        return result;
      });

  void setPassword(KdbxEntry entry, String value) => entry.setString(
    KdbxKeyCommon.PASSWORD,
    ProtectedValue.fromString(value),
  );

  String? password(KdbxEntry entry) =>
      entry.getString(KdbxKeyCommon.PASSWORD)?.getText();

  KdbxEntry add(KdbxGroup group, String title) {
    final entry = KdbxEntry.create(file, group);
    group.addEntry(entry);
    entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
    setPassword(entry, 'first');
    return entry;
  }

  VaultRollback before(int onDay) => VaultRollback.of(file, day(onDay));

  setUp(() {
    withClock(Clock.fixed(start), () {
      file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      root = file.body.rootGroup;
      work = file.createGroup(parent: root, name: 'Work');
      museum = file.createGroup(parent: root, name: 'Harbour Museum');
      file
        ..getRecycleBinOrCreate()
        ..markClean(file.dirtyObjects);
    });
  });

  test('takes everything back in one step, and undoes that', () {
    final (bank, mail, tickets) = at(
      1,
      () => (add(work, 'Bank'), add(work, 'Mail'), add(work, 'Tickets')),
    );
    at(2, () => setPassword(bank, 'second'));
    at(5, () => setPassword(bank, 'third'));
    at(5, () => TreeChange.trash([mail]));
    at(6, () => TreeChange.move([tickets], museum));
    final shop = at(7, () => add(museum, 'Shop'));

    final rollback = before(5);
    expect(rollback.restored, [(object: mail, to: work)]);
    expect(rollback.moved, [(object: tickets, to: work)]);
    expect(rollback.trashed, [shop]);
    expect(rollback.values.single.entry, bank);
    expect(rollback.deletedForGood, 0);
    expect(rollback.isMasterPasswordNewer, isFalse);

    final change = at(8, rollback.apply);
    expect(password(bank), 'second');
    expect(mail.parent, work);
    expect(tickets.parent, work);
    expect(shop.isInRecycleBin(), isTrue);

    expect(change.undo(), isTrue);
    expect(password(bank), 'third');
    expect(mail.isInRecycleBin(), isTrue);
    expect(tickets.parent, museum);
    expect(shop.parent, museum);
  });

  test('can be taken back later, too', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => setPassword(bank, 'second'));
    at(3, () => before(2).apply());
    expect(password(bank), 'first');
    at(4, () => before(3).apply());
    expect(password(bank), 'second');
  });

  test('has nothing left to do after going back', () {
    final (mail, tickets) = at(
      1,
      () => (add(work, 'Mail'), add(work, 'Tickets')),
    );
    at(5, () => TreeChange.trash([mail]));
    at(6, () => TreeChange.move([tickets], museum));
    final change = at(7, () => before(5).apply());
    expect(before(5).isEmpty, isTrue);
    // It still knows what was in between.
    expect(before(7).trashed, isEmpty);
    expect(before(7).outside, [mail]);
    expect(before(7).moved, [(object: tickets, to: museum)]);

    at(8, change.undo);
    expect(before(8).isEmpty, isFalse);
    expect(before(5).restored, [(object: mail, to: work)]);
    expect(before(5).moved, [(object: tickets, to: work)]);
  });

  test('doesn’t delete what was in the trash for a moment', () {
    final bank = at(1, () => add(work, 'Bank'));
    final mail = at(1, () => add(museum, 'Mail'));
    final change = at(5, () => TreeChange.trash([bank, museum]));
    at(6, change.undo);
    expect(bank.parent, work);
    expect(mail.isInRecycleBin(), isFalse);
    expect(before(4).isEmpty, isTrue);
  });

  test('an older expiry date gets saved', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () {
      bank.modify(() {
        bank.times.expires.set(true);
        bank.times.expiryTime.set(day(100));
      });
    });
    expect(before(2).values.single.parts, const [ExpiryPart()]);
    withClock(Clock.fixed(day(3)), () => before(2).apply());
    expect(ExpiryPart.of(bank), isNull);
    expect(bank.isDirty, isTrue);
    expect(ExpiryPart.of(bank.history.last), day(100));
  });

  test('an older icon comes back, and the newer one with undo', () {
    final bank = at(1, () => add(work, 'Bank'));
    final picture = KdbxCustomIcon(
      uuid: KdbxUuid.random(),
      data: Uint8List.fromList([1, 2, 3]),
    );
    at(2, () => bank.customIcon = picture);
    final change = at(3, () => before(2).apply());
    expect(bank.customIcon, isNull);
    expect(at(4, change.undo), isTrue);
    expect(bank.customIcon?.uuid, picture.uuid);

    at(5, () => bank.customIcon = null);
    at(6, () => bank.icon.set(KdbxIcon.Star));
    expect(before(6).values.single.parts, const [IconPart()]);
  });

  test('new groups go to the trash with what is in them', () {
    final bank = at(1, () => add(work, 'Bank'));
    final (import, inner) = at(3, () {
      final import = file.createGroup(parent: root, name: 'Import');
      final inner = file.createGroup(parent: import, name: 'Inner');
      add(inner, 'Shop');
      return (import, inner);
    });
    expect(before(2).trashed, [import]);

    // What is older leaves first.
    at(4, () => TreeChange.move([bank], inner));
    expect(before(2).trashed, [import]);
    final change = at(5, () => before(2).apply());
    expect(bank.parent, work);
    expect(import.isInRecycleBin(), isTrue);
    expect(at(6, change.undo), isTrue);
    expect(bank.parent, inner);
    expect(import.parent, root);
  });

  test('nothing goes to the trash without a proof', () {
    file.body.meta.historyMaxItems.set(0);
    final bank = at(1, () => add(work, 'Bank'));
    final change = at(5, () => TreeChange.trash([bank]));
    at(6, change.undo);
    expect(before(4).isEmpty, isTrue);
    expect(before(4).keepsVersions, isFalse);
  });

  test('keeps each version only once', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => setPassword(bank, 'second'));
    withClock(Clock.fixed(day(3)), () {
      TreeChange.move([bank], museum);
      TreeChange.useAgain(bank, bank.versions.first, const [
        FieldPart(KdbxKeyCommon.PASSWORD),
      ]);
    });
    expect(bank.versions.map(password), ['first', 'second', 'first']);
  });

  test('nothing old follows a new group into the trash', () {
    final bank = at(1, () => add(work, 'Bank'));
    final finance = at(3, () {
      final finance = file.createGroup(parent: root, name: 'Finance');
      TreeChange.move([work], finance);
      return finance;
    });
    final money = at(4, () {
      final money = file.createGroup(parent: root, name: 'Money');
      // Another app doesn't keep the move before this one.
      file.move(work, money);
      return money;
    });
    final rollback = before(2);
    expect(rollback.trashed, [finance]);
    expect(rollback.moved, isEmpty);
    expect(rollback.unplaced, [work]);
    at(5, rollback.apply);
    expect(rollback.isComplete, isFalse);
    expect(work.parent, money);
    expect(bank.isInRecycleBin(), isFalse);

    // It wasn't in the trash either.
    at(6, () => TreeChange.move([work], root));
    at(7, () => TreeChange.restore([finance]));
    at(8, () => TreeChange.move([work], finance));
    at(9, () => TreeChange.trash([work]));
    at(10, () => before(2).apply());
    expect(work.parent, root);
    expect(bank.isInRecycleBin(), isFalse);
  });

  test('what is in a new group in the trash comes out', () {
    at(3, () {
      final first = file.createGroup(parent: root, name: 'First');
      TreeChange.move([work], first);
    });
    final second = at(4, () {
      final second = file.createGroup(parent: root, name: 'Second');
      file.move(work, second);
      return second;
    });
    at(5, () => TreeChange.trash([second]));
    final rollback = before(2);
    expect(rollback.restored, [(object: work, to: root)]);
    at(6, rollback.apply);
    expect(work.parent, root);
    // Nobody knows whether it was there.
    expect(rollback.isComplete, isFalse);
  });

  test('an entry gets back into a group whose own place is unknown', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(3, () => TreeChange.trash([bank]));
    KdbxGroup create(String name) => file.createGroup(parent: root, name: name);
    at(4, () => TreeChange.move([work], create('First')));
    at(5, () {
      final second = create('Second');
      file.move(work, second);
      TreeChange.trash([second]);
    });
    final rollback = before(2);
    expect(rollback.restored.toSet(), {
      (object: work, to: root),
      (object: bank, to: work),
    });
    at(6, rollback.apply);
    expect(bank.parent, work);
    expect(bank.isInRecycleBin(), isFalse);
    expect(rollback.isComplete, isFalse);
  });

  test('a group which was deleted before the one around it comes back', () {
    final projects = at(
      1,
      () => file.createGroup(parent: work, name: 'Projects'),
    );
    final bank = at(1, () => add(projects, 'Bank'));
    at(3, () => TreeChange.trash([projects]));
    at(4, () => TreeChange.trash([work]));
    final rollback = before(2);
    expect(rollback.restored.toSet(), {
      (object: work, to: root),
      (object: projects, to: work),
    });
    at(5, rollback.apply);
    expect(rollback.isComplete, isTrue);
    expect(work.parent, root);
    expect(projects.parent, work);
    expect(bank.isInRecycleBin(), isFalse);
  });

  test('a group in the way keeps the new one around it', () {
    final projects = at(
      1,
      () => file.createGroup(parent: work, name: 'Projects'),
    );
    final bank = at(1, () => add(projects, 'Bank'));
    KdbxGroup create(String name) => file.createGroup(parent: root, name: name);
    at(3, () => TreeChange.move([projects], create('Archive')));
    at(4, () => TreeChange.move([work], create('Parking')));
    at(5, () => file.move(work, projects));
    final rollback = before(2);
    expect(rollback.trashed.map((it) => (it as KdbxGroup).name.get()), [
      'Parking',
    ]);
    expect(rollback.unplaced, {work, projects});
    at(6, rollback.apply);
    expect(rollback.isComplete, isFalse);
    expect(bank.isInRecycleBin(), isFalse);
  });

  test('goes back twice, with a group or an entry without room', () {
    file.body.meta.historyMaxItems.set(2);
    final attic = at(0, () => file.createGroup(parent: root, name: 'Attic'));
    final bank = at(0, () => add(root, 'Bank'));
    at(0, () => setPassword(bank, 'second'));
    at(1, () => setPassword(bank, 'third'));
    at(1, () => setPassword(bank, 'fourth'));
    expect(bank.history, hasLength(2));

    at(2, () => TreeChange.move([work, bank], museum));
    at(4, () => TreeChange.move([work, bank], attic));
    at(6, () => before(4).apply());
    expect([work.parent, bank.parent], [museum, museum]);
    expect(before(4).isEmpty, isTrue);
    final rollback = before(2);
    at(7, rollback.apply);
    expect([work.parent, bank.parent], [root, root]);
    expect(rollback.isComplete, isTrue);
    // And forward again, to any of these moments.
    for (final (day, place) in [(6, attic), (4, museum), (7, museum)]) {
      at(8, () => before(day).apply());
      expect([work.parent, bank.parent], [place, place], reason: 'day $day');
    }
  });

  test('says what goes to the trash with a new group, and which one stays', () {
    final bank = at(1, () => add(work, 'Bank'));
    final (import, shop) = at(3, () {
      final import = file.createGroup(parent: root, name: 'Import');
      TreeChange.move([bank], import);
      return (import, add(import, 'Shop'));
    });
    expect(before(2).trashed, [import]);
    expect(before(2).contentsOf(import), [shop]);
    expect(before(2).kept, isEmpty);
    final shown = before(2);
    expect(before(2).isSameAs(shown), isTrue);
    at(3, () => add(import, 'Library'));
    expect(before(2).isSameAs(shown), isFalse);

    // Nobody knows where this was.
    at(4, () => file.deletePermanently(work));
    expect(before(2).unplaced, [bank]);
    expect(before(2).kept, [import]);
  });

  test('does what it says in any vault, and never loses anything', () {
    var exact = 0;
    var twice = 0;
    for (var seed = 0; seed < 400; seed++) {
      final random = Random(seed);
      T any<T>(List<T> of) => of[random.nextInt(of.length)];
      // Other apps don't keep earlier moves.
      final hasOtherApp = seed.isOdd;
      final limit = [20, 20, 2, 1][seed % 8 ~/ 2];
      withClock(Clock.fixed(start), () {
        file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
        file
          ..getRecycleBinOrCreate()
          ..markClean(file.dirtyObjects);
        file.body.meta.historyMaxItems.set(limit);
      });
      root = file.body.rootGroup;
      final bin = file.recycleBin!;
      List<KdbxObject> all() => [
        for (final group in root.getAllGroups()) ...[
          if (group != root && group != bin) ...[group],
          ...group.entries,
        ],
      ];
      Map<KdbxObject, KdbxGroup> places() => {
        for (final object in all()) ...{object: object.parent!},
      };
      Map<KdbxEntry, String?> passwords() => {
        for (final entry in all().whereType<KdbxEntry>()) ...{
          entry: password(entry),
        },
      };
      Set<KdbxObject> inTrash() => {
        for (final object in all()) ...{
          if (object.isInRecycleBin()) ...{object},
        },
      };

      final states = [
        for (var i = 1; i <= 14; i++) ...[
          () {
            final state = (
              places: places(),
              trash: inTrash(),
              passwords: passwords(),
            );
            at(i, () {
              final group = any(root.getAllGroups().toList());
              final objects = all();
              switch (random.nextInt(9)) {
                case 0:
                  file.createGroup(parent: group, name: 'g$i');
                case 1:
                  add(group, 'e$i');
                case 2 when objects.isNotEmpty:
                  TreeChange.trash([any(objects)]);
                case 3 when objects.isNotEmpty:
                  TreeChange.restore([any(objects)]);
                case 4 || 5:
                  if (objects.whereType<KdbxEntry>().toList() case final entries
                      when entries.isNotEmpty) {
                    setPassword(any(entries), 'of day $i');
                  }
                case 6 when random.nextInt(4) == 0 && objects.isNotEmpty:
                  if (any(objects) case final KdbxEntry entry) {
                    file.deletePermanently(entry);
                  }
                case _ when objects.isNotEmpty:
                  final object = any(objects);
                  if (!hasOtherApp) {
                    TreeChange.move([object], group);
                  } else if (object != group &&
                      !(object is KdbxGroup && group.isInGroup(object))) {
                    file.move(object, group);
                  }
              }
            });
            return state;
          }(),
        ],
      ];
      final to = 1 + random.nextInt(14);
      final then = states[to - 1];
      final now = (
        places: places(),
        trash: inTrash(),
        passwords: passwords(),
      );
      // A vault only knows some moves. A version which makes room for a change
      // takes its move along.
      final isAllKnown =
          !hasOtherApp &&
          limit == 20 &&
          now.places.keys.every((object) {
            final all = [
              for (final state in [...states, now]) ...[?state.places[object]],
            ];
            var moves = 0;
            for (var i = 1; i < all.length; i++) {
              moves += all[i] == all[i - 1] ? 0 : 1;
            }
            return moves < 6;
          });
      final rollback = before(to);
      final reason = 'seed $seed';
      final change = at(20, rollback.apply);

      final after = places();
      final trash = inTrash();
      expect(after.keys.toSet(), now.places.keys.toSet(), reason: reason);
      // Only what is new gets into the trash.
      for (final object in trash.difference(now.trash)) {
        expect(then.places.keys, isNot(contains(object)), reason: reason);
      }
      if (rollback.isComplete && isAllKnown) {
        exact++;
        for (final MapEntry(key: object, value: parent) in after.entries) {
          expect(
            trash.contains(object),
            then.trash.contains(object) || !then.places.containsKey(object),
            reason: reason,
          );
          if (!trash.contains(object)) {
            expect(parent, then.places[object], reason: reason);
          }
        }
      }
      for (final MapEntry(key: entry, value: text) in passwords().entries) {
        final isOutside = !trash.contains(entry);
        if (rollback.unknown.contains(entry)) {
          expect(limit, lessThan(20), reason: reason);
          expect(text, now.passwords[entry], reason: reason);
        } else if (then.passwords.containsKey(entry) && isOutside) {
          expect(text, then.passwords[entry], reason: reason);
        } else {
          expect(text, now.passwords[entry], reason: reason);
        }
      }
      // The preview says all of it.
      expect(
        {
          for (final MapEntry(key: object, value: parent) in after.entries) ...{
            if (parent != now.places[object]) ...{object},
          },
        },
        {
          ...rollback.restored.map((move) => move.object),
          ...rollback.moved.map((move) => move.object),
          ...rollback.trashed,
        },
        reason: reason,
      );
      for (final (:object, :to) in [
        ...rollback.restored,
        ...rollback.moved,
      ]) {
        expect(object.parent, to, reason: reason);
        expect(trash, isNot(contains(object)), reason: reason);
      }
      expect(rollback.trashed.every(trash.contains), isTrue, reason: reason);
      final leaving = {
        ...rollback.trashed,
        for (final object in rollback.trashed) ...rollback.contentsOf(object),
      };
      expect(trash, containsAll(leaving), reason: reason);
      // Some were there before, in an older group which came out.
      expect(leaving, containsAll(trash.difference(now.trash)), reason: reason);

      expect(at(21, change.undo), isTrue, reason: reason);
      expect(places(), now.places, reason: reason);
      expect(passwords(), now.passwords, reason: reason);

      // Going back, and then further back.
      at(22, () => before(to).apply());
      if (!hasOtherApp) {
        final left = [...before(to).moved, ...before(to).restored].where(
          (move) => limit == 20 || move.object is KdbxGroup,
        );
        expect(left, isEmpty, reason: reason);
      }
      final further = 1 + random.nextInt(to);
      final earlier = states[further - 1];
      final second = before(further);
      at(23, second.apply);
      if (second.isComplete && isAllKnown) {
        twice++;
        for (final object in earlier.places.keys) {
          if (after.containsKey(object) && !object.isInRecycleBin()) {
            expect(object.parent, earlier.places[object], reason: reason);
          }
        }
      }
    }
    expect(exact, greaterThan(40));
    expect(twice, greaterThan(40));
  });

  test('undo brings back a version which had to make room', () {
    file.body.meta.historyMaxItems.set(2);
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => setPassword(bank, 'second'));
    at(3, () => setPassword(bank, 'third'));
    late TreeChange change;
    void useFirst() => change = TreeChange.useAgain(
      bank,
      bank.versions.first,
      const [FieldPart(KdbxKeyCommon.PASSWORD)],
    );
    withClock(Clock.fixed(day(4)), useFirst);
    expect(bank.history.map(password), ['second', 'third']);
    withClock(Clock.fixed(day(5)), change.undo);
    expect(bank.versions.map(password), ['first', 'second', 'third', 'third']);

    // The same after saving, and never twice.
    at(6, useFirst);
    at(7, change.undo);
    expect(bank.versions.map(password).where((it) => it == 'first').length, 2);
    expect(password(bank), 'third');
  });

  test('keeps only a few moves between two changes', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => setPassword(bank, 'second'));
    for (var i = 0; i < 10; i++) {
      at(3 + i, () => TreeChange.move([bank], [museum, root, work][i % 3]));
    }
    expect(bank.history, hasLength(6));
    expect(bank.changeCount, 1);
    expect(password(bank.versions.first), 'first');
    expect(bank.parent, museum);
    // The first one says where it was before all of them, and the last ones
    // are there as well.
    expect(before(3).moved, [(object: bank, to: work)]);
    expect(before(12).moved, [(object: bank, to: work)]);
    expect(before(11).moved, [(object: bank, to: root)]);
  });

  test('keeping a move costs no older version', () {
    file.body.meta.historyMaxItems.set(2);
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => setPassword(bank, 'second'));
    at(3, () => setPassword(bank, 'third'));
    at(4, () => TreeChange.move([bank], museum));
    at(5, () => TreeChange.move([bank], root));
    expect(bank.history, hasLength(2));
    expect(password(bank.history.first), 'first');
  });

  test('has nothing to do if nothing happened since then', () {
    at(1, () => add(work, 'Bank'));
    expect(before(2).isEmpty, isTrue);
    expect(at(3, () => before(2).apply()).isEmpty, isTrue);
  });

  test('a group comes out of the trash with what was in it', () {
    final (bank, mail) = at(1, () => (add(work, 'Bank'), add(museum, 'Mail')));
    at(2, () => TreeChange.move([mail], work));
    at(3, () => TreeChange.trash([work]));
    final rollback = before(2);
    expect(rollback.restored, [
      (object: work, to: root),
      (object: mail, to: museum),
    ]);
    at(4, rollback.apply);
    expect(work.parent, root);
    expect(bank.parent, work);
    expect(mail.parent, museum);
  });

  test('groups which changed places do so again', () {
    at(2, () => TreeChange.move([work], museum));
    at(3, () => TreeChange.move([museum], root));
    final rollback = before(2);
    expect(rollback.moved, [(object: work, to: root)]);
    at(4, rollback.apply);
    expect(work.parent, root);
  });

  test('what seems to have been in the trash stays out of it', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => TreeChange.trash([bank]));
    at(4, () => TreeChange.restore([bank]));
    at(5, () => setPassword(bank, 'second'));
    final rollback = before(3);
    expect(rollback.trashed, isEmpty);
    expect(rollback.outside, [bank]);
    at(6, rollback.apply);
    expect(bank.parent, work);
    expect(password(bank), 'first');
    expect(rollback.isComplete, isFalse);
  });

  test('a move which another app didn’t keep puts nothing in the trash', () {
    final bank = at(1, () => add(root, 'Bank'));
    at(2, () => file.move(bank, work));
    // This version has the first move, but the next one is missing.
    at(3, () => setPassword(bank, 'second'));
    at(5, () => file.move(bank, file.recycleBin!));
    at(6, () => file.move(bank, work));
    final rollback = before(4);
    expect(rollback.isEmpty, isTrue);
    expect(rollback.outside, [bank]);
    at(8, rollback.apply);
    expect(bank.parent, work);
  });

  test('nothing goes into a group which may have been in the trash', () {
    final attic = file.createGroup(parent: root, name: 'Attic');
    at(0, () => TreeChange.trash([attic]));
    final mail = at(1, () => add(museum, 'Mail'));
    at(3, () => TreeChange.move([mail], work));
    at(4, () => TreeChange.trash([museum]));
    // Another app keeps no earlier move.
    at(5, () => file.move(museum, attic));
    final rollback = before(2);
    expect(rollback.isEmpty, isTrue);
    expect(rollback.outside, [mail]);
    at(6, rollback.apply);
    expect(mail.parent, work);
    expect(rollback.isComplete, isFalse);
  });

  test('stays where it is if its group was in the trash', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => TreeChange.trash([work]));
    at(3, () => TreeChange.restore([bank]));
    expect(bank.parent, root);
    final rollback = before(3);
    expect(rollback.isEmpty, isTrue);
    expect(rollback.outside, [bank]);

    // Before that, neither was.
    at(5, () => before(2).apply());
    expect(work.parent, root);
    expect(bank.parent, work);
  });

  test('nothing goes into one of two groups with the same id', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(3, () => TreeChange.move([bank], root));
    museum.forceSetUuid(work.uuid);
    final rollback = before(2);
    expect(rollback.isEmpty, isTrue);
    expect(rollback.unplaced, [bank]);
  });

  test('leaves alone what it doesn’t know', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => setPassword(bank, 'second'));
    bank.history.clear();
    final rollback = before(2);
    expect(rollback.unknown, [bank]);
    expect(rollback.isEmpty, isTrue);
  });

  test('counts what is gone', () async {
    final bank = at(1, () => add(work, 'Bank'));
    // Only leaves a trace if the entry was in a saved file.
    file = await KdbxFormat().read(
      await file.save(),
      kdbx3FixtureCredentials(),
    );
    at(
      4,
      () => file.deletePermanently(
        file.body.rootGroup.getAllEntries().singleWhere(
          (entry) => entry.uuid == bank.uuid,
        ),
      ),
    );
    expect(before(3).deletedForGood, 1);
    expect(before(5).deletedForGood, 0);
  });
}
