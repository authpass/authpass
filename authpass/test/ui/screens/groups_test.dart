import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/main_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/screens/groups/selection_bar.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;
import 'package:material_ui/material_ui.dart';

import '../../util/clipboard_util.dart';
import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();

  const phone = Size(400, 900);
  const tablet = Size(1000, 900);
  const computer = Size(1400, 900);

  late KdbxFile file;
  late KdbxGroup root;
  late String vault;

  KdbxGroup groupOf(String name) =>
      root.getAllGroups().firstWhere((group) => group.name.get() == name);
  KdbxEntry entry(String title) =>
      root.getAllEntries().firstWhere((entry) => entry.label == title);

  /// Bank and Router, Work/Mail, Work/Servers/Host, Travel/Hotel, and Old in
  /// the trash.
  Future<UpgradeHarness> show(
    WidgetTester tester, {
    Size size = phone,
    TargetPlatform? platform,
    double textScale = 1,
    bool withGroups = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final root = file.body.rootGroup;
      KdbxEntry add(KdbxGroup group, String title) {
        final entry = KdbxEntry.create(file, group)
          ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
          ..setString(
            KdbxKeyCommon.PASSWORD,
            ProtectedValue.fromString('secret of $title'),
          );
        group.addEntry(entry);
        return entry;
      }

      add(root, 'Bank');
      add(root, 'Router');
      if (withGroups) {
        final work = file.createGroup(parent: root, name: 'Work');
        add(work, 'Mail');
        add(file.createGroup(parent: work, name: 'Servers'), 'Host');
        add(file.createGroup(parent: root, name: 'Travel'), 'Hotel');
        file.deleteEntry(add(root, 'Old'));
      }
      return UpgradeHarness.open(await file.save());
    }))!;
    file = harness.file;
    root = file.body.rootGroup;
    vault = harness.source.displayName;
    await pumpMainApp(
      tester,
      harness.bloc,
      theme: ThemeData(platform: platform),
      textScaler: TextScaler.linear(textScale),
    );
    return harness;
  }

  Future<void> tap(
    WidgetTester tester,
    Finder finder, {
    int buttons = kPrimaryButton,
  }) async {
    await tester.tap(finder, buttons: buttons);
    await tester.pumpAndSettle();
  }

  Future<void> rightClick(WidgetTester tester, Finder finder) =>
      tap(tester, finder, buttons: kSecondaryButton);

  Future<void> longPress(WidgetTester tester, Finder finder) async {
    await tester.longPress(finder);
    await tester.pumpAndSettle();
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey? holding,
  }) async {
    if (holding != null) {
      await tester.sendKeyDownEvent(holding);
    }
    await tester.sendKeyEvent(key);
    if (holding != null) {
      await tester.sendKeyUpEvent(holding);
    }
    await tester.pumpAndSettle();
  }

  Finder place(String name) => find.widgetWithText(PlaceTile, name);
  Finder row(String title) => find.widgetWithText(PasswordEntryTile, title);
  Finder button(String text) => find.widgetWithText(FilledButton, text);

  /// "Move" below the list, which is only an icon if there is little room.
  Finder moveSelection() => find.descendant(
    of: find.byType(SelectionBar),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is FilledButton ||
          widget is IconButton && widget.tooltip == loc.selectionMove,
    ),
  );
  Finder message(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));

  /// Goes to a group, which on a computer is in the tree.
  Future<void> go(WidgetTester tester, String name) async {
    if (find.byType(NavigationSidePanel).evaluate().isEmpty) {
      await tap(tester, find.byTooltip(loc.placesShow));
    }
    await tap(tester, place(name));
  }

  Iterable<String?> titles(WidgetTester tester) => tester
      .widgetList<PasswordEntryTile>(find.byType(PasswordEntryTile))
      .map((tile) => tile.vm.label);

  AppNavigation navigation() => AppNavigation.current!;

  testWidgets('a new group on a phone: name, then what belongs in it', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, find.byTooltip(loc.placesShow));
    await tap(tester, find.byTooltip(loc.placesNewGroup));
    expect(find.byType(PlacesList), findsNothing);
    expect(
      tester.widget<FilledButton>(button(loc.groupNext)).onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField).last, '  Home ');
    await tester.pumpAndSettle();
    // Nothing exists yet.
    expect(root.groups.map((g) => g.name.get()), isNot(contains('Home')));
    await tap(tester, button(loc.groupNext));

    expect(find.text(loc.fillTitle('Home')), findsOneWidget);
    expect(find.text(loc.fillUngrouped), findsOneWidget);
    await tap(tester, find.widgetWithText(CheckboxListTile, 'Router'));
    await tap(tester, find.widgetWithText(CheckboxListTile, 'Hotel'));
    await tap(tester, button(loc.fillMove(2)));
    expect(entry('Router').parent, groupOf('Home'));
    expect(entry('Hotel').parent, groupOf('Home'));
    expect(titles(tester), ['Hotel', 'Router']);
    expect(
      message(loc.changeMovedToNew(loc.contentsEntries(2), 'Home')),
      findsOneWidget,
    );

    // One undo for everything.
    await tap(tester, find.text(loc.undoButtonLabel));
    expect(message(loc.changeUndone), findsOneWidget);
    expect(entry('Router').parent, root);
    expect(entry('Hotel').parent, groupOf('Travel'));
    expect(root.groups.map((g) => g.name.get()), isNot(contains('Home')));
    expect(titles(tester), hasLength(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new group can stay empty, and be filled later', (
    tester,
  ) async {
    await show(tester, size: computer);
    await tap(tester, find.byTooltip(loc.placesNewGroup));
    await tester.enterText(find.byType(TextField).last, 'Home');
    await tester.pumpAndSettle();
    await tap(tester, button(loc.groupNext));
    await tap(tester, find.text(loc.fillLeaveEmpty));
    expect(message(loc.changeCreated('Home')), findsOneWidget);
    expect(find.text(loc.placeGroupEmpty), findsOneWidget);

    await tap(tester, button(loc.groupChooseEntries));
    await tester.enterText(find.byType(TextField).last, 'hot');
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsOneWidget);
    await tap(tester, find.byType(CheckboxListTile));
    await tap(tester, button(loc.fillMove(1)));
    expect(entry('Hotel').parent, groupOf('Home'));
  });

  testWidgets('the menu of a group on a phone', (tester) async {
    await show(tester);
    await go(tester, 'Work');
    await tap(tester, find.byTooltip(loc.groupMenu('Work')));
    expect(find.text(loc.trashWith('2 entries and 1 group')), findsOneWidget);
    expect(find.text(loc.groupRemoveOnlyWhere(vault)), findsOneWidget);
    await tap(tester, find.text(loc.groupNameAndIcon));
    await tester.enterText(find.widgetWithText(TextField, 'Work'), 'Job');
    await tester.pumpAndSettle();
    await tap(tester, button(loc.saveButtonLabel));
    expect(find.byTooltip(loc.groupMenu('Job')), findsOneWidget);
    expect(message(loc.changeSaved('Job')), findsOneWidget);
    await tap(tester, find.text(loc.undoButtonLabel));
    expect(find.byTooltip(loc.groupMenu('Work')), findsOneWidget);
  });

  testWidgets('a group is renamed in the tree', (tester) async {
    await show(tester, size: computer, platform: TargetPlatform.windows);
    final field = find.descendant(
      of: find.byType(PlacesList),
      matching: find.byType(TextField),
    );
    await rightClick(tester, place('Travel'));
    await tap(tester, find.text(loc.groupRename));
    expect(field, findsOneWidget);
    await tester.enterText(field, 'Trips');
    await press(tester, LogicalKeyboardKey.escape);
    expect(field, findsNothing);
    expect(place('Travel'), findsOneWidget);

    // The keys work in the text, not with the group.
    await go(tester, 'Travel');
    await press(tester, LogicalKeyboardKey.f2);
    expect(field, findsOneWidget);
    await press(tester, LogicalKeyboardKey.delete);
    expect(field, findsOneWidget);
    await tester.enterText(field, 'Trips');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(place('Trips'), findsOneWidget);

    await press(
      tester,
      LogicalKeyboardKey.keyZ,
      holding: LogicalKeyboardKey.control,
    );
    expect(place('Travel'), findsOneWidget);
    expect(
      message(loc.changeUndoneWhat(loc.changeRenamed('Trips'))),
      findsOneWidget,
    );
  });

  testWidgets('leaving the name of a group keeps what was typed', (
    tester,
  ) async {
    await show(tester, size: computer);
    await rightClick(tester, place('Travel'));
    await tap(tester, find.text(loc.groupRename));
    await tester.enterText(
      find.descendant(
        of: find.byType(PlacesList),
        matching: find.byType(TextField),
      ),
      'Trips',
    );
    await tap(tester, find.widgetWithText(TextField, loc.searchHint));
    expect(place('Trips'), findsOneWidget);
  });

  for (final size in [phone, computer]) {
    testWidgets('deleting the group which is open at ${size.width}', (
      tester,
    ) async {
      await show(tester, size: size);
      await go(tester, 'Work');
      await tap(tester, find.byTooltip(loc.groupMenu('Work')).last);
      await tap(tester, find.text(loc.trashAction));
      expect(groupOf('Work').isInRecycleBin(), isTrue);
      expect(navigation().place, const AllEntries());
      expect(titles(tester), ['Bank', 'Hotel', 'Router']);
      expect(
        message(
          loc.changeTrashed(1, loc.quotedWith('Work', '2 entries and 1 group')),
        ),
        findsOneWidget,
      );
      await tap(tester, find.text(loc.undoButtonLabel));
      expect(titles(tester), hasLength(5));
    });
  }

  testWidgets('removing only a group keeps what is in it', (tester) async {
    await show(tester);
    await go(tester, 'Work');
    await longPress(tester, find.widgetWithText(ListTile, 'Servers'));
    await tap(tester, find.text(loc.groupRemoveOnly));
    expect(entry('Host').parent, groupOf('Work'));
    expect(groupOf('Servers').isInRecycleBin(), isTrue);
    expect(titles(tester), ['Host', 'Mail']);
  });

  testWidgets('a group moves where it is told, but not into itself', (
    tester,
  ) async {
    await show(tester);
    await go(tester, 'Work');
    await tap(tester, find.byTooltip(loc.groupMenu('Work')));
    await tap(tester, find.text(loc.moveToAction));
    expect(find.text(loc.pickTitle(loc.quotedTitle('Work'))), findsOneWidget);
    // With so few groups, there is nothing to search.
    expect(find.text(loc.pickSearch), findsNothing);
    expect(place('Work'), findsNothing);
    expect(place('Servers'), findsNothing);
    expect(tester.widget<PlaceTile>(place(vault)).onTap, isNull);
    await tap(tester, place('Travel'));
    expect(groupOf('Work').parent, groupOf('Travel'));
  });

  testWidgets('an entry says where it is, and moves from there', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, find.text('Host'));
    expect(find.text('Work › Servers'), findsOneWidget);
    await tap(tester, find.text(loc.selectionMove));
    expect(
      find.descendant(
        of: place('Servers'),
        matching: find.text(loc.pickHere),
      ),
      findsOneWidget,
    );
    await tap(tester, place('Travel'));
    expect(entry('Host').parent, groupOf('Travel'));
    expect(
      find.descendant(
        of: find.byType(EntryView),
        matching: find.text('Travel'),
      ),
      findsOneWidget,
    );
    await tap(tester, find.text(loc.undoButtonLabel));
    expect(find.text('Work › Servers'), findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('appBarOverflowMenu')));
    await tap(tester, find.text(loc.trashAction));
    expect(find.text(loc.entryInTrash), findsOneWidget);
    await tap(tester, find.text(loc.restoreFromRecycleBinAction));
    expect(entry('Host').parent, groupOf('Servers'));
  });

  testWidgets('an entry without a group goes into a new one', (tester) async {
    await show(tester, withGroups: false);
    await tap(tester, find.text('Bank'));
    await tap(tester, find.text(loc.entryPutInGroup));
    await tap(tester, place(loc.placesNewGroup));
    await tester.enterText(find.byType(TextField).last, 'Money');
    await tester.pumpAndSettle();
    await tap(tester, button(loc.groupCreateAndMove));
    expect(entry('Bank').parent, groupOf('Money'));
    // Still at the entry.
    expect(find.byType(EntryView), findsOneWidget);
  });

  testWidgets('an entry without a name is just an entry', (tester) async {
    await show(tester);
    entry('Bank').setString(KdbxKeyCommon.TITLE, PlainValue(''));
    navigation().select([root.entries.first]);
    await tester.pumpAndSettle();
    await tap(tester, moveSelection());
    expect(find.text(loc.pickTitle(loc.contentsEntries(1))), findsOneWidget);
  });

  testWidgets('a vault without groups says what they are for', (tester) async {
    await show(tester, size: computer, withGroups: false);
    expect(find.text(loc.groupsHint), findsOneWidget);
  });

  testWidgets('many groups can be searched, and the last ones come first', (
    tester,
  ) async {
    await show(tester, size: computer);
    for (var i = 0; i < 5; i++) {
      file.createGroup(parent: groupOf('Work'), name: 'Client $i');
    }
    await tester.pumpAndSettle();
    await rightClick(tester, row('Bank'));
    await tap(tester, find.text(loc.moveToAction));
    expect(find.text(loc.pickRecent), findsNothing);
    final sheet = find.byType(Dialog);
    Finder target(String name) =>
        find.descendant(of: sheet, matching: place(name));
    await tester.enterText(
      find.descendant(of: sheet, matching: find.byType(TextField)),
      'client 3',
    );
    await tester.pumpAndSettle();
    expect(target('Client 2'), findsNothing);
    expect(
      find.descendant(of: target('Client 3'), matching: find.text('Work')),
      findsOneWidget,
    );
    expect(target(loc.pickNewNamed('client 3')), findsOneWidget);
    await tap(tester, target('Client 3'));
    expect(entry('Bank').parent, groupOf('Client 3'));

    await rightClick(tester, row('Router'));
    await tap(tester, find.text(loc.moveToAction));
    expect(find.text(loc.pickRecent), findsOneWidget);
    await tap(tester, target('Client 3').first);
    expect(entry('Router').parent, groupOf('Client 3'));
  });

  testWidgets('a phone selects entries in several groups', (tester) async {
    await show(tester);
    await longPress(tester, row('Bank'));
    expect(find.byType(SelectionBar), findsOneWidget);
    expect(find.byType(BottomNavigation), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text(loc.selectionCount(1)), findsOneWidget);
    // A tap selects now.
    await tap(tester, row('Router'));
    expect(find.byType(EntryDetailsScreen), findsNothing);
    expect(find.text(loc.selectionCount(2)), findsOneWidget);

    await go(tester, 'Work');
    expect(find.text(loc.selectionElsewhere(2)), findsOneWidget);
    await tap(tester, find.widgetWithText(ListTile, 'Servers'));
    expect(navigation().selection, contains(groupOf('Servers')));
    await tap(tester, find.byTooltip(loc.groupGoTo('Servers')));
    expect(titles(tester), ['Host']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tap(tester, moveSelection());
    await tap(tester, place('Travel'));
    expect(entry('Bank').parent, groupOf('Travel'));
    expect(groupOf('Servers').parent, groupOf('Travel'));
    expect(find.byType(SelectionBar), findsNothing);
    expect(find.byType(BottomNavigation), findsOneWidget);
  });

  testWidgets('selecting ends with the last one, Back or the button', (
    tester,
  ) async {
    await show(tester);
    await longPress(tester, row('Bank'));
    await tap(tester, row('Bank'));
    expect(find.byType(SelectionBar), findsNothing);

    await longPress(tester, row('Bank'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SelectionBar), findsNothing);

    await tap(tester, find.byTooltip(loc.groupMenu(vault)));
    await tap(tester, find.text(loc.selectEntriesAction));
    expect(find.text(loc.selectionCount(0)), findsOneWidget);
    await tap(tester, find.text(loc.selectionAll));
    expect(find.text(loc.selectionCount(5)), findsOneWidget);
    await tap(tester, find.byTooltip(loc.selectionStop));
    expect(find.byType(SelectionBar), findsNothing);
  });

  testWidgets('a computer selects with Ctrl and Shift', (tester) async {
    await show(tester, size: computer, platform: TargetPlatform.windows);
    await tap(tester, row('Bank'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tap(tester, row('Hotel'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    expect(navigation().selection, {entry('Bank'), entry('Hotel')});
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tap(tester, row('Router'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(navigation().selection, hasLength(4));

    await press(tester, LogicalKeyboardKey.escape);
    expect(navigation().isSelecting, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tap(tester, row('Mail'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await press(tester, LogicalKeyboardKey.delete);
    expect(entry('Mail').isInRecycleBin(), isTrue);
    expect(entry('Bank').isInRecycleBin(), isTrue);
    await press(
      tester,
      LogicalKeyboardKey.keyZ,
      holding: LogicalKeyboardKey.control,
    );
    expect(entry('Mail').parent, groupOf('Work'));
    expect(entry('Bank').parent, root);
  });

  testWidgets('Delete in the search only deletes text', (tester) async {
    await show(tester, size: computer, platform: TargetPlatform.windows);
    await tap(tester, row('Bank'));
    await tap(tester, find.byType(TextField));
    await press(tester, LogicalKeyboardKey.delete);
    expect(entry('Bank').parent, root);
  });

  /// Another device deletes the entry with [title] for good.
  Future<void> removeElsewhere(WidgetTester tester, String title) async {
    await tester.runAsync(() async {
      final remote = await file.kdbxFormat.read(
        await file.save(),
        file.credentials,
      );
      remote.deletePermanently(
        remote.body.rootGroup.getAllEntries().singleWhere(
          (entry) => entry.label == title,
        ),
      );
      file.merge(remote);
    });
    await tester.pumpAndSettle();
  }

  testWidgets('another device removes a selected entry', (tester) async {
    await show(tester);
    await longPress(tester, row('Bank'));
    await tap(tester, row('Router'));
    await removeElsewhere(tester, 'Bank');
    expect(find.text(loc.selectionCount(1)), findsOneWidget);
    await removeElsewhere(tester, 'Router');
    expect(find.byType(SelectionBar), findsNothing);
  });

  testWidgets('a group goes away while its menu is open', (tester) async {
    await show(tester);
    await go(tester, 'Travel');
    await tap(tester, find.byTooltip(loc.groupMenu('Travel')));
    file.deletePermanently(groupOf('Travel'));
    await tester.pumpAndSettle();
    await tap(tester, find.text(loc.groupNameAndIcon));
    expect(message(loc.changeImpossible), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an entry closes once it is deleted for good', (tester) async {
    await show(tester, size: computer, platform: TargetPlatform.windows);
    navigation().go(GroupPlace(file.recycleBin!));
    await tester.pumpAndSettle();
    await tap(tester, row('Old'));
    expect(find.byType(EntryView), findsOneWidget);
    await press(tester, LogicalKeyboardKey.delete);
    await tap(tester, find.text(loc.deleteForGood));
    expect(find.byType(EntryDetailsScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Delete leaves an entry alone which was open before', (
    tester,
  ) async {
    await show(tester, size: computer, platform: TargetPlatform.windows);
    await tap(tester, row('Hotel'));
    await go(tester, 'Travel');
    await press(tester, LogicalKeyboardKey.delete);
    expect(entry('Hotel').parent, groupOf('Travel'));
    await tap(tester, row('Hotel'));
    await press(tester, LogicalKeyboardKey.delete);
    expect(entry('Hotel').isInRecycleBin(), isTrue);

    // Nobody sees any more what this undoes.
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await press(
      tester,
      LogicalKeyboardKey.keyZ,
      holding: LogicalKeyboardKey.control,
    );
    expect(entry('Hotel').parent, groupOf('Travel'));
    expect(
      message(
        loc.changeUndoneWhat(loc.changeTrashed(1, loc.quotedTitle('Hotel'))),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Shift selects from the last click in this group', (
    tester,
  ) async {
    await show(tester, size: computer, platform: TargetPlatform.windows);
    await tap(tester, row('Hotel'));
    await go(tester, 'Work');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tap(tester, row('Mail'));
    expect(navigation().selection, {entry('Mail')});
    await tap(tester, find.widgetWithText(ListTile, 'Servers'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(navigation().selection, {entry('Mail'), groupOf('Servers')});
  });

  testWidgets('a new entry which stays empty goes with its group', (
    tester,
  ) async {
    await show(tester, size: computer);
    await go(tester, 'Travel');
    await tap(tester, find.byIcon(AppIcons.add).first);
    expect(root.getAllEntries(), hasLength(7));
    await rightClick(tester, place('Travel'));
    await tap(tester, find.text(loc.groupRemoveOnly));
    await tap(tester, row('Hotel'));
    expect(root.getAllEntries(), hasLength(6));
    expect(entry('Hotel').parent, root);
  });

  testWidgets('a new group cannot be in a group which moves into it', (
    tester,
  ) async {
    await show(tester, size: computer);
    await rightClick(tester, place('Work'));
    await tap(tester, find.text(loc.moveToAction));
    await tap(tester, find.widgetWithText(PlaceTile, loc.placesNewGroup));
    await tap(tester, find.text(loc.groupParentLabel));
    final picker = find.byType(BottomSheet).evaluate().isEmpty
        ? find.byType(Dialog).last
        : find.byType(BottomSheet).last;
    expect(
      find.descendant(of: picker, matching: place('Travel')),
      findsOneWidget,
    );
    expect(find.descendant(of: picker, matching: place('Work')), findsNothing);
  });

  testWidgets('a group whose row is not visible is renamed in the form', (
    tester,
  ) async {
    await show(tester, size: computer, platform: TargetPlatform.windows);
    for (var i = 0; i < 40; i++) {
      file.createGroup(parent: root, name: 'Group ${100 + i}');
    }
    await tester.pumpAndSettle();
    navigation().go(GroupPlace(groupOf('Work')));
    await tester.pumpAndSettle();
    expect(place('Work'), findsNothing);
    await press(tester, LogicalKeyboardKey.f2);
    expect(find.text(loc.groupEditTitle), findsOneWidget);
    expect(navigation().renaming, isNull);
  });

  testWidgets('a smaller window ends changing a name in the tree', (
    tester,
  ) async {
    await show(tester, size: computer, platform: TargetPlatform.windows);
    navigation().go(GroupPlace(groupOf('Travel')));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.f2);
    expect(navigation().renaming, groupOf('Travel'));
    tester.view.physicalSize = tablet;
    await tester.pumpAndSettle();
    tester.view.physicalSize = computer;
    await tester.pumpAndSettle();
    expect(navigation().renaming, isNull);
    expect(groupOf('Travel').isInTree, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a message is above the keyboard and above the selection', (
    tester,
  ) async {
    await show(tester, size: tablet);
    GroupActions.of(
      tester.element(find.byType(PasswordList)),
    ).trash([entry('Bank')]);
    await tester.pumpAndSettle();
    final undo = find.text(loc.undoButtonLabel);
    expect(tester.getBottomLeft(undo).dy, greaterThan(820));
    navigation().select([entry('Router')]);
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(undo).dy,
      lessThan(tester.getTopLeft(find.byType(SelectionBar)).dy),
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(undo).dy, lessThan(600));
    await tap(tester, undo);
    expect(entry('Bank').parent, root);
  });

  testWidgets('selecting from a search closes the keyboard', (tester) async {
    await show(tester);
    await tap(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'o');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await longPress(tester, row('Router'));
    expect(navigation().isSelecting, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(row('Router'), findsOneWidget);
  });

  testWidgets('undo stays for somebody with a screen reader', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await show(tester);
    GroupActions.of(
      tester.element(find.byType(PasswordList)),
    ).trash([entry('Bank')]);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text(loc.undoButtonLabel), findsOneWidget);
  });

  testWidgets('asks with everything that is in several groups', (
    tester,
  ) async {
    await show(tester);
    TreeChange.trash([groupOf('Work'), groupOf('Travel')]);
    await go(tester, file.recycleBin!.name.get()!);
    navigation().select([groupOf('Work'), groupOf('Travel'), entry('Old')]);
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip(loc.deleteForGood));
    expect(
      find.text(
        loc.deleteForGoodBodyWith(
          loc.contentsBoth(loc.contentsEntries(4), loc.contentsGroups(3)),
        ),
      ),
      findsOneWidget,
    );
  });

  for (final (width, scale) in [
    (320.0, 1.0),
    (360.0, 1.3),
    (400.0, 2.0),
    (320.0, 2.0),
  ]) {
    testWidgets('the selection fits in the trash at $width, $scale', (
      tester,
    ) async {
      await show(tester, size: Size(width, 900), textScale: scale);
      navigation()
        ..go(GroupPlace(file.recycleBin!))
        ..select([entry('Old')]);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionBar), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, find.byTooltip(loc.restoreFromRecycleBinAction));
      expect(entry('Old').parent, root);
    });
  }

  testWidgets('the trash restores, and asks before it deletes for good', (
    tester,
  ) async {
    await show(tester);
    TreeChange.trash([groupOf('Work')]);
    await tester.pumpAndSettle();
    final bin = file.recycleBin!.name.get()!;
    await go(tester, bin);
    expect(find.text(loc.restoreFromRecycleBinAction), findsNWidgets(2));
    await tap(tester, find.text(loc.restoreFromRecycleBinAction).first);
    expect(groupOf('Work').parent, root);
    expect(
      message(loc.changeRestored(loc.quotedTitle('Work'), vault)),
      findsOneWidget,
    );

    await tap(tester, find.byTooltip(loc.groupMenu(bin)));
    await tap(tester, find.text(loc.trashEmptyAction));
    expect(
      find.text(loc.deleteForGoodBodyWith(loc.contentsEntries(1))),
      findsOneWidget,
    );
    await tap(tester, find.text('Cancel'));
    expect(titles(tester), ['Old']);
    await tap(tester, find.byTooltip(loc.groupMenu(bin)));
    await tap(tester, find.text(loc.trashEmptyAction));
    await tap(tester, find.text(loc.deleteForGood));
    expect(titles(tester), isEmpty);
    expect(find.text(loc.trashIsEmpty), findsWidgets);
    expect(find.byTooltip(loc.groupMenu(bin)), findsNothing);

    // It is only in the tree while somebody is there.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip(loc.placesShow));
    expect(place(bin), findsNothing);
  });

  /// Drags with the mouse, in small steps like a real one.
  Future<TestGesture> drag(
    WidgetTester tester,
    Finder from,
    Finder to,
  ) async {
    final start = tester.getCenter(from);
    final end = tester.getCenter(to);
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 1; i <= 40; i++) {
      await gesture.moveTo(Offset.lerp(start, end, i / 40)!);
      await tester.pump(const Duration(milliseconds: 8));
    }
    return gesture;
  }

  Future<void> drop(WidgetTester tester, TestGesture gesture) async {
    await gesture.up();
    await tester.pumpAndSettle();
  }

  group('a mouse', () {
    testWidgets('drags an entry into a group of the tree', (tester) async {
      await show(tester, size: computer, platform: TargetPlatform.macOS);
      final gesture = await drag(tester, row('Bank'), place('Travel'));
      expect(find.text(loc.quotedTitle('Bank')), findsOneWidget);
      expect(tester.widget<PlaceTile>(place('Travel')).isTarget, isTrue);
      await drop(tester, gesture);
      expect(entry('Bank').parent, groupOf('Travel'));
    });

    testWidgets('drags everything which is selected', (tester) async {
      await show(tester, size: computer, platform: TargetPlatform.windows);
      navigation().select([entry('Bank'), entry('Hotel')]);
      await tester.pumpAndSettle();
      final gesture = await drag(tester, row('Hotel'), place('Work'));
      expect(find.text(loc.contentsEntries(2)), findsOneWidget);
      await drop(tester, gesture);
      expect(entry('Bank').parent, groupOf('Work'));
      expect(entry('Hotel').parent, groupOf('Work'));
      expect(navigation().isSelecting, isFalse);
    });

    testWidgets('drags a group into another, the top and the trash', (
      tester,
    ) async {
      await show(tester, size: computer, platform: TargetPlatform.windows);
      await drop(tester, await drag(tester, place('Travel'), place('Work')));
      expect(groupOf('Travel').parent, groupOf('Work'));
      navigation().go(GroupPlace(groupOf('Travel')));
      await tester.pumpAndSettle();
      await drop(
        tester,
        await drag(
          tester,
          place('Travel'),
          find.text(loc.groupListAppBarTitle),
        ),
      );
      expect(groupOf('Travel').parent, root);
      await drop(
        tester,
        await drag(
          tester,
          place('Travel'),
          place(file.recycleBin!.name.get()!),
        ),
      );
      expect(groupOf('Travel').isInRecycleBin(), isTrue);
    });

    testWidgets('opens a group by waiting on it', (tester) async {
      await show(tester, size: computer, platform: TargetPlatform.windows);
      expect(place('Servers'), findsNothing);
      final gesture = await drag(tester, row('Bank'), place('Work'));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(place('Servers'), findsOneWidget);
      await gesture.moveTo(tester.getCenter(place('Servers')));
      await tester.pump();
      await drop(tester, gesture);
      expect(entry('Bank').parent, groupOf('Servers'));
    });

    testWidgets('may move a little during a click', (tester) async {
      await show(tester, size: computer, platform: TargetPlatform.windows);
      final gesture = await tester.startGesture(
        tester.getCenter(row('Bank')),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(2, 1));
      await gesture.moveBy(const Offset(1, 1));
      await drop(tester, gesture);
      expect(
        tester
            .widget<EntryDetailsScreen>(find.byType(EntryDetailsScreen))
            .entry
            .label,
        'Bank',
      );
      expect(entry('Bank').parent, root);
    });

    testWidgets('may move a little on a button in a row', (tester) async {
      await show(tester, size: computer, platform: TargetPlatform.windows);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byTooltip(loc.placesShowSubgroups('Work'))),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(2, 1));
      await gesture.moveBy(const Offset(1, 1));
      await drop(tester, gesture);
      expect(place('Servers'), findsOneWidget);
      expect(navigation().place, const AllEntries());
    });
  });

  testWidgets('a finger still swipes to copy', (tester) async {
    final copies = recordCopiesOnAndroid();
    await show(tester, platform: TargetPlatform.android);
    await tester.fling(row('Bank'), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(copies, [('secret of Bank', isSecret: true)]);
    expect(entry('Bank').parent, root);
  });

  testWidgets('a damaged vault is not made worse', (tester) async {
    await show(tester);
    final travel = groupOf('Travel');
    final twin = KdbxEntry.create(file, travel)
      ..setString(KdbxKeyCommon.TITLE, PlainValue('Twin'));
    travel.addEntry(twin);
    twin.forceSetUuid(entry('Bank').uuid);
    await tester.pumpAndSettle();
    await longPress(tester, row('Bank'));
    await tap(tester, moveSelection());
    await tap(tester, place('Travel'));
    expect(entry('Bank').parent, root);
    expect(find.text(loc.duplicateEntriesDialogTitle), findsOneWidget);
  });

  for (final size in [phone, tablet]) {
    testWidgets('large text fits everywhere at ${size.width}', (tester) async {
      await show(tester, size: size, textScale: 2);
      await longPress(tester, row('Bank'));
      await tap(tester, moveSelection());
      expect(find.byType(GroupSheetTitle), findsOneWidget);
      await tap(tester, place(loc.placesNewGroup));
      expect(button(loc.groupCreateAndMove), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('contents', () {
    final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
    final root = file.body.rootGroup;
    String? contents() => GroupActions.contentsOf(loc, root);
    expect(contents(), isNull);
    final work = file.createGroup(parent: root, name: 'Work');
    expect(contents(), loc.contentsGroups(1));
    work.addEntry(KdbxEntry.create(file, work));
    expect(
      contents(),
      loc.contentsBoth(loc.contentsEntries(1), loc.contentsGroups(1)),
    );
    expect(GroupActions.contentsOf(loc, work), loc.contentsEntries(1));
  });
}
