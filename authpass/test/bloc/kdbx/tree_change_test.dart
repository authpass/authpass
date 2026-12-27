import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;

import '../../util/kdbx3_fixture.dart';

void main() {
  late KdbxFile file;
  late KdbxGroup root;
  late KdbxGroup work;
  late KdbxGroup servers;
  late KdbxGroup travel;
  late KdbxEntry bank;
  late KdbxEntry mail;
  late KdbxEntry host;

  KdbxEntry add(KdbxGroup group, String title) {
    final entry = KdbxEntry.create(group.file, group)
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title));
    group.addEntry(entry);
    return entry;
  }

  setUp(() {
    file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
    root = file.body.rootGroup;
    work = file.createGroup(parent: root, name: 'Work');
    servers = file.createGroup(parent: work, name: 'Servers');
    travel = file.createGroup(parent: root, name: 'Travel');
    bank = add(root, 'Bank');
    mail = add(work, 'Mail');
    host = add(servers, 'Host');
  });

  const look = (name: 'New', icon: KdbxIcon.Star, customIcon: null);

  test('moves entries and groups, and moves them back', () {
    final change = TreeChange.move([bank, mail, servers], travel);
    expect(
      [bank.parent, mail.parent, servers.parent],
      [travel, travel, travel],
    );
    expect(host.parent, servers);
    expect(change.undo(), isTrue);
    expect([bank.parent, mail.parent, servers.parent], [root, work, work]);
  });

  test('moves what is in a moved group only with it', () {
    final change = TreeChange.move([host, mail, work], travel);
    expect(change.moved, [work]);
    expect([host.parent, mail.parent], [servers, work]);
  });

  test('leaves alone what is there already, and groups in themselves', () {
    expect(TreeChange.move([bank], root).isEmpty, isTrue);
    expect(TreeChange.move([work], servers).isEmpty, isTrue);
    expect(TreeChange.move([work], work).isEmpty, isTrue);
    expect(TreeChange.move([root], work).isEmpty, isTrue);
  });

  test('never moves something to another vault', () {
    final other = KdbxFormat().create(kdbx3FixtureCredentials(), 'Other');
    expect(
      TreeChange.move([bank], other.body.rootGroup).isEmpty,
      isTrue,
    );
  });

  test('changes nothing if one of several cannot be moved', () {
    // A damaged vault, with the same entry in two groups.
    final twin = add(travel, 'Twin')..forceSetUuid(bank.uuid);
    expect(
      () => TreeChange.move([mail, bank], travel),
      throwsA(isA<KdbxDuplicateUuidException>()),
    );
    expect(mail.parent, work);
    expect(bank.parent, root);
    expect(twin.parent, travel);
  });

  test('puts a group in the trash with everything in it', () {
    final change = TreeChange.trash([work, mail]);
    expect(change.moved, [work]);
    expect(work.parent, file.recycleBin);
    expect(host.isInRecycleBin(), isTrue);
    expect(TreeChange.trash([work, host]).isEmpty, isTrue);
    expect(TreeChange.trash([file.recycleBin!]).isEmpty, isTrue);
    expect(change.undo(), isTrue);
    expect(work.parent, root);
  });

  test('restores to where something was', () {
    TreeChange.trash([mail, servers]);
    TreeChange.restore([mail, servers]);
    expect([mail.parent, servers.parent], [work, work]);
  });

  test('restores an entry of a deleted group to where the group was', () {
    TreeChange.trash([servers]);
    expect(TreeChange.formerGroup(host), work);
    TreeChange.restore([host]);
    expect(host.parent, work);
    expect(servers.isInRecycleBin(), isTrue);
  });

  test('restores to the top if the former group is gone', () {
    TreeChange.trash([mail]);
    TreeChange.trash([work]);
    TreeChange.restore([mail]);
    expect(mail.parent, root);

    TreeChange.trash([bank]);
    TreeChange.restore([bank, work]);
    expect([bank.parent, work.parent], [root, root]);
  });

  test('restores a group and what was deleted from it before', () {
    TreeChange.trash([mail]);
    TreeChange.trash([work]);
    TreeChange.restore([mail, work]);
    expect(work.parent, root);
    expect(mail.parent, work);
  });

  test('removes only the group', () {
    final change = TreeChange.dissolve(work);
    expect([mail.parent, servers.parent], [root, root]);
    expect(work.isInRecycleBin(), isTrue);
    expect(change.undo(), isTrue);
    expect([mail.parent, servers.parent, work.parent], [work, work, root]);
  });

  test('creates a group for something, and undoes both at once', () {
    final (:change, :group) = TreeChange.create(work, look, objects: [bank]);
    expect(group.parent, work);
    expect(group.name.get(), 'New');
    expect(group.icon.get(), KdbxIcon.Star);
    expect(bank.parent, group);
    expect(change.undo(), isTrue);
    expect(bank.parent, root);
    expect(work.groups, [servers]);
  });

  test('leaves nothing behind if creating a group fails', () {
    final other = add(travel, 'Other')..forceSetUuid(bank.uuid);
    expect(
      () => TreeChange.create(root, look, objects: [bank, other]),
      throwsA(isA<KdbxDuplicateUuidException>()),
    );
    expect([bank.parent, other.parent], [root, travel]);
    expect(root.groups, [work, travel]);
  });

  test('keeps a new group which got something else meanwhile', () {
    final (:change, :group) = TreeChange.create(root, look, objects: [bank]);
    TreeChange.move([mail], group);
    expect(change.undo(), isFalse);
    expect(bank.parent, root);
    expect(mail.parent, group);
    expect(group.isInTree, isTrue);
  });

  test('edits a group, and undoes that', () {
    final change = TreeChange.edit(servers, look: look, parent: travel);
    expect(servers.look, look);
    expect(servers.parent, travel);
    expect(change.undo(), isTrue);
    expect(servers.look.name, 'Servers');
    expect(servers.look.icon, isNot(KdbxIcon.Star));
    expect(servers.parent, work);
    expect(TreeChange.edit(work, look: work.look).isEmpty, isTrue);
  });

  test('undoes only what is still as it was left', () {
    final change = TreeChange.move([bank, mail], travel);
    TreeChange.move([mail], servers);
    expect(change.undo(), isFalse);
    expect(bank.parent, root);
    expect(mail.parent, servers);
  });

  group('after a merge', () {
    /// What another device does with a copy of the vault, a minute later.
    Future<void> elsewhere(void Function(KdbxFile remote) change) async {
      final remote = await file.kdbxFormat.read(
        await file.save(),
        file.credentials,
      );
      withClock(
        Clock.fixed(DateTime.now().add(const Duration(minutes: 1))),
        () => change(remote),
      );
      file.merge(remote);
    }

    KdbxGroup groupIn(KdbxFile vault, KdbxGroup group) =>
        vault.body.rootGroup.getAllGroups().singleWhere(
          (other) => other.uuid == group.uuid,
        );

    test('undo does not follow a former group into the trash', () async {
      final change = TreeChange.move([mail], travel);
      await elsewhere((remote) => remote.deleteGroup(groupIn(remote, work)));
      expect(work.isInRecycleBin(), isTrue);
      expect(change.undo(), isFalse);
      expect(mail.parent, travel);
    });

    test('undo leaves alone what is elsewhere now', () async {
      final change = TreeChange.move([bank, mail], travel);
      await elsewhere(
        (remote) => remote.move(
          remote.body.rootGroup.getAllEntries().singleWhere(
            (entry) => entry.uuid == mail.uuid,
          ),
          groupIn(remote, servers),
        ),
      );
      expect(mail.parent, servers);
      expect(change.undo(), isFalse);
      expect(mail.parent, servers);
      expect(bank.parent, root);
    });

    test('what is restored goes back into the trash', () async {
      TreeChange.trash([work]);
      final change = TreeChange.restore([work]);
      await elsewhere((remote) => remote.body.rootGroup.name.set('Home'));
      expect(change.undo(), isTrue);
      expect(work.isInRecycleBin(), isTrue);
    });
  });

  test('a group with the trash in it stays, but can be removed alone', () {
    final bin = file.getRecycleBinOrCreate();
    file.move(bin, work);
    expect(TreeChange.containsTrash(work), isTrue);
    expect(TreeChange.trash([work]).isEmpty, isTrue);
    expect(TreeChange.trash([work, bank]).moved, [bank]);
    TreeChange.dissolve(work);
    expect(bin.parent, root);
    expect(work.parent, bin);
    expect(mail.parent, root);
  });

  test('does not bring back what was deleted for good', () {
    final change = TreeChange.trash([work]);
    expect(change.isObsolete, isFalse);
    file.deletePermanently(work);
    expect(host.isInTree, isFalse);
    expect(change.isObsolete, isTrue);
    expect(change.undo(), isFalse);
    expect(TreeChange.move([bank], servers).isEmpty, isTrue);
  });
}
