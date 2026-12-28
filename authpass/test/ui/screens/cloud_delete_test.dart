import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/cloud/cloud_vault.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/settings/cloud_delete_settings.dart';
import 'package:authpass/ui/widgets/code_field.dart';
import 'package:authpass/ui/widgets/savefile/save_file_diag_button.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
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
  final page = find.byType(CloudDeleteSettings);
  final now = DateTime(2026, 12, 27, 15);

  late FakeCloudAccount account;
  late FakeCloudVaults cloud;
  late UpgradeHarness harness;

  setUp(() {
    account = FakeCloudAccount(signedIn: true)..lastEmail = fakeCloudEmail;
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

  /// With [open], that many vaults of the cloud are open. With [login], the
  /// vault on this device has a login with it.
  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 1200),
    int open = 0,
    String? login,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    harness = (await tester.runAsync(() async {
      Future<Uint8List> vault(String name, {String? login}) {
        final file = KdbxFormat().create(kdbx3FixtureCredentials(), name);
        if (login != null) {
          final entry = KdbxEntry.create(file, file.body.rootGroup)
            ..setString(KdbxKeyCommon.TITLE, PlainValue('Shop'))
            ..setString(KdbxKeyCommon.USER_NAME, PlainValue(login));
          file.body.rootGroup.addEntry(entry);
        }
        return file.save();
      }

      final harness = await UpgradeHarness.open(
        await vault('Vault', login: login),
      );
      for (final info in cloud.vaults.take(open)) {
        cloud.content = await vault(info.name);
        await harness.bloc
            .openFile(
              CloudVault(cloud, info, AppData()).source,
              kdbx3FixtureCredentials(),
            )
            .last;
      }
      // The copies are written after that.
      await pumpEventQueue();
      return harness;
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      cloud: account,
      storages: {cloud},
    );
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(cloudName));
    await tap(tester, find.text(loc.cloudAccountDelete));
    expect(page, findsOneWidget);
  }

  Future<void> type(WidgetTester tester, String code) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(CodeField),
        matching: find.byType(EditableText),
      ),
      code,
    );
    await tester.pump();
  }

  final delete = find.widgetWithText(FilledButton, loc.cloudAccountDelete);
  final later = find.widgetWithText(FilledButton, loc.cloudDeleteLater);

  bool canTap(WidgetTester tester, Finder button) =>
      tester.widget<FilledButton>(button).onPressed != null;

  void testAt(String description, Future<void> Function(WidgetTester) body) =>
      testWidgets(
        description,
        (tester) => withClock(Clock.fixed(now), () => body(tester)),
      );

  AttachmentInfo attachment(String token, {DateTime? deletedUntil}) =>
      AttachmentInfo(
        attachmentToken: token,
        createdAt: now,
        size: 1,
        deletedUntil: deletedUntil,
        deletable: false,
        files: const [],
      );

  testAt('deletes with a code, and says until when it can come back', (
    tester,
  ) async {
    await show(tester);
    expect(find.text(loc.cloudDeleteAccount), findsOneWidget);
    expect(delete, findsNothing);
    await tap(tester, find.text(loc.cloudDeleteSend));
    expect(account.sentCodes, ['deleteAccount']);
    expect(canTap(tester, delete), isFalse);

    await type(tester, '123456');
    await tap(tester, delete);
    expect(account.tokenStatus, TokenStatus.confirmed);
    expect(page, findsOneWidget);

    await type(tester, FakeCloudAccount.code);
    await tap(tester, delete);
    expect(account.tokenStatus, TokenStatus.none);
    expect(account.lastEmail, isNull);
    // Although nobody is signed in any more.
    expect(find.text(loc.cloudDeletedTitle), findsOneWidget);
    expect(find.text(loc.cloudDeletedText('Sun, Jan 3')), findsOneWidget);
    await tap(tester, find.text('OK'));
    expect(page, findsNothing);
  });

  testAt('says what goes away', (tester) async {
    account.addMailbox('Shop');
    final address = account.mailboxes.single.address;
    cloud
      ..add('Personal.kdbx', now)
      ..add('Garden club.kdbx', now)
      ..attachments = [
        attachment('a'),
        attachment('b', deletedUntil: now),
      ];
    await show(tester, login: address.toUpperCase());
    expect(find.text(loc.cloudDeleteVaults(2)), findsOneWidget);
    expect(find.text(loc.cloudDeleteAttachments(1)), findsOneWidget);
    expect(find.text(loc.cloudDeleteMail(1)), findsOneWidget);
    expect(find.text(loc.cloudDeleteLogins(1)), findsOneWidget);
    expect(find.text(loc.cloudDeleteStays), findsNothing);
    expect(
      find.text(loc.cloudDeleteOnlyThere(thisDevice, 'Personal')),
      findsOneWidget,
    );

    await tap(
      tester,
      find.text(loc.cloudDeleteOnlyThere(thisDevice, 'Garden club')),
    );
    expect(find.byType(CredentialsScreen), findsOneWidget);
  });

  testAt('a vault which is open has a copy and can be saved elsewhere', (
    tester,
  ) async {
    cloud
      ..add('Personal.kdbx', now)
      ..add('Garden club.kdbx', now);
    await show(tester, open: 1);
    expect(find.text(loc.cloudDeleteStays), findsOneWidget);
    expect(find.textContaining('The copy of “Personal”'), findsOneWidget);
    expect(find.textContaining('The copy of “Garden'), findsNothing);
    expect(
      find.text(loc.cloudDeleteOnlyThere(thisDevice, 'Garden club')),
      findsOneWidget,
    );

    await tap(tester, find.text(loc.cloudDeleteSave('Personal')));
    expect(find.byType(SaveFileAsDialogButton), findsNothing);
    // Somewhere else is not there again.
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.textContaining(cloudName),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListTile),
      ),
      findsWidgets,
    );
  });

  Future<void> closePersonal(WidgetTester tester) async {
    final opened = harness.bloc.openedFilesWithSources.firstWhere(
      (file) => file.key.displayName == 'Personal',
    );
    await tester.runAsync(() => harness.bloc.close(opened.value));
    await settle(tester);
  }

  testAt('an old copy is not enough', (tester) async {
    cloud
      ..add('Personal.kdbx', now)
      ..contentVersion = 'older';
    await show(tester, open: 1);
    expect(find.text(loc.cloudDeleteStays), findsNothing);
    await closePersonal(tester);
    expect(find.text(loc.cloudDeleteStays), findsNothing);
    final older = find.text(loc.cloudDeleteOlder('Personal', thisDevice));
    expect(older, findsOneWidget);
    await tap(tester, older);
    expect(find.byType(CredentialsScreen), findsOneWidget);
  });

  testAt('never leaves out what could not be loaded', (tester) async {
    account
      ..addMailbox('Shop')
      ..offline = true;
    await show(tester);
    expect(find.text(loc.cloudAccountFailed), findsOneWidget);
    expect(find.text(loc.cloudDeleteSend), findsNothing);
    account.offline = false;
    await tap(tester, find.text(loc.cloudAccountFailed));
    expect(find.text(loc.cloudDeleteMail(1)), findsOneWidget);
  });

  testAt('a late answer still says that it is deleted', (tester) async {
    final delay = Completer<void>();
    await show(tester);
    await tap(tester, find.text(loc.cloudDeleteSend));
    await type(tester, FakeCloudAccount.code);
    account.deleteDelay = delay.future;
    await tap(tester, delete);
    await tester.pump(const Duration(seconds: 31));
    expect(find.text(loc.cloudAddressFailed), findsOneWidget);
    delay.complete();
    await settle(tester);
    expect(find.text(loc.cloudDeletedTitle), findsOneWidget);
  });

  testAt('says if it was too late to keep the account', (tester) async {
    account.deletion = FakeCloudAccount.deletionAt(now);
    await show(tester);
    account.isTooLate = true;
    await tap(tester, find.text(loc.cloudDeleteKeep));
    expect(find.text(loc.cloudDeleteKeepLate), findsOneWidget);
    expect(page, findsNothing);
  });

  testAt('nothing is left to do for a closed vault with a copy', (
    tester,
  ) async {
    cloud.add('Personal.kdbx', now);
    await show(tester, open: 1);
    await closePersonal(tester);
    expect(find.textContaining('The copy of “Personal”'), findsOneWidget);
    expect(find.text(loc.cloudDeleteSave('Personal')), findsNothing);
    expect(
      find.text(loc.cloudDeleteOnlyThere(thisDevice, 'Personal')),
      findsNothing,
    );
  });

  testAt('waits without the mailbox, and can be stopped', (tester) async {
    await show(tester);
    await tap(tester, find.text(loc.cloudCodeNoEmail));
    expect(find.text(loc.cloudDeleteWithout(fakeCloudEmail)), findsOneWidget);

    account.changeError = EmailRefusedException(
      EmailRefusal.tooMany,
      nextAt: now.add(const Duration(hours: 1)),
    );
    await tap(tester, later);
    expect(account.deletion, isNull);
    expect(canTap(tester, later), isTrue);

    account.changeError = null;
    await tap(tester, later);
    expect(find.text(loc.cloudDeleteWaits('Wed, Dec 30')), findsOneWidget);
    expect(find.text(loc.cloudDeleteWaitsWhy(fakeCloudEmail)), findsOneWidget);
    expect(account.tokenStatus, TokenStatus.confirmed);

    AppNavigation.current!.showSettingsPage(SettingsPage.cloudAccount);
    await settle(tester);
    await tap(tester, find.text(loc.cloudDeleteWaits('Wed, Dec 30')));
    await tap(tester, find.text(loc.cloudDeleteKeep));
    expect(account.deletion, isNull);
    expect(find.text(loc.cloudDeleteKept), findsOneWidget);
    expect(find.text(loc.cloudDeleteSend), findsOneWidget);
  });

  testAt('a device with an old link leads to the web page', (tester) async {
    cloud.devices[0] = FakeCloudVaults.device(
      UserDeviceSystem.macos,
      isCurrent: true,
    );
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
    await tap(tester, find.text(loc.cloudCodeNoEmail));
    expect(find.text(loc.cloudDeleteWithoutCode), findsOneWidget);
    expect(canTap(tester, later), isFalse);
    await tap(tester, find.text(loc.cloudAccountDeleteHow));
    expect(opened, ['https://cloud.example.com/user/delete']);

    Future<void> comeBack() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
    }

    // Nothing happened there.
    await comeBack();
    expect(account.lastEmail, fakeCloudEmail);
    cloud.error = CloudSignInRequiredException();
    await comeBack();
    expect(account.tokenStatus, TokenStatus.none);
    // Nobody signs in to it again by accident.
    expect(account.lastEmail, isNull);
    expect(page, findsNothing);
  });

  testAt('the server can say that it needs the code', (tester) async {
    cloud.devicesError = StateError('synthetic');
    await show(tester);
    await tap(tester, find.text(loc.cloudCodeNoEmail));
    account.changeError = const CloudAccountRefusedException(
      CloudAccountRefusal.deviceWithoutCode,
    );
    await tap(tester, later);
    expect(find.text(loc.cloudDeleteWithoutCode), findsOneWidget);
  });

  testAt('loads again after a problem', (tester) async {
    cloud.error = StateError('synthetic');
    await show(tester);
    expect(find.text(loc.cloudAccountFailed), findsOneWidget);
    expect(find.text(loc.cloudDeleteSend), findsNothing);
    cloud.error = null;
    await tap(tester, find.text(loc.cloudAccountFailed));
    expect(find.text(loc.cloudDeleteSend), findsOneWidget);
  });

  for (final (size, scale) in [
    (const Size(320, 480), 1.0),
    (const Size(320, 700), 3.0),
    (const Size(1200, 700), 2.0),
  ]) {
    testAt('fits $size with text $scale times as large', (tester) async {
      cloud.add('A vault with quite a long name for this.kdbx', now);
      account.addMailbox('Shop');
      await show(tester);
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await settle(tester);
      await tap(tester, find.text(loc.cloudDeleteSend));
      expect(tester.takeException(), isNull);
      await tap(tester, find.text(loc.cloudCodeNoEmail));
      expect(tester.takeException(), isNull);
    });
  }
}
