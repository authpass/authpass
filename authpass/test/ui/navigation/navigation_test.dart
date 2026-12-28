import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/main_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/mail/mail_screen.dart';
import 'package:authpass/ui/screens/password_generator.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/copy_button.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

/// A file on this device, as far as the notice about it is concerned.
class _LocalFileSource extends UpgradeFileSource implements FileSourceLocal {
  _LocalFileSource(super.stored);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final loc = AppLocalizationsEn();
  final details = find.byType(EntryDetailsScreen);

  const phone = Size(400, 900);
  const tablet = Size(1000, 900);
  const computer = Size(1400, 900);

  /// Two groups, of which one has a group in it:
  /// Bank, Work/Mail (with a code), Work/Servers/Host, and Old in the bin.
  Future<UpgradeHarness> show(
    WidgetTester tester, {
    Size size = phone,
    TargetPlatform? platform,
    double textScale = 1,
    bool local = false,
    FakeMailCloud? cloud,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final root = file.body.rootGroup;
      final work = file.createGroup(parent: root, name: 'Work');
      final servers = file.createGroup(parent: work, name: 'Servers');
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
      add(work, 'Mail').setString(
        KdbxKey('otp'),
        ProtectedValue.fromString('otpauth://totp/Mail?secret=MZXW6YTB'),
      );
      add(servers, 'Host');
      file.deleteEntry(add(root, 'Old'));
      final bytes = await file.save();
      if (!local) {
        return UpgradeHarness.open(bytes);
      }
      final harness = await UpgradeHarness.create(_LocalFileSource(bytes));
      await harness.bloc
          .openFile(harness.source, kdbx3FixtureCredentials())
          .last;
      return harness;
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      theme: ThemeData(platform: platform),
      textScaler: TextScaler.linear(textScale),
      cloud: cloud,
    );
    return harness;
  }

  Iterable<String?> titles(WidgetTester tester) => tester
      .widgetList<PasswordEntryTile>(find.byType(PasswordEntryTile))
      .map((tile) => tile.vm.label);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Goes to a group from the title of the list.
  Future<void> open(WidgetTester tester, String group) async {
    await tap(tester, find.byTooltip(loc.placesShow));
    await tap(tester, find.widgetWithText(PlaceTile, group));
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
  }

  for (final (size, bar) in [
    (const Size(839, 900), BottomNavigation),
    (const Size(840, 900), NavigationSideRail),
    (const Size(1199, 900), NavigationSideRail),
    (const Size(1200, 900), NavigationSidePanel),
    // Phones held sideways.
    (const Size(667, 375), BottomNavigation),
    (const Size(832, 384), NavigationSideRail),
  ]) {
    testWidgets('$size has a $bar', (tester) async {
      await show(tester, size: size);
      for (final type in [
        BottomNavigation,
        NavigationSideRail,
        NavigationSidePanel,
      ]) {
        expect(
          find.byType(type),
          type == bar ? findsOneWidget : findsNothing,
          reason: '$type',
        );
      }
      expect(titles(tester), contains('Bank'));
    });
  }

  for (final size in [phone, tablet]) {
    testWidgets('the title leads to a group at ${size.width}', (tester) async {
      await show(tester, size: size);
      await open(tester, 'Work');
      expect(find.byType(PlacesList), findsNothing);
      expect(titles(tester), ['Mail']);

      // The groups in it come first, and lead further.
      await tap(tester, find.widgetWithText(ListTile, 'Servers'));
      expect(titles(tester), ['Host']);
      await tap(tester, find.byType(BackButton));
      expect(titles(tester), ['Mail']);
      await tap(tester, find.byType(BackButton));
      expect(titles(tester), ['Bank', 'Host', 'Mail']);
      expect(find.byType(BackButton), findsNothing);
    });
  }

