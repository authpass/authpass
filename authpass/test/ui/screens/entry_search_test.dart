import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/entry_search.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  final notes = KdbxKey('Notes');

  /// Adds an entry to [group], with a field for each of [fields].
  void add(
    KdbxGroup group,
    String title, [
    Map<KdbxKey, Object> fields = const {},
  ]) {
    final entry = KdbxEntry.create(group.file, group)
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title));
    for (final MapEntry(:key, :value) in fields.entries) {
      entry.setString(
        key,
        value is StringValue ? value : PlainValue(value as String),
      );
    }
    group.addEntry(entry);
  }

  Future<UpgradeHarness> open(
    WidgetTester tester,
    void Function(KdbxGroup root, KdbxGroup work) fill,
  ) async => (await tester.runAsync(() async {
    final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Passwords');
    fill(
      file.body.rootGroup,
      file.createGroup(parent: file.body.rootGroup, name: 'Work'),
    );
    return UpgradeHarness.open(await file.save());
  }))!;

  List<EntryViewModel> all(UpgradeHarness harness) => [
    for (final entry in harness.file.body.rootGroup.getAllEntries()) ...[
      EntryViewModel(entry, harness.bloc),
    ],
  ]..sort();

  List<String?> found(UpgradeHarness harness, String query, {String? fields}) =>
      [
        for (final vm in EntrySearch(
          query,
          fields: fields,
        ).filter(all(harness))) ...[vm.label],
      ];

  void fields(KdbxGroup root, KdbxGroup work) {
    add(root, 'Zoo mail');
    add(root, 'Mailbox', {KdbxKeyCommon.USER_NAME: 'jane'});
    add(root, 'Bank', {KdbxKeyCommon.USER_NAME: 'jane@mail.example'});
    add(root, 'Forum', {KdbxKeyCommon.URL: 'https://mail.example/login'});
    add(root, 'Attic', {notes: 'Old mail account'});
    add(root, 'Öffi', {KdbxKey('Customer number'): 'X-4711'});
    add(root, 'Secret', {
      KdbxKeyCommon.PASSWORD: ProtectedValue.fromString('mail-secret'),
      KdbxKey('PIN'): ProtectedValue.fromString('4711'),
      KdbxKey('KPEX_PASSKEY_CREDENTIAL_ID'): 'mail4711',
    });
    add(work, 'Host', {notes: 'Mail server'});
  }

  testWidgets('the best results come first', (tester) async {
    final harness = await open(tester, fields);
    expect(found(harness, 'mail'), [
      'Mailbox',
      'Zoo mail',
      'Bank',
      'Forum',
      'Attic',
      'Host',
    ]);
  });

  testWidgets('it finds own fields, but nothing hidden', (tester) async {
    final harness = await open(tester, fields);
    expect(found(harness, '4711'), ['Öffi']);
    expect(found(harness, 'secret'), ['Secret']);
    expect(found(harness, 'mail-secret'), isEmpty);
  });

  testWidgets('all words have to be found, but anywhere', (tester) async {
    final harness = await open(tester, fields);
    expect(found(harness, 'mail jane'), ['Mailbox', 'Bank']);
    expect(found(harness, ' mail  work '), ['Host']);
    expect(found(harness, 'mail nobody'), isEmpty);
  });

  testWidgets('accents and case make no difference', (tester) async {
    final harness = await open(tester, fields);
    expect(found(harness, 'OFFI'), ['Öffi']);
    expect(found(harness, 'öff'), ['Öffi']);
  });

  testWidgets('the name of the vault finds nothing', (tester) async {
    final harness = await open(tester, fields);
    expect(found(harness, 'passwords'), isEmpty);
    expect(found(harness, 'work'), ['Host']);
  });

  testWidgets('chosen fields are the only ones', (tester) async {
    final harness = await open(tester, fields);
    expect(found(harness, 'mail', fields: 'Title, notes'), [
      'Mailbox',
      'Zoo mail',
      'Attic',
      'Host',
    ]);
    // Somebody asked for it.
    expect(found(harness, 'mail-secret', fields: '*'), ['Secret']);
  });

  testWidgets('there is no limit', (tester) async {
    final harness = await open(tester, (root, work) {
      for (var i = 0; i < 40; i++) {
        add(root, 'Mail $i');
      }
    });
    expect(found(harness, 'mail'), hasLength(40));
  });

  testWidgets('only what the row does not show needs a reason', (
    tester,
  ) async {
    final harness = await open(tester, fields);
    KdbxKey? reason(String title, String query) => EntrySearch(
      query,
    ).reason(all(harness).singleWhere((vm) => vm.label == title));
    expect(reason('Mailbox', 'mail'), isNull);
    expect(reason('Bank', 'mail'), isNull);
    expect(reason('Host', 'work'), isNull);
    expect(reason('Forum', 'mail'), KdbxKeyCommon.URL);
    expect(reason('Forum', 'forum mail'), KdbxKeyCommon.URL);
    expect(reason('Attic', 'mail'), notes);
  });

  Future<void> show(
    WidgetTester tester,
    UpgradeHarness harness, {
    Size size = const Size(400, 1000),
    TextScaler? textScaler,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpMainApp(tester, harness.bloc, textScaler: textScaler);
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.pumpAndSettle();
  }

  /// All texts of the row with [title], with the marked parts in brackets.
  List<String> texts(WidgetTester tester, String title) => [
    for (final text in tester.widgetList<RichText>(
      find.descendant(
        of: find.byWidgetPredicate(
          (row) => row is PasswordEntryTile && row.vm.label == title,
        ),
        matching: find.byType(RichText),
      ),
    )) ...[
      () {
        final result = StringBuffer();
        text.text.visitChildren((span) {
          if (span case TextSpan(:final text?, :final style)) {
            result.write(
              style?.backgroundColor == null ? text : '[$text]',
            );
          }
          return true;
        });
        return '$result';
      }(),
    ],
  ];

  testWidgets('a result says why it is one', (tester) async {
    await show(tester, await open(tester, fields));
    await search(tester, 'mail');
    expect(texts(tester, 'Mailbox'), contains('[Mail]box'));
    expect(texts(tester, 'Bank'), contains('jane@[mail].example'));
    expect(texts(tester, 'Forum'), contains('[mail].example/login'));
    expect(texts(tester, 'Attic'), contains(loc.searchFoundIn('Notes')));
    await search(tester, 'offi');
    expect(texts(tester, 'Öffi'), contains('[Öffi]'));
    await search(tester, 'work');
    expect(texts(tester, 'Host'), contains('[Work]'));
  });

  testWidgets('nothing found says what was not searched', (tester) async {
    await show(tester, await open(tester, fields));
    await search(tester, 'mail-secret');
    expect(find.text(loc.searchNotHidden), findsOneWidget);
  });

  testWidgets('choosing a place goes on with the search', (tester) async {
    await show(tester, await open(tester, fields));
    await search(tester, 'mail');
    expect(find.byType(PasswordEntryTile), findsNWidgets(6));
    await tester.tap(find.byTooltip(loc.placesShow));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PlaceTile, 'Work'));
    await tester.pumpAndSettle();
    expect(find.byType(PasswordEntryTile), findsOneWidget);
    expect(find.text('mail'), findsOneWidget, reason: 'the search field');

    await tester.tap(find.byTooltip(loc.searchClear));
    await tester.pumpAndSettle();
    // Closing the places without choosing one leaves nothing behind.
    await tester.tap(find.byTooltip(loc.placesShow));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.byType(PlaceTile), findsNothing);
    expect(find.byIcon(AppIcons.search), findsOneWidget);
  });

  testWidgets('large text fits', (tester) async {
    await show(
      tester,
      await open(tester, fields),
      size: const Size(320, 640),
      textScaler: const TextScaler.linear(3),
    );
    await search(tester, 'mail');
    expect(tester.takeException(), isNull);
  });
}
