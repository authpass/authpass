import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/main_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/mail/first_address_screen.dart';
import 'package:authpass/ui/screens/mail/found_band.dart';
import 'package:authpass/ui/screens/mail/mail_reader.dart';
import 'package:authpass/ui/screens/mail/mail_screen.dart';
import 'package:authpass/ui/screens/mail/mail_tile.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../../util/kdbx3_fixture.dart';
import '../../../util/kdbx4_upgrade_util.dart';
import '../../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  const phone = Size(400, 900);
  const tablet = Size(1000, 900);
  const computer = Size(1400, 900);

  /// A Tuesday at noon, wherever this runs.
  final now = DateTime(2026, 12, 22, 12);
  final reader = find.byType(MailReader);
  final cards = find.byType(FoundBand);

  late FakeMailCloud cloud;
  late Mailbox shop;
  late Mailbox rental;
  late UpgradeHarness harness;

  setUp(() => cloud = FakeMailCloud(available: true, signedIn: true));

  /// The entry "Shop" with the website shop.example.com has an address, and
  /// "Rental" is one without an entry.
  Future<void> prepare(WidgetTester tester) async {
    late String entryUuid;
    harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final root = file.body.rootGroup;
      final entry = KdbxEntry.create(file, root)
        ..setString(KdbxKeyCommon.TITLE, PlainValue('Shop'))
        ..setString(
          KdbxKeyCommon.URL,
          PlainValue('https://www.shop.example.com/login'),
        );
      root.addEntry(entry);
      entryUuid = entry.uuid.uuid;
      return UpgradeHarness.open(await file.save());
    }))!;
    shop = cloud.addMailbox('', entryUuid: entryUuid);
    rental = cloud.addMailbox('Rental');
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Runs [body] with the mail open.
  Future<void> show(
    WidgetTester tester,
    Future<void> Function() body, {
    Size size = phone,
    TargetPlatform platform = TargetPlatform.android,
    double textScale = 1,
    Locale? locale,
  }) => withClock(Clock.fixed(now), () async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpMainApp(
      tester,
      harness.bloc,
      theme: ThemeData(platform: platform),
      cloud: cloud,
      textScaler: TextScaler.linear(textScale),
      locale: locale,
    );
    await tap(tester, find.byIcon(AppIcons.email).first);
    expect(find.byType(MailScreen), findsOneWidget);
    await body();
  });

  DateTime ago({int days = 0, int minutes = 0}) =>
      now.subtract(Duration(days: days, minutes: minutes));

  /// The texts of the list, from top to bottom.
  List<String> texts(WidgetTester tester, Iterable<String> wanted) {
    final found = [
      for (final text in wanted) ...[
        for (final element in find.text(text).evaluate()) ...[
          (
            text,
            tester.getTopLeft(find.byElementPredicate((e) => e == element)).dy,
          ),
        ],
      ],
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final (text, _) in found) text];
  }

  testWidgets('groups the mail by day, and names the entry', (tester) async {
    await prepare(tester);
    cloud
      ..receive(rental, 'Contract', at: ago(days: 60), isRead: true)
      ..receive(rental, 'Keys', at: ago(days: 1), isRead: true)
      ..receive(shop, 'Parcel', at: ago(minutes: 120));
    await show(tester, () async {
      expect(find.text(loc.mailInbox), findsOneWidget);
      expect(
        texts(tester, [
          loc.mailToday,
          'Parcel',
          loc.mailYesterday,
          'Keys',
          'October 2026',
          'Contract',
        ]),
        [
          loc.mailToday,
          'Parcel',
          loc.mailYesterday,
          'Keys',
          'October 2026',
          'Contract',
        ],
      );
      expect(find.text('Shop'), findsOneWidget);
      expect(find.text('Rental'), findsNWidgets(2));
      expect(find.byType(EntryAvatar), findsOneWidget);
      expect(find.text('10:00 AM'), findsOneWidget);
      expect(find.text('Oct 23'), findsOneWidget);
      // Nobody knows who sent it before it is loaded.
      expect(find.textContaining('someone'), findsNothing);
    });
  });

  testWidgets('shows a code which just arrived', (tester) async {
    final copied = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map<Object?, Object?>)['text']);
        }
        return null;
      },
    );
    await prepare(tester);
    cloud
      ..receive(rental, 'Old', at: ago(minutes: 61), text: 'Code: 111111')
      ..receive(
        rental,
        'Read',
        at: ago(minutes: 2),
        text: 'Code: 222222',
        isRead: true,
      )
      ..receive(shop, 'Sign in', at: ago(minutes: 1), text: 'Code: 482913');
    await show(tester, () async {
      expect(cards, findsOneWidget);
      expect(find.text(loc.mailJustArrived), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('482 913'), findsOneWidget);

      await tap(tester, find.text(loc.entryCopyAction));
      expect(copied, ['482913']);
      expect(find.text(loc.entryCopied), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(loc.entryCopied), findsNothing);
      // Looking into the mail is not reading it.
      expect(cloud.told, isEmpty);

      await tap(tester, find.text('Sign in'));
      expect(cloud.told, ['read Sign in']);
      await tap(tester, find.byType(BackButton));
      expect(cards, findsNothing);
      expect(find.text('Sign in'), findsOneWidget);
    });
  });

  testWidgets('a card stays while its mail is open beside it', (tester) async {
    await prepare(tester);
    cloud
      ..receive(shop, 'Sign in', at: ago(minutes: 1), text: 'Code: 482913')
      ..receive(rental, 'Keys', at: ago(days: 1), isRead: true);
    await show(tester, size: computer, () async {
      final list = find.descendant(
        of: find.byType(MailTile),
        matching: cards,
      );
      await tap(tester, find.text('Sign in'));
      expect(cloud.told, ['read Sign in']);
      expect(list, findsOneWidget);

      await tap(tester, find.text('Keys'));
      expect(list, findsNothing);
      await tap(tester, find.text('Sign in'));
      expect(list, findsNothing);
      expect(cards, findsOneWidget);
    });
  });

  testWidgets('a link needs the website of its entry', (tester) async {
    await prepare(tester);
    const good = 'Confirm: https://id.shop.example.com/c1';
    const bad = 'Confirm: https://shop.example.org/c2';
    cloud
      ..receive(rental, 'No entry', at: ago(minutes: 1), text: good)
      ..receive(shop, 'Bad', at: ago(minutes: 2), text: bad)
      ..receive(shop, 'Good', at: ago(minutes: 3), text: good);
    await show(tester, () async {
      expect(cards, findsOneWidget);
      expect(find.text('id.shop.example.com'), findsOneWidget);
      final reader = find.byType(MailReader);
      final band = find.descendant(
        of: reader,
        matching: find.byType(FoundBand),
      );
      await tap(tester, find.text('Good'));
      expect(band, findsOneWidget);
      await tap(tester, find.byType(BackButton));
      // Only its text has it, which doesn't suggest to open it.
      await tap(tester, find.text('Bad'));
      expect(reader, findsOneWidget);
      expect(band, findsNothing);
      expect(find.textContaining('shop.example.org/c2'), findsOneWidget);
    });
  });

  testWidgets('looks for older mail to an address', (tester) async {
    await prepare(tester);
    for (var number = 0; number < 20; number++) {
      // The inbox loads the next page at its end.
      cloud.receive(rental, 'Keys $number', at: ago(days: 1));
    }
    cloud
      ..older.add(cloud.receive(shop, 'Parcel', at: ago(days: 9)))
      ..mails.removeWhere((mail) => mail.subject == 'Parcel');
    await show(tester, () async {
      await tap(tester, find.byTooltip(loc.mailShowPlaces));
      await tap(tester, find.text('Shop').last);
      expect(find.text('Parcel'), findsNothing);

      cloud.offline = true;
      await tap(tester, find.text(loc.mailOlder));
      expect(find.byType(LoadingFailed), findsOneWidget);

      cloud.offline = false;
      cloud.slow = Completer();
      await tester.tap(find.text(loc.retryDialogActionLabel));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      cloud.slow!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Parcel'), findsOneWidget);
      expect(find.text(loc.mailOlder), findsNothing);
    });
  });

  testWidgets('new mail arrives by itself', (tester) async {
    await prepare(tester);
    await show(tester, () async {
      expect(find.text(loc.mailEmptyTitle), findsOneWidget);
      cloud.receive(shop, 'Sign in', at: now, text: 'Code: 482913');
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(cards, findsOneWidget);

      // A lost connection doesn't take away what is there.
      cloud.offline = true;
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
    });
  });

  testWidgets('Back leads from the mail to its address, then to the inbox', (
    tester,
  ) async {
    await prepare(tester);
    cloud
      ..receive(shop, 'Parcel', at: ago(days: 1))
      ..receive(rental, 'Keys', at: ago(days: 1));
    await show(tester, () async {
      await tap(tester, find.byTooltip(loc.mailShowPlaces));
      await tap(tester, find.widgetWithText(PlaceTile, 'Rental'));
      expect(find.text('Parcel'), findsNothing);
      expect(find.text(rental.address), findsOneWidget);
      // Here the sender is what tells them apart.
      expect(find.text('someone@example.org'), findsOneWidget);
      await tap(tester, find.text('Keys'));
      expect(reader, findsOneWidget);
      expect(find.byType(BottomNavigation), findsNothing);

      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      await back();
      expect(reader, findsNothing);
      expect(find.byType(BottomNavigation), findsOneWidget);
      expect(find.text('Parcel'), findsNothing);
      await back();
      expect(find.text('Parcel'), findsOneWidget);
      expect(find.text(loc.mailInbox), findsOneWidget);
      await back();
      expect(find.byType(MailScreen), findsNothing);
    });
  });

  testWidgets('an open mail survives another size of the window', (
    tester,
  ) async {
    await prepare(tester);
    cloud.receive(shop, 'Parcel', at: ago(days: 1), text: 'It is there.');
    await show(tester, size: tablet, () async {
      expect(find.text(loc.mailUnreadCount(1)), findsOneWidget);
      await tap(tester, find.text('Parcel'));
      for (final size in [computer, phone, tablet]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(reader, findsOneWidget);
        expect(find.textContaining('It is there.'), findsOneWidget);
        expect(
          find.byType(MailTile),
          size == phone ? findsNothing : findsOneWidget,
        );
      }
      expect(cloud.told, ['read Parcel']);
    });
  });

  testWidgets('the side panel has the addresses', (tester) async {
    await prepare(tester);
    cloud
      ..addMailbox('Zoo', off: true)
      ..receive(shop, 'Parcel', at: ago(days: 1))
      ..receive(rental, 'Keys', at: ago(days: 1), isRead: true);
    await show(tester, size: computer, () async {
      final panel = find.byType(NavigationSidePanel);
      Finder inPanel(Finder finder) =>
          find.descendant(of: panel, matching: finder);
      expect(
        texts(tester, [loc.mailAddresses, 'Zoo']),
        [loc.mailAddresses, 'Zoo'],
      );
      expect(inPanel(find.text(loc.mailNew(1))), findsNWidgets(2));
      expect(inPanel(find.text(loc.mailAddressOff)), findsOneWidget);
      expect(inPanel(find.text(loc.mailNewAddress)), findsOneWidget);

      await tap(tester, inPanel(find.text('Rental')));
      expect(find.text('Parcel'), findsNothing);
      await tap(tester, inPanel(find.text(loc.mailInbox)));
      expect(find.text('Parcel'), findsOneWidget);

      await tap(tester, inPanel(find.text(loc.navEntries)));
      expect(find.byType(MailScreen), findsNothing);
      expect(inPanel(find.text(loc.mailAddresses)), findsNothing);
      expect(inPanel(find.text(loc.newEntryAction)), findsOneWidget);
    });
  });

  testWidgets('a swipe deletes, unless somebody undoes it', (tester) async {
    await prepare(tester);
    cloud
      ..receive(shop, 'One', at: ago(days: 1), isRead: true)
      ..receive(shop, 'Two', at: ago(days: 2), isRead: true)
      ..receive(shop, 'Three', at: ago(days: 3), isRead: true);
    await show(tester, () async {
      Future<void> swipe(String subject) async {
        await tester.fling(find.text(subject), const Offset(-300, 0), 1000);
        await tester.pumpAndSettle();
      }

      await swipe('Two');
      expect(find.text('Two'), findsNothing);
      expect(cloud.told, isEmpty);
      await tap(tester, find.text(loc.undoButtonLabel));
      expect(texts(tester, ['One', 'Two', 'Three']), ['One', 'Two', 'Three']);
      await tester.pump(const Duration(seconds: 10));
      expect(cloud.told, isEmpty);

      // The next one doesn't wait for the one before.
      await swipe('Two');
      await swipe('One');
      expect(cloud.told, ['delete Two']);
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(cloud.told, ['delete Two', 'delete One']);

      cloud.offline = true;
      await swipe('Three');
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text(loc.genericErrorDialogTitle), findsOneWidget);
      await tap(tester, find.text('OK'));
      expect(find.text('Three'), findsOneWidget);
    });
  });

  testWidgets('the menu of a mail names the swipe on phones', (tester) async {
    await prepare(tester);
    cloud.receive(shop, 'Parcel', at: ago(days: 1), isRead: true);
    await show(tester, () async {
      await tester.longPress(find.text('Parcel'));
      await tester.pumpAndSettle();
      expect(find.text(loc.mailSwipeHint), findsOneWidget);
      await tap(tester, find.text(loc.mailMarkUnread));
      expect(cloud.told, ['unread Parcel']);

      await tester.longPress(find.text('Parcel'));
      await tester.pumpAndSettle();
      expect(find.text(loc.mailMarkUnread), findsNothing);
      await tap(tester, find.text(loc.mailForward));
      expect(cloud.told.last, 'forward Parcel');
      expect(find.text(loc.mailForwarded), findsOneWidget);
    });
  });

  testWidgets('the menu of a mail has a button on computers', (tester) async {
    await prepare(tester);
    cloud.receive(shop, 'Parcel', at: ago(days: 1), isRead: true);
    await show(
      tester,
      size: computer,
      platform: TargetPlatform.macOS,
      () async {
        await tap(tester, find.text('Parcel'));
        expect(reader, findsOneWidget);
        await tap(tester, find.byTooltip(loc.mailMenu));
        expect(find.text(loc.mailSwipeHint), findsNothing);
        // Or else it would be read again right away.
        await tap(tester, find.text(loc.mailMarkUnread));
        expect(reader, findsNothing);
        expect(cloud.told, ['unread Parcel']);

        await tester.tap(find.text('Parcel'), buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        await tap(tester, find.text(loc.deleteAction));
        expect(find.byType(MailTile), findsNothing);
        await tester.pump(const Duration(seconds: 8));
        await tester.pumpAndSettle();
        expect(cloud.told.last, 'delete Parcel');
      },
    );
  });

  testWidgets('warns about somebody else, and can stop them', (tester) async {
    await prepare(tester);
    cloud
      ..receive(
        shop,
        'Parcel',
        at: ago(days: 1),
        from: 'Shop <a@mail.shop.example.com>',
      )
      ..receive(rental, 'Keys', at: ago(days: 2), from: 'a@example.org')
      ..receive(
        shop,
        'You won',
        at: ago(days: 3),
        from: 'a@win.lottery-example.com',
      );
    await show(tester, () async {
      final warning = find.text(loc.mailWarningTitle('Shop'));
      for (final subject in ['Parcel', 'Keys']) {
        await tap(tester, find.text(subject));
        expect(warning, findsNothing);
        await tap(tester, find.byType(BackButton));
      }
      await tap(tester, find.text('You won'));
      expect(warning, findsOneWidget);
      expect(
        find.text(loc.mailWarningBody('win.lottery-example.com', 'Shop')),
        findsOneWidget,
      );
      await tap(tester, find.text(loc.mailTurnOff));
      expect(cloud.told.last, 'off ${shop.address}');
      expect(find.text(loc.mailIsOff), findsOneWidget);
    });
  });

  testWidgets('shows the plain text first', (tester) async {
    await prepare(tester);
    cloud.receive(
      shop,
      'News',
      at: ago(days: 1),
      type: 'text/html',
      text: '<h1>Hello</h1><p>What is new</p>',
    );
    await show(tester, () async {
      await tap(tester, find.text('News'));
      expect(find.byType(HtmlWidget), findsNothing);
      expect(find.textContaining('What is new'), findsOneWidget);
      await tap(tester, find.text(loc.mailShowDesigned));
      expect(find.byType(HtmlWidget), findsOneWidget);
      await tap(tester, find.text(loc.mailShowPlainText));
      expect(find.byType(HtmlWidget), findsNothing);
    });
  });

  testWidgets('a mail which did not load can be loaded again', (tester) async {
    await prepare(tester);
    cloud.receive(shop, 'Parcel', at: ago(days: 1), text: 'It is there.');
    await show(tester, () async {
      cloud.offline = true;
      await tap(tester, find.text('Parcel'));
      expect(cloud.told, isEmpty);
      cloud.offline = false;
      await tap(tester, find.text(loc.retryDialogActionLabel));
      expect(find.textContaining('It is there.'), findsOneWidget);
      expect(cloud.told, ['read Parcel']);
    });
  });

  testWidgets('an address leads to its entry', (tester) async {
    await prepare(tester);
    for (final size in [phone, computer]) {
      await show(tester, size: size, () async {
        if (size == phone) {
          await tap(tester, find.byTooltip(loc.mailShowPlaces));
        }
        await tap(tester, find.widgetWithText(PlaceTile, 'Shop'));
        expect(find.text(loc.mailAddressEmptyTitle), findsOneWidget);
        await tap(tester, find.text(loc.mailOpenEntry));
        expect(find.byType(MailScreen), findsNothing);
        expect(find.byType(EntryDetailsScreen), findsOneWidget);
      });
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('an address can be turned off and on', (tester) async {
    await prepare(tester);
    await show(tester, () async {
      await tap(tester, find.byTooltip(loc.mailShowPlaces));
      await tap(tester, find.widgetWithText(PlaceTile, 'Rental'));
      await tap(tester, find.byType(Switch));
      expect(cloud.told, ['off ${rental.address}']);
      expect(find.text(loc.mailReceivesOff), findsOneWidget);
      expect(find.text(loc.mailAddressTurnedOff('Rental')), findsOneWidget);
      await tap(tester, find.byType(Switch));
      expect(cloud.told.last, 'on ${rental.address}');

      cloud.offline = true;
      await tap(tester, find.byType(Switch));
      await tap(tester, find.text('OK'));
      expect(find.text(loc.mailReceivesOn), findsOneWidget);
    });
  });

  testWidgets('asks before it deletes an address', (tester) async {
    await prepare(tester);
    cloud
      ..receive(rental, 'Keys', at: ago(days: 1), isRead: true)
      ..receive(rental, 'Contract', at: ago(days: 2), isRead: true)
      ..receive(shop, 'Parcel', at: ago(days: 2), isRead: true);
    await show(tester, () async {
      await tap(tester, find.byTooltip(loc.mailShowPlaces));
      await tap(tester, find.widgetWithText(PlaceTile, 'Rental'));

      await tap(tester, find.text(loc.mailDeleteAddress));
      expect(
        find.textContaining(loc.mailDeleteAddressMail(2)),
        findsOneWidget,
      );
      await tap(tester, find.text(loc.mailTurnOffInstead));
      expect(cloud.told, ['off ${rental.address}']);

      await tap(tester, find.text(loc.mailDeleteAddress));
      expect(find.text(loc.mailTurnOffInstead), findsNothing);
      await tap(tester, find.text(loc.cancel));
      expect(cloud.told, hasLength(1));

      await tap(tester, find.text(loc.mailDeleteAddress));
      await tap(tester, find.text(loc.deleteAction));
      expect(cloud.told.last, 'delete ${rental.address}');
      expect(find.text(loc.mailInbox), findsOneWidget);
      expect(find.text('Parcel'), findsOneWidget);
      expect(find.text('Keys'), findsNothing);
    });
  });

  testWidgets('leaves an address which another device deleted', (tester) async {
    await prepare(tester);
    await show(tester, () async {
      await tap(tester, find.byTooltip(loc.mailShowPlaces));
      await tap(tester, find.widgetWithText(PlaceTile, 'Rental'));
      cloud.mailboxes.remove(rental);
      await cloud.mailboxList.reload();
      await tester.pumpAndSettle();
      expect(find.text(loc.mailInbox), findsOneWidget);
    });
  });

  testWidgets('makes a new address, which needs a name', (tester) async {
    await prepare(tester);
    await show(tester, () async {
      await tap(tester, find.text(loc.mailNewAddress));
      await tap(tester, find.text(loc.mailCreateAddress));
      expect(find.text(loc.mailNewAddressMissing), findsOneWidget);
      expect(cloud.mailboxes, hasLength(2));

      await tester.enterText(find.byType(TextField), 'Club');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text(loc.mailAddressFor('Club')), findsOneWidget);
      expect(find.text(cloud.mailboxes.last.address), findsOneWidget);
      await tap(tester, find.text(loc.doneButtonLabel));

      await tap(tester, find.byTooltip(loc.mailShowPlaces));
      expect(find.widgetWithText(PlaceTile, 'Club'), findsOneWidget);
    });
  });

  testWidgets('says what to know before the first address', (tester) async {
    await prepare(tester);
    cloud.mailboxes.clear();
    await show(tester, () async {
      await tap(tester, find.text(loc.mailNewAddress));
      expect(find.byType(FirstAddressScreen), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      // Whoever goes back gets none.
      await tap(tester, find.byType(BackButton));
      expect(find.byType(FirstAddressScreen), findsNothing);
      expect(find.byType(TextField), findsNothing);

      await tap(tester, find.text(loc.mailNewAddress));
      await tap(tester, find.text(loc.firstAddressCreate));
      await tester.enterText(find.byType(TextField), 'Club');
      await tap(tester, find.text(loc.mailCreateAddress));
      expect(cloud.mailboxes, hasLength(1));
      await tap(tester, find.text(loc.doneButtonLabel));

      // Only once.
      await tap(tester, find.text(loc.mailNewAddress));
      expect(find.byType(FirstAddressScreen), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  testWidgets('goes on after the page if the window changed', (tester) async {
    await prepare(tester);
    cloud.mailboxes.clear();
    await show(tester, () async {
      await tap(tester, find.text(loc.mailNewAddress));
      tester.view.physicalSize = computer;
      await tester.pumpAndSettle();
      await tap(tester, find.text(loc.firstAddressCreate));
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  testWidgets('a second tap while the addresses load does nothing', (
    tester,
  ) async {
    await prepare(tester);
    cloud.slowAddresses = Completer();
    await show(tester, () async {
      await tap(tester, find.text(loc.mailNewAddress));
      await tap(tester, find.text(loc.mailNewAddress));
      expect(find.byType(TextField), findsNothing);
      cloud.slowAddresses!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  testWidgets('nobody waits long for the addresses', (tester) async {
    await prepare(tester);
    cloud.slowAddresses = Completer();
    await show(tester, () async {
      await tap(tester, find.text(loc.mailNewAddress));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byType(FirstAddressScreen), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  testWidgets('goes on if the addresses do not load', (tester) async {
    await prepare(tester);
    cloud.offline = true;
    await show(tester, () async {
      await tap(tester, find.text(loc.mailNewAddress));
      expect(find.byType(FirstAddressScreen), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  testWidgets('the next user sees nothing of the one before', (tester) async {
    await prepare(tester);
    cloud.receive(shop, 'Parcel', at: ago(days: 1), isRead: true);
    await show(tester, size: tablet, () async {
      await tap(tester, find.text('Parcel'));
      await tap(tester, find.text(loc.navEntries));
      cloud.signedIn = false;
      await tester.pumpAndSettle();
      cloud
        ..mails.clear()
        ..signedIn = true;
      await tester.pumpAndSettle();
      await tap(tester, find.text(loc.navMail));
      expect(find.byType(MailScreen), findsOneWidget);
      expect(find.text('Parcel'), findsNothing);
      expect(reader, findsNothing);
    });
  });

  for (final (size, scale, locale) in [
    (const Size(320, 480), 1.0, null),
    (const Size(320, 700), 3.0, const Locale('de')),
    (const Size(860, 360), 2.0, null),
    (const Size(1200, 700), 2.0, null),
    (phone, 1.3, const Locale('he')),
  ]) {
    testWidgets('everything fits $size with text $scale times as large, '
        '$locale', (tester) async {
      await prepare(tester);
      cloud
        ..receive(
          shop,
          'A very long subject which does not fit into one line, or into two',
          at: ago(minutes: 1),
          text:
              'Your code: 482913\n'
              'https://www.example.org/a/${'long/' * 60}',
          from: 'Somebody <somebody.with.a.long.address@example.org>',
        )
        ..receive(
          shop,
          'Confirm',
          at: ago(minutes: 2),
          text: 'Confirm: https://a.long.host.shop.example.com/${'x' * 300}',
        );
      await show(
        tester,
        size: size,
        textScale: scale,
        locale: locale,
        () async {
          await tester.scrollUntilVisible(
            find.text('Confirm'),
            50,
            scrollable: find
                .descendant(
                  of: find.byType(MailScreen),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          // Not at the edge of the window.
          await tester.ensureVisible(find.text('Confirm'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Confirm'));
          await tester.pumpAndSettle();
          expect(reader, findsOneWidget);
          await tester.drag(reader, const Offset(0, -5000));
          await tester.pumpAndSettle();
        },
      );
    });
  }
}