  testWidgets('a computer always shows the groups', (tester) async {
    await show(tester, size: computer);
    expect(find.widgetWithText(PlaceTile, 'Servers'), findsNothing);
    await tap(tester, find.byTooltip(loc.placesShowSubgroups('Work')));
    await tap(tester, find.widgetWithText(PlaceTile, 'Servers'));
    expect(titles(tester), ['Host']);
    await tap(tester, find.widgetWithText(PlaceTile, loc.placeAllEntries));
    expect(titles(tester), ['Bank', 'Host', 'Mail']);
  });

  testWidgets('the recycle bin is a group like the others', (tester) async {
    final harness = await show(tester, size: computer);
    final bin = harness.file.recycleBin!;
    await tap(tester, find.widgetWithText(PlaceTile, bin.name.get()!));
    expect(titles(tester), ['Old']);
  });

  testWidgets('a search in a group covers the groups in it', (tester) async {
    await show(tester);
    await open(tester, 'Work');
    await search(tester, 'host');
    expect(titles(tester), ['Host']);

    await search(tester, 'bank');
    expect(titles(tester), isEmpty);
    expect(find.text(loc.searchNoResults), findsOneWidget);
    await tap(tester, find.text(loc.searchEverywhere));
    expect(titles(tester), ['Bank']);
    expect(find.text('bank'), findsOneWidget);
    expect(find.text(loc.searchEverywhere), findsNothing);

    await tap(tester, find.byTooltip(loc.searchClear));
    expect(titles(tester), ['Bank', 'Host', 'Mail']);
  });

  testWidgets('notices do not cover a search or a group', (tester) async {
    final harness = await show(tester, local: true);
    final notice = find.text(
      loc.backupWarningMessage(harness.source.displayName),
    );
    expect(notice, findsOneWidget);

    await search(tester, 'bank');
    expect(notice, findsNothing);
    await tap(tester, find.byTooltip(loc.searchClear));
    expect(notice, findsOneWidget);

    await open(tester, 'Work');
    expect(notice, findsNothing);
    await tap(tester, find.byType(BackButton));
    expect(notice, findsOneWidget);
    await tap(tester, find.byTooltip(loc.dismissBackupButton));
    final appData = await harness.bloc.appDataBloc.load();
    expect(appData.dismissedBackupLocalFiles, [harness.source.uuid]);
  });

  testWidgets('going to another place at the side ends the search', (
    tester,
  ) async {
    await show(tester, size: computer);
    await search(tester, 'bank');
    await tap(tester, find.widgetWithText(PlaceTile, 'Work'));
    expect(titles(tester), ['Mail']);
    expect(find.text('bank'), findsNothing);
  });

  testWidgets('a new entry goes into the group', (tester) async {
    final harness = await show(tester);
    await open(tester, 'Work');
    await tap(tester, find.byTooltip(loc.newEntryAction));
    expect(details, findsOneWidget);
    final work = harness.file.body.rootGroup.groups.firstWhere(
      (group) => group.name.get() == 'Work',
    );
    expect(work.entries, hasLength(2));
  });

  for (final size in [phone, tablet, computer]) {
    testWidgets('nothing stays of a deleted group at ${size.width}', (
      tester,
    ) async {
      final harness = await show(tester, size: size);
      final file = harness.file;
      final group = file.createGroup(
        parent: file.body.rootGroup,
        name: 'Short',
      );
      await tester.pumpAndSettle();
      if (size == computer) {
        await tap(tester, find.widgetWithText(PlaceTile, 'Short'));
      } else {
        await open(tester, 'Short');
      }
      expect(find.text(loc.placeGroupEmpty), findsOneWidget);

      file.deletePermanently(group);
      await tester.pumpAndSettle();
      expect(find.text('Short'), findsNothing);
      expect(titles(tester), ['Bank', 'Host', 'Mail']);
    });
  }

  testWidgets('shortcuts do nothing with the entry behind the generator', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    await show(tester, size: computer, platform: TargetPlatform.windows);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
    }

    await tap(tester, find.text('Bank'));
    await press(LogicalKeyboardKey.keyC);
    expect(copied, ['secret of Bank']);

