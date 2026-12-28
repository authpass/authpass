import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

/// The window which has saved a login leads to its form.
void main() {
  final loc = AppLocalizationsEn();
  final details = find.byType(EntryDetailsScreen);
  final form = find.byType(EntryDetails);
  final layouts = ValueVariant({
    const Size(400, 900),
    const Size(1000, 900),
    const Size(1200, 900),
  });

  late KdbxEntry entry;

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = layouts.currentValue!;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      for (final title in ['Login', 'Other']) {
        file.body.rootGroup.addEntry(
          KdbxEntry.create(file, file.body.rootGroup)
            ..setString(KdbxKeyCommon.TITLE, PlainValue(title)),
        );
      }
      return UpgradeHarness.open(await file.save());
    }))!;
    entry = harness.file.body.rootGroup.getAllEntries().singleWhere(
      (e) => e.getString(KdbxKeyCommon.TITLE)?.getText() == 'Login',
    );
    await pumpMainApp(tester, harness.bloc);
  }

  NavigatorState root(WidgetTester tester) => Navigator.of(
    // Another page can cover it.
    tester.element(find.byType(MainAppScaffold, skipOffstage: false)),
    rootNavigator: true,
  );

  Future<void> edit(WidgetTester tester) async {
    MainAppScaffold.editEntry(root(tester), entry);
    await tester.pumpAndSettle();
  }

  KdbxEntry shown(WidgetTester tester) =>
      tester.widget<EntryDetailsScreen>(details).entry;

  testWidgets('opens the form of an entry', (tester) async {
    await show(tester);
    AppNavigation.current!.showSection(AppSection.settings);
    await tester.pumpAndSettle();
    await edit(tester);
    expect(form, findsOneWidget);
    expect(shown(tester), entry);
  }, variant: layouts);

  testWidgets('shows the form of an entry which is open', (tester) async {
    await show(tester);
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(form, findsNothing);
    await edit(tester);
    expect(form, findsOneWidget);
    // Not a second page above it.
    expect(find.byType(EntryDetailsScreen, skipOffstage: false), findsOne);
  }, variant: layouts);

  testWidgets('only the wanted entry opens with its form', (tester) async {
    await show(tester);
    AppNavigation.current!.showEntry(entry);
    await tester.pumpAndSettle();
    expect(details, findsOneWidget);
    expect(form, findsNothing);
  }, variant: layouts);

  testWidgets('leaves other pages alone, and waits behind them', (
    tester,
  ) async {
    await show(tester);
    final navigator = root(tester);
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/test'),
          builder: (context) => const Text('Import'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      showDialog<void>(
        context: navigator.context,
        routeSettings: const RouteSettings(name: '/dialog'),
        builder: (context) => const Text('Menu'),
      ),
    );
    await tester.pumpAndSettle();
    await edit(tester);
    expect(find.text('Menu'), findsNothing);
    expect(find.text('Import'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(form, findsOneWidget);
    expect(shown(tester), entry);
  }, variant: layouts);

  testWidgets('keeps the unsaved edit of another entry', (tester) async {
    await show(tester);
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.editAction));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: form, matching: find.byType(TextField)).first,
      'typed',
    );
    await tester.pumpAndSettle();
    await edit(tester);
    expect(form, findsOneWidget);
    expect(shown(tester), isNot(entry));
    expect(find.text('typed'), findsWidgets);
  }, variant: layouts);
}
