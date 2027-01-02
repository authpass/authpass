import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/utils/file_picker_writable_noop.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../util/dropbox_util.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/memory_cloud_helper.dart';
import '../../util/secure_storage_util.dart';
import '../../util/setup_util.dart';
import '../../util/storage_places_util.dart';
import '../../util/test_util.dart';

/// Signs in to made-up accounts of Dropbox, which first needs a code, and then
/// perhaps has to ask whether it is the right account. What the screens say is
/// the same as in `several_google_test.dart`.
void main() {
  final loc = AppLocalizationsEn();
  const anna = 'anna@example.com';
  const team = 'team@example.com';

  late CloudStorageBloc clouds;
  late MemoryDropbox dropbox;
  FileSourceCloudStorage? opened;

  CloudStorageProvider first() => clouds.providerById(dropboxType)!;

  void testPlaces(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        FakeSecureStorage();
        final vaults = await SetupBloc.create();
        opened = null;
        dropbox = MemoryDropbox({
          'anna': DropboxAccount(anna, identity: 'dbid:1')
            ..files['id:family'] = 'family.kdbx',
          'team': DropboxAccount(team, identity: 'dbid:2')
            ..files['id:work'] = 'work.kdbx',
        });
        await http.runWithClient(() async {
          final analytics = MockAnalytics() as Analytics;
          clouds = CloudStorageBloc(
            DropboxEnv(),
            MemoryCloudHelper().pathUtil,
            analytics,
          );
          await pumpWithStorages(
            tester,
            env: DropboxEnv(),
            analytics: analytics,
            clouds: clouds,
            vaults: vaults,
            appData: FakeAppDataBloc(),
            screen: StoragePlaces(
              onChosen: (result) =>
                  opened = result?.fileSource as FileSourceCloudStorage?,
            ),
            providers: [
              Provider<FilePickerState>.value(value: FilePickerStateNoop()),
            ],
          );
          await body(tester);
          // Closes the pages, which then look whether an account is still
          // needed.
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
        }, dropbox.client);
      });

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  /// Copies the code from the page of Dropbox.
  Future<void> signIn(WidgetTester tester, String who) async {
    await tap(tester, loc.cloudStorageLogInCode);
    await tester.enterText(find.byType(TextField), 'code-$who');
    await tap(tester, 'OK');
  }

  testPlaces('a vault opens with the account which was just added', (
    tester,
  ) async {
    await tap(tester, 'Dropbox');
    await signIn(tester, 'anna');
    await tap(tester, 'family.kdbx');
    expect(opened!.provider, same(first()));

    await tap(tester, loc.storageAddAnother('Dropbox'));
    await signIn(tester, 'team');
    await tap(tester, 'work.kdbx');
    final [one, two] = clouds.accountsOf(first(), used: {});
    expect(one, same(first()));
    expect(opened!.provider, same(two));
    expect(opened!.fileInfo['id'], 'id:work');
    expect(two.nameOnScreen, 'Dropbox ($team)');
  });

  testPlaces('another account does not get the vaults of one', (tester) async {
    await tap(tester, 'Dropbox');
    await signIn(tester, 'anna');
    // So that the list asks for a new sign-in.
    dropbox.accounts['anna']!.isRevoked = true;
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, 'Dropbox');
    await signIn(tester, 'team');
    expect(find.text(loc.storageOtherAccountTitle), findsOneWidget);
    expect(
      find.text(loc.storageOtherAccount(team, anna)),
      findsOneWidget,
    );
    await tap(tester, loc.storageOtherAccountAddButton);
    await tap(tester, 'OK');
    expect(find.text('work.kdbx'), findsNothing);
    expect(
      [
        for (final account in clouds.accountsOf(first(), used: {})) ...[
          clouds.accountById(account.id)!.name,
        ],
      ],
      [anna, team],
    );
  });
}
