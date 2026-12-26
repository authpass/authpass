import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/main_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  const phone = Size(400, 1000);
  const rail = Size(1000, 1000);
  const panel = Size(1400, 1000);

  Future<UpgradeHarness> show(
    WidgetTester tester, {
    Size size = phone,
    Set<String> favorites = const {'Mail'},
    TextScaler? textScaler,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      for (final title in ['Bank', 'Mail', 'Zoo']) {
        final entry = KdbxEntry.create(file, file.body.rootGroup)
          ..setString(KdbxKeyCommon.TITLE, PlainValue(title));
        file.body.rootGroup.addEntry(entry);
        if (favorites.contains(title)) {
          entry.setFavorite(true);
        }
      }
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(tester, harness.bloc, textScaler: textScaler);
    return harness;
  }

  Finder row(String title) => find.widgetWithText(PasswordEntryTile, title);

  /// The titles in the list, from the top.
  List<String?> titles(WidgetTester tester) => [
    for (final tile in tester.widgetList<PasswordEntryTile>(
      find.byType(PasswordEntryTile),
    )) ...[tile.vm.label],
  ];

  /// Waits until the star can be used again, which is after saving.
  Future<void> tapAndSave(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    await tester.pump();
    final star = find.widgetWithIcon(IconButton, AppIcons.favorite);
    expect(tester.widget<IconButton>(star).onPressed, isNull);
    for (var i = 0; i < 500; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (tester.widget<IconButton>(star).onPressed != null) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  testWidgets('favorites are on top, and also below their letter', (
    tester,
  ) async {
    await show(tester, favorites: {'Zoo', 'Mail'});
    expect(titles(tester), ['Mail', 'Zoo', 'Bank', 'Mail', 'Zoo']);
    expect(find.text(loc.placeFavorites), findsOneWidget);
    expect(find.text('B'), findsNWidgets(2), reason: 'heading and tile');

    await tester.enterText(find.byType(TextField), 'mail');
    await tester.pumpAndSettle();
    expect(titles(tester), ['Mail']);
    expect(find.text(loc.placeFavorites), findsNothing);
  });

  testWidgets('the arrow keys go through the rows as they stand', (
    tester,
  ) async {
    await show(tester, size: panel, favorites: {'Zoo', 'Mail'});
    String? label() => tester
        .widgetList<PasswordEntryTile>(find.byType(PasswordEntryTile))
        .firstWhere((tile) => tile.isSelected)
        .vm
        .label;
    for (final title in ['Mail', 'Zoo', 'Bank', 'Mail', 'Zoo', 'Mail']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(label(), title);
    }
    // From the row which was tapped, not from the first one of its entry.
    await tester.tap(row('Mail').last);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(label(), 'Bank');
  });

  testWidgets('without favorites there is no heading for them', (tester) async {
    await show(tester, favorites: {});
    expect(titles(tester), ['Bank', 'Mail', 'Zoo']);
    expect(find.text(loc.placeFavorites), findsNothing);
  });

  testWidgets('the star marks an entry and saves the vault', (tester) async {
    final harness = await show(tester, size: panel, favorites: {});
    await tester.tap(row('Bank'));
    await tester.pumpAndSettle();
    await tapAndSave(tester, find.byTooltip(loc.favoriteAdd));
    expect(titles(tester), ['Bank', 'Bank', 'Mail', 'Zoo']);
    expect(find.byTooltip(loc.saveButtonLabel), findsNothing);
    Future<Iterable<String?>> stored() async => [
      for (final entry
          in (await harness.readStored()).body.rootGroup.entries) ...[
        if (entry.isFavorite) ...[entry.label],
      ],
    ];
    expect(await tester.runAsync(stored), ['Bank']);

    await tapAndSave(tester, find.byTooltip(loc.favoriteRemove));
    expect(titles(tester), ['Bank', 'Mail', 'Zoo']);
    expect(await tester.runAsync(stored), isEmpty);
  });

  testWidgets('a star which could not be saved can be saved again', (
    tester,
  ) async {
    final harness = await show(tester, favorites: {});
    harness.source.signedOut = true;
    await tester.tap(row('Bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(loc.favoriteAdd));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pumpAndSettle();
    expect(find.text(loc.saveSignInTitle), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(harness.entry('Bank').isFavorite, isTrue);

    harness.source.signedOut = false;
    await tapAndSave(tester, find.byTooltip(loc.saveButtonLabel));
    expect(harness.file.isDirty, isFalse);
    expect(find.byTooltip(loc.favoriteRemove), findsOneWidget);
  });

  testWidgets('the star changes nothing in a vault which cannot be saved', (
    tester,
  ) async {
    final harness = await show(tester, favorites: {});
    harness.source.readOnly = true;
    await tester.tap(row('Bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(loc.favoriteAdd));
    await tester.pumpAndSettle();
    expect(find.text(loc.databaseDoesNotSupportSaving), findsOneWidget);
    expect(harness.entry('Bank').isFavorite, isFalse);
    expect(harness.file.isDirty, isFalse);
  });

  testWidgets('a deleted entry has no star and is no favorite', (tester) async {
    final harness = await show(tester, size: panel);
    await tester.tap(row('Mail').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip(loc.favoriteRemove), findsOneWidget);
    harness.file.deleteEntry(harness.entry('Mail'));
    await tester.pumpAndSettle();
    expect(find.byTooltip(loc.favoriteRemove), findsNothing);
    expect(titles(tester), ['Bank', 'Zoo']);
  });

  testWidgets('the panel and the bar have a place for favorites', (
    tester,
  ) async {
    for (final size in [rail, panel]) {
      await show(tester, size: size);
      final place = size == panel
          ? find.widgetWithText(PlaceTile, loc.placeFavorites)
          : find.descendant(
              of: find.byType(NavigationSideRail),
              matching: find.text(loc.placeFavorites),
            );
      await tester.tap(place);
      await tester.pumpAndSettle();
      expect(titles(tester), ['Mail'], reason: '$size');
    }
  });

  testWidgets('the place says how to fill it', (tester) async {
    await show(tester, size: panel, favorites: {});
    await tester.tap(find.widgetWithText(PlaceTile, loc.placeFavorites));
    await tester.pumpAndSettle();
    expect(titles(tester), isEmpty);
    expect(find.text(loc.placeFavoritesEmpty), findsOneWidget);
  });

  testWidgets('a phone leads to the favorites and back', (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip(loc.placesShow));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PlaceTile, loc.placeFavorites));
    await tester.pumpAndSettle();
    expect(titles(tester), ['Mail']);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(titles(tester), ['Mail', 'Bank', 'Mail', 'Zoo']);
  });

  testWidgets('large text fits', (tester) async {
    for (final size in [const Size(320, 640), const Size(1000, 640)]) {
      await show(
        tester,
        size: size,
        textScaler: const TextScaler.linear(3),
      );
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });
}
