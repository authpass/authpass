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

  List<String?> titlesOf(WidgetTester tester) => [
    for (final row in tester.widgetList<PasswordEntryTile>(
      find.byType(PasswordEntryTile),
    )) ...[row.vm.label],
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

  testWidgets('a website is found by what the row shows of it', (
    tester,
  ) async {
    final harness = await open(tester, (root, work) {
      add(root, 'One', {
        KdbxKeyCommon.URL: 'https://a.example\nHTTP://b.test/x',
      });
      add(root, 'Two', {KdbxKeyCommon.URL: 'c.example'});
    });
    expect(found(harness, 'http'), isEmpty);
    expect(found(harness, 'https://c.example'), ['Two']);
    await show(tester, harness);
    await search(tester, 'http://b.test');
    expect(texts(tester, 'One'), contains('[b.test]/x'));
  });

  testWidgets('something hidden is never shown as the reason', (tester) async {
    final harness = await open(tester, (root, work) {
      add(root, 'One', {
        KdbxKeyCommon.USER_NAME: ProtectedValue.fromString('jane-hidden'),
        KdbxKeyCommon.URL: ProtectedValue.fromString(
          'https://site-hidden.test',
        ),
      });
      add(root, 'Two', {
        KdbxKey('otp'): 'otpauth://totp/a?secret=JBSWY3DPEHPK3PXP',
        KdbxKeyCommon.OTP: 'otpauth://totp/a?secret=JBSWY3DPEHPK3PXP',
        KdbxKey('TOTP Seed'): 'JBSWY3DPEHPK3PXP',
        KdbxKey('KPEX_PASSKEY_PRIVATE_KEY_PEM'): 'JBSWY3DPEHPK3PXP',
      });
    });
    expect(found(harness, 'jbsw'), isEmpty);
    expect(
      all(harness).first.usualFields.keys,
      isNot(contains(KdbxKeyCommon.USER_NAME)),
    );
    await show(tester, harness);
    for (final (query, field) in [
      ('jane', loc.fieldUserName),
      ('site', loc.fieldWebsite),
    ]) {
      await search(tester, query);
      final row = texts(tester, 'One');
      expect(row, contains(loc.searchFoundIn(field)));
      expect(row.join(), isNot(contains('hidden')));
    }
  });

  testWidgets('the best result is open, unless somebody opened another', (
    tester,
  ) async {
    await show(
      tester,
      await open(tester, fields),
      size: const Size(1300, 1000),
    );
    String? selected() => tester
        .widgetList<PasswordEntryTile>(find.byType(PasswordEntryTile))
        .where((row) => row.isSelected)
        .single
        .vm
        .label;
    // The first letter finds others than the whole word.
    await search(tester, 'o');
    expect(selected(), 'Öffi');
    await search(tester, 'oo');
    expect(selected(), 'Zoo mail');
    await search(tester, 'mail');
    expect(selected(), 'Mailbox');
    await search(tester, 'mail jane');
    expect(selected(), 'Mailbox');

    // It counts even if the search opened the same one before.
    await tester.tap(
      find.byWidgetPredicate(
        (row) => row is PasswordEntryTile && row.vm.label == 'Mailbox',
      ),
    );
    await tester.pumpAndSettle();
    await search(tester, 'jane');
    expect(titlesOf(tester).first, 'Bank');
    expect(selected(), 'Mailbox');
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
