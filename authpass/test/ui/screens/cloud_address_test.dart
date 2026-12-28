import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/settings/cloud_account_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_address_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_devices_settings.dart';
import 'package:authpass/ui/widgets/cloud_account_notice.dart';
import 'package:authpass/ui/widgets/code_field.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/cloud_account_util.dart';
import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  const newAddress = 'alex@example.org';
  const masked = 'a…@example.org';
  final page = find.byType(CloudAddressSettings);
  final notice = find.byType(CloudAccountNotice);
  final now = DateTime(2026, 12, 27, 15);

  late FakeCloudAccount account;
  late FakeCloudVaults cloud;

  setUp(() {
    account = FakeCloudAccount(signedIn: true);
    cloud = FakeCloudVaults(account);
    cloud.devices[0] = FakeCloudVaults.device(
      UserDeviceSystem.macos,
      isCurrent: true,
      withCode: true,
    );
  });

  Future<void> settle(WidgetTester tester) async {
    // Not until everything settles, as circles turn for ever.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      return UpgradeHarness.open(await file.save());
    }))!;
    await account.reloadAccount();
    await pumpMainApp(
      tester,
      harness.bloc,
      cloud: account,
      storages: {cloud},
      liveAppData: true,
    );
  }

  Future<void> showPage(WidgetTester tester) async {
    await show(tester);
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text('AuthPass Cloud'));
    await tap(tester, find.text(loc.cloudAddressTitle));
    expect(page, findsOneWidget);
  }

  Future<void> send(WidgetTester tester, [String address = newAddress]) async {
    await tester.enterText(find.byType(TextFormField), address);
    await tap(tester, find.text(loc.cloudAddressSend));
  }

  Future<void> type(WidgetTester tester, String code, {int field = 0}) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(CodeField).at(field),
        matching: find.byType(EditableText),
      ),
      code,
    );
    await tester.pump();
  }

  FilledButton button(WidgetTester tester, String label) =>
      tester.widget(find.widgetWithText(FilledButton, label));

  void testAt(String description, Future<void> Function(WidgetTester) body) =>
      testWidgets(
        description,
        (tester) => withClock(Clock.fixed(now), () => body(tester)),
      );

  testAt('changes with both codes', (tester) async {
    await showPage(tester);
    expect(find.text(loc.cloudAddressNow(fakeCloudEmail)), findsOneWidget);
    await send(tester);
    expect(account.sentCodes, [newAddress, 'changeEmail']);
    expect(find.text(loc.cloudAccountCodeFrom(newAddress)), findsOneWidget);
    expect(find.text(loc.cloudAccountCodeFrom(fakeCloudEmail)), findsOneWidget);

    await type(tester, FakeCloudAccount.code);
    expect(button(tester, loc.cloudAddressTitle).onPressed, isNull);
    await type(tester, '111111', field: 1);
    await tap(
      tester,
      find.widgetWithText(FilledButton, loc.cloudAddressTitle),
    );
    expect(find.text(loc.cloudCodeWrong(4)), findsOneWidget);
    await type(tester, FakeCloudAccount.code, field: 1);
    expect(find.text(loc.cloudCodeWrong(4)), findsNothing);
    await tap(
      tester,
      find.widgetWithText(FilledButton, loc.cloudAddressTitle),
    );
    expect(account.email, newAddress);
    expect(page, findsNothing);
    expect(find.byType(CloudAccountSettings), findsOneWidget);
    expect(find.text(loc.cloudAddressChanged(newAddress)), findsOneWidget);
    expect(find.text(newAddress), findsOneWidget);
  });

  testAt('waits without the old mailbox, and can be stopped', (tester) async {
    await showPage(tester);
    await send(tester);
    await type(tester, FakeCloudAccount.code);
    await tap(tester, find.text(loc.cloudAddressLost));
    expect(find.text(loc.cloudAddressWithout(fakeCloudEmail)), findsOneWidget);
    expect(find.text(loc.cloudAddressCodesSent), findsNothing);
    await tap(tester, find.text(loc.cloudAddressChangeLater));
    expect(find.text('The address changes on Wed, Dec 30'), findsOneWidget);
    expect(find.text(loc.cloudAddressNewIs(newAddress)), findsOneWidget);
    expect(account.email, fakeCloudEmail);

    await tap(tester, find.text(loc.cloudAddressKeep));
    expect(find.text(loc.cloudAddressKept(fakeCloudEmail)), findsOneWidget);
    expect(find.text(loc.cloudAddressSend), findsOneWidget);
  });

  testAt('a device with an old link needs both codes', (tester) async {
    cloud.devices[0] = FakeCloudVaults.device(
      UserDeviceSystem.macos,
      isCurrent: true,
    );
    await showPage(tester);
    await send(tester);
    await type(tester, FakeCloudAccount.code);
    await tap(tester, find.text(loc.cloudAddressLost));
    expect(find.text(loc.cloudAddressWithoutCode), findsOneWidget);
    expect(button(tester, loc.cloudAddressChangeLater).onPressed, isNull);
    await tap(tester, find.text(loc.cloudAddressCanOpen));
    expect(find.byType(CodeField), findsNWidgets(2));
  });

  testAt('the server can say that it needs both codes', (tester) async {
    cloud.devicesError = StateError('synthetic');
    account.changeError = const CloudAccountRefusedException(
      CloudAccountRefusal.deviceWithoutCode,
    );
    await showPage(tester);
    await send(tester);
    await type(tester, FakeCloudAccount.code);
    await tap(tester, find.text(loc.cloudAddressLost));
    await tap(tester, find.text(loc.cloudAddressChangeLater));
    expect(find.text(loc.cloudAddressWithoutCode), findsOneWidget);
  });

  testAt('says why an address is no use', (tester) async {
    await showPage(tester);
    await send(tester, 'alex');
    expect(find.text(loc.authPassCloudAuthEmailInvalid), findsOneWidget);
    for (final (reason, text) in [
      (EmailRefusal.ownAddress, loc.cloudAddressOwn),
      (EmailRefusal.currentAddress, loc.cloudAddressSame),
    ]) {
      account.sendError = EmailRefusedException(reason);
      await send(tester);
      expect(find.text(text), findsOneWidget);
    }
    // Nothing went to the current address.
    expect(account.sentCodes, isEmpty);

    account
      ..sendError = null
      ..changeError = const CloudAccountRefusedException(
        CloudAccountRefusal.addressInUse,
      );
    await send(tester);
    await type(tester, FakeCloudAccount.code);
    await type(tester, FakeCloudAccount.code, field: 1);
    await tap(
      tester,
      find.widgetWithText(FilledButton, loc.cloudAddressTitle),
    );
    expect(find.text(loc.cloudAddressInUse(newAddress)), findsOneWidget);
    await tap(tester, find.text(loc.cloudLinkOther));
    expect(find.text(loc.cloudAddressSend), findsOneWidget);
  });

  testAt('sends a new code for one which ran out', (tester) async {
    account.changeError = const CloudAccountRefusedException(
      CloudAccountRefusal.expired,
    );
    await showPage(tester);
    await send(tester);
    await type(tester, FakeCloudAccount.code);
    await type(tester, FakeCloudAccount.code, field: 1);
    await tap(
      tester,
      find.widgetWithText(FilledButton, loc.cloudAddressTitle),
    );
    expect(find.text(loc.cloudCodeRanOut), findsOneWidget);
    expect(find.byType(CodeField), findsOneWidget);
    await tap(tester, find.text(loc.cloudLinkNewEmail));
    expect(account.sentCodes.last, newAddress);
    expect(find.byType(CodeField), findsNWidgets(2));
  });

  group('the note above the logins', () {
    testAt('stops a change and leads to the devices', (tester) async {
      account.addressChange = FakeCloudAccount.changeTo(masked);
      await show(tester);
      expect(notice, findsOneWidget);
      expect(find.textContaining('Wed, Dec 30, to $masked'), findsOneWidget);
      expect(find.textContaining('an Android device'), findsOneWidget);

      account.changeError = StateError('synthetic');
      await tap(tester, find.text(loc.cloudAccountStop));
      expect(find.text(loc.cloudAddressKeepFailed), findsOneWidget);
      expect(notice, findsOneWidget);

      account.changeError = null;
      await tap(tester, find.text(loc.cloudAccountStop));
      expect(notice, findsNothing);
      await tap(tester, find.text(loc.cloudDevicesTitle));
      expect(find.byType(CloudDevicesSettings), findsOneWidget);
    });

    testAt('says if it was too late to stop it', (tester) async {
      account
        ..addressChange = FakeCloudAccount.changeTo(newAddress)
        ..isTooLate = true;
      await show(tester);
      await tap(tester, find.text(loc.cloudAccountStop));
      expect(
        find.textContaining(loc.cloudAddressTooLate(newAddress)),
        findsOneWidget,
      );
      expect(find.textContaining('stays'), findsNothing);
    });

    testAt('stopping it here does not blame other devices', (tester) async {
      account.addressChange = FakeCloudAccount.changeTo(
        masked,
        isCurrentDevice: true,
      );
      await show(tester);
      await tap(tester, find.text(loc.cloudAccountStop));
      expect(find.text(loc.cloudAddressKept(fakeCloudEmail)), findsOneWidget);
      expect(find.text(loc.cloudDevicesTitle), findsNothing);
    });

    testAt('also shows an earlier one, of another account', (tester) async {
      account.addressChange = FakeCloudAccount.changeTo(masked);
      await show(tester);
      await tap(tester, find.text(loc.cloudAccountWasMe));
      expect(notice, findsNothing);
      account
        ..addressChange = FakeCloudAccount.changeTo(
          masked,
          requestedAt: now.subtract(const Duration(days: 1)),
        )
        ..signedIn = true;
      await settle(tester);
      expect(notice, findsOneWidget);
    });

    testAt('says that the account closes, and stops it', (tester) async {
      account
        ..deletion = FakeCloudAccount.deletionAt(now)
        ..addressChange = FakeCloudAccount.changeTo(masked);
      await show(tester);
      expect(notice, findsOneWidget);
      expect(find.textContaining('closes on Wed, Dec 30'), findsOneWidget);

      account.changeError = StateError('synthetic');
      await tap(tester, find.text(loc.cloudAccountStop));
      expect(find.text(loc.cloudDeleteKeepFailed), findsOneWidget);
      account.changeError = null;
      await tap(tester, find.text(loc.cloudAccountStop));
      expect(account.deletion, isNull);
      expect(find.textContaining(loc.cloudDeleteKept), findsOneWidget);
      // Then the other one.
      expect(find.textContaining('to $masked'), findsOneWidget);
    });

    testAt('goes once the account is closed', (tester) async {
      account.deletion = FakeCloudAccount.deletionAt(
        now.subtract(const Duration(days: 3)),
      );
      await show(tester);
      expect(notice, findsNothing);
    });

    testAt('says if it was too late to keep the account', (tester) async {
      account
        ..deletion = FakeCloudAccount.deletionAt(now)
        ..isTooLate = true;
      await show(tester);
      await tap(tester, find.text(loc.cloudAccountStop));
      expect(find.text(loc.cloudDeleteKeepLate), findsOneWidget);
      expect(notice, findsNothing);
    });

    testAt('stays away once somebody knows, until the next one', (
      tester,
    ) async {
      account.addressChange = FakeCloudAccount.changeTo(masked);
      await show(tester);
      await tap(tester, find.text(loc.cloudAccountWasMe));
      expect(notice, findsNothing);
      expect(account.addressChange, isNotNull);

      account
        ..addressChange = FakeCloudAccount.changeTo(
          masked,
          requestedAt: now.add(const Duration(minutes: 1)),
        )
        ..signedIn = true;
      await settle(tester);
      expect(notice, findsOneWidget);
    });

    testAt('asks for another address, once', (tester) async {
      account.hasOwnMailAddress = true;
      await show(tester);
      expect(find.text(loc.cloudAddressOwnNow), findsOneWidget);
      await tap(
        tester,
        find.byTooltip(loc.dismissAutofillSuggestionBannerButton),
      );
      expect(notice, findsNothing);
    });

    testAt('leads to the page', (tester) async {
      account.hasOwnMailAddress = true;
      await show(tester);
      await tap(tester, find.text(loc.cloudAddressTitle));
      expect(page, findsOneWidget);
    });

    testAt('there is none after signing out', (tester) async {
      account.addressChange = FakeCloudAccount.changeTo(masked);
      await show(tester);
      account.signedIn = false;
      await settle(tester);
      expect(notice, findsNothing);
    });
  });
}
