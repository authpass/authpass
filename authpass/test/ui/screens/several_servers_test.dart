import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/storage_account_records.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/open_vault_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../util/kdbx4_upgrade_util.dart';
import '../../util/memory_cloud_helper.dart';
import '../../util/secure_storage_util.dart';
import '../../util/setup_util.dart';
import '../../util/test_util.dart';
import '../../util/webdav_server_util.dart';

const _type = 'WebDavProvider';

/// Without storages of others, which need plugins.
class _WebDavEnv extends TestEnv {
  _WebDavEnv() : super(EnvSecrets.nullSecrets);

  @override
  bool get featureCloudStorageProprietary => false;
}

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Analytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _Events();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Only its list of places, where somebody chooses a folder to save in.
class _SaveScreen extends StatelessWidget {
  const _SaveScreen({required this.onChosen});

  final ValueChanged<CloudStorageSelectorSaveResult?> onChosen;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      body: Column(
        children: [
          for (final place in StoragePlace.of(context)) ...[
            TextButton(
              onPressed: () async => onChosen(
                await place.choose(
                  context,
                  CloudStorageBrowserConfig(
                    isSave: true,
                    defaultFileName: 'new.kdbx',
                  ),
                ),
              ),
              child: Text(place.name(loc)),
            ),
          ],
        ],
      ),
    );
  }
}

