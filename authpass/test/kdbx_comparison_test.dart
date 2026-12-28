import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:xml/xml.dart';

import 'util/kdbx3_fixture.dart';

void main() {
  late Uint8List stored;
  late KdbxFile before;
  late KdbxFile after;

  setUpAll(() async => stored = await createKdbx3Fixture());

  Future<KdbxFile> read(Uint8List bytes) =>
      KdbxFormat().read(bytes, kdbx3FixtureCredentials());

  setUp(() async {
    before = await read(stored);
    after = await read(stored);
  });

  tearDown(() {
    before.dispose();
    after.dispose();
  });

  KdbxEntry entryIn(KdbxFile file, String label) => file.body.rootGroup
      .getAllEntries()
      .singleWhere((entry) => entry.label == label);

  KdbxGroup groupIn(KdbxFile file, String name) => file.body.rootGroup
      .getAllGroups()
      .singleWhere((group) => group.name.get() == name);

  KdbxEntry addEntry(KdbxFile file, KdbxGroup group, String label) {
    final entry = KdbxEntry.create(file, group);
    group.addEntry(entry);
    return entry..setString(KdbxKeyCommon.TITLE, PlainValue(label));
  }

  KdbxComparison compare() => KdbxComparison.of(before, after);

  ObjectDifference onlyDifference() {
    final comparison = compare();
    expect(comparison.length, 1, reason: '$comparison');
    return comparison.objects.single;
  }

  List<ComparedValue> kindsOf(List<ValueDifference> values) => [
    for (final value in values) ...[
      value.value,
    ],
  ];

  test('has no differences for the same file', () {
    expect(compare().isEmpty, isTrue);
  });

  test('ignores what a save changes on its own', () async {
    after.body.meta.customData
      ..setKeepingVersion(saveCountKey, '7')
      ..setKeepingVersion('${cloudAttachmentKeyPrefix}synthetic', '{}')
      ..setKeepingVersion('${earlierMovesKeyPrefix}synthetic', '[]');
    final saved = await read(await after.save());
    addTearDown(saved.dispose);
    expect(KdbxComparison.of(before, saved).isEmpty, isTrue);
  });

  test('ignores the version of the format', () async {
    after.upgrade(4);
    final upgraded = await read(await after.save());
    addTearDown(upgraded.dispose);
    expect(KdbxComparison.of(before, upgraded).isEmpty, isTrue);
    expect(KdbxComparison.of(upgraded, before).isEmpty, isTrue);
  });

  test('tells a changed field from both sides', () {
    entryIn(after, 'Login')
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('newest'))
      ..setString(KdbxKeyCommon.URL, PlainValue('https://example.com'))
      ..setString(KdbxKey('Empty'), null);
    final difference = onlyDifference();
    expect(difference.kind, DifferenceKind.changed);
    expect(difference.label, 'Login');
    expect(difference.movedTo, isNull);
    expect(difference.time, isNotNull);
    expect(kindsOf(difference.values), everyElement(ComparedValue.field));
    final [password, url] = difference.values;
    expect(password.name, 'Password');
    expect(password.before, ProtectedValue.fromString('new password'));
    expect(password.after, ProtectedValue.fromString('newest'));
    expect(url.name, 'URL');
    expect(url.before, isNull);
    expect(url.after?.getText(), 'https://example.com');
  });

  test('has all values of a new and of a deleted entry', () {
    final entry = addEntry(after, after.body.rootGroup, 'Added')
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('somebody'));
    var difference = onlyDifference();
    expect(difference.kind, DifferenceKind.added);
    expect(difference.object, same(entry));
    expect(difference.values.map((value) => value.name), ['Title', 'UserName']);
    expect(difference.values.map((value) => value.before), [null, null]);

    // The other way round, as it does not matter which file is newer.
    difference = KdbxComparison.of(after, before).objects.single;
    expect(difference.kind, DifferenceKind.deleted);
    expect(difference.label, 'Added');
    expect(difference.values.last.before?.getText(), 'somebody');
    expect(difference.values.last.after, isNull);
  });

  test('takes moving something to the recycle bin for a deletion', () {
    after.deleteEntry(entryIn(after, 'Other'));
    // Not the recycle bin, which this created.
    expect(onlyDifference().kind, DifferenceKind.deleted);
    expect(onlyDifference().label, 'Other');
  });

  test('says nothing about emptying the recycle bin', () {
    for (final file in [before, after]) {
      file.deleteEntry(entryIn(file, 'Other'));
    }
    after.deletePermanently(entryIn(after, 'Other'));
    expect(compare().isEmpty, isTrue);
  });

  test('knows when an entry was deleted permanently', () {
    after.deletePermanently(entryIn(after, 'Other'));
    final difference = onlyDifference();
    expect(difference.kind, DifferenceKind.deleted);
    expect(difference.time, isNotNull);
  });

  test('tells where an entry was moved', () {
    after.move(entryIn(after, 'Other'), groupIn(after, 'Group'));
    var difference = onlyDifference();
    expect(difference.kind, DifferenceKind.moved);
    expect(difference.movedTo, 'Group');
    expect(difference.values, isEmpty);

    entryIn(after, 'Other').setString(KdbxKeyCommon.URL, PlainValue('x'));
    difference = onlyDifference();
    expect(difference.kind, DifferenceKind.changed);
    expect(difference.movedTo, 'Group');
  });

  test('tells an entry taken out of the recycle bin', () {
    before.deleteEntry(entryIn(before, 'Other'));
    final difference = onlyDifference();
    expect(difference.kind, DifferenceKind.moved);
    expect(difference.movedTo, 'Synthetic');
  });

  test('lists a group on its own', () {
    groupIn(after, 'Group').name.set('Renamed');
    final difference = onlyDifference();
    expect(difference.isGroup, isTrue);
    expect(difference.kind, DifferenceKind.changed);
    expect(difference.label, 'Renamed');
    expect(kindsOf(difference.values), [ComparedValue.name]);
    expect(difference.values.single.before?.getText(), 'Group');
  });

  test('compares the root groups', () {
    after.body.rootGroup
      ..name.set('Renamed')
      ..notes.set('Notes');
    final difference = onlyDifference();
    expect(difference.isGroup, isTrue);
    expect(difference.kind, DifferenceKind.changed);
    expect(difference.label, 'Renamed');
    expect(kindsOf(difference.values), [
      ComparedValue.name,
      ComparedValue.notes,
    ]);
  });

  test('says nothing about an entry which was created and deleted again', () {
    after.deleteEntry(addEntry(after, after.body.rootGroup, 'Added'));
    expect(compare().isEmpty, isTrue);
  });

  group('other elements', () {
    void autoType(KdbxFile file, String xml) => entryIn(
      file,
      'Other',
    ).node.children.add(XmlDocument.parse(xml).rootElement.copy());

    test('can be written in another way', () {
      autoType(
        before,
        '<AutoType><Enabled>True</Enabled><DefaultSequence/>'
        '<Association><Window>a</Window></Association></AutoType>',
      );
      autoType(after, '''
<AutoType>
  <Association>
    <Window>a</Window>
  </Association>
  <DefaultSequence></DefaultSequence>
  <Enabled>true</Enabled>
</AutoType>''');
      expect(compare().isEmpty, isTrue);
    });

    test('of a group can have another order', () {
      for (final (file, first, second) in [
        (before, 'a', 'b'),
        (after, 'b', 'a'),
      ]) {
        groupIn(file, 'Group').node.children.add(
          XmlDocument.parse(
            '<CustomData><Item><Key>$first</Key><Value>$first</Value></Item>'
            '<Item><Key>$second</Key><Value>$second</Value></Item>'
            '</CustomData>',
          ).rootElement.copy(),
        );
      }
      expect(compare().isEmpty, isTrue);
    });

    test('are compared with all of their content', () {
      autoType(
        before,
        '<AutoType><Association><Window>a</Window></Association></AutoType>',
      );
      autoType(
        after,
        '<AutoType><Association><Window>b</Window></Association></AutoType>',
      );
      expect(kindsOf(onlyDifference().values), [ComparedValue.other]);
    });
  });

  test('finds what is not a field', () {
    final entry = entryIn(after, 'Login');
    entry.removeBinary(KdbxKey('a.txt'));
    entry.createBinary(
      isProtected: false,
      name: 'c.txt',
      bytes: utf8.encode('file c'),
    );
    entry.tags.set('important');
    entry.customIcon = null;
    entry.icon.set(KdbxIcon.EMail);
    entry.times.expires.set(false);
    entry.customData['plugin'] = 'changed';
    final difference = onlyDifference();
    expect(kindsOf(difference.values), [
      ComparedValue.attachment,
      ComparedValue.attachment,
      ComparedValue.tags,
      ComparedValue.icon,
      ComparedValue.expiry,
      ComparedValue.other,
    ]);
    final attachments = {
      for (final value in difference.values.take(2)) ...{
        value.name: (value.before != null, value.after != null),
      },
    };
    expect(attachments, {'a.txt': (true, false), 'c.txt': (false, true)});
  });

  test('finds a value which is not protected any more', () {
    entryIn(after, 'Login').setString(
      KdbxKeyCommon.PASSWORD,
      PlainValue('new password'),
    );
    expect(kindsOf(onlyDifference().values), [ComparedValue.other]);
  });

  test('compares protected values which are not text', () {
    final entry = entryIn(after, 'Login');
    entry.setString(
      KdbxKey('Raw'),
      ProtectedValue.fromBinary(Uint8List.fromList([0xff, 0xfe])),
    );
    expect(kindsOf(onlyDifference().values), [ComparedValue.field]);
  });

  test('mentions the history only if nothing else differs', () {
    entryIn(after, 'Login').history.clear();
    expect(kindsOf(onlyDifference().values), [ComparedValue.history]);
    entryIn(after, 'Login').setString(KdbxKeyCommon.URL, PlainValue('x'));
    expect(kindsOf(onlyDifference().values), [ComparedValue.field]);
  });

  test('compares the settings', () {
    after.body.meta
      ..databaseName.set('Renamed')
      ..defaultUserName.set('somebody')
      ..historyMaxItems.set(3);
    final comparison = compare();
    expect(comparison.objects, isEmpty);
    expect(kindsOf(comparison.settings), [
      ComparedValue.name,
      ComparedValue.defaultUserName,
      ComparedValue.other,
    ]);
    expect(comparison.settings.first.before?.getText(), 'Synthetic');
  });

  test('compares files which have nothing in common', () {
    final other = KdbxFormat().create(kdbx3FixtureCredentials(), 'Unrelated');
    addTearDown(other.dispose);
    addEntry(other, other.body.rootGroup, 'Mine');
    final comparison = KdbxComparison.of(before, other);
    expect(
      {
        for (final difference in comparison.objects) ...{
          difference.label: difference.kind,
        },
      },
      {
        'Unrelated': DifferenceKind.changed,
        'Mine': DifferenceKind.added,
        'Group': DifferenceKind.deleted,
        'Login': DifferenceKind.deleted,
        'Other': DifferenceKind.deleted,
      },
    );
  });

  test('changes neither of the files', () {
    entryIn(after, 'Login').setString(KdbxKeyCommon.URL, PlainValue('x'));
    final old = before.body.node.toXmlString();
    final dirty = after.dirtyObjects.toSet();
    compare();
    expect(before.isDirty, isFalse);
    expect(before.body.node.toXmlString(), old);
    expect(after.dirtyObjects, dirty);
  });

  test('has no content in its description', () {
    entryIn(after, 'Login')
      ..setString(KdbxKeyCommon.PASSWORD, PlainValue('secret'))
      ..setString(KdbxKey('private name'), PlainValue('x'));
    expect(compare().toString(), contains('changed'));
    for (final text in ['secret', 'private name', 'Login', 'new password']) {
      expect(compare().toString(), isNot(contains(text)));
    }
  });

  test('finds the last change', () {
    final last = DateTime.utc(2050);
    expect(lastChangeIn(before)!.isBefore(last), isTrue);
    entryIn(after, 'Other').times.locationChanged.set(last);
    expect(lastChangeIn(after), last);
  });
}
