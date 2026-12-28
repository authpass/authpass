import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx/vault_history.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/main_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/screens/history/event_list.dart';
import 'package:authpass/ui/screens/history/event_view.dart';
import 'package:authpass/ui/screens/history/history_screen.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:clock/clock.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../../util/history_fixture.dart';
import '../../../util/kdbx4_upgrade_util.dart';
import '../../../util/main_app_util.dart';
import '../../../util/passkey_fixture.dart';

void main() {
  final loc = AppLocalizationsEn();
  const phone = Size(400, 900);
  const wide = Size(1300, 1000);

  Future<UpgradeHarness> start(
    WidgetTester tester,
    Size size, {
    TextScaler? textScaler,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(historyHarness))!;
    await pumpMainApp(tester, harness.bloc, textScaler: textScaler);
    await tester.pumpAndSettle();
    return harness;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openHistory(WidgetTester tester, Size size) async {
    if (size == phone) {
      await tap(tester, find.byTooltip(loc.placesShow));
    }
    await tap(tester, find.widgetWithText(PlaceTile, loc.historyTitle));
    expect(find.byType(HistoryScreen), findsOneWidget);
  }

  Finder inList(String text) => find.descendant(
    of: find.byType(EventList),
    matching: find.text(text),
  );

  KdbxEntry entry(UpgradeHarness harness, String title) => harness
      .bloc
      .openedFilesKdbx
      .single
      .body
      .rootGroup
      .getAllEntries()
      .singleWhere((entry) => entry.label == title);

  String? password(KdbxEntry entry) =>
      entry.getString(KdbxKeyCommon.PASSWORD)?.getText();

  void testAt(
    String name,
    Future<void> Function(WidgetTester tester, Size size) test, {
    List<Size> sizes = const [phone, wide],
  }) {
    for (final size in sizes) {
      testWidgets(
        '$name, ${size == phone ? 'phone' : 'wide'}',
        (tester) =>
            withClock(Clock.fixed(historyNow), () => test(tester, size)),
      );
    }
  }

  testAt('says what happened, by day', (tester, size) async {
    await start(tester, size);
    await openHistory(tester, size);
    for (final text in [
      loc.mailToday,
      loc.historyPartsChanged('Password, User'),
      loc.mailYesterday,
      loc.historyTrashed,
      'Sat, Dec 26',
      loc.historyMoved('Work', 'Harbour Museum'),
      loc.historyPartsRemoved(loc.entryPasskeyLabel),
      loc.historyPartsAdded(loc.entryPasskeyLabel),
      loc.historyNewEntry,
    ]) {
      expect(inList(text), findsOneWidget, reason: text);
    }
    await tester.scrollUntilVisible(
      find.text(loc.historyEndVersions(20)),
      200,
      scrollable: find.descendant(
        of: find.byType(EventList),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text(loc.historyAdded), findsOneWidget);
  });

  testAt('shows a change, and uses the old password again', (
    tester,
    size,
  ) async {
    final harness = await start(tester, size);
    final bank = entry(harness, 'Bank');
    await openHistory(tester, size);
    await tap(tester, find.text(loc.historyPartsChanged('Password, User')));
    expect(find.byType(EventView), findsOneWidget);
    expect(
      find.byType(BottomNavigation),
      findsNothing,
      reason: 'covers everything',
    );
    expect(find.text('jane'), findsOneWidget);
    expect(find.text('jane.bank'), findsOneWidget);
    expect(find.textContaining('of Bank'), findsNothing);

    await tap(tester, find.text(loc.historyUseOldPassword));
    expect(password(bank), 'first of Bank');
    expect(bank.getString(KdbxKeyCommon.USER_NAME)?.getText(), 'jane.bank');
    expect(find.text(loc.earlierPasswordBack), findsOneWidget);
    // The change is still open, but there is nothing left to do.
    expect(find.byType(EventView), findsOneWidget);
    expect(find.text(loc.historyUseOldPassword), findsNothing);
    expect(find.byTooltip(loc.saveButtonLabel), findsWidgets);

    await tap(tester, find.text(loc.undoButtonLabel));
    expect(password(bank), 'second of Bank');
    expect(find.text(loc.historyUseOldPassword), findsOneWidget);
  });

  testAt('brings a passkey back', (tester, size) async {
    final harness = await start(tester, size);
    await openHistory(tester, size);
    await tap(
      tester,
      find.text(loc.historyPartsRemoved(loc.entryPasskeyLabel)),
    );
    expect(find.text('example.com'), findsOneWidget);
    expect(find.text(loc.entryPartNone), findsOneWidget);
    expect(find.text(loc.historyOldKeyHint), findsOneWidget);
    await tap(tester, find.text(loc.historyUseOldPasskey));
    expect(KdbxPasskey.isPresent(entry(harness, 'Shop')), isTrue);
  });

  testAt('takes something out of the trash, and moves it back', (
    tester,
    size,
  ) async {
    final harness = await start(tester, size);
    await openHistory(tester, size);
    await tap(tester, find.text(loc.historyTrashed));
    await tap(tester, find.text(loc.restoreFromRecycleBinAction));
    expect(entry(harness, 'Mail').parent?.name.get(), 'Work');
    // It still happened, but there is nothing left to do about it.
    expect(find.byType(EventView), findsOneWidget);
    expect(find.text(loc.restoreFromRecycleBinAction), findsNothing);
    if (size == phone) {
      await tap(tester, find.byType(BackButton));
    }
    await tap(tester, find.text(loc.historyMoved('Work', 'Harbour Museum')));
    await tap(tester, find.text(loc.historyMoveBack('Work')));
    expect(entry(harness, 'Tickets').parent?.name.get(), 'Work');
  });

  testAt('finds something in the history', (tester, size) async {
    await start(tester, size);
    await openHistory(tester, size);
    final search = find.widgetWithText(TextField, loc.historySearch);
    await tester.enterText(search, 'tick');
    await tester.pumpAndSettle();
    expect(inList(loc.historyNewEntry), findsOneWidget);
    expect(inList(loc.historyTrashed), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'nothing like it');
    await tester.pumpAndSettle();
    expect(find.text(loc.historyNothingFound), findsOneWidget);
    await tap(tester, find.byTooltip(loc.searchClear).last);
    expect(find.text(loc.historyTrashed), findsOneWidget);
  });

  testAt('takes the whole vault back, and undoes that', (tester, size) async {
    final harness = await start(tester, size);
    await openHistory(tester, size);
    await tap(
      tester,
      find.text(loc.historyPartsRemoved(loc.entryPasskeyLabel)),
    );
    await tester.ensureVisible(find.text(loc.rollbackAction));
    await tap(tester, find.text(loc.rollbackAction));
    final sheet = find.byType(GroupSheetActions);
    for (final text in [
      loc.rollbackTitle('Dec 12, 11:05 AM'),
      loc.rollbackRestored(loc.contentsEntries(1)),
      loc.rollbackMoved(loc.contentsEntries(1)),
      loc.rollbackValues(loc.contentsEntries(2)),
      loc.restoreTo('Work'),
    ]) {
      expect(
        find.text(text, skipOffstage: false),
        findsWidgets,
        reason: text,
      );
    }
    // It has none now, so nothing can get lost.
    expect(find.byIcon(AppIcons.warning), findsNothing);
    await tap(
      tester,
      find.descendant(of: sheet, matching: find.text(loc.cancel)),
    );
    expect(password(entry(harness, 'Bank')), 'second of Bank');

    await tap(tester, find.text(loc.rollbackAction));
    await tap(tester, find.text(loc.rollbackConfirm));
    expect(find.text(loc.rollbackDone('Dec 12, 11:05 AM')), findsOneWidget);
    expect(password(entry(harness, 'Bank')), 'first of Bank');
    expect(entry(harness, 'Mail').parent?.name.get(), 'Work');
    expect(entry(harness, 'Tickets').parent?.name.get(), 'Work');
    expect(KdbxPasskey.isPresent(entry(harness, 'Shop')), isTrue);

    await tap(tester, find.text(loc.undoButtonLabel));
    expect(password(entry(harness, 'Bank')), 'second of Bank');
    expect(entry(harness, 'Mail').isInRecycleBin(), isTrue);
    expect(entry(harness, 'Tickets').parent?.name.get(), 'Harbour Museum');
    expect(KdbxPasskey.isPresent(entry(harness, 'Shop')), isFalse);
  });

  testAt('warns if an entry loses its passkey', (tester, size) async {
    final harness = await start(tester, size);
    final shop = entry(harness, 'Shop');
    KdbxPasskey.write(shop, generatePasskey());
    await tester.pumpAndSettle();
    await openHistory(tester, size);
    await tap(tester, inList(loc.historyTrashed));
    await tester.ensureVisible(find.text(loc.rollbackAction));
    await tap(tester, find.text(loc.rollbackAction));
    expect(find.text(loc.rollbackLosesPasskey('Shop')), findsOneWidget);
  });

  testAt('leads to the entry', (tester, size) async {
    await start(tester, size);
    await openHistory(tester, size);
    await tap(tester, find.text(loc.historyPartsChanged('Password, User')));
    await tester.ensureVisible(find.text(loc.mailOpenEntry));
    await tap(tester, find.text(loc.mailOpenEntry));
    expect(find.byType(EntryView), findsOneWidget);
    expect(find.byType(HistoryScreen), findsNothing);
  });

  testAt('asks again if the vault changed in the meantime', (
    tester,
    size,
  ) async {
    final harness = await start(tester, size);
    await openHistory(tester, size);
    await tap(tester, inList(loc.historyTrashed));
    await tester.ensureVisible(find.text(loc.rollbackAction));
    await tap(tester, find.text(loc.rollbackAction));
    expect(find.text(loc.rollbackChanged), findsNothing);

    final group = entry(harness, 'Bank').parent!;
    final added = KdbxEntry.create(harness.bloc.openedFilesKdbx.single, group);
    group.addEntry(added);
    added.setString(KdbxKeyCommon.TITLE, PlainValue('Library'));
    await tap(tester, find.text(loc.rollbackConfirm));
    expect(find.text(loc.rollbackChanged), findsOneWidget);
    expect(added.isInRecycleBin(), isFalse);

    await tap(tester, find.text(loc.rollbackConfirm));
    expect(find.text(loc.rollbackConfirm), findsNothing);
    expect(added.isInRecycleBin(), isTrue);
  });

  testAt('asks again even if what happened is gone', (tester, size) async {
    final harness = await start(tester, size);
    await openHistory(tester, size);
    await tap(tester, inList(loc.historyTrashed));
    await tester.ensureVisible(find.text(loc.rollbackAction));
    await tap(tester, find.text(loc.rollbackAction));

    final file = harness.bloc.openedFilesKdbx.single;
    file.recycleBin!.entries.forEach(file.deletePermanently);
    await tester.pumpAndSettle();
    await tap(tester, find.text(loc.rollbackConfirm));
    expect(find.text(loc.rollbackChanged), findsOneWidget);
    await tap(tester, find.text(loc.cancel));
    expect(find.text(loc.rollbackConfirm), findsNothing);
  });

  testAt('says which new group stays, and what goes to the trash', (
    tester,
    size,
  ) async {
    final harness = await start(tester, size);
    final file = harness.bloc.openedFilesKdbx.single;
    final root = file.body.rootGroup;
    final bank = entry(harness, 'Bank');
    KdbxGroup create(String name) => file.createGroup(parent: root, name: name);
    final (first, second) = (create('First'), create('Second'));
    TreeChange.move([bank], first);
    // The vault doesn't know any more where the entry was.
    file.move(bank, second);
    bank.history.clear();
    final shop = KdbxEntry.create(file, first);
    first.addEntry(shop);
    await openHistory(tester, size);
    await tap(tester, inList(loc.historyTrashed));
    await tester.ensureVisible(find.text(loc.rollbackAction));
    await tap(tester, find.text(loc.rollbackAction));
    final note = find.text(loc.rollbackKept(loc.contentsGroups(1)));
    await tester.scrollUntilVisible(
      note,
      200,
      scrollable: find
          .ancestor(
            of: find.byType(GroupSheetTitle),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(note, findsOneWidget);
    expect(
      find.text(loc.rollbackTrashed(loc.contentsGroups(1))),
      findsOneWidget,
    );
  });

  testAt('goes back step by step', sizes: [phone], (tester, size) async {
    await start(tester, size);
    await openHistory(tester, size);
    await tap(tester, find.text(loc.historyTrashed));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(EventView), findsNothing);
    expect(find.byType(HistoryScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HistoryScreen), findsNothing);
  });

  testAt('an entry leads to its own history', (tester, size) async {
    final harness = await start(tester, size);
    AppNavigation.current!.showEntry(entry(harness, 'Bank'));
    await tester.pumpAndSettle();
    final row = find.text(loc.entryChangedAt(loc.timeToday('8:47 AM')));
    await tester.ensureVisible(row);
    await tap(tester, row);
    expect(find.byType(EntryHistoryScreen), findsOneWidget);
    // Together with what happened to several entries at once.
    expect(find.text(loc.historyAdded), findsOneWidget);
    expect(find.text(loc.historyTrashed), findsNothing);
    await tap(tester, find.text(loc.historyPartsChanged('Password, User')));
    await tap(tester, find.text(loc.historyUseOldPassword));
    expect(password(entry(harness, 'Bank')), 'first of Bank');
    await tap(tester, find.byType(BackButton).last);
    await tap(tester, find.byType(BackButton).last);
    expect(find.byType(EntryView), findsOneWidget);
  });

  testAt('closes the preview and the history of an entry, too', (
    tester,
    size,
  ) async {
    for (final opensPreview in [true, false]) {
      final harness = await start(tester, size);
      if (opensPreview) {
        await openHistory(tester, size);
        await tap(tester, inList(loc.historyTrashed));
        await tester.ensureVisible(find.text(loc.rollbackAction));
        await tap(tester, find.text(loc.rollbackAction));
      } else {
        AppNavigation.current!.showEntry(entry(harness, 'Bank'));
        await tester.pumpAndSettle();
        final row = find.text(loc.entryChangedAt(loc.timeToday('8:47 AM')));
        await tester.ensureVisible(row);
        await tap(tester, row);
        await tap(tester, find.text(loc.historyPartsChanged('Password, User')));
      }
      await tester.runAsync(
        () => harness.bloc.close(harness.bloc.openedFilesKdbx.single),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testAt('reads the history once after a large change', (tester, size) async {
    final harness = await start(tester, size);
    final file = harness.bloc.openedFilesKdbx.single;
    final group = file.body.rootGroup.groups.first;
    await openHistory(tester, size);
    for (var i = 0; i < 1000; i++) {
      final added = KdbxEntry.create(file, group);
      group.addEntry(added);
      added.setString(KdbxKeyCommon.TITLE, PlainValue('$i'));
    }
    final time = Stopwatch()..start();
    TreeChange.trash(group.entries.toList());
    await tester.pumpAndSettle();
    // Reading it for each of them took more than a minute.
    expect(time.elapsed, lessThan(const Duration(seconds: 10)));
    await tap(tester, inList(loc.historyAdded).first);
    expect(tester.widgetList(find.byType(ListTile)).length, lessThan(100));
  });

  testAt('an older value stays hidden if the field is protected now', (
    tester,
    size,
  ) async {
    final harness = await start(tester, size);
    final bank = entry(harness, 'Bank');
    final pin = KdbxKey('PIN');
    bank.setString(pin, PlainValue('1111'));
    harness.bloc.openedFilesKdbx.single.markClean([bank]);
    bank.setString(pin, ProtectedValue.fromString('2222'));
    await tester.pumpAndSettle();
    await openHistory(tester, size);
    await tap(tester, inList(loc.historyPartsChanged('PIN')));
    expect(find.byTooltip(loc.entryShowValue('PIN')), findsNWidgets(2));
    expect(find.text('1111'), findsNothing);
  });

  testAt('leaves when the vault closes', (tester, size) async {
    final harness = await start(tester, size);
    await openHistory(tester, size);
    final file = harness.bloc.openedFilesKdbx.single;
    expect(VaultHistory.of(file).events, isNotEmpty);
    await tester.runAsync(() => harness.bloc.close(file));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('has room for large text', (tester) async {
    await withClock(Clock.fixed(historyNow), () async {
      await start(
        tester,
        const Size(320, 700),
        textScaler: const TextScaler.linear(2),
      );
      await openHistory(tester, phone);
      await tap(
        tester,
        find.textContaining(loc.historyPartsChanged('Password, User')).first,
      );
      expect(find.byType(EventView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text(loc.rollbackAction),
        200,
        scrollable: find.descendant(
          of: find.byType(EventView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text(loc.rollbackAction));
      expect(find.text(loc.rollbackConfirm), findsOneWidget);
      final title = tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: find.byType(GroupSheetTitle),
              matching: find.byType(RichText),
            )
            .first,
      );
      expect(title.text.toPlainText(), contains('8:47'));
      expect(title.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
