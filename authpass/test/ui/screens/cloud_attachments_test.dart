import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/settings/cloud_account_settings.dart';
import 'package:authpass/ui/screens/settings/cloud_attachments_settings.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/attachment_cloud_util.dart';
import '../../util/cloud_account_util.dart';
import '../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  void fill(AttachmentHarness harness) {
    attachFromCloud(harness.entry, 'used', 'Passport scan.pdf');
    attachFromCloud(harness.entry, 'earlier', 'Old passport.jpg');
    for (final (id, name) in [
      ('unused1', 'Rental contract.pdf'),
      ('unused2', 'Router label.png'),
    ]) {
      harness.file.body.meta.customData['$cloudAttachmentKeyPrefix$id'] = json
          .encode({'name': name, 'entry': 'Flat'});
    }
    harness.server
      ..add('used', size: 2400000)
      ..add('earlier', size: 5100000, deletable: true)
      ..add('unused1', size: 1100000, deletable: true)
      ..add('unused2', size: 900, deletable: true)
      ..add('unknown', size: 1900000, deletable: true)
      ..add(
        'family',
        size: 6200000,
        files: const [
          AttachmentFile(
            usage: AttachmentFileUsage.unknown,
            fileToken: 'family',
            name: 'Family.kdbx',
          ),
        ],
      );
  }

  Future<AttachmentHarness> show(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    bool empty = false,
    bool offline = false,
    AppData? appData,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final harness = await AttachmentHarness.open();
      if (!empty) {
        fill(harness);
        await harness.save();
        harness.entry.removeBinary(KdbxKey('Old passport.jpg'));
        await harness.save();
      }
      return harness;
    }))!;
    harness.server.offline = offline;
    await pumpMainApp(
      tester,
      harness.bloc,
      cloud: harness.cloud,
      appData: appData,
      home: const PreferencesScreen(initialPage: SettingsPage.vaults),
    );
    await tap(tester, find.text(loc.cloudAttachmentsTitle));
    return harness;
  }

  testWidgets('shows what each attachment is for', (tester) async {
    final harness = await show(
      tester,
      appData: AppData(
        (b) => b.previousFiles.add(
          OpenedFile(
            (b) => b
              ..uuid = 'shared'
              ..sourceType = OpenedFilesSourceType.CloudStorage
              ..sourcePath = json.encode({
                'storageId': 'AuthPassCloudProvider',
                'data': {'id': 'shared-token', 'name': 'Shared.kdbx'},
              })
              ..name = 'Shared',
          ),
        ),
      ),
    );
    expect(harness.server.knownFiles, ['shared-token']);
    expect(find.text(loc.cloudAttachmentsSum(6, '16.7 MB')), findsOneWidget);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    final order = [
      loc.cloudAttachmentsUnused,
      'Rental contract.pdf',
      'Router label.png',
      loc.cloudAttachmentsEarlier,
      'Old passport.jpg',
      loc.cloudAttachmentsInUse,
      'Passport scan.pdf',
      loc.cloudAttachmentsClosed,
      'Family.kdbx',
      loc.cloudAttachmentsUnknown,
      loc.cloudAttachmentsUnknownFile,
    ].map(top).toList();
    expect(order, [...order]..sort());
    expect(find.text(loc.sizeKilobytes(1)), findsOneWidget);
    expect(find.text(loc.cloudAttachmentsDeletedTitle), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deletes what nothing uses, and brings it back', (tester) async {
    final harness = await show(tester);
    await tap(tester, find.text(loc.cloudAttachmentsDeleteAll(2)));
    // Keeps one of them.
    await tap(
      tester,
      find.widgetWithText(CheckboxListTile, 'Router label.png'),
    );
    await tap(tester, find.widgetWithText(TextButton, loc.deleteAction));
    expect(find.text(loc.cloudAttachmentsDeleted(1)), findsOneWidget);
    expect(harness.server.attachments['unused1']!.deletedUntil, isNotNull);
    expect(harness.server.attachments['unused2']!.deletedUntil, isNull);

    await tap(tester, find.text(loc.undoButtonLabel));
    expect(harness.server.attachments['unused1']!.deletedUntil, isNull);
    expect(find.text(loc.cloudAttachmentsRestored(1)), findsOneWidget);
    expect(find.text(loc.cloudAttachmentsDeletedTitle), findsNothing);
  });

  testWidgets('lists what was deleted', (tester) async {
    final harness = await show(tester);
    await tap(tester, find.text(loc.cloudAttachmentsUnknownFile));
    expect(find.text(loc.cloudAttachmentsSeen), findsOneWidget);
    expect(find.text(loc.entryAttachmentOpenActionLabel), findsNothing);
    await tap(tester, find.text(loc.deleteAction));
    expect(
      find.textContaining(loc.cloudAttachmentsDeleteUnknown),
      findsOneWidget,
    );
    await tap(tester, find.text(loc.deleteAction));
    expect(harness.server.attachments['unknown']!.deletedUntil, isNotNull);
    await tap(tester, find.text(loc.cloudAttachmentsDeletedTitle));
    await tap(tester, find.text(loc.cloudAttachmentsRestore));
    expect(harness.server.attachments['unknown']!.deletedUntil, isNull);
  });

  testWidgets('shows older names until a vault has them', (tester) async {
    final harness = await show(tester);
    expect(find.text(loc.cloudAttachmentsEncrypted), findsOneWidget);
    harness.server.add('unknown', name: 'Lease.pdf', deletable: true);
    harness.file.body.meta.customData['${cloudAttachmentKeyPrefix}unused1'] =
        json.encode({'name': 'Contract.pdf', 'entry': ''});
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.text(loc.cloudAttachmentsTitle));
    expect(find.text(loc.cloudAttachmentsOldNames(1)), findsOneWidget);
    expect(find.text(loc.cloudAttachmentsEncrypted), findsNothing);
    await tap(tester, find.text('Contract.pdf'));
    expect(find.text(loc.cloudAttachmentsInfoNoEntry), findsOneWidget);
    await tap(tester, find.text('Close'));
    await tap(tester, find.text('Lease.pdf'));
    expect(find.text(loc.cloudAttachmentsInfoUnknown), findsOneWidget);
  });

  testWidgets('starts with nothing chosen in earlier versions', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, find.text(loc.cloudAttachmentsChoose));
    final delete = tester.widget<TextButton>(
      find.widgetWithText(TextButton, loc.deleteAction),
    );
    expect(delete.onPressed, isNull);
  });

  testWidgets('says if a file is still needed', (tester) async {
    final harness = await show(tester);
    // Another device has saved a vault with it since then.
    harness.server.add('unknown');
    await tap(tester, find.text(loc.cloudAttachmentsUnknownFile));
    await tap(tester, find.text(loc.deleteAction));
    await tap(tester, find.text(loc.deleteAction));
    expect(find.text(loc.cloudAttachmentsStillNeeded(1)), findsOneWidget);
    expect(find.text(loc.undoButtonLabel), findsNothing);
  });

  testWidgets('does not delete what an entry has', (tester) async {
    await show(tester);
    await tap(tester, find.text('Passport scan.pdf'));
    expect(
      find.text(loc.cloudAttachmentsInfoInUse('Passport')),
      findsOneWidget,
    );
    expect(find.text(loc.deleteAction), findsNothing);
    expect(find.text(loc.entryAttachmentOpenActionLabel), findsOneWidget);
  });

  testWidgets('shows what the vault knows without a connection', (
    tester,
  ) async {
    final harness = await show(tester, offline: true);
    expect(find.text(loc.cloudAttachmentsOffline), findsOneWidget);
    expect(find.text('Passport scan.pdf'), findsOneWidget);
    expect(find.text('Old passport.jpg'), findsOneWidget);
    expect(find.text(loc.cloudAttachmentsChoose), findsNothing);
    harness.server.offline = false;
    await tap(tester, find.text(loc.cloudAttachmentsRetry));
    expect(find.text('Rental contract.pdf'), findsOneWidget);
  });

  testWidgets('says that there is nothing', (tester) async {
    await show(tester, empty: true);
    expect(find.text(loc.cloudAttachmentsEmpty), findsOneWidget);
    await tap(tester, find.byType(BackButton));
    expect(find.text(loc.placesVaults), findsOneWidget);
    expect(find.text(loc.cloudAttachmentsSubtitle), findsOneWidget);
  });

  testWidgets('leads to the entry, beside the overview', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1300, 900);
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final harness = await AttachmentHarness.open();
      fill(harness);
      await harness.save();
      return harness;
    }))!;
    await pumpMainApp(tester, harness.bloc, cloud: harness.cloud);
    AppNavigation.current!
      ..showSection(AppSection.settings)
      ..showSettingsPage(SettingsPage.cloudAttachments);
    await tester.pumpAndSettle();
    expect(find.text(loc.cloudAttachmentsInUse), findsOneWidget);
    await tap(tester, find.text('Passport scan.pdf'));
    await tap(tester, find.text(loc.cloudAttachmentsShowEntry));
    expect(AppNavigation.current!.section, AppSection.entries);
    expect(find.byType(EntryView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  /// The whole app with a vault and an account.
  Future<void> showApp(
    WidgetTester tester,
    Size size, {
    bool filled = false,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final harness = await AttachmentHarness.open();
      if (filled) {
        fill(harness);
        await harness.save();
      }
      return harness;
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      cloud: harness.cloud,
      storages: {FakeCloudVaults(harness.cloud)},
    );
  }

  for (final wide in [false, true]) {
    testWidgets('leads to the attachments and back, wide: $wide', (
      tester,
    ) async {
      await showApp(
        tester,
        wide ? const Size(1200, 900) : const Size(400, 900),
      );
      final navigation = AppNavigation.current!
        ..showSection(AppSection.settings);
      for (final (from, name, row) in [
        (
          SettingsPage.cloudAccount,
          AppConstants.authPassCloud,
          loc.cloudAccountAttachments,
        ),
        (SettingsPage.vaults, loc.placesVaults, loc.cloudAttachmentsTitle),
        (
          SettingsPage.cloudAccount,
          AppConstants.authPassCloud,
          loc.cloudAccountAttachments,
        ),
      ]) {
        navigation.showSettingsPage(from);
        await tester.pumpAndSettle();
        await tap(tester, find.text(row));
        expect(find.byType(CloudAttachmentsSettings), findsOneWidget);
        if (wide) {
          final selected = find.byWidgetPredicate(
            (widget) => widget is ListTile && widget.selected,
          );
          expect(
            find.descendant(of: selected, matching: find.text(name)),
            findsOneWidget,
          );
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(CloudAttachmentsSettings), findsNothing);
        expect(navigation.settingsPage, from);
      }
    });
  }

  testWidgets('leads to the attachments and back above the main screen', (
    tester,
  ) async {
    await showApp(tester, const Size(400, 900));
    unawaited(
      Navigator.of(
        tester.element(find.byType(NavigationBar)),
      ).push(PreferencesScreen.route(page: SettingsPage.cloudAccount)),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text(loc.cloudAccountAttachments));
    expect(find.byType(CloudAttachmentsSettings), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CloudAttachmentsSettings), findsNothing);
    expect(find.byType(CloudAccountSettings), findsOneWidget);
  });

  for (final wide in [false, true]) {
    testWidgets('settings above the main screen show an entry, wide: $wide', (
      tester,
    ) async {
      await showApp(
        tester,
        wide ? const Size(1200, 900) : const Size(400, 900),
        filled: true,
      );
      final route = PreferencesScreen.route(page: SettingsPage.cloudAccount);
      unawaited(
        tester.state<NavigatorState>(find.byType(Navigator).first).push(route),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text(loc.cloudAccountAttachments));
      await tap(tester, find.text('Passport scan.pdf'));
      await tap(tester, find.text(loc.cloudAttachmentsShowEntry));
      expect(route.isActive, isFalse);
      expect(find.byType(EntryView), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });
  }

  testWidgets('is only there for somebody who is signed in', (tester) async {
    final harness = (await tester.runAsync(AttachmentHarness.open))!;
    harness.cloud.signedIn = false;
    await pumpMainApp(
      tester,
      harness.bloc,
      cloud: harness.cloud,
      home: const PreferencesScreen(initialPage: SettingsPage.vaults),
    );
    expect(find.text(loc.cloudAttachmentsTitle), findsNothing);
  });
}