/// The screens with made-up servers.
void main() {
  final loc = AppLocalizationsEn();
  final addAnother = find.text(loc.storageAddWebDav);
  final password = find.byType(TextFormField);

  late FakeSecureStorage storage;
  late CloudStorageBloc clouds;
  late FakeAppDataBloc appData;
  late SetupBloc vaults;
  late Map<String, MemoryDav> servers;

  /// The servers only answer after this.
  Completer<void>? answering;

  setUp(() async {
    storage = FakeSecureStorage();
    answering = null;
    clouds = CloudStorageBloc(
      _WebDavEnv(),
      MemoryCloudHelper().pathUtil,
      MockAnalytics() as Analytics,
    );
    appData = FakeAppDataBloc();
    vaults = await SetupBloc.create();
    servers = {
      for (final name in ['one', 'two']) ...{
        '$name.example': MemoryDav()..put('/dav/$name.kdbx', utf8.encode(name)),
      },
    };
  });

  Future<void> withScreen(
    WidgetTester tester,
    Widget screen,
    Future<void> Function() body,
  ) => http.runWithClient(() async {
    tester.view
      ..physicalSize = const Size(1000, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: _WebDavEnv()),
          Provider<Analytics>.value(value: _Analytics()),
          Provider<KdbxBloc>.value(value: vaults),
          Provider<AppDataBloc>.value(value: appData),
          ValueListenableProvider<AppData>.value(value: appData.changes),
          // Like in the app.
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
    await body();
    // Closes the pages, which then look whether an account is still needed.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }, () => davClient(servers, before: (_) async => answering?.future));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Signs in on the page to add a server.
  Future<void> signIn(
    WidgetTester tester,
    String host, {
    String password = 'synthetic',
  }) async {
    await tap(tester, find.text(loc.cloudStorageLogInActionLabel('WebDAV')));
    expect(find.text(loc.webDavSettings), findsOneWidget);
    for (final (index, text) in [
      'https://$host/dav/',
      'somebody',
      password,
    ].indexed) {
      await tester.enterText(find.byType(TextFormField).at(index), text);
    }
    await tap(tester, find.text('OK'));
  }

  Future<void> back(WidgetTester tester) =>
      tap(tester, find.byType(BackButton));

  Future<void> addOne(WidgetTester tester) async {
    await tap(tester, find.text(loc.openVaultWebDav));
    await signIn(tester, 'one.example');
    await back(tester);
  }

  testWidgets('without any server there is one row, as before', (tester) async {
    await withScreen(tester, const OpenVaultScreen(), () async {
      expect(find.text(loc.openVaultWebDav), findsOneWidget);
      expect(find.text(loc.openVaultWebDavHint), findsOneWidget);
      expect(addAnother, findsNothing);

      await tap(tester, find.text(loc.openVaultWebDav));
      expect(find.text(loc.cloudStorageAppBarTitle('WebDAV')), findsOneWidget);
      // Nothing is left of somebody who only had a look.
      await back(tester);
      expect(find.text(loc.openVaultWebDavHint), findsOneWidget);
      expect(storage.records, isEmpty);
    });
  });

  testWidgets('each server has its own row and list of files', (tester) async {
    await withScreen(tester, const OpenVaultScreen(), () async {
      await tap(tester, find.text(loc.openVaultWebDav));
      await signIn(tester, 'one.example');
      expect(
        find.text('one.example'),
        findsOneWidget,
      );
      expect(find.text('one.kdbx'), findsOneWidget);
      await back(tester);
      expect(find.text('one.example'), findsOneWidget);
      // Says what kind of storage it is.
      expect(find.text(loc.openVaultWebDav), findsOneWidget);
      expect(find.text(loc.openVaultWebDavHint), findsOneWidget);
      expect(addAnother, findsOneWidget);

      await tap(tester, addAnother);
      await signIn(tester, 'two.example');
      expect(find.text('two.kdbx'), findsOneWidget);
      expect(find.text('one.kdbx'), findsNothing);
      await back(tester);

      await tap(tester, find.text('one.example'));
      expect(find.text('one.kdbx'), findsOneWidget);
      await back(tester);
      await tap(tester, find.text('two.example'));
      expect(find.text('two.kdbx'), findsOneWidget);
      await back(tester);

      // The one which is there, instead of a second one.
      await tap(tester, addAnother);
      await signIn(tester, 'one.example');
      expect(find.text('one.kdbx'), findsOneWidget);
      await back(tester);
      expect(find.text('one.example'), findsOneWidget);
      expect(find.text('two.example'), findsOneWidget);
      expect(json.decode(storage.records['CloudAccounts']!), hasLength(1));
    });
  });

  testWidgets('a tap before the accounts are there opens the right one', (
    tester,
  ) async {
    await withScreen(tester, const OpenVaultScreen(), () => addOne(tester));
    // After a start, with a slow keyring.
    clouds = CloudStorageBloc(
      _WebDavEnv(),
      MemoryCloudHelper().pathUtil,
      MockAnalytics() as Analytics,
    );
    final gate = Completer<void>();
    storage.beforeRead = (_) => gate.future;
    await withScreen(tester, const OpenVaultScreen(), () async {
      await tap(tester, find.text(loc.openVaultWebDav));
      expect(find.byType(OpenVaultScreen), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('one.kdbx'), findsOneWidget);
    });
  });

  testWidgets('a tap before several accounts are there lets one choose', (
    tester,
  ) async {
    await withScreen(tester, const OpenVaultScreen(), () async {
      await addOne(tester);
      await tap(tester, addAnother);
      await signIn(tester, 'two.example');
      await back(tester);
    });
    clouds = CloudStorageBloc(
      _WebDavEnv(),
      MemoryCloudHelper().pathUtil,
      MockAnalytics() as Analytics,
    );
    final gate = Completer<void>();
    storage.beforeRead = (_) => gate.future;
    await withScreen(tester, const OpenVaultScreen(), () async {
      await tap(tester, find.text(loc.openVaultWebDav));
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(OpenVaultScreen), findsOneWidget);
      expect(find.text('one.example'), findsOneWidget);
      expect(find.text('two.example'), findsOneWidget);
    });
  });

  for (final isNew in [true, false]) {
    testWidgets('going back while signing in to '
        '${isNew ? 'a new' : 'an earlier'} server leaves nothing', (
      tester,
    ) async {
      await withScreen(tester, const OpenVaultScreen(), () async {
        if (isNew) {
          await tap(tester, find.text(loc.openVaultWebDav));
        } else {
          await addOne(tester);
          await tap(tester, find.text('one.example'));
          await tap(tester, find.byTooltip(loc.logoutTooltip));
        }
        await tap(
          tester,
          find.text(
            loc.cloudStorageLogInActionLabel(isNew ? 'WebDAV' : 'one.example'),
          ),
        );
        for (final (index, text) in [
          if (isNew) ...[
            'https://one.example/dav/',
            'somebody',
          ],
          'synthetic',
        ].indexed) {
          await tester.enterText(password.at(index), text);
        }
        final answer = answering = Completer<void>();
        await tester.tap(find.text('OK'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.byType(BackButton));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        answer.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('one.example'), findsNothing);
        expect(find.text(loc.openVaultWebDavHint), findsOneWidget);
        expect(
          storage.records.values,
          everyElement(isNot(contains('one.example'))),
        );
      });
    });
  }

  testWidgets('a wrong password adds nothing', (tester) async {
    await withScreen(tester, const OpenVaultScreen(), () async {
      await addOne(tester);
      final before = {...storage.records};
      await tap(tester, addAnother);
      await signIn(tester, 'two.example', password: 'wrong');
      expect(find.text(loc.cloudStorageAuthErrorTitle), findsOneWidget);
      await tap(tester, find.text('OK'));
      expect(
        find.text(loc.cloudStorageLogInActionLabel('WebDAV')),
        findsOneWidget,
      );
      await back(tester);
      expect(find.text('two.example'), findsNothing);
      expect(storage.records, before);
    });
  });

  testWidgets('says so if an account could not be stored', (tester) async {
    await withScreen(tester, const OpenVaultScreen(), () async {
      await addOne(tester);
      final before = {...storage.records};
      await tap(tester, addAnother);
      storage.failingChange = storage.changes + 2;
      await signIn(tester, 'two.example');
      expect(find.text(loc.storageNotAddedTitle), findsOneWidget);
      expect(find.text(loc.storageNotAddedText), findsOneWidget);
      await tap(tester, find.text('OK'));
      expect(find.text('two.kdbx'), findsNothing);
      for (final MapEntry(:key, :value) in before.entries) {
        expect(storage.records[key], value, reason: key);
      }

      // It can be tried again on the same page.
      storage.failingChange = null;
      await signIn(tester, 'two.example');
      expect(find.text('two.kdbx'), findsOneWidget);
      await back(tester);
      expect(find.text('one.example'), findsOneWidget);
      expect(find.text('two.example'), findsOneWidget);
    });
  });

  testWidgets('says so if there are too many accounts', (tester) async {
    await withScreen(tester, const OpenVaultScreen(), () async {
      await addOne(tester);
      storage.records['CloudAccounts'] = json.encode([
        for (var i = 0; i < StorageAccountRecords.maxAccounts; i++) ...[
          'OtherProvider:$i',
        ],
      ]);
      await tap(tester, addAnother);
      expect(find.text(loc.storageTooManyAccounts), findsOneWidget);
      await tap(tester, find.text('OK'));
      expect(find.byType(OpenVaultScreen), findsOneWidget);
    });
  });

  testWidgets('a server is gone after signing out, if no vault needs it', (
    tester,
  ) async {
    await withScreen(tester, const OpenVaultScreen(), () async {
      await addOne(tester);
      await tap(tester, addAnother);
      await signIn(tester, 'two.example');
      await tap(tester, find.byTooltip(loc.logoutTooltip));
      // Still there, to sign in again with only the password.
      await tap(
        tester,
        find.text(loc.cloudStorageLogInActionLabel('two.example')),
      );
      expect(find.text('https://two.example/dav/'), findsOneWidget);
      expect(find.text('somebody'), findsOneWidget);
      expect(password, findsOneWidget);
      await tester.enterText(password, 'synthetic');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('two.kdbx'), findsOneWidget);

      await tap(tester, find.byTooltip(loc.logoutTooltip));
      await back(tester);
      expect(find.text('two.example'), findsNothing);
      expect(find.text('one.example'), findsOneWidget);
      expect(
        storage.records.values,
        everyElement(isNot(contains('two.example'))),
      );

      await tap(tester, find.text('one.example'));
      await tap(tester, find.byTooltip(loc.logoutTooltip));
      await back(tester);
      expect(find.text('one.example'), findsNothing);
      expect(find.text(loc.openVaultWebDavHint), findsOneWidget);
      expect(addAnother, findsNothing);
    });
  });

  testWidgets('a server stays as long as a vault needs it', (tester) async {
    appData.appData = recentVaults([
      OpenedFile(
        (b) => b
          ..uuid = 'vault'
          ..name = 'Vault'
          ..sourceType = OpenedFilesSourceType.CloudStorage
          ..sourcePath = json.encode({
            OpenedFile.SOURCE_CLOUD_STORAGE_ID: _type,
            OpenedFile.SOURCE_CLOUD_STORAGE_DATA: {'id': '/dav/one.kdbx'},
          })
          ..lastOpenedAt = DateTime.utc(2026),
      ),
    ]);
    await withScreen(tester, const OpenVaultScreen(), () async {
      // Nobody knows yet whose it is, for example after restoring a backup.
      expect(find.text(loc.openVaultWebDav), findsOneWidget);
      expect(addAnother, findsOneWidget);
      await addOne(tester);
      await tap(tester, find.text('one.example'));
      await tap(tester, find.byTooltip(loc.logoutTooltip));
      await back(tester);
      expect(find.text('one.example'), findsOneWidget);
      await tap(tester, find.text('one.example'));
      expect(
        find.text(loc.cloudStorageLogInActionLabel('one.example')),
        findsOneWidget,
      );
    });
  });

  testWidgets('saving in a new account says which one it is', (tester) async {
    CloudStorageSelectorSaveResult? chosen;
    await withScreen(
      tester,
      _SaveScreen(onChosen: (result) => chosen = result),
      () async {
        for (final (row, host) in [
          ('WebDAV', 'one.example'),
          (loc.storageAddWebDav, 'two.example'),
        ]) {
          await tap(tester, find.text(row));
          await signIn(tester, host);
          await tap(tester, find.text(loc.saveButtonLabel));
          expect(chosen!.fileName, 'new.kdbx');
          expect(
            chosen!.provider!.id,
            host == 'one.example' ? _type : isNot(_type),
          );
          expect(
            clouds.accountsOf(
              clouds.providerById(_type)!,
              used: {},
            ),
            contains(chosen!.provider),
          );
          expect(find.text(host), findsOneWidget);
        }
      },
    );
  });

  group('a server which moved', () {
    final url = find.widgetWithText(TextFormField, 'https://one.example/dav/');

    Future<void> openPage(WidgetTester tester) async {
      await tap(tester, find.byIcon(AppIcons.more));
      await tap(tester, find.text(loc.storageChangeAddress));
      expect(find.text(loc.storageChangeAddressText), findsOneWidget);
      // The user name stays as it is.
      expect(find.text('somebody'), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(2));
    }

    Future<void> enter(WidgetTester tester, String host) async {
      await tester.enterText(url, 'https://$host/dav/');
      await tester.enterText(password.last, 'synthetic');
      await tap(tester, find.text(loc.storageAddressCheck));
    }

    for (final signsOut in [false, true]) {
      testWidgets('gets its new address '
          '${signsOut ? 'without' : 'with'} a sign-in', (tester) async {
        await withScreen(tester, const OpenVaultScreen(), () async {
          await addOne(tester);
          await tap(tester, find.text('one.example'));
          if (signsOut) {
            await tap(tester, find.byTooltip(loc.logoutTooltip));
          }
          await openPage(tester);
          await enter(tester, 'two.example');
          expect(find.text('two.kdbx'), findsOneWidget);
          expect(find.text('one.kdbx'), findsNothing);
          expect(find.text('two.example'), findsOneWidget);
          await back(tester);
          expect(find.text('two.example'), findsOneWidget);
          expect(find.text('one.example'), findsNothing);
          expect(storage.records, isNot(contains('CloudAccounts')));
        });
      });
    }

    testWidgets('does not take the address of another one', (tester) async {
      await withScreen(tester, const OpenVaultScreen(), () async {
        await addOne(tester);
        await tap(tester, addAnother);
        await signIn(tester, 'two.example');
        await back(tester);
        await tap(tester, find.text('one.example'));
        await openPage(tester);
        await enter(tester, 'two.example');
        expect(
          find.text(loc.storageAddressTaken('two.example')),
          findsOneWidget,
        );
        await tap(tester, find.text('OK'));
        // What somebody entered is still there, to correct it.
        expect(find.text('https://two.example/dav/'), findsOneWidget);
        await back(tester);
        expect(find.text('one.kdbx'), findsOneWidget);
      });
    });

    testWidgets('can not be changed while adding it', (tester) async {
      await withScreen(tester, const OpenVaultScreen(), () async {
        await tap(tester, find.text(loc.openVaultWebDav));
        expect(find.byIcon(AppIcons.more), findsNothing);
      });
    });
  });
}
