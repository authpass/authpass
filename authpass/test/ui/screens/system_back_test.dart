import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  final list = find.byType(PasswordList);
  final details = find.byType(EntryDetailsScreen);
  final settings = find.byType(PreferencesScreen);
  final form = find.byType(EntryDetails);
  final unsavedChanges = find.text(loc.unsavedChangesWarningTitle);

  /// How often Back closed the app.
  late int closed;

  /// Whether Flutter told Android that it wants the next Back.
  late bool handlesBack;

  const phone = Size(400, 900);

  /// A tablet shows the list and the entry side by side, a computer also the
  /// groups.
  const tablet = Size(1000, 900);
  const computer = Size(1200, 900);
  final layouts = ValueVariant({phone, tablet, computer});

  /// Shows the app with a vault which has one entry.
  Future<void> show(WidgetTester tester, {Size? size}) async {
    tester.view.physicalSize = size ?? layouts.currentValue!;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    closed = 0;
    handlesBack = false;
    // Flutter tells Android nothing before the app is in front.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'SystemNavigator.pop':
          closed++;
        case 'SystemNavigator.setFrameworkHandlesBack':
          handlesBack = call.arguments as bool;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      file.body.rootGroup.addEntry(
        KdbxEntry.create(file, file.body.rootGroup)
          ..setString(KdbxKeyCommon.TITLE, PlainValue('Login')),
      );
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(tester, harness.bloc);
    expect(list, findsOneWidget);
  }

  /// Like Android 13 and later, which close the app without asking Flutter
  /// unless that said before that it wants Back.
  Future<void> back(WidgetTester tester) async {
    if (!handlesBack) {
      closed++;
      return;
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  /// Back by a swipe from the edge. Unlike the button, this goes to the pages
  /// first.
  Future<void> swipeBack(WidgetTester tester) async {
    if (!handlesBack) {
      closed++;
      return;
    }
    for (final call in [
      const MethodCall('startBackGesture', {
        'touchOffset': [5.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      }),
      const MethodCall('commitBackGesture'),
    ]) {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.backGesture.name,
        SystemChannels.backGesture.codec.encodeMethodCall(call),
        (_) {},
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> openEntry(WidgetTester tester) async {
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(details, findsOneWidget);
  }

  Future<void> editEntry(WidgetTester tester) async {
    await openEntry(tester);
    await tester.tap(find.text(loc.editAction));
    await tester.pumpAndSettle();
    expect(form, findsOneWidget);
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.text(loc.navSettings));
    await tester.pumpAndSettle();
    expect(settings, findsOneWidget);
    expect(list, findsNothing);
  }

  Future<void> search(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), 'nothing');
    await tester.pumpAndSettle();
    expect(find.text(loc.searchNoResults), findsOneWidget);
  }

  testWidgets('Back leaves an entry which was not edited', (tester) async {
    await show(tester);
    await openEntry(tester);

    await back(tester);
    expect(unsavedChanges, findsNothing);
    expect(details, findsNothing);
    expect(list, findsOneWidget);
    expect(closed, 0);

    await back(tester);
    expect(closed, 1);
  }, variant: layouts);

  testWidgets('Back leads from the form to the entry', (tester) async {
    await show(tester);
    await editEntry(tester);

    await back(tester);
    expect(unsavedChanges, findsNothing);
    expect(form, findsNothing);
    expect(details, findsOneWidget);

    await back(tester);
    expect(details, findsNothing);
    expect(closed, 0);
  }, variant: layouts);

  testWidgets('a swipe leads from the form to the entry', (tester) async {
    await show(tester);
    await editEntry(tester);

    await swipeBack(tester);
    expect(form, findsNothing);
    expect(details, findsOneWidget);
    expect(closed, 0);
  }, variant: layouts);

  testWidgets('Back asks before it discards an edit', (tester) async {
    await show(tester);
    await editEntry(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Login'),
      'Edited',
    );
    await tester.pumpAndSettle();

    await back(tester);
    expect(unsavedChanges, findsOneWidget);
    expect(details, findsOneWidget);

    // Back on the question keeps the edit.
    await back(tester);
    expect(unsavedChanges, findsNothing);
    expect(details, findsOneWidget);
    expect(find.text('Edited'), findsOneWidget);

    await back(tester);
    await tester.tap(find.text(loc.unsavedChangesDiscardActionLabel));
    await tester.pumpAndSettle();
    expect(form, findsNothing);
    expect(details, findsOneWidget);
    expect(find.text('Edited'), findsNothing);

    await back(tester);
    expect(details, findsNothing);
    expect(list, findsOneWidget);
    expect(closed, 0);
  }, variant: layouts);

  for (final (name, goBack) in [('Back', back), ('a swipe', swipeBack)]) {
    testWidgets('$name leads from the settings to the entries', (tester) async {
      await show(tester);
      await openSettings(tester);

      await goBack(tester);
      expect(settings, findsNothing);
      expect(list, findsOneWidget);
      expect(closed, 0);
      expect(handlesBack, isFalse);
    }, variant: layouts);

    testWidgets('$name ends a search', (tester) async {
      await show(tester);
      await search(tester);

      await goBack(tester);
      expect(find.text('nothing'), findsNothing);
      expect(find.text('Login'), findsOneWidget);
      expect(closed, 0);
      expect(handlesBack, isFalse);
    }, variant: layouts);

    testWidgets('$name hides the keyboard before it ends a search', (
      tester,
    ) async {
      await show(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await search(tester);

      await goBack(tester);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.text('nothing'), findsOneWidget);
      expect(handlesBack, isTrue);

      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      await goBack(tester);
      expect(find.text('nothing'), findsNothing);
      expect(closed, 0);
      expect(handlesBack, isFalse);
    }, variant: layouts);
  }

  testWidgets('the keyboard stays hidden after opening a result', (
    tester,
  ) async {
    await show(tester, size: phone);
    await tester.enterText(find.byType(TextField), 'login');
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byType(PasswordEntryTile));
    await tester.pumpAndSettle();
    expect(details, findsOneWidget);

    await back(tester);
    expect(find.byType(PasswordEntryTile), findsOneWidget);
    expect(find.text('login'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('a swipe leaves an entry', (tester) async {
    await show(tester);
    await openEntry(tester);

    await swipeBack(tester);
    expect(details, findsNothing);
    expect(list, findsOneWidget);
    expect(closed, 0);
    // Android can show the home screen behind the next swipe.
    expect(handlesBack, isFalse);
  }, variant: layouts);

  testWidgets('a swipe asks before it discards an edit', (tester) async {
    await show(tester);
    await editEntry(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Login'),
      'Edited',
    );
    await tester.pumpAndSettle();

    await swipeBack(tester);
    expect(unsavedChanges, findsOneWidget);

    // The dialog also covers the page, which must not lose the edit.
    await swipeBack(tester);
    expect(unsavedChanges, findsNothing);
    expect(find.text('Edited'), findsOneWidget);
    expect(closed, 0);
  }, variant: layouts);

  testWidgets('a swipe closes only the dialog over an entry', (tester) async {
    await show(tester);
    await openEntry(tester);
    unawaited(
      showDialog<void>(
        context: tester.element(details),
        builder: (_) => const AlertDialog(title: Text('Dialog')),
      ),
    );
    await tester.pumpAndSettle();

    await swipeBack(tester);
    expect(find.text('Dialog'), findsNothing);
    expect(details, findsOneWidget);

    await swipeBack(tester);
    expect(details, findsNothing);
    expect(closed, 0);
  }, variant: layouts);

  for (final (name, goBack) in [('Back', back), ('a swipe', swipeBack)]) {
    testWidgets('$name closes the entry beside a search first', (tester) async {
      await show(tester, size: tablet);
      await openEntry(tester);
      await search(tester);

      await goBack(tester);
      expect(details, findsNothing);
      expect(find.text('nothing'), findsOneWidget);
      expect(handlesBack, isTrue);

      await goBack(tester);
      expect(find.text('nothing'), findsNothing);
      expect(closed, 0);
      expect(handlesBack, isFalse);
    });

    testWidgets('$name leaves the settings before the entry they hide', (
      tester,
    ) async {
      await show(tester, size: tablet);
      await openEntry(tester);
      await openSettings(tester);

      await goBack(tester);
      expect(settings, findsNothing);
      expect(details, findsOneWidget);
      expect(handlesBack, isTrue);

      await goBack(tester);
      expect(details, findsNothing);
      expect(closed, 0);
      expect(handlesBack, isFalse);
    });
  }

  testWidgets('a swipe closes only the page over an entry', (tester) async {
    await show(tester);
    await openEntry(tester);
    unawaited(
      Navigator.of(tester.element(details), rootNavigator: true).push(
        MaterialPageRoute<void>(builder: (_) => const Text('Page')),
      ),
    );
    await tester.pumpAndSettle();

    await swipeBack(tester);
    expect(find.text('Page'), findsNothing);
    expect(details, findsOneWidget);

    await swipeBack(tester);
    expect(details, findsNothing);
    expect(closed, 0);
  }, variant: layouts);

  /// Turns the device, which switches between the layouts.
  Future<void> turn(WidgetTester tester) async {
    tester.view.physicalSize = tester.view.physicalSize == phone
        ? tablet
        : phone;
    await tester.pumpAndSettle();
  }

  testWidgets('turning the device keeps an edit', (tester) async {
    await show(tester);
    await editEntry(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Login'),
      'Edited',
    );
    await tester.pumpAndSettle();

    for (var i = 0; i < 2; i++) {
      await turn(tester);
      expect(details, findsOneWidget);
      expect(find.text('Edited'), findsOneWidget);

      await back(tester);
      expect(unsavedChanges, findsOneWidget);
      await back(tester);
      expect(unsavedChanges, findsNothing);
    }
    expect(closed, 0);
  }, variant: layouts);

  testWidgets('an edit can be discarded after turning the device', (
    tester,
  ) async {
    await show(tester);
    await editEntry(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Login'),
      'Edited',
    );
    await tester.pumpAndSettle();
    await back(tester);
    expect(unsavedChanges, findsOneWidget);

    await turn(tester);
    await tester.tap(find.text(loc.unsavedChangesDiscardActionLabel));
    await tester.pumpAndSettle();
    expect(form, findsNothing);
    expect(details, findsOneWidget);

    // It does not come back.
    await turn(tester);
    expect(form, findsNothing);
    expect(details, findsOneWidget);
    expect(find.text('Edited'), findsNothing);
    expect(closed, 0);
  }, variant: layouts);

  testWidgets('turning the device keeps a search', (tester) async {
    await show(tester);
    await search(tester);
    for (var i = 0; i < 2; i++) {
      await turn(tester);
      expect(find.text('nothing'), findsOneWidget);
      expect(handlesBack, isTrue);
    }
    await back(tester);
    expect(find.text('nothing'), findsNothing);
    expect(closed, 0);
    expect(handlesBack, isFalse);
  }, variant: layouts);

  testWidgets('a phone shows an edit which the settings hid on a tablet', (
    tester,
  ) async {
    await show(tester, size: tablet);
    await editEntry(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Login'),
      'Edited',
    );
    await openSettings(tester);

    await turn(tester);
    expect(find.text('Edited'), findsOneWidget);
    await back(tester);
    await tester.tap(find.text(loc.unsavedChangesDiscardActionLabel));
    await tester.pumpAndSettle();
    await back(tester);
    expect(list, findsOneWidget);
    expect(settings, findsNothing);
    expect(closed, 0);
  });

  final titles = ValueVariant({phone, tablet});
  testWidgets('Back closes the list of vaults and groups', (tester) async {
    await show(tester, size: titles.currentValue);
    await tester.tap(find.byTooltip(loc.placesShow));
    await tester.pumpAndSettle();
    expect(find.byType(PlacesList), findsOneWidget);

    await back(tester);
    expect(find.byType(PlacesList), findsNothing);
    expect(list, findsOneWidget);
    expect(closed, 0);
  }, variant: titles);
}
