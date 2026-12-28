import 'dart:typed_data';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/cloud/cloud_other_account.dart';
import 'package:authpass/ui/screens/cloud/cloud_sign_in.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';
import '../../util/offline_storage_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  const alex = 'alex@example.com';
  const sam = 'sam@example.org';

  Future<void> show(
    WidgetTester tester,
    FileAccount account, {
    bool hasCopy = true,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(
      () => UpgradeHarness.create(UpgradeFileSource(Uint8List(0))),
    ))!;
    final storage = OfflineStorage(displayName: 'AuthPass Cloud')
      ..fileAccount = account;
    await pumpMainApp(
      tester,
      harness.bloc,
      cloud: FakeMailCloud(available: true, signedIn: true),
      home: CloudOtherAccountScreen(
        source: storage.source('Vault'),
        hasCopy: hasCopy,
      ),
    );
    await tester.pump();
  }

  testWidgets('says whose vault it is', (tester) async {
    await show(tester, const FileAccount(owner: sam, current: alex));
    expect(find.text(loc.cloudOtherAccountTitle), findsOneWidget);
    expect(
      find.text(
        '${loc.cloudOtherAccountOwner(sam)} '
        '${loc.cloudOtherAccountSignedInAs(alex)}',
      ),
      findsOneWidget,
    );
    expect(find.text(loc.cloudOtherAccountSignInAs(sam)), findsOneWidget);
    expect(find.text(loc.cloudOtherAccountOpenCopy), findsOneWidget);
  });

  testWidgets('says if nobody knows whose it is', (tester) async {
    await show(tester, const FileAccount(), hasCopy: false);
    expect(find.text(loc.cloudOtherAccountUnknownTitle), findsOneWidget);
    expect(find.text(loc.cloudOtherAccountUnknown), findsOneWidget);
    expect(find.text(loc.cloudOtherAccountSignIn), findsOneWidget);
    expect(find.text(loc.cloudOtherAccountOpenCopy), findsNothing);
  });

  testWidgets('no sign-in helps if it is gone', (tester) async {
    await show(
      tester,
      const FileAccount(owner: alex, current: alex, isGone: true),
    );
    expect(
      find.text(loc.cloudOtherAccountGoneTitle('AuthPass Cloud')),
      findsOneWidget,
    );
    expect(find.textContaining(loc.cloudOtherAccountGone), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, loc.cloudOtherAccountOpenCopy),
      findsOneWidget,
    );
    expect(find.text(loc.cloudOtherAccountSignIn), findsNothing);
    expect(find.textContaining('Sign in as'), findsNothing);
  });

  testWidgets('whoever is signed in stays so until the link is opened', (
    tester,
  ) async {
    await show(tester, const FileAccount(owner: sam, current: alex));
    await tester.tap(find.text(loc.cloudOtherAccountSignInAs(sam)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CloudSignIn), findsOneWidget);
    expect(find.widgetWithText(TextFormField, sam), findsOneWidget);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CloudSignIn), findsNothing);
    expect(find.text(loc.cloudOtherAccountTitle), findsOneWidget);
  });
}
