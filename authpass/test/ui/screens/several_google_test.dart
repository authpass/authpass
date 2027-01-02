import 'dart:convert';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_helper.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_account.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_android_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/open_vault_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../util/google_drive_util.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/memory_cloud_helper.dart';
import '../../util/secure_storage_util.dart';
import '../../util/setup_util.dart';
import '../../util/test_util.dart';

const _anna = StorageAccount(identity: '1', name: 'anna@example.com');
const _team = StorageAccount(identity: '2', name: 'team@example.com');

String _signInOf(StorageAccount account) => json.encode({
  'clientId': 'test-client',
  'refreshToken': 'refresh-${account.identity}',
  'accountId': account.identity,
  'account': account.name,
});

/// Where somebody chooses a storage, and then a vault.
class _Places extends StatelessWidget {
  const _Places({required this.onChosen});

  final ValueChanged<CloudStorageSelectorLoadResult?> onChosen;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      body: Column(
        children: [
          for (final place in StoragePlace.of(context)) ...[
            TextButton(
              onPressed: () async => onChosen(
                await place.choose(context, CloudStorageOpenConfig()),
              ),
              child: Text(place.name(loc)),
            ),
          ],
        ],
      ),
    );
  }
}

/// What the screens say about accounts of Google Drive, which is made-up.
void main() {
  final loc = AppLocalizationsEn();

  late FakeSecureStorage storage;
  late CloudStorageBloc clouds;
  late FakeAppDataBloc appData;
  late SetupBloc vaults;

  CloudStorageProvider first() => clouds.providerById(googleType)!;

  setUp(() async {
    storage = FakeSecureStorage();
    appData = FakeAppDataBloc();
    vaults = await SetupBloc.create();
  });

  Future<void> open(
    WidgetTester tester, {
    required List<StorageAccount> accounts,
    bool isAndroid = false,
    Widget screen = const OpenVaultScreen(),
  }) async {
    final env = GoogleEnv();
    final paths = MemoryCloudHelper().pathUtil;
    final analytics = MockAnalytics() as Analytics;
    clouds = CloudStorageBloc(env, paths, analytics);
    if (isAndroid) {
      clouds.availableCloudStorage
        ..removeWhere((kind) => kind.type == googleType)
        ..add(
          GoogleDriveAndroidProvider(
            helper: CloudStorageHelper(env, paths, analytics),
          ),
        );
    }
    for (final account in accounts) {
      await clouds.addSignedIn(
        SignedInAccount(
          account: account,
          signIn: _signInOf(account),
          hasFile: (_) async => false,
        ),
        instead: first(),
        used: {},
        files: (_) => [],
      );
    }
    tester.view
      ..physicalSize = const Size(1000, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: GoogleEnv()),
          Provider<Analytics>.value(value: analytics),
          Provider<KdbxBloc>.value(value: vaults),
          Provider<AppDataBloc>.value(value: appData),
          ValueListenableProvider<AppData>.value(value: appData.changes),
          StreamProvider<CloudStorageBloc>(
            create: (_) => clouds.accountsChanged.map((_) => clouds),
            updateShouldNotify: (_, _) => true,
            initialData: clouds,
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('on Android', () {
    const channel = MethodChannel('app.authpass/google_authorization');
    late MemoryGoogle google;
    FileSourceCloudStorage? opened;

    setUp(() {
      opened = null;
      google = MemoryGoogle({
        'anna': GoogleAccount(_anna.name, identity: _anna.identity)
          ..files['family'] = 'family.kdbx',
        'team': GoogleAccount(_team.name, identity: _team.identity)
          ..files['work'] = 'work.kdbx',
      });
      final messenger =
          TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      // Google Play services, which show the pages themselves.
      messenger.setMockMethodCallHandler(channel, (call) async {
        final account = switch (call.arguments) {
          {'account': final String email} =>
            google.accounts.entries
                .firstWhere((account) => account.value.email == email)
                .key,
          _ => google.choice,
        };
        return call.method == 'token'
            ? 'access-$account'
            : {'token': 'access-$account', 'files': google.chosenFile};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    Future<void> withPlaces(
      WidgetTester tester,
      Future<void> Function() body,
    ) => http.runWithClient(() async {
      await open(
        tester,
        accounts: [],
        isAndroid: true,
        screen: _Places(
          onChosen: (result) =>
              opened = result?.fileSource as FileSourceCloudStorage?,
        ),
      );
      await body();
      // Closes the pages, which then look whether an account is still needed.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }, google.client);

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
      // Reading only the start of a vault ends outside of the made-up time.
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, String who, String file) async {
      google
        ..choice = who
        ..chosenFile = file;
      await tap(tester, loc.cloudStorageChooseVault);
    }

    testWidgets('a vault opens with the account which was just added', (
      tester,
    ) async {
      await withPlaces(tester, () async {
        await tap(tester, 'Google Drive');
        await choose(tester, 'anna', 'family');
        expect(opened!.provider, same(first()));
        expect(opened!.fileInfo['id'], 'family');

        await tap(tester, loc.storageAddAnother('Google Drive'));
        await choose(tester, 'team', 'work');
        final second = opened!.provider;
        expect(second, same(clouds.accountsOf(first(), used: {}).last));
        expect(second, isNot(same(first())));
        expect(opened!.fileInfo['id'], 'work');
        // Both are stored, and each stays with its account.
        for (final (provider, name) in [
          (first(), 'family.kdbx'),
          (second, 'work.kdbx'),
        ]) {
          final files = await (provider as GoogleDriveAndroidProvider)
              // Only has what is stored.
              .providerOfAccount(provider.id)
              .list();
          expect(files.results.single!.name, name);
        }
      });
    });

    testWidgets('a vault which is already there opens with its account', (
      tester,
    ) async {
      await withPlaces(tester, () async {
        await tap(tester, 'Google Drive');
        await choose(tester, 'anna', 'family');
        await tap(tester, loc.storageAddAnother('Google Drive'));
        await choose(tester, 'anna', 'family');
        expect(opened!.provider, same(first()));
        expect(clouds.accountsOf(first(), used: {}), hasLength(1));
      });
    });

    testWidgets('a vault which can not be added opens nothing', (tester) async {
      await withPlaces(tester, () async {
        await tap(tester, 'Google Drive');
        await choose(tester, 'anna', 'family');
        opened = null;
        final before = {...storage.records};
        await tap(tester, loc.storageAddAnother('Google Drive'));
        storage.failingChange = storage.changes + 1;
        await choose(tester, 'team', 'work');
        expect(find.text(loc.storageNotAddedTitle), findsOneWidget);
        await tap(tester, 'OK');
        expect(opened, isNull);
        expect(storage.records, before);
        expect(find.text(loc.cloudStorageChooseVault), findsOneWidget);
      });
    });

    testWidgets('another account does not get the vaults of one', (
      tester,
    ) async {
      await withPlaces(tester, () async {
        await tap(tester, 'Google Drive');
        await choose(tester, 'anna', 'family');
        await tap(tester, 'Google Drive');
        google
          ..choice = 'team'
          ..chosenFile = 'work';
        opened = null;
        await tap(tester, loc.cloudStorageChooseAnotherVault);
        expect(find.text(loc.storageOtherAccountTitle), findsOneWidget);
        await tap(tester, loc.storageOtherAccountAddButton);
        await tap(tester, 'OK');
        expect(opened, isNull);
        // Still the list of the first one.
        expect(find.text('family.kdbx'), findsOneWidget);
        expect(find.text('work.kdbx'), findsNothing);
        expect(
          [
            for (final account in clouds.accountsOf(first(), used: {})) ...[
              clouds.accountById(account.id)!.name,
            ],
          ],
          [_anna.name, _team.name],
        );
      });
    });
  });

  group('the list of storages', () {
    final addAnother = find.text(loc.storageAddAnother('Google Drive'));

    testWidgets('is as before without an account', (tester) async {
      await open(tester, accounts: []);
      expect(find.text('Google Drive'), findsOneWidget);
      expect(addAnother, findsNothing);
    });

    testWidgets('has one account below the storage', (tester) async {
      await open(tester, accounts: [_anna]);
      expect(find.text('Google Drive'), findsOneWidget);
      expect(find.text(_anna.name), findsOneWidget);
      expect(addAnother, findsOneWidget);
    });

    testWidgets('has a row for each of several accounts', (tester) async {
      await open(tester, accounts: [_anna, _team]);
      expect(find.text(_anna.name), findsOneWidget);
      expect(find.text(_team.name), findsOneWidget);
      expect(find.text('Google Drive'), findsNWidgets(2));
      expect(addAnother, findsOneWidget);
    });
  });

  group('after signing in to another account', () {
    bool? isSame;

    /// Somebody signed in as [found], but AuthPass asked for [known].
    Future<void> signIn(
      WidgetTester tester, {
      required StorageAccount found,
      StorageAccount? known = _anna,
      List<StorageAccount> accounts = const [_anna],
    }) async {
      isSame = null;
      await open(
        tester,
        accounts: accounts,
        screen: Builder(
          builder: (context) => TextButton(
            onPressed: () async => isSame = await isSameAccount(
              context,
              first(),
              AccountPromptData(
                SignedInAccount(
                  account: found,
                  signIn: _signInOf(found),
                  hasFile: (_) async => false,
                ),
                known: known,
              ),
            ),
            child: const Text('sign in'),
          ),
        ),
      );
      await tester.tap(find.text('sign in'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    List<String?> names() => [
      for (final account in clouds.accountsOf(first(), used: {})) ...[
        clouds.accountById(account.id)?.name,
      ],
    ];

    testWidgets('says so, and can change nothing', (tester) async {
      await signIn(tester, found: _team);
      expect(find.text(loc.storageOtherAccountTitle), findsOneWidget);
      expect(
        find.text(loc.storageOtherAccount(_team.name, _anna.name)),
        findsOneWidget,
      );
      expect(find.text(loc.storageUnsureAccountUse), findsNothing);
      await tap(tester, 'Cancel');
      expect(isSame, isFalse);
      expect(names(), [_anna.name]);
    });

    testWidgets('can add it', (tester) async {
      await signIn(tester, found: _team);
      await tap(tester, loc.storageOtherAccountAddButton);
      expect(find.text(loc.storageOtherAccountAdded(_team.name)), findsOne);
      await tap(tester, 'OK');
      expect(isSame, isFalse);
      expect(names(), [_anna.name, _team.name]);
    });

    testWidgets('says if it could not be added', (tester) async {
      await signIn(tester, found: _team);
      final before = {...storage.records};
      storage.failingChange = storage.changes + 1;
      await tap(tester, loc.storageOtherAccountAddButton);
      expect(find.text(loc.storageNotAddedTitle), findsOneWidget);
      await tap(tester, 'OK');
      expect(isSame, isFalse);
      expect(storage.records, before);
    });

    testWidgets('says if it is already there', (tester) async {
      await signIn(tester, found: _team, accounts: [_anna, _team]);
      expect(
        find.text(loc.storageOtherAccountThere(_team.name)),
        findsOneWidget,
      );
      expect(find.text(loc.storageOtherAccountAddButton), findsNothing);
      await tap(tester, 'Cancel');
      expect(isSame, isFalse);
    });

    testWidgets('asks nothing if it is a new one', (tester) async {
      await signIn(tester, found: _team, known: null, accounts: []);
      expect(isSame, isTrue);
    });

    group('if nobody knows whose the vaults are', () {
      setUp(() {
        appData.appData = appData.appData.rebuild(
          (b) => b.previousFiles.add(
            OpenedFile(
              (b) => b
                ..uuid = 'family'
                ..name = 'Family'
                ..sourceType = OpenedFilesSourceType.CloudStorage
                ..sourcePath = json.encode({
                  OpenedFile.SOURCE_CLOUD_STORAGE_ID: googleType,
                  OpenedFile.SOURCE_CLOUD_STORAGE_DATA: {
                    'id': 'family',
                    'name': 'Family.kdbx',
                  },
                })
                ..lastOpenedAt = DateTime.utc(2026),
            ),
          ),
        );
      });

      testWidgets('asks, and uses it', (tester) async {
        await signIn(tester, found: _team, known: null, accounts: []);
        expect(find.text(loc.storageUnsureAccountTitle), findsOneWidget);
        expect(
          find.text(loc.storageUnsureAccount(_team.name, 'Family', 1)),
          findsOneWidget,
        );
        await tap(tester, loc.storageUnsureAccountUse);
        expect(isSame, isTrue);
      });

      testWidgets('explains the same address without the vault', (
        tester,
      ) async {
        await signIn(
          tester,
          found: StorageAccount(identity: 'other', name: _anna.name),
        );
        expect(find.text(loc.storageOtherAccountTitle), findsOneWidget);
        expect(
          find.text(loc.storageOtherAccountVaults(_anna.name, 'Family')),
          findsOneWidget,
        );
        await tap(tester, 'Cancel');
        expect(isSame, isFalse);
      });

      testWidgets('asks, and adds it', (tester) async {
        await signIn(tester, found: _team, known: null, accounts: []);
        await tap(tester, loc.storageOtherAccountAddButton);
        await tap(tester, 'OK');
        expect(isSame, isFalse);
        expect(clouds.accountById(googleType), isNull);
        expect(
          clouds.accountsOf(first(), used: {googleType}),
          hasLength(2),
        );
      });
    });
  });
}
