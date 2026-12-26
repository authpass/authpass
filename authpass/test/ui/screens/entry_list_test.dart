import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();

  /// Shows entries with these titles, the second half of them in a group.
  Future<UpgradeHarness> show(
    WidgetTester tester,
    List<String?> titles, {
    Size size = const Size(400, 1600),
    TextScaler? textScaler,
    void Function(KdbxEntry entry)? change,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final work = file.createGroup(parent: file.body.rootGroup, name: 'Work');
      for (final (index, title) in titles.indexed) {
        final group = index * 2 < titles.length ? file.body.rootGroup : work;
        final entry = KdbxEntry.create(file, group);
        if (title != null) {
          entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
        }
        change?.call(entry);
        group.addEntry(entry);
      }
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(tester, harness.bloc, textScaler: textScaler);
    return harness;
  }

  /// All texts of the list which are a heading or a title, from the top.
  List<String> rows(WidgetTester tester, List<String> of) {
    final found = [
      for (final text in of.toSet()) ...[
        for (final element
            in find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.text(text),
                )
                .evaluate()) ...[
          if (element.findAncestorWidgetOfExactType<EntryAvatar>() == null) ...[
            (
              tester
                  .getTopLeft(find.byElementPredicate((e) => e == element))
                  .dy,
              text,
            ),
          ],
        ],
      ],
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [
      for (final (_, text) in found) ...[text],
    ];
  }

  testWidgets('entries stand below their letter', (tester) async {
    await show(tester, [
      'zoo',
      null,
      'Öffi',
      '7-Zip',
      'Office',
      'Zebra',
      'Bank',
    ]);
    const expected = [
      '#',
      '7-Zip',
      'B',
      'Bank',
      'O',
      'Öffi',
      'Office',
      'Z',
      'Zebra',
      'zoo',
    ];
    expect(rows(tester, [...expected, loc.entriesWithoutTitle, loc.noTitle]), [
      ...expected,
      loc.entriesWithoutTitle,
      loc.noTitle,
    ]);
    // Where it is only matters while searching.
    expect(find.text('Work'), findsNothing);
  });

  testWidgets('there are no letters in a search', (tester) async {
    await show(tester, ['Bank', 'Mail', 'Blog', 'Zoo']);
    await tester.enterText(find.byType(TextField), 'b');
    await tester.pumpAndSettle();
    expect(rows(tester, ['B', 'Z']), isEmpty);
    expect(find.byType(PasswordEntryTile), findsNWidgets(2));
    expect(find.text('Work'), findsOneWidget);
  });

  testWidgets('the picture says what the entry is', (tester) async {
    await show(
      tester,
      ['Bank', null, 'Chosen'],
      change: (entry) {
        if (entry.label == 'Chosen') {
          entry.icon.set(KdbxIcon.Star);
        }
      },
    );
    Finder picture(String title) => find.descendant(
      of: find.widgetWithText(PasswordEntryTile, title),
      matching: find.byType(EntryAvatar),
    );
    Finder inPicture(String title, Type type) =>
        find.descendant(of: picture(title), matching: find.byType(type));
    expect(
      tester.widget<Text>(inPicture('Bank', Text)).data,
      'B',
    );
    expect(inPicture(loc.noTitle, Icon), findsOneWidget);
    expect(inPicture(loc.noTitle, Text), findsNothing);
    expect(inPicture('Chosen', Icon), findsOneWidget);
    expect(inPicture('Chosen', Text), findsNothing);
  });

  testWidgets('a letter has the same color in the list and in the entry', (
    tester,
  ) async {
    await show(tester, ['Bank', 'Mail'], size: const Size(1400, 900));
    Color? letter(Finder parent) => tester
        .widget<Text>(
          find.descendant(
            of: find.descendant(of: parent, matching: find.byType(EntryAvatar)),
            matching: find.byType(Text),
          ),
        )
        .style
        ?.color;
    final row = find.widgetWithText(PasswordEntryTile, 'Bank');
    final color = letter(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(letter(row), color);
    expect(letter(find.byType(EntryView)), color);
  });

  testWidgets('a screen reader reads the letter and the entry apart', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final width in [400.0, 1400.0]) {
      await show(tester, ['Bank', 'Mail'], size: Size(width, 900));
      expect(
        tester.getSemantics(find.bySemanticsLabel('M')),
        isSemantics(label: 'M', isHeader: true),
      );
      final entry = find.bySemanticsLabel(RegExp('^Mail'));
      expect(entry, findsOneWidget);
      // Where the screen reader is has to offer them.
      expect(
        tester.getSemantics(entry),
        isSemantics(
          hasTapAction: true,
          customActions: [
            CustomSemanticsAction(label: loc.swipeCopyPassword),
            CustomSemanticsAction(label: loc.swipeCopyUsername),
          ],
        ),
      );
    }
    handle.dispose();
  });

  testWidgets('large text fits', (tester) async {
    await show(
      tester,
      ['A title which needs more than one line', 'Bank'],
      size: const Size(320, 640),
      textScaler: const TextScaler.linear(3),
    );
    expect(tester.takeException(), isNull);
  });
}
