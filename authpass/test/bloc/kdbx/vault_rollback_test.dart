import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx/vault_rollback.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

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
    expect(before(7).trashed, [mail]);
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

  test('what was in the trash goes there again', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => TreeChange.trash([bank]));
    at(4, () => TreeChange.restore([bank]));
    final rollback = before(3);
    expect(rollback.trashed, [bank]);
    at(5, rollback.apply);
    expect(bank.parent, file.recycleBin);
  });

  test('what was in the trash with its group goes there again', () {
    final bank = at(1, () => add(work, 'Bank'));
    at(2, () => TreeChange.trash([work]));
    at(3, () => TreeChange.restore([bank]));
    expect(bank.parent, root);
    final rollback = before(3);
    expect(rollback.trashed, [bank]);
    expect(rollback.moved, isEmpty);
    at(4, rollback.apply);
    expect(bank.isInRecycleBin(), isTrue);

    // Before that, neither was.
    at(5, () => before(2).apply());
    expect(work.parent, root);
    expect(bank.isInRecycleBin(), isFalse);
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
