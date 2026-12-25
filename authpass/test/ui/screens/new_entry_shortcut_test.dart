import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/password_generator.dart';
import 'package:authpass/ui/widgets/no_entry_selected.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/ui/widgets/shortcut/shortcuts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  final details = find.byType(EntryDetailsScreen);
  final hint = find.text(loc.selectEntryPlaceholder);

  const wide = Size(1200, 900);
  const narrow = Size(400, 900);

  Future<KdbxFile> createFile(String name, {required bool withEntry}) async {
    final file = KdbxFormat().create(kdbx3FixtureCredentials(), name);
    if (withEntry) {
      file.body.rootGroup.addEntry(
        KdbxEntry.create(file, file.body.rootGroup)
          ..setString(KdbxKeyCommon.TITLE, PlainValue('Login $name')),
      );
    }
    return file;
  }

  Future<UpgradeHarness> show(
    WidgetTester tester, {
    Size size = wide,
    TargetPlatform platform = TargetPlatform.windows,
    bool withEntry = true,
    bool secondFile = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = await createFile('One', withEntry: withEntry);
      final harness = await UpgradeHarness.open(await file.save());
      if (secondFile) {
        final other = await createFile('Two', withEntry: true);
        await harness.bloc
            .openFile(
              UpgradeFileSource(await other.save(), uuid: 'other'),
              kdbx3FixtureCredentials(),
            )
            .last;
      }
      return harness;
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      theme: ThemeData(platform: platform),
    );
    return harness;
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey modifier,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
  }

  /// Opens the form of the entry in the list.
  Future<void> edit(WidgetTester tester) async {
    await tester.tap(find.text('Login One'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.editAction));
    await tester.pumpAndSettle();
  }

  int count(UpgradeHarness harness) =>
      harness.file.body.rootGroup.getAllEntries().length;

  group('with no entry selected', () {
    testWidgets('a computer shows the shortcuts', (tester) async {
      await show(tester);
      expect(hint, findsOneWidget);
      for (final keys in ['Ctrl+F', '↑ ↓', 'Ctrl+C', 'Ctrl+T', 'Ctrl+N']) {
        expect(find.text(keys), findsOneWidget, reason: keys);
      }
    });

    testWidgets('a Mac shows its own keys', (tester) async {
      await show(tester, platform: TargetPlatform.macOS);
      for (final keys in ['⌘F', '⌘C', '⌘T', '⌘N']) {
        expect(find.text(keys), findsOneWidget, reason: keys);
      }
    });

    testWidgets('a tablet shows no shortcuts', (tester) async {
      await show(tester, platform: TargetPlatform.android);
      expect(hint, findsOneWidget);
      expect(find.textContaining('Ctrl'), findsNothing);
      expect(find.text(loc.shortcutMoveUpDown), findsNothing);
    });

    testWidgets('an empty database has only the button in the list', (
      tester,
    ) async {
      final harness = await show(tester, withEntry: false);
      expect(find.byType(NoEntrySelected), findsOneWidget);
      expect(hint, findsNothing);
      expect(find.text(loc.emptyPasswordVaultButtonLabel), findsOneWidget);

      // An entry which arrives later, for example by a sync.
      harness.file.body.rootGroup.addEntry(
        KdbxEntry.create(harness.file, harness.file.body.rootGroup),
      );
      await tester.pumpAndSettle();
      expect(hint, findsOneWidget);
    });
  });

  group('the shortcut for a new entry', () {
    for (final (platform, modifier) in [
      (TargetPlatform.windows, LogicalKeyboardKey.control),
      (TargetPlatform.linux, LogicalKeyboardKey.control),
      (TargetPlatform.macOS, LogicalKeyboardKey.meta),
    ]) {
      testWidgets('works on ${platform.name}', (tester) async {
        final harness = await show(tester, platform: platform);
        await press(tester, modifier, LogicalKeyboardKey.keyN);
        expect(details, findsOneWidget);
        expect(count(harness), 2);
      });
    }

    testWidgets('leaves no blank entries behind', (tester) async {
      final harness = await show(tester);
      for (var i = 0; i < 3; i++) {
        await press(
          tester,
          LogicalKeyboardKey.control,
          LogicalKeyboardKey.keyN,
        );
      }
      expect(count(harness), 2);
      await tester.tap(find.text('Login One'));
      await tester.pumpAndSettle();
      expect(count(harness), 1);
      expect(harness.file.hasChangesToSave, false);
    });

    testWidgets('asks before it leaves an edit', (tester) async {
      final harness = await show(tester);
      await edit(tester);
      await tester.enterText(
        find.descendant(of: details, matching: find.byType(TextField)).first,
        'Edited',
      );
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyN);
      expect(find.text(loc.unsavedChangesWarningTitle), findsOneWidget);
      // The question covers the app, so a second one does nothing.
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyN);
      await tester.tap(
        find.text(
          MaterialLocalizations.of(
            tester.element(details),
          ).cancelButtonLabel,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edited'), findsOneWidget);
      expect(count(harness), 1);
    });

    testWidgets('does nothing on a phone while an entry covers the list', (
      tester,
    ) async {
      final harness = await show(tester, size: narrow);
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyN);
      expect(details, findsOneWidget);
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyN);
      expect(details, findsOneWidget);
      expect(count(harness), 2);
    });

    testWidgets('asks for the database if there are several', (tester) async {
      final harness = await show(tester, secondFile: true);
      // Also from a search, which hides the add button.
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyF);
      expect(find.byType(SpeedDial), findsNothing);
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyN);
      expect(details, findsNothing);
      expect(count(harness), 1);
      // Both have the same name in this test.
      expect(find.text(harness.source.displayName), findsNWidgets(2));
      await tester.tap(find.text(harness.source.displayName).first);
      await tester.pumpAndSettle();
      expect(details, findsOneWidget);
    });

    testWidgets('asks again after a search closed the question', (
      tester,
    ) async {
      final harness = await show(tester, secondFile: true);
      final names = find.text(harness.source.displayName);
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyN);
      expect(names, findsNWidgets(2));
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyF);
      expect(names, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byIcon(AppIcons.add), findsOneWidget);
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyN);
      expect(names, findsNWidgets(2));
    });

    testWidgets('closes the drawer', (tester) async {
      final harness = await show(tester);
      await tester.tap(find.byType(DrawerButton));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyN);
      expect(find.byType(Drawer), findsNothing);
      expect(details, findsOneWidget);
      expect(count(harness), 2);
    });
  });

  group('the shortcut for a password', () {
    Future<void> openAndPress(WidgetTester tester, {String? password}) async {
      final harness = await show(tester);
      if (password != null) {
        harness.file.body.rootGroup.getAllEntries().single.setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString(password),
        );
      }
      await edit(tester);
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyG);
    }

    testWidgets('changes nothing while reading an entry', (tester) async {
      final harness = await show(tester);
      await tester.tap(find.text('Login One'));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyG);
      expect(find.byType(PasswordGeneratorScreen), findsNothing);
      expect(harness.file.hasChangesToSave, false);
    });

    testWidgets('fills an empty field', (tester) async {
      await openAndPress(tester);
      expect(find.byType(PasswordGeneratorScreen), findsNothing);
      final password = tester
          .widgetList<EditableText>(
            find.descendant(of: details, matching: find.byType(EditableText)),
          )
          .singleWhere(
            (field) => field.style.fontFamily == AuthPassTheme.monoFontFamily,
          );
      expect(password.controller.text, isNotEmpty);
    });

    testWidgets('fills it once while the keys are held', (tester) async {
      await show(tester);
      await edit(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyG);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(find.byType(PasswordGeneratorScreen), findsNothing);
    });

    testWidgets('never replaces a password without asking', (tester) async {
      await openAndPress(tester, password: 'keep me');
      expect(find.byType(PasswordGeneratorScreen), findsOneWidget);
      // Not a second generator on top.
      await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyG);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PasswordGeneratorScreen), findsNothing);
      expect(details, findsOneWidget);
      expect(find.byType(ObscuredEntryFieldEditor), findsOneWidget);
    });
  });

  for (final (platform, lines) in [
    (TargetPlatform.windows, ['Ctrl+N: Add New Password', '?: Keyboard']),
    (TargetPlatform.macOS, ['⌘N: Add New Password', '⌃N: Select the next']),
  ]) {
    testWidgets('the help names the keys on ${platform.name}', (tester) async {
      await show(tester, platform: platform);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
      await tester.pumpAndSettle();
      expect(find.text(loc.shortcutHelpTitle), findsOneWidget);
      for (final line in lines) {
        expect(find.textContaining(line), findsOneWidget, reason: line);
      }
    });
  }

  testWidgets('Ctrl+N still moves through the list on a Mac', (tester) async {
    final harness = await show(tester, platform: TargetPlatform.macOS);
    await press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyN);
    expect(details, findsOneWidget);
    expect(find.text('Login One'), findsWidgets);
    expect(count(harness), 1);
  });

  test('the web app leaves Ctrl+N to the browser', () {
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    ]) {
      final web = shortcutsFor(platform, isWeb: true).map((s) => s.intent);
      expect(web.whereType<NewEntryIntent>(), isEmpty);
      expect(web.whereType<MoveDownIntent>(), hasLength(2));
      final app = shortcutsFor(platform, isWeb: false).map((s) => s.intent);
      expect(app.whereType<NewEntryIntent>(), hasLength(1));
      expect(
        app.whereType<MoveDownIntent>(),
        hasLength(platform == TargetPlatform.macOS ? 2 : 1),
      );
    }
  });
}