    await tap(tester, find.text(loc.navGenerator));
    expect(find.byType(PasswordGeneratorScreen), findsOneWidget);
    await press(LogicalKeyboardKey.keyC);
    expect(copied, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    // A search leaves it, and the entry is still the same.
    await press(LogicalKeyboardKey.keyF);
    expect(find.byType(PasswordGeneratorScreen), findsNothing);
    expect(
      tester.widget<EntryDetailsScreen>(details).entry.label,
      'Bank',
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
  });

  for (final size in [tablet, computer]) {
    testWidgets('a screen reader finds everything at ${size.width}', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await show(tester, size: size);
      Finder label(Pattern text) => find.bySemanticsLabel(text);
      final list = label(RegExp('^Host'));
      final settings = label(loc.navSettings);
      expect(list, findsOneWidget);
      expect(settings, findsOneWidget);

      await tap(tester, find.text('Bank'));
      expect(label(loc.editAction), findsOneWidget);
      expect(list, findsOneWidget);
      expect(settings, findsOneWidget);

      await tap(tester, find.text(loc.navSettings));
      expect(settings, findsWidgets);
      expect(label(loc.navGenerator), findsOneWidget);
      expect(list, findsNothing);
      handle.dispose();
    });
  }

  /// Opens the form of an entry and changes its title.
  Future<void> edit(WidgetTester tester) async {
    await tap(tester, find.text('Bank'));
    await tap(tester, find.text(loc.editAction));
    await tester.enterText(
      find
          .descendant(
            of: find.byType(EntryDetails),
            matching: find.byType(TextField),
          )
          .first,
      'Edited',
    );
    await tester.pumpAndSettle();
  }

  for (final (from, to) in [(phone, tablet), (tablet, phone)]) {
    testWidgets('a group stays open for editing from $from to $to', (
      tester,
    ) async {
      await show(tester, size: from);
      await open(tester, 'Work');
      await tester.longPress(find.widgetWithText(ListTile, 'Servers'));
      await tester.pumpAndSettle();
      await tap(tester, find.text(loc.groupNameAndIcon));
      await tester.enterText(
        find.widgetWithText(TextField, 'Servers'),
        'Renamed',
      );
      tester.view.physicalSize = to;
      await tester.pumpAndSettle();
      expect(find.text('Renamed'), findsOneWidget);
    });
  }

  testWidgets('locking asks before it loses an edit', (tester) async {
    final harness = await show(tester, size: tablet);
    await edit(tester);
    await tap(tester, find.text(loc.lockAction));
    expect(find.text(loc.unsavedChangesWarningTitle), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Edited'), findsWidgets);
    expect(harness.bloc.openedFiles.values, isNotEmpty);

    await tap(tester, find.text(loc.lockAction));
    // Without the screen which follows, as it needs more than is here.
    await tester.tap(find.text(loc.unsavedChangesDiscardActionLabel));
    await tester.idle();
    expect(harness.bloc.openedFiles.values, isEmpty);
  });

  testWidgets('locking in the settings asks before it loses an edit', (
    tester,
  ) async {
    final harness = await show(tester, size: tablet);
    await edit(tester);
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.lockAllFiles));
    expect(find.text(loc.unsavedChangesWarningTitle), findsOneWidget);
    expect(harness.bloc.openedFiles.values, isNotEmpty);
  });

  testWidgets('the settings from the menu of a Mac ask, too', (tester) async {
    final harness = await show(tester, size: tablet);
    await edit(tester);
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(PreferencesScreen.route())
        .ignore();
    await tester.pumpAndSettle();
    await tap(tester, find.text(loc.lockAllFiles));
    expect(find.text(loc.unsavedChangesWarningTitle), findsOneWidget);
    expect(harness.bloc.openedFiles.values, isNotEmpty);
  });

  testWidgets('opening another vault asks before it loses an edit', (
    tester,
  ) async {
    await show(tester, size: tablet);
    await edit(tester);
    await tap(tester, find.byTooltip(loc.placesShow));
    await tap(
      tester,
      find.widgetWithText(PlaceTile, loc.menuItemOpenAnotherFile),
    );
    expect(find.text(loc.unsavedChangesWarningTitle), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // Still in the sheet, with the edit below it.
    expect(find.byType(PlacesList), findsOneWidget);
    expect(find.text('Edited'), findsWidgets);

    await tap(
      tester,
      find.widgetWithText(PlaceTile, loc.menuItemOpenAnotherFile),
    );
    await tap(tester, find.text(loc.unsavedChangesDiscardActionLabel));
    // Asks only once.
    expect(find.text(loc.unsavedChangesWarningTitle), findsNothing);
    expect(find.byType(PlacesList), findsNothing);
    expect(find.byType(SelectFileScreen), findsOneWidget);
  });

  testWidgets('shortcuts leave a hidden form and search alone', (tester) async {
    final harness = await show(
      tester,
      size: computer,
      platform: TargetPlatform.windows,
    );
    harness.file.body.rootGroup.entries
        .firstWhere((entry) => entry.label == 'Bank')
        .setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(''));
    await search(tester, 'bank');
    await tap(tester, find.widgetWithText(PasswordEntryTile, 'Bank'));
    await tap(tester, find.text(loc.editAction));
    await tap(tester, find.text(loc.navSettings));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tap(tester, find.widgetWithText(PlaceTile, loc.placeAllEntries));
    expect(titles(tester), ['Bank']);
    expect(
      tester
          .widgetList<EditableText>(
            find.descendant(
              of: find.byType(EntryDetails),
              matching: find.byType(EditableText),
            ),
          )
          .map((field) => field.controller.text)
          .where((text) => text.isNotEmpty),
      ['Bank'],
    );
  });

  testWidgets('deleting a group in the sheet can be undone', (tester) async {
    final harness = await show(tester);
    final root = harness.file.body.rootGroup;
    final group = harness.file.createGroup(parent: root, name: 'Short');
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip(loc.placesShow));
    await tester.longPress(find.widgetWithText(PlaceTile, 'Short'));
    await tester.pumpAndSettle();
    await tap(tester, find.text(loc.trashAction));
    // The sheet would cover the message.
    expect(find.byType(PlacesList), findsNothing);
    expect(group.parent, isNot(root));
    await tap(tester, find.text(loc.undoButtonLabel));
    expect(group.parent, root);
  });

  for (final (size, bar) in [
    (tablet, NavigationSideRail),
    (computer, NavigationSidePanel),
  ]) {
    testWidgets('a $bar on the right keeps out of the system bar', (
      tester,
    ) async {
      tester.platformDispatcher.localesTestValue = const [Locale('ar')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      tester.view.padding = const FakeViewPadding(right: 48);
      await show(tester, size: size);
      final add = find.descendant(
        of: find.byType(bar),
        matching: find.byIcon(AppIcons.add),
      );
      expect(tester.getRect(find.byType(bar)).right, size.width);
      expect(tester.getRect(add).right, lessThan(size.width - 48));
    });
  }

  testWidgets('turning a phone keeps the password of the generator', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, find.text(loc.navGenerator));
    String password() => tester
        .widget<CopyButton>(
          find.descendant(
            of: find.byType(PasswordGeneratorScreen),
            matching: find.byType(CopyButton),
          ),
        )
        .text;
    final made = password();
    for (final size in [phone.flipped, computer, phone]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(password(), made, reason: '$size');
    }
  });

  testWidgets('the generator in the navigation stays open', (tester) async {
    await show(tester);
    await tap(tester, find.text(loc.navGenerator));
    await tap(tester, find.text(loc.entryCopyAction));
    expect(find.byType(PasswordGeneratorScreen), findsOneWidget);
  });

  testWidgets('the tabs make room for the keyboard', (tester) async {
    await show(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(find.byType(BottomNavigation), findsNothing);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(find.byType(BottomNavigation), findsOneWidget);
  });

  for (final (size, scale) in [
    (const Size(280, 480), 1.0),
    (const Size(320, 480), 3.0),
    (const Size(740, 320), 2.0),
    (const Size(860, 360), 1.0),
    (const Size(860, 360), 3.0),
    (const Size(1200, 400), 3.0),
  ]) {
    testWidgets('everything fits $size with text $scale times as large', (
      tester,
    ) async {
      await show(
        tester,
        size: size,
        textScale: scale,
        cloud: FakeMailCloud(available: true, signedIn: true),
      );
      if (size.width < 1200) {
        await tap(tester, find.byTooltip(loc.placesShow));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tap(tester, find.byTooltip(loc.placesShow));
      }
      final work = find.widgetWithText(PlaceTile, 'Work');
      await tester.scrollUntilVisible(
        work,
        50,
        scrollable: find
            .descendant(
              of: find.byType(PlacesList),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      // Not at the edge of the window.
      await Scrollable.ensureVisible(tester.element(work), alignment: 0.5);
      await tester.pumpAndSettle();
      await tap(tester, work);
      if (size.width >= 1200) {
        await tester.drag(find.byType(PlacesList), const Offset(0, 1000));
        await tester.pumpAndSettle();
      }
      expect(find.text(loc.searchInPlace('Work')), findsOneWidget);
      await search(tester, 'nothing');
      for (final section in [
        loc.navMail,
        loc.navGenerator,
        loc.navSettings,
      ]) {
        final target = find.text(section).first;
        // Twice, because the list in the panel is in another one.
        for (var i = 0; i < 2; i++) {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
        }
        await tester.tap(target, warnIfMissed: true);
        await tester.pumpAndSettle();
      }
      expect(find.byType(PreferencesScreen), findsOneWidget);
    });
  }

  for (final size in [phone, tablet, computer]) {
    testWidgets('mail is there while signed in at ${size.width}', (
      tester,
    ) async {
      final cloud = FakeMailCloud(available: true);
      await show(tester, size: size, cloud: cloud);
      final mail = find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is BottomNavigation ||
              widget is NavigationSideRail ||
              widget is NavigationSidePanel,
        ),
        matching: find.text(loc.navMail),
      );
      expect(mail, findsNothing);

      cloud
        ..signedIn = true
        ..cloudStatus.add(
          CloudStatus(lastFetched: DateTime.utc(2026), messagesUnread: 3),
        );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Badge, '3'), findsOneWidget);
      await tap(tester, mail);
      expect(find.byType(MailScreen), findsOneWidget);
      expect(find.text(loc.mailEmptyTitle), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(MailScreen), findsNothing);
      expect(titles(tester), contains('Bank'));

      // Signing out hides the mail, wherever that happens.
      await tap(tester, mail);
      cloud.signedIn = false;
      await tester.pumpAndSettle();
      expect(find.byType(MailScreen), findsNothing);
      expect(mail, findsNothing);
      expect(titles(tester), contains('Bank'));
    });
  }

  testWidgets('mail which did not load can be loaded again', (tester) async {
    final cloud = FakeMailCloud(available: true, signedIn: true)
      ..offline = true
      ..messageList.add(const EmailMessageList.empty());
    await show(tester, cloud: cloud);
    await tap(tester, find.byIcon(AppIcons.email));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    // Another size of the window is no reason to try again.
    tester.view.physicalSize = const Size(420, 900);
    await tester.pumpAndSettle();
    expect(cloud.loads, 1);

    cloud.offline = false;
    await tap(tester, find.text(loc.retryDialogActionLabel));
    expect(find.text(loc.mailEmptyTitle), findsOneWidget);
  });

  testWidgets('signs out from the mail after asking', (tester) async {
    final cloud = FakeMailCloud(available: true, signedIn: true);
    await show(tester, cloud: cloud);
    await tap(tester, find.byIcon(AppIcons.email));
    final menu = find.descendant(
      of: find.byType(MailScreen),
      matching: find.byType(PopupMenuButton<VoidCallback>),
    );

    // Back only closes the menu.
    await tap(tester, menu);
    expect(find.text(loc.mailSignOut), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(loc.mailSignOut), findsNothing);
    expect(find.byType(MailScreen), findsOneWidget);

    await tap(tester, menu);
    await tap(tester, find.text(loc.mailSignOut));
    expect(find.text(loc.cloudSignOutVaults), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(cloud.tokenStatus, TokenStatus.confirmed);
    expect(find.byType(MailScreen), findsOneWidget);

    // Tells if it did not work.
    cloud.offline = true;
    await tap(tester, menu);
    await tap(tester, find.text(loc.mailSignOut));
    await tap(tester, find.text(loc.mailSignOut));
    expect(find.text(loc.genericErrorDialogTitle), findsOneWidget);
    await tap(tester, find.text('OK'));
    expect(find.byType(MailScreen), findsOneWidget);

    cloud.offline = false;
    await tap(tester, menu);
    await tap(tester, find.text(loc.mailSignOut));
    await tap(tester, find.text(loc.mailSignOut));
    expect(cloud.tokenStatus, TokenStatus.none);
    expect(find.byType(MailScreen), findsNothing);
    expect(titles(tester), contains('Bank'));
  });

  testWidgets('the bar at the bottom ignores the status bar', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
    await show(tester);
    expect(tester.getSize(find.byType(NavigationBar)).height, 72 + 34);
  });

  for (final size in [phone, tablet, computer]) {
    testWidgets('filling a login only needs the list at ${size.width}', (
      tester,
    ) async {
      tester.platformDispatcher.defaultRouteNameTestValue = '/autofill';
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      await show(tester, size: size);
      // The app has this route, but not the one around the screen here.
      expect(tester.takeException(), contains('/autofill'));
      expect(find.byType(PasswordList), findsOneWidget);
      expect(find.byType(BottomNavigation), findsNothing);
      expect(find.byType(NavigationSideRail), findsNothing);
      expect(find.byType(NavigationSidePanel), findsNothing);
      expect(find.byIcon(AppIcons.add), findsNothing);
    });
  }

  testWidgets('a login beside the list for filling can only be read', (
    tester,
  ) async {
    tester.platformDispatcher.defaultRouteNameTestValue = '/autofill';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final harness = await show(tester, size: computer);
    expect(tester.takeException(), contains('/autofill'));
    final entry = harness.file.body.rootGroup.getAllEntries().first;
    tester
        .widget<PasswordList>(find.byType(PasswordList))
        .onEntrySelected(entry, EntrySelectionType.passiveHighlight);
    await tester.pumpAndSettle();
    expect(find.byType(EntryView), findsOneWidget);
    expect(find.text(loc.editAction), findsNothing);
    expect(find.text(loc.selectionMove), findsNothing);
    expect(find.text(loc.entryPutInGroup), findsNothing);
    expect(find.byTooltip(loc.favoriteAdd), findsNothing);
    expect(find.byKey(const ValueKey('appBarOverflowMenu')), findsNothing);
  });

  group('the way back', () {
    const all = AllEntries();
    final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
    final work = GroupPlace(
      file.createGroup(parent: file.body.rootGroup, name: 'Work'),
    );

    test('leads through the places', () {
      final navigation = AppNavigation();
      expect(navigation.canGoBack, isFalse);
      navigation
        ..go(work)
        ..showSection(AppSection.settings)
        ..back();
      expect(navigation.section, AppSection.entries);
      expect(navigation.place, work);
      navigation.back();
      expect(navigation.place, all);
      expect(navigation.canGoBack, isFalse);
    });

    test('ends at all entries', () {
      final navigation = AppNavigation()
        ..go(work)
        ..go(all);
      expect(navigation.canGoBack, isFalse);
    });

    test('of the tab leads from another section to the last place', () {
      final navigation = AppNavigation()
        ..go(work)
        ..showSection(AppSection.generator)
        ..showEntries();
      expect(navigation.place, work);
      expect(navigation.section, AppSection.entries);
      navigation.showEntries();
      expect(navigation.place, all);
    });
  });
}
