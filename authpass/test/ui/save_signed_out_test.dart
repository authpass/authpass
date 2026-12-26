import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/master_password_change.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';
import '../util/main_app_util.dart';

/// Signs in with a new token, which the storage accepts again.
class _Cloud extends FakeMailCloud {
  _Cloud(this.sources, {super.signedIn}) : super(available: true);

  final List<UpgradeFileSource> sources;
  int cleared = 0;

  @override
  Future<void> clearToken() async {
    cleared++;
    await super.clearToken();
  }

  void signIn() {
    for (final source in sources) {
      source.signedOut = false;
    }
    signedIn = true;
  }
}

void main() {
  final loc = AppLocalizationsEn();
  final question = find.text(loc.saveSignInTitle);
  final signInScreen = find.byType(AuthPassCloudAuthScreen);

  late UpgradeHarness harness;
  late UpgradeFileSource second;
  late _Cloud cloud;

  /// Two vaults in AuthPass Cloud, which cannot be saved.
  Future<void> open(WidgetTester tester, {bool tokenRejected = false}) async {
    await tester.runAsync(() async {
      Future<UpgradeFileSource> source(String uuid) async {
        final file = KdbxFormat().create(kdbx3FixtureCredentials(), uuid);
        file.body.rootGroup.addEntry(
          KdbxEntry.create(file, file.body.rootGroup)
            ..setString(KdbxKeyCommon.TITLE, PlainValue('Entry $uuid')),
        );
        return UpgradeFileSource(await file.save(), uuid: uuid)
          ..signedOut = true;
      }

      harness = await UpgradeHarness.create(await source('first'));
      second = await source('second');
      for (final source in [harness.source, second]) {
        await harness.bloc.openFile(source, kdbx3FixtureCredentials()).last;
      }
    });
    cloud = _Cloud([harness.source, second], signedIn: tokenRejected);
  }

  Future<void> show(WidgetTester tester, {Widget? home}) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpMainApp(tester, harness.bloc, cloud: cloud, home: home);
  }

  /// Saving encrypts, which takes real time.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
    // The dialogs and pages move for a moment.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  bool asks() => question.evaluate().isNotEmpty;

  Future<void> signIn(WidgetTester tester) async {
    await tester.tap(find.text(loc.saveSignInButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(signInScreen, findsOneWidget);
    cloud.signIn();
    // The screen closes itself after it was built again.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(signInScreen, findsNothing);
  }

  Future<void> edit(WidgetTester tester) async {
    for (final source in [harness.source, second]) {
      harness.bloc
          .fileForFileSource(source)!
          .kdbxFile
          .body
          .rootGroup
          .entries
          .single
          .setString(KdbxKeyCommon.USER_NAME, PlainValue('changed'));
    }
    await tester.pump();
    await tester.pump();
  }

  for (final tokenRejected in [false, true]) {
    testWidgets('signing in saves all vaults '
        '(token no longer valid: $tokenRejected)', (tester) async {
      await open(tester, tokenRejected: tokenRejected);
      await show(tester);
      await edit(tester);
      await tester.tap(find.byIcon(AppIcons.save));
      await waitFor(tester, asks);
      expect(find.text(loc.saveSignInBody), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
      expect(harness.source.written, isEmpty);

      await signIn(tester);
      expect(cloud.cleared, tokenRejected ? 1 : 0);
      await waitFor(
        tester,
        () => harness.source.written.isNotEmpty && second.written.isNotEmpty,
      );
      await waitFor(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(harness.source.written, hasLength(1));
      expect(second.written, hasLength(1));
      expect(question, findsNothing);
      expect(find.byIcon(AppIcons.save), findsNothing);
    });
  }

  testWidgets('asks once for all vaults, and keeps the changes', (
    tester,
  ) async {
    await open(tester);
    await show(tester);
    await edit(tester);
    await tester.tap(find.byIcon(AppIcons.save));
    await waitFor(tester, asks);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(question, findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(signInScreen, findsNothing);
    expect(harness.file.isDirty, isTrue);
    expect(find.byIcon(AppIcons.save), findsOneWidget);
  });

  testWidgets('leaving the sign in screen saves nothing', (tester) async {
    await open(tester);
    await show(tester);
    await edit(tester);
    await tester.tap(find.byIcon(AppIcons.save));
    await waitFor(tester, asks);
    await tester.tap(find.text(loc.saveSignInButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(signInScreen, findsNothing);
    expect(question, findsNothing);
    expect(harness.source.written, isEmpty);
    expect(harness.file.isDirty, isTrue);
  });

  testWidgets('the form of an entry is saved after signing in', (tester) async {
    await open(tester);
    await show(tester);
    await tester.tap(find.text('Entry first'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.edit));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Entry first'),
      'Renamed',
    );
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.save).first);
    await waitFor(tester, asks);
    await signIn(tester);
    await waitFor(tester, () => harness.source.written.isNotEmpty);
    final stored = (await tester.runAsync(harness.readStored))!;
    expect(stored.body.rootGroup.entries.single.label, 'Renamed');
    expect(question, findsNothing);
  });

  testWidgets('the master password is changed after signing in', (
    tester,
  ) async {
    await open(tester);
    await show(
      tester,
      home: Scaffold(
        body: MasterPasswordChangeForm(
          fileSource: harness.source,
          file: harness.file,
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField).last, 'new synthetic');
    await tester.tap(find.text(loc.changeMasterPasswordFormSubmit));
    await waitFor(tester, asks);
    // What is open still has the password of what is stored.
    expect(
      harness.file.credentials.getHash(),
      kdbx3FixtureCredentials().getHash(),
    );
    await signIn(tester);
    await waitFor(tester, () => harness.source.written.isNotEmpty);
    await waitFor(
      tester,
      () => find.text(loc.changeMasterPasswordSuccess).evaluate().isNotEmpty,
    );
    expect(cloud.tokenStatus, TokenStatus.confirmed);
  });
}
