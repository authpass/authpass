import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/cloud/cloud_sign_in.dart';
import 'package:authpass/ui/screens/cloud/cloud_vault.dart';
import 'package:authpass/ui/screens/mail/mail_screen.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/settings/cloud_account_settings.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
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
  final page = find.byType(CloudAccountSettings);
  final now = DateTime(2026, 5, 4, 15);

  late FakeCloudAccount account;
  late FakeCloudVaults cloud;

  void signIn({required bool isSignedIn}) {
    account = FakeCloudAccount(signedIn: isSignedIn);
    cloud = FakeCloudVaults(account);
  }

  setUp(() => signIn(isSignedIn: true));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    // Not until everything settles, as circles turn for ever.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// Opens the settings. With [openFirst], the first vault of the cloud is
  /// open, too.
  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    bool openFirst = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      Future<Uint8List> vault(String name) =>
          KdbxFormat().create(kdbx3FixtureCredentials(), name).save();
      final harness = await UpgradeHarness.open(await vault('Vault'));
      if (openFirst) {
        cloud.content = await vault('In the cloud');
        await harness.bloc
            .openFile(
              CloudVault(cloud, cloud.vaults.first, AppData()).source,
              kdbx3FixtureCredentials(),
            )
            .last;
      }
      return harness;
    }))!;
    await pumpMainApp(tester, harness.bloc, cloud: account, storages: {cloud});
    await tap(tester, find.text(loc.navSettings));
  }

  void testAt(String description, Future<void> Function(WidgetTester) body) =>
      testWidgets(
        description,
        (tester) => withClock(Clock.fixed(now), () => body(tester)),
      );

  testAt('has the address, the vaults and the mail', (tester) async {
    cloud
      ..add('Personal.kdbx', DateTime(2026, 5, 4, 10, 50))
      ..add('Garden club.kdbx', DateTime(2026, 5, 3));
    account
      ..addMailbox('Shop')
      ..addMailbox('Club')
      ..unread = 2;
    await show(tester);
    expect(find.text(fakeCloudEmail), findsOneWidget);
    await tap(tester, find.text(cloudName));
    expect(page, findsOneWidget);
    expect(find.text(fakeCloudEmail), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Changed today, 10:50 AM'), findsOneWidget);
    expect(find.text('Garden club'), findsOneWidget);
    expect(find.text('2 new mails'), findsOneWidget);

    await tap(tester, find.text('2 mail addresses'));
    expect(find.byType(MailScreen), findsOneWidget);
  });

  testAt('a vault which is not open asks for its password', (tester) async {
    cloud.add('Personal.kdbx', now);
    await show(tester);
    await tap(tester, find.text(cloudName));
    await tap(tester, find.text('Personal'));
    expect(find.byType(CredentialsScreen), findsOneWidget);
  });

  testAt('a vault which is open leads to its page, and back', (tester) async {
    cloud.add('Personal.kdbx', now);
    await show(tester, openFirst: true);
    await tap(tester, find.text(cloudName));
    await tap(tester, find.text('Personal'));
    expect(find.byType(CredentialsScreen), findsNothing);
    expect(find.byType(ManageFileScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
  });

  testAt('asks before it signs out, and then offers to sign in', (
    tester,
  ) async {
    account
      ..addMailbox('Shop')
      ..addMailbox('Club', off: true);
    await show(tester);
    await tap(tester, find.text(cloudName));
    expect(find.text(loc.cloudAccountNoVault), findsOneWidget);
    await tap(tester, find.text(loc.mailSignOut));
    expect(find.textContaining(loc.cloudSignOutVaults), findsOneWidget);
    expect(find.textContaining(loc.cloudSignOutMail(1)), findsOneWidget);
    expect(account.tokenStatus, TokenStatus.confirmed);
    await tap(tester, find.text(loc.mailSignOut).last);
    expect(account.tokenStatus, TokenStatus.none);
    // It stays here.
    expect(page, findsOneWidget);
    expect(find.text(fakeCloudEmail), findsNothing);
    await tap(tester, find.text(loc.cloudAccountSignIn));
    expect(find.byType(CloudSignIn), findsOneWidget);
    account.signedIn = true;
    await tester.pumpAndSettle();
    expect(find.byType(CloudSignIn), findsNothing);
    expect(find.text(fakeCloudEmail), findsOneWidget);
  });

  testAt('signing in leads to the account', (tester) async {
    signIn(isSignedIn: false);
    await show(tester);
    expect(find.text(loc.cloudAccountSignIn), findsOneWidget);
    await tap(tester, find.text(cloudName));
    expect(find.byType(CloudSignIn), findsOneWidget);
    account.signedIn = true;
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    expect(find.text(fakeCloudEmail), findsOneWidget);
  });

  testAt('everything can be loaded again', (tester) async {
    account
      ..addMailbox('Shop')
      ..unread = 1
      ..offline = true
      ..email = null;
    cloud
      ..add('Personal.kdbx', now)
      ..error = StorageUnreachableException(cloudName, 'synthetic');
    await show(tester);
    await tap(tester, find.text(cloudName));
    expect(find.text(loc.noConnectionTitle), findsOneWidget);
    expect(find.text(loc.mailSignOut), findsOneWidget);
    cloud.error = StateError('synthetic');
    await tap(tester, find.text(loc.placeTryAgain));
    expect(find.text(loc.cloudAccountVaultsFailed), findsOneWidget);
    expect(find.textContaining('synthetic'), findsNothing);
    expect(find.text(fakeCloudEmail), findsNothing);
    expect(find.text('1 mail address'), findsNothing);
    cloud.error = null;
    account
      ..offline = false
      ..email = fakeCloudEmail;
    await tap(tester, find.text(loc.placeTryAgain));
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text(loc.placeTryAgain), findsNothing);
    expect(find.text(fakeCloudEmail), findsOneWidget);
    expect(find.text('1 mail address'), findsOneWidget);
    expect(find.text('1 new mail'), findsOneWidget);
  });

  testAt('loads again after coming back to AuthPass', (tester) async {
    cloud.add('Personal.kdbx', now);
    await show(tester);
    await tap(tester, find.text(cloudName));
    expect(find.text('Personal'), findsOneWidget);

    Future<void> leaveAndComeBack() async {
      [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await tester.pumpAndSettle();
    }

    account.unread = 3;
    cloud.error = StorageUnreachableException(cloudName, 'synthetic');
    await leaveAndComeBack();
    expect(find.text('3 new mails'), findsOneWidget);
    // What was there stays.
    expect(find.text(loc.noConnectionTitle), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);

    // The account was deleted in the browser.
    cloud.error = CloudSignInRequiredException();
    await leaveAndComeBack();
    expect(find.text(loc.cloudAccountEnded), findsOneWidget);
    expect(find.text('Personal'), findsNothing);
  });

  testAt('ignores vaults which arrive after signing out', (tester) async {
    final answer = Completer<void>();
    cloud
      ..add('Personal.kdbx', now)
      ..delay = answer.future;
    await show(tester);
    await tap(tester, find.text(cloudName));
    account.signedIn = false;
    await tester.pumpAndSettle();
    cloud
      ..vaults = []
      ..delay = null;
    account.signedIn = true;
    await tester.pumpAndSettle();
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text('Personal'), findsNothing);
    expect(find.text(loc.cloudAccountNoVault), findsOneWidget);
  });

  testAt('does not claim to know the addresses when signing out', (
    tester,
  ) async {
    account
      ..addMailbox('Shop')
      ..offline = true;
    await show(tester);
    await tap(tester, find.text(cloudName));
    await tap(tester, find.text(loc.mailSignOut));
    expect(find.textContaining(loc.cloudSignOutMailUnknown), findsOneWidget);
  });

  for (final first in [null, SettingsPage.cloudAccount]) {
    testAt('the mail opens from settings above the main screen, first $first', (
      tester,
    ) async {
      account.addMailbox('Shop');
      await show(tester);
      final route = PreferencesScreen.route(page: first);
      unawaited(
        Navigator.of(tester.element(find.byType(NavigationBar))).push(route),
      );
      await tester.pumpAndSettle();
      if (first == null) {
        await tap(tester, find.text(cloudName));
      }
      await tap(tester, find.text('1 mail address'));
      expect(route.isActive, isFalse);
      expect(page, findsNothing);
      expect(find.byType(MailScreen), findsOneWidget);
    });
  }

  testAt('says it if the server signed the device out', (tester) async {
    account.lastEmail = fakeCloudEmail;
    cloud.error = CloudSignInRequiredException();
    await show(tester);
    await tap(tester, find.text(cloudName));
    expect(account.tokenStatus, TokenStatus.none);
    expect(account.lastEmail, fakeCloudEmail);
    expect(find.text(loc.cloudAccountEnded), findsOneWidget);
  });

  testAt('deleting leads right to the web page', (tester) async {
    account.lastEmail = fakeCloudEmail;
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opened = <Object?>[];
    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (call.method == 'launch') {
        opened.add((call.arguments as Map)['url']);
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    await show(tester);
    await tap(tester, find.text(cloudName));
    await tap(tester, find.text(loc.cloudAccountDelete));
    expect(opened, ['https://cloud.example.com/user/delete']);

    // Back from there, it is gone, and nobody signs in to it again.
    expect(account.lastEmail, fakeCloudEmail);
    cloud.error = CloudSignInRequiredException();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(account.tokenStatus, TokenStatus.none);
    expect(account.lastEmail, isNull);
  });

  testAt('is not there without AuthPass Cloud', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(tester, harness.bloc);
    AppNavigation.current!.showSection(AppSection.settings);
    await tester.pumpAndSettle();
    expect(find.text(loc.settingsSecurity), findsOneWidget);
    expect(find.text(cloudName), findsNothing);
  });

  for (final (size, scale) in [
    (const Size(320, 480), 1.0),
    (const Size(320, 700), 3.0),
    (const Size(1200, 700), 2.0),
  ]) {
    testAt('fits $size with text $scale times as large', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      cloud.add('A vault with quite a long name for this.kdbx', now);
      account.addMailbox('Shop');
      await show(tester, size: size);
      AppNavigation.current!.showSettingsPage(SettingsPage.cloudAccount);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(loc.cloudAccountDelete));
      await tester.pumpAndSettle();
      expect(find.text(loc.cloudAccountDelete), findsOneWidget);
    });
  }
}
