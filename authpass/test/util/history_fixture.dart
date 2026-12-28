import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:clock/clock.dart';
import 'package:kdbx/kdbx.dart';

import 'kdbx3_fixture.dart';
import 'kdbx4_upgrade_util.dart';
import 'passkey_fixture.dart';

/// When somebody looks at the [historyHarness].
final historyNow = DateTime(2026, 12, 28, 14, 30);

/// A made-up vault in which something happened on several days.
Future<UpgradeHarness> historyHarness() async {
  late KdbxFile file;
  final entries = <String, KdbxEntry>{};

  void at(DateTime time, void Function() change) =>
      withClock(Clock.fixed(time), () {
        change();
        file.markClean(file.dirtyObjects);
      });

  void set(String title, KdbxKey key, String? value) =>
      entries[title]!.setString(
        key,
        value == null
            ? null
            : key == KdbxKeyCommon.PASSWORD
            ? ProtectedValue.fromString(value)
            : PlainValue(value),
      );

  void add(KdbxGroup group, String title, String userName) {
    final entry = KdbxEntry.create(file, group);
    group.addEntry(entry);
    entries[title] = entry;
    set(title, KdbxKeyCommon.TITLE, title);
    set(title, KdbxKeyCommon.USER_NAME, userName);
    set(title, KdbxKeyCommon.PASSWORD, 'first of $title');
  }

  late KdbxGroup work;
  late KdbxGroup museum;
  at(DateTime(2026, 5, 11, 9), () {
    file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Personal');
    final root = file.body.rootGroup;
    work = file.createGroup(parent: root, name: 'Work');
    museum = file.createGroup(parent: root, name: 'Harbour Museum');
    file.getRecycleBinOrCreate();
  });
  at(DateTime(2026, 6, 2, 10), () {
    add(work, 'Bank', 'jane');
    add(work, 'Mail', 'jane@mail.example');
    add(work, 'Shop', 'jane.doe');
  });
  at(DateTime(2026, 11, 3, 9), () => add(work, 'Tickets', 'desk'));
  at(
    DateTime(2026, 11, 20, 9),
    () => KdbxPasskey.write(entries['Shop']!, generatePasskey()),
  );
  at(DateTime(2026, 12, 12, 11, 5), () {
    KdbxPasskey.fields.forEach(entries['Shop']!.removeString);
  });
  at(DateTime(2026, 12, 26, 16, 40), () {
    TreeChange.move([entries['Tickets']!], museum);
  });
  at(DateTime(2026, 12, 27, 18, 30), () {
    TreeChange.trash([entries['Mail']!]);
  });
  at(DateTime(2026, 12, 28, 8, 47), () {
    set('Bank', KdbxKeyCommon.PASSWORD, 'second of Bank');
    set('Bank', KdbxKeyCommon.USER_NAME, 'jane.bank');
  });
  return UpgradeHarness.open(await file.save());
}
