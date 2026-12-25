import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:diac_client/diac_client.dart';
// Keep the test host on the same Material library as AuthPassApp.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kdbx/kdbx.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/test_util.dart';

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Analytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _Events();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Cloud extends Fake with ChangeNotifier implements AuthPassCloudBloc {
  @override
  final FeatureFlags featureFlags = FeatureFlags();

  @override
  final BehaviorSubject<CloudStatus?> cloudStatus =
      BehaviorSubject<CloudStatus?>();
}

class _Deps extends Fake implements Deps {}

/// There are no announcements.
class _Diac extends Fake implements DiacBloc {
  @override
  Stream<Never> messageForLabel(String label) => const Stream.empty();
}

void main() {
  final loc = AppLocalizationsEn();
  final list = find.byType(PasswordList);
  final details = find.byType(EntryDetailsScreen);
  final drawer = find.byType(Drawer);
  final unsavedChanges = find.text(loc.unsavedChangesWarningTitle);

  /// How often Back closed the app.
  late int closed;

  /// Whether Flutter told Android that it wants the next Back.
  late bool handlesBack;

  /// A tablet shows the list and the entry side by side.
  const phone = Size(400, 900);
  const tablet = Size(1200, 900);
  final layouts = ValueVariant({phone, tablet});

  /// Shows the app with a vault which has one entry.
  Future<void> show(WidgetTester tester, {Size? size}) async {
    await initializeDateFormatting('en');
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
    final cloud = _Cloud();
    addTearDown(cloud.cloudStatus.close);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
          Provider<Deps>.value(value: _Deps()),
          Provider<Analytics>.value(value: _Analytics()),
          Provider<AppData>.value(value: AppData()),
          Provider<KdbxBloc>.value(value: harness.bloc),
          Provider<OpenedKdbxFiles>.value(value: harness.bloc.openedFiles),
          ChangeNotifierProvider<AuthPassCloudBloc>.value(value: cloud),
          Provider.value(value: CommonFields(loc)),
          Provider.value(value: FormatUtils(locale: 'en')),
          Provider<DiacBloc>.value(value: _Diac()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MainAppScaffold(),
        ),
      ),
    );
    await tester.pumpAndSettle();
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

  Future<void> openDrawer(WidgetTester tester) async {
    await tester.tap(find.byType(DrawerButton));
    await tester.pumpAndSettle();
    expect(drawer, findsOneWidget);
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

  testWidgets('Back asks before it discards an edit', (tester) async {
    await show(tester);
    await openEntry(tester);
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
    expect(details, findsNothing);
    expect(list, findsOneWidget);
    expect(closed, 0);
  }, variant: layouts);

  testWidgets('Back closes the open drawer', (tester) async {
    await show(tester);
    await openDrawer(tester);

    await back(tester);
    expect(closed, 0);
    expect(drawer, findsNothing);
    expect(list, findsOneWidget);

    await back(tester);
    expect(closed, 1);
  }, variant: layouts);

  testWidgets('Back closes the app after the drawer was dragged shut', (
    tester,
  ) async {
    await show(tester);
    await openDrawer(tester);
    // Slow enough that the drawer is past the middle before it is released.
    await tester.timedDrag(
      drawer,
      const Offset(-250, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(drawer, findsNothing);

    await back(tester);
    expect(closed, 1);
  }, variant: layouts);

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
    await openEntry(tester);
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

  testWidgets('a swipe closes the open drawer', (tester) async {
    await show(tester);
    await openDrawer(tester);

    await swipeBack(tester);
    expect(drawer, findsNothing);
    expect(closed, 0);
    expect(handlesBack, isFalse);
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
    testWidgets('$name closes the drawer before the entry beside it', (
      tester,
    ) async {
      await show(tester, size: tablet);
      await openEntry(tester);
      await openDrawer(tester);

      await goBack(tester);
      expect(drawer, findsNothing);
      expect(details, findsOneWidget);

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
    await openEntry(tester);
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
    await openEntry(tester);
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
    expect(details, findsNothing);
    expect(list, findsOneWidget);

    // It does not come back.
    await turn(tester);
    expect(details, findsNothing);
    await openEntry(tester);
    expect(find.text('Edited'), findsNothing);
    expect(closed, 0);
  }, variant: layouts);

  for (final (name, button) in [
    ('filter', find.byTooltip(loc.filterButtonLabel)),
    ('overflow', find.byKey(const ValueKey('appBarOverflowMenu'))),
  ]) {
    testWidgets('Back closes the $name menu', (tester) async {
      await show(tester);
      final menu = find.byWidgetPredicate((w) => w is PopupMenuEntry);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(menu, findsWidgets);

      await back(tester);
      expect(menu, findsNothing);
      expect(list, findsOneWidget);
      expect(closed, 0);
    }, variant: layouts);
  }
}
