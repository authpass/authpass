import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/widgets/setup_card.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';
import '../util/main_app_util.dart';

/// The list mentions once that Android can offer to save logins.
void main() {
  const popup = MethodChannel('app.authpass/popup/v1');
  const service = MethodChannel('codeux.design/autofill_service');
  final loc = AppLocalizationsEn();
  final notice = find.text(loc.androidOfferSaveNotice);

  bool? offerSave;
  var refuse = false;
  var autofill = true;
  var session = 'launcher';
  var questions = 0;

  Future<void> show(
    WidgetTester tester, {
    AppData? appData,
    bool isNew = false,
  }) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      service,
      (call) async => call.method != 'hasEnabledAutofillServices' || autofill,
    );
    messenger.setMockMethodCallHandler(popup, (call) async {
      switch (call.method) {
        case 'session':
          return session;
        case 'offerSave':
          questions++;
          return offerSave;
        case 'setOfferSave':
          if (!refuse) {
            offerSave = call.arguments as bool;
          }
          return !refuse;
      }
      return null;
    });
    await AndroidPopupSession.initialize();
    addTearDown(() async {
      messenger.setMockMethodCallHandler(service, null);
      messenger.setMockMethodCallHandler(popup, (call) async => null);
      await AndroidPopupSession.initialize();
      messenger.setMockMethodCallHandler(popup, null);
    });
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      return UpgradeHarness.open(await file.save());
    }))!;
    if (isNew) {
      (harness.bloc.appDataBloc as FakeAppDataBloc).appData = AppData(
        (b) => b
          ..fetchWebsiteIcons = false
          ..previousFiles.add(
            OpenedFile(
              (b) => b
                ..uuid = harness.source.uuid
                ..sourceType = OpenedFilesSourceType.Local
                ..sourcePath = '/vault.kdbx'
                ..name = 'Vault'
                ..setup.createdAt = DateTime.now().toUtc()
                ..setup.isFirst = true,
            ),
          ),
      );
    }
    await pumpMainApp(
      tester,
      harness.bloc,
      appData: appData,
      liveAppData: appData == null,
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    offerSave = null;
    refuse = false;
    autofill = true;
    session = 'launcher';
    questions = 0;
  });

  testWidgets('turns it on', (tester) async {
    await show(tester);
    expect(notice, findsOneWidget);
    refuse = true;
    await tester.tap(find.text(loc.androidOfferSaveTurnOn));
    await tester.pumpAndSettle();
    expect(find.text(loc.androidOfferSaveFailed), findsOneWidget);
    expect(notice, findsOneWidget);
    refuse = false;
    await tester.tap(find.text(loc.androidOfferSaveTurnOn));
    await tester.pumpAndSettle();
    expect(offerSave, isTrue);
    expect(notice, findsNothing);
  });

  testWidgets('can be dismissed, which chooses nothing', (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip(loc.dismissAutofillSuggestionBannerButton));
    await tester.pumpAndSettle();
    expect(notice, findsNothing);
    expect(offerSave, isNull);
  });

  testWidgets('goes away after a choice in the settings', (tester) async {
    await show(tester);
    expect(notice, findsOneWidget);
    await AndroidPopupSession.setOfferSave(false);
    await tester.pumpAndSettle();
    expect(notice, findsNothing);
  });

  for (final (device, size) in [
    ('phone', const Size(400, 800)),
    ('tablet', const Size(1300, 900)),
  ]) {
    testWidgets('waits for the suggestions for a new vault on a $device', (
      tester,
    ) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await show(tester, isNew: true);
      expect(find.byType(SetupCard), findsOneWidget);
      expect(notice, findsNothing);
    });
  }

  testWidgets('never comes back', (tester) async {
    await show(
      tester,
      appData: AppData(
        (b) => b
          ..fetchWebsiteIcons = false
          ..dismissedSaveLogins = true,
      ),
    );
    expect(notice, findsNothing);
  });

  for (final (reason, prepare) in [
    ('off', () => offerSave = false),
    ('on', () => offerSave = true),
    ('AutoFill is off', () => autofill = false),
    ('there is no menu', () => session = 'legacy'),
  ]) {
    testWidgets('is not shown if $reason', (tester) async {
      prepare();
      await show(tester);
      expect(notice, findsNothing);
      // Nobody else can answer, and that is an exception.
      expect(questions, session == 'launcher' ? isPositive : 0);
    });
  }
}
