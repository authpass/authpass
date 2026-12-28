import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/settings/cloud_account_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_devices_settings.dart';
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
  const cloudName = 'AuthPass Cloud';
  final accountPage = find.byType(CloudAccountSettings);
  final page = find.byType(CloudDevicesSettings);
  final now = DateTime(2027, 2, 4, 15);

  late FakeCloudAccount account;
  late FakeCloudVaults cloud;

  setUp(() {
    account = FakeCloudAccount(signedIn: true);
    cloud = FakeCloudVaults(account);
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    // Not until everything settles, as circles turn for ever.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// Opens the account in the settings.
  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(tester, harness.bloc, cloud: account, storages: {cloud});
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(cloudName));
  }

  void testAt(String description, Future<void> Function(WidgetTester) body) =>
      testWidgets(
        description,
        (tester) => withClock(Clock.fixed(now), () => body(tester)),
      );

  void addOthers() => cloud.devices
    ..add(
      FakeCloudVaults.device(
        UserDeviceSystem.android,
        lastUsedAt: DateTime(2027, 2, 3, 23),
      ),
    )
    ..add(
      FakeCloudVaults.device(
        UserDeviceSystem.ios,
        lastUsedAt: DateTime(2027, 1, 20),
      ),
    );

  /// Sign-ins which nobody used since the server notes that.
  void addOlder() => cloud.devices
    ..add(
      FakeCloudVaults.device(
        UserDeviceSystem.windows,
        signedInAt: DateTime(2023),
      ),
    )
    ..add(
      FakeCloudVaults.device(
        UserDeviceSystem.windows,
        signedInAt: DateTime(2024),
      ),
    );

  testAt('lists the devices and signs out one of them', (tester) async {
    addOthers();
    await show(tester);
    expect(find.text('This one and 2 others'), findsOneWidget);
    await tap(tester, find.text(loc.cloudDevicesTitle));
    expect(page, findsOneWidget);
    expect(find.text('Mac, this one'), findsOneWidget);
    expect(find.text('Used yesterday'), findsOneWidget);
    expect(find.text(loc.cloudDevicesUnused), findsOneWidget);

    await tap(tester, find.text('iPhone or iPad'));
    expect(find.text(loc.cloudDeviceSignOutTitle), findsOneWidget);
    expect(find.textContaining('AuthPass 2.0.0'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(cloud.devices, hasLength(3));

    await tap(tester, find.text('iPhone or iPad'));
    await tap(tester, find.text(loc.mailSignOut));
    expect(cloud.devices, hasLength(2));
    expect(find.text('iPhone or iPad'), findsNothing);
    expect(find.text('Android device'), findsOneWidget);
    expect(find.text(loc.cloudDevicesSignedOut(1)), findsOneWidget);

    // The account knows it, too.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(accountPage, findsOneWidget);
    expect(find.text('This one and 1 other'), findsOneWidget);
  });

  group('a lost device', () {
    void signInWithCode() => cloud.devices[0] = FakeCloudVaults.device(
      UserDeviceSystem.macos,
      isCurrent: true,
      withCode: true,
    );

    testAt('can be reported', (tester) async {
      signInWithCode();
      addOthers();
      await show(tester);
      await tap(tester, find.text(loc.cloudDevicesTitle));
      await tap(tester, find.text('Android device'));
      await tap(tester, find.text(loc.mailSignOut));
      expect(cloud.lost, isEmpty);

      await tap(tester, find.text('iPhone or iPad'));
      await tap(tester, find.text(loc.cloudDeviceLost));
      await tap(tester, find.text(loc.mailSignOut));
      expect(cloud.lost, [UserDeviceSystem.ios]);
      expect(cloud.devices, hasLength(1));
      expect(find.text(loc.cloudDeviceLostDone), findsOneWidget);
    });

    testAt('needs a sign-in with a code', (tester) async {
      addOthers();
      await show(tester);
      await tap(tester, find.text(loc.cloudDevicesTitle));
      await tap(tester, find.text('iPhone or iPad'));
      expect(find.text(loc.cloudDeviceSignOutTitle), findsOneWidget);
      expect(find.text(loc.cloudDeviceLost), findsNothing);
    });

    testAt('is not a browser, and not all of them', (tester) async {
      signInWithCode();
      cloud.devices.add(
        FakeCloudVaults.device(
          UserDeviceSystem.web,
          lastUsedAt: DateTime(2027, 2, 3),
        ),
      );
      await show(tester);
      await tap(tester, find.text(loc.cloudDevicesTitle));
      await tap(tester, find.text(loc.cloudDeviceName('web')));
      expect(find.text(loc.cloudDeviceSignOutTitle), findsOneWidget);
      expect(find.text(loc.cloudDeviceLost), findsNothing);
      await tap(tester, find.text('Cancel'));
      await tap(tester, find.text(loc.cloudDevicesSignOutOthers));
      expect(find.text(loc.cloudDevicesSignOutOthersTitle), findsOneWidget);
      expect(find.text(loc.cloudDeviceLost), findsNothing);
    });
  });

  testAt('older sign-ins are one entry', (tester) async {
    addOthers();
    addOlder();
    await show(tester);
    expect(
      find.text('This one, 2 others and older sign-ins'),
      findsOneWidget,
    );
    await tap(tester, find.text(loc.cloudDevicesTitle));
    expect(find.text('Windows computer'), findsNothing);
    await tap(tester, find.text('2 older sign-ins'));
    expect(
      find.textContaining(loc.cloudDevicesOlderSignOutText),
      findsOneWidget,
    );
    await tap(tester, find.text(loc.mailSignOut));
    expect(cloud.devices.map((device) => device.system), [
      UserDeviceSystem.macos,
      UserDeviceSystem.android,
      UserDeviceSystem.ios,
    ]);
    expect(find.text(loc.cloudDevicesSignedOut(2)), findsOneWidget);
  });

  testAt('a new one which was never used is not an older one', (tester) async {
    cloud.devices.add(
      FakeCloudVaults.device(
        UserDeviceSystem.linux,
        signedInAt: DateTime(2027, 2, 2),
      ),
    );
    await show(tester);
    await tap(tester, find.text(loc.cloudDevicesTitle));
    expect(find.text('Linux computer'), findsOneWidget);
    expect(find.text('Signed in on Feb 2, 2027'), findsOneWidget);
  });

  testAt('signs out all others', (tester) async {
    addOthers();
    addOlder();
    await show(tester);
    await tap(tester, find.text(loc.cloudDevicesTitle));
    // One which isn't on the list yet.
    cloud.devices.add(
      FakeCloudVaults.device(UserDeviceSystem.linux, lastUsedAt: now),
    );
    await tap(tester, find.text(loc.cloudDevicesSignOutOthers));
    expect(find.text(loc.cloudDevicesSignOutOthersTitle), findsOneWidget);
    await tap(tester, find.text(loc.mailSignOut));
    expect(cloud.devices.single.isCurrent, isTrue);
    expect(find.text(loc.cloudDevicesSignOutOthers), findsNothing);
    expect(account.tokenStatus, TokenStatus.confirmed);
  });

  testAt('signing out this one leads back to the account', (tester) async {
    await show(tester);
    expect(find.text(loc.cloudDevicesOnlyThis), findsOneWidget);
    await tap(tester, find.text(loc.cloudDevicesTitle));
    await tap(tester, find.text('Mac, this one'));
    expect(find.text(loc.mailSignOutTitle), findsOneWidget);
    await tap(tester, find.text(loc.mailSignOut));
    expect(account.tokenStatus, TokenStatus.none);
    expect(page, findsNothing);
    expect(find.text(loc.cloudAccountSignIn), findsOneWidget);
  });

  testAt('says it if the server signed this one out', (tester) async {
    await show(tester);
    cloud
      ..devicesError = CloudSignInRequiredException()
      ..error = CloudSignInRequiredException();
    await tap(tester, find.text(loc.cloudDevicesTitle));
    expect(page, findsNothing);
    expect(find.text(loc.cloudAccountEnded), findsOneWidget);
  });

  testAt('can be tried again', (tester) async {
    cloud.devicesError = StorageUnreachableException(cloudName, 'synthetic');
    await show(tester);
    // The page is there without knowing them.
    await tap(tester, find.text(loc.cloudDevicesTitle));
    expect(find.text(loc.noConnectionTitle), findsOneWidget);
    cloud.devicesError = StateError('synthetic');
    await tap(tester, find.text(loc.placeTryAgain));
    expect(find.text(loc.cloudDevicesFailed), findsOneWidget);
    expect(find.textContaining('synthetic'), findsNothing);
    cloud.devicesError = null;
    addOthers();
    await tap(tester, find.text(loc.placeTryAgain));
    expect(find.text('Android device'), findsOneWidget);

    cloud.devicesError = StateError('synthetic');
    await tap(tester, find.text('Android device'));
    await tap(tester, find.text(loc.mailSignOut));
    expect(find.text(loc.cloudDevicesSignOutFailed), findsOneWidget);
    expect(cloud.devices, hasLength(3));
  });

  testAt('one which was signed out is gone, even if loading fails', (
    tester,
  ) async {
    addOthers();
    await show(tester);
    await tap(tester, find.text(loc.cloudDevicesTitle));
    cloud.listDevicesError = StateError('synthetic');
    await tap(tester, find.text('Android device'));
    await tap(tester, find.text(loc.mailSignOut));
    expect(find.text('Android device'), findsNothing);
    expect(find.text('iPhone or iPad'), findsOneWidget);
  });

  testAt('Back leads to the account beside the overview, too', (tester) async {
    await show(tester, size: const Size(1280, 800));
    await tap(tester, find.text(loc.cloudDevicesTitle));
    expect(page, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(accountPage, findsOneWidget);
  });
}
