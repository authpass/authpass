import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_in_use.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/settings/storage_account_settings.dart';
import 'package:authpass/ui/screens/settings/storage_accounts_settings.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/fast_argon2.dart';
import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';
import '../../util/memory_cloud_helper.dart';
import '../../util/secure_storage_util.dart';
import '../../util/setup_util.dart';
import '../../util/test_util.dart';
import '../../util/webdav_server_util.dart';

/// Without storages of others, which need plugins.
class _WebDavEnv extends TestEnv {
  _WebDavEnv() : super(EnvSecrets.nullSecrets);

  @override
  bool get featureCloudStorageProprietary => false;
}

/// Remembers where the vaults are, like the real one.
class _AppData extends FakeAppDataBloc {
  _AppData() {
    // There is no cache for them.
    appData = AppData((b) => b.fetchWebsiteIcons = false);
  }

  /// So many changes don't work.
  int failing = 0;

  @override
  Future<T> update<T>(
    T Function(AppDataBuilder builder, AppData data) updater,
  ) async {
    if (failing > 0) {
      failing--;
      throw StateError('No space left.');
    }
    return super.update(updater);
  }

  @override
  Future<OpenedFile> openedFile(
    FileSource file, {
    required String? name,
    OpenedFile? oldFile,
    Color? defaultColor,
  }) => update((b, data) {
    final opened = OpenedFile.fromFileSource(file, name);
    b.previousFiles
      ..removeWhere((old) => old.uuid == file.uuid)
      ..add(opened);
    return opened;
  });
}

/// Somebody is signed in to a storage with only one account, or not.
class _OneAccount extends FakeCloud {
  _OneAccount(super.displayName, {this.signedIn = false});

  bool signedIn;

  @override
  Object? get signInMarker => signedIn ? this : null;

  @override
  Future<bool> loadSavedAuth() async => signedIn;

  @override
  FileSource toFileSourceFromFileInfo(
    Map<String, String?> fileInfo, {
    required String uuid,
    String? databaseName,
    required FileContent? initialCachedContent,
  }) => FileSourceCloudStorage(
    provider: this,
    fileInfo: fileInfo,
    uuid: uuid,
    databaseName: databaseName,
  );
}

class _QuickUnlock extends RecordingQuickUnlock {
  @override
  bool get supportsBiometricKeystoreAlready => true;
}

final _format = KdbxFormat(FastArgon2());

void _addEntry(KdbxFile file, String title) => file.body.rootGroup.addEntry(
  KdbxEntry.create(file, file.body.rootGroup)
    ..setString(KdbxKeyCommon.TITLE, PlainValue(title)),
);

/// The page about the accounts of storages, with made-up servers.
void main() {
  final loc = AppLocalizationsEn();
  final list = find.byType(StorageAccountsSettings);
  final page = find.byType(StorageAccountSettings);

  late FakeSecureStorage storage;
  late MemoryCloudHelper files;
  late PathUtil paths;
  late _AppData appData;
  late CloudStorageBloc clouds;
  late KdbxBloc vaults;
  late MemoryDav one;
  late MemoryDav two;
  late Map<String, MemoryDav> servers;

  /// Runs before each answer of a server.
  Future<void> Function()? beforeAnswer;

  setUp(() {
    beforeAnswer = null;
    storage = FakeSecureStorage();
    files = MemoryCloudHelper();
    paths = files.pathUtil;
    appData = _AppData();
    one = MemoryDav(user: 'jane');
    two = MemoryDav(user: 'team');
    servers = {'one.example': one, 'two.example': two};
  });

  /// Lets everything finish, also what needs a real thread.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settle(tester);
  }

  /// New objects, like after a start.
  Future<void> start() async {
    clouds = CloudStorageBloc(
      _WebDavEnv(),
      paths,
      MockAnalytics() as Analytics,
    );
    vaults = KdbxBloc(
      env: await TestUtil.createEnv(),
      appDataBloc: appData,
      analytics: FakeAnalytics(),
      cloudStorageBloc: clouds,
      kdbxFormat: _format,
      quickUnlockStorage: _QuickUnlock(),
      autofillMirror: RecordingMirror(),
    );
    await clouds.loadAccounts();
  }

  /// Runs [prepare] before the app is there, and [body] with its settings open.
  void testAccounts(
    String description,
    Future<void> Function(WidgetTester tester) body, {
    Future<void> Function()? prepare,
    Size size = const Size(400, 1400),
  }) => testWidgets(
    description,
    (tester) => http.runWithClient(() async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await start();
        await prepare?.call();
        await pumpEventQueue();
      });
      await pumpMainApp(tester, vaults, clouds: clouds, liveAppData: true);
      await settle(tester);
      await tap(tester, find.text(loc.navSettings));
      await body(tester);
      expect(tester.takeException(), isNull);
      // Closes the pages, which then look whether an account is still needed.
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    }, () => davClient(servers, before: (_) async => beforeAnswer?.call())),
  );

  Future<CloudStorageProvider> add(String host) async {
    final server = servers[host]!;
    final adding = await clouds.startAdding(
      StorageInUse.kindsOf(clouds).single,
      used: appData.appData.cloudStorageIds,
    );
    await signInToDav(adding.provider, 'https://$host/dav/', server);
    return (await adding.finish(files: (_) => [])).provider;
  }

  /// Puts a vault on the server of [provider] and opens it.
  Future<KdbxFile> open(
    CloudStorageProvider provider,
    MemoryDav server,
    String name,
  ) async {
    final file = _format.create(kdbx3FixtureCredentials(), name);
    _addEntry(file, 'First');
    server.put('/dav/$name.kdbx', await file.save());
    final entity = (await provider.list()).results.firstWhere(
      (entity) => entity!.name == '$name.kdbx',
    )!;
    final source = FileSourceCloudStorage(
      provider: provider,
      fileInfo: entity.toSimpleFileInfo(),
      uuid: name,
      databaseName: name,
    );
    await vaults.openFile(source, kdbx3FixtureCredentials()).last;
    await pumpEventQueue();
    return vaults.fileForFileSource(source)!.kdbxFile;
  }

  Future<List<String?>> titles(MemoryDav server, String name) async => [
    for (final entry in (await _format.read(
      server.files['/dav/$name.kdbx']!,
      kdbx3FixtureCredentials(),
    )).body.rootGroup.entries) ...[
      entry.label,
    ],
  ];

  FileSourceCloudStorage? recent(String name) =>
      appData.appData.recentFileByUuid(name)?.toFileSource(clouds)
          as FileSourceCloudStorage?;

  Set<String> openVaults() => {
    for (final vault in vaults.openedFiles.values) ...[
      vault.fileSource.uuid,
    ],
  };

  Future<void> openAccount(WidgetTester tester, String host) async {
    await tap(tester, find.text(loc.storageAccountsTitle));
    await tap(tester, find.text(host));
    expect(page, findsOneWidget);
  }

  Future<void> signOut(WidgetTester tester, String host) async {
    await openAccount(tester, host);
    await tap(tester, find.text(loc.mailSignOut));
    expect(find.text(loc.storageSignOutTitle(host)), findsOneWidget);
  }

  Finder button(String label) => find.widgetWithText(FilledButton, label);

  testAccounts('without an account there is only a text', (tester) async {
    expect(find.text(loc.storageAccountsCount(0)), findsOneWidget);
    await tap(tester, find.text(loc.storageAccountsTitle));
    expect(find.text(loc.storageAccountsNoneServer), findsOneWidget);

    await tap(tester, button(loc.storageAddAccount));
    // There is only one kind, so nothing to choose.
    await tap(tester, find.text(loc.cloudStorageLogInActionLabel('WebDAV')));
    for (final (index, text) in [
      'https://one.example/dav/',
      'jane',
      'synthetic',
    ].indexed) {
      await tester.enterText(find.byType(TextFormField).at(index), text);
    }
    await tap(tester, find.text('OK'));
    await tap(tester, find.byType(BackButton));
    expect(find.text(loc.storageAccountsSignedIn), findsOneWidget);
    expect(find.text('one.example'), findsOneWidget);
    expect(find.text('jane'), findsOneWidget);
  });

  testAccounts(
    'those which need a sign-in come first, without asking any server',
    prepare: () async {
      final first = await add('one.example');
      await open(first, one, 'Personal');
      await open(first, one, 'Family');
      final second = await add('two.example');
      await open(second, two, 'Team');
      await clouds.signOut(second);
      one.requests.clear();
      two.requests.clear();
    },
    (tester) async {
      expect(find.text(loc.storageAccountsNeedSignIn(1)), findsOneWidget);
      await tap(tester, find.text(loc.storageAccountsTitle));
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(
        [
          loc.storageAccountsToSignIn,
          'two.example',
          'team, for Team',
          loc.storageSignedOut,
          loc.storageAccountsSignedIn,
          'one.example',
          'jane, for Personal and Family',
          loc.storageAddAccount,
        ].map(top),
        orderedEquals(
          [
            loc.storageAccountsToSignIn,
            'two.example',
            'team, for Team',
            loc.storageSignedOut,
            loc.storageAccountsSignedIn,
            'one.example',
            'jane, for Personal and Family',
            loc.storageAddAccount,
          ].map(top).toList()..sort(),
        ),
      );
      expect(one.requests, isEmpty);
      expect(two.requests, isEmpty);

      await tap(tester, button(loc.saveSignInButton));
      // Only the password, as the vaults need this account.
      await tester.enterText(find.byType(TextFormField), 'synthetic');
      await tap(tester, find.text('OK'));
      expect(list, findsOneWidget);
      expect(find.text(loc.storageAccountsToSignIn), findsNothing);
      expect(find.text('two.example'), findsOneWidget);
    },
  );

  testAccounts(
    'says that a server refused the sign-in, until it takes another one',
    prepare: () async {
      final provider = await add('one.example');
      final file = await open(provider, one, 'Personal');
      one.password = 'changed';
      _addEntry(file, 'Second');
      await expectLater(vaults.saveFile(file), throwsA(isA<Exception>()));
    },
    (tester) async {
      await tap(tester, find.text(loc.storageAccountsTitle));
      expect(find.text(loc.storageSignInRefused), findsOneWidget);
      await tap(tester, find.text('one.example'));
      expect(find.text(loc.storageRefusedTitle('one.example')), findsOneWidget);
      expect(
        find.text(loc.storageSignInToSave(1, 'Personal')),
        findsOneWidget,
      );

      await tap(tester, button(loc.storageSignInAgain));
      await tester.enterText(find.byType(TextFormField), 'changed');
      await tap(tester, find.text('OK'));
      expect(find.text(loc.storageRefusedTitle('one.example')), findsNothing);
      // What wasn't saved is still there.
      expect(
        vaults.openedFiles.values.single.kdbxFile.hasChangesToSave,
        isTrue,
      );
    },
  );

  testAccounts(
    'knows what the list of files found out about the sign-in',
    prepare: () => add('one.example'),
    (tester) async {
      await openAccount(tester, 'one.example');
      one.password = 'changed';
      await tap(tester, find.text(loc.menuItemOpenAnotherFile));
      expect(find.byType(CloudStorageSelector), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      expect(find.text(loc.storageRefusedTitle('one.example')), findsOneWidget);
    },
  );

  testAccounts(
    'says so if the sign-in can not be read',
    prepare: () async {
      await open(await add('one.example'), one, 'Personal');
      storage.unreadable.addAll(storage.records.keys);
      // After a start, with a locked keyring.
      await start();
    },
    (tester) async {
      await tap(tester, find.text(loc.storageAccountsTitle));
      expect(find.text(loc.storageSignInUnreadable), findsOneWidget);
      expect(find.text(loc.storageSignedOut), findsNothing);
    },
  );

  testAccounts(
    'an account leads to its vaults, and Back to the account',
    prepare: () async {
      final provider = await add('one.example');
      await vaults.close(await open(provider, one, 'Family'));
      await open(provider, one, 'Personal');
    },
    (tester) async {
      await openAccount(tester, 'one.example');
      expect(find.text('jane'), findsOneWidget);
      expect(find.text('https://one.example/dav/'), findsOneWidget);
      expect(find.text(loc.storageVaultOpen), findsOneWidget);

      await tap(tester, find.text('Personal'));
      expect(find.byType(ManageFileScreen), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      expect(page, findsOneWidget);

      await tap(tester, find.text('Family'));
      expect(find.byType(CredentialsScreen), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.text(loc.menuItemOpenAnotherFile));
      expect(find.text('Family.kdbx'), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      expect(page, findsOneWidget);
      await tap(tester, find.byType(BackButton));
      expect(list, findsOneWidget);
    },
  );

  testAccounts(
    'the address can be changed, and the page follows',
    prepare: () async {
      await open(await add('one.example'), one, 'Personal');
      two = servers['two.example'] = MemoryDav(user: 'jane')
        ..put('/dav/Personal.kdbx', one.files['/dav/Personal.kdbx']!);
    },
    (tester) async {
      await openAccount(tester, 'one.example');
      await tap(tester, find.text(loc.storageAddressChange));
      expect(find.text(loc.storageAddressCheckedNow), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'https://one.example/dav/'),
        'https://two.example/dav/',
      );
      await tester.enterText(find.byType(TextFormField).last, 'synthetic');
      await tap(tester, find.text(loc.storageAddressCheck));
      expect(page, findsOneWidget);
      expect(find.text('two.example'), findsOneWidget);
      expect(find.text('https://two.example/dav/'), findsOneWidget);
      expect(vaults.offlineCopies.value, isEmpty);
    },
  );

  group('signing out', () {
    testAccounts(
      'asks only once without vaults, and the account is gone',
      prepare: () => add('one.example'),
      (tester) async {
        await signOut(tester, 'one.example');
        expect(find.text(loc.storageSignOutNoVaults), findsOneWidget);
        expect(find.bySubtype<RadioListTile<Object>>(), findsNothing);
        await tap(tester, button(loc.mailSignOut));
        expect(list, findsOneWidget);
        expect(find.text('one.example'), findsNothing);
        expect(find.text(loc.storageAccountsNoneServer), findsOneWidget);
        expect(
          storage.records.values,
          everyElement(isNot(contains('one.example'))),
        );
      },
    );

    testAccounts(
      'shows a complete line around each choice',
      prepare: () async {
        await open(await add('one.example'), one, 'Personal');
      },
      (tester) async {
        await signOut(tester, 'one.example');
        final choices = find.bySubtype<RadioListTile<Object>>();
        expect(choices, findsNWidgets(2));
        for (var i = 0; i < 2; i++) {
          final choice = choices.at(i);
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find
                .ancestor(of: choice, matching: find.byType(RepaintBoundary))
                .first,
          );
          final area = tester.getRect(choice);
          final colors = Theme.of(tester.element(choice)).colorScheme;
          final (width, pixels) = (await tester.runAsync(() async {
            final image = await boundary.toImage();
            final data = await image.toByteData();
            final width = image.width;
            image.dispose();
            return (width, data!);
          }))!;
          for (final point in [
            area.centerLeft + const Offset(0.5, 0),
            area.centerRight - const Offset(0.5, 0),
            area.topCenter + const Offset(0, 0.5),
            area.bottomCenter - const Offset(0, 0.5),
          ]) {
            final at = boundary.globalToLocal(point);
            final rgba = pixels.getUint32(
              (at.dy.floor() * width + at.dx.floor()) * 4,
            );
            final color = Color((rgba & 0xff) << 24 | rgba >> 8);
            final expected = i == 0 ? colors.primary : colors.outline;
            expect(
              (color.computeLuminance() - expected.computeLuminance()).abs(),
              lessThan(0.15),
              reason: 'choice $i at $point: $color instead of $expected',
            );
          }
        }
      },
    );

    testAccounts(
      'can be cancelled',
      prepare: () async {
        await open(await add('one.example'), one, 'Personal');
      },
      (tester) async {
        final before = {...storage.records};
        await signOut(tester, 'one.example');
        await tap(tester, find.text(loc.cancel));
        expect(storage.records, before);
        expect(openVaults(), {'Personal'});
        expect(find.text(loc.mailSignOut), findsOneWidget);
      },
    );

    testAccounts(
      'keeps the vaults, which still open with their copies',
      prepare: () async {
        final provider = await add('one.example');
        await vaults.close(await open(provider, one, 'Family'));
        await open(provider, one, 'Personal');
      },
      (tester) async {
        await signOut(tester, 'one.example');
        await tap(tester, button(loc.mailSignOut));
        expect(
          find.text(loc.storageSignedOutTitle('one.example')),
          findsOneWidget,
        );
        expect(
          find.text(loc.storageSignInToSave(2, 'Personal and Family')),
          findsOneWidget,
        );
        expect(openVaults(), {'Personal'});
        expect(
          vaults.offlineCopies.value.values.single.reason,
          OfflineReason.noAccess,
        );
        for (final name in ['Personal', 'Family']) {
          expect(
            await tester.runAsync(recent(name)!.copySavedAt),
            isNotNull,
            reason: name,
          );
        }
      },
    );

    testAccounts(
      'removes the vaults and their copies, but nothing on the server',
      prepare: () async {
        final provider = await add('one.example');
        await vaults.close(await open(provider, one, 'Family'));
        await open(provider, one, 'Personal');
        await open(await add('two.example'), two, 'Team');
      },
      (tester) async {
        final files = {...one.files};
        final copies = [recent('Personal')!, recent('Family')!];
        await signOut(tester, 'one.example');
        await tap(tester, find.text(loc.storageSignOutRemove(2)));
        expect(
          find.textContaining(loc.storageSignOutCloses(1, 'Personal')),
          findsOneWidget,
        );
        await tap(tester, button(loc.storageSignOutRemoveButton(2)));
        expect(openVaults(), {'Team'});
        expect(recent('Personal'), isNull);
        expect(recent('Family'), isNull);
        expect(recent('Team'), isNotNull);
        for (final copy in copies) {
          expect(await tester.runAsync(copy.copySavedAt), isNull);
        }
        expect(one.files, files);
        expect(list, findsOneWidget);
        expect(find.text('one.example'), findsNothing);
        expect(find.text('two.example'), findsOneWidget);
      },
    );

    testAccounts(
      'leaves the main screen if no vault is open any more',
      prepare: () async {
        await open(await add('one.example'), one, 'Personal');
      },
      (tester) async {
        await signOut(tester, 'one.example');
        await tap(tester, find.text(loc.storageSignOutRemove(1)));
        await tester.tap(button(loc.storageSignOutRemoveButton(1)));
        await settle(tester);
        expect(openVaults(), isEmpty);
        // To open another one.
        expect(find.byType(SelectFileScreen), findsOneWidget);
        expect(list, findsNothing);
      },
    );

    testAccounts(
      'removes nothing if the sign-in is still there',
      prepare: () async {
        await open(await add('one.example'), one, 'Personal');
        storage.failingChange = storage.changes + 1;
      },
      (tester) async {
        await signOut(tester, 'one.example');
        await tap(tester, find.text(loc.storageSignOutRemove(1)));
        await tap(tester, button(loc.storageSignOutRemoveButton(1)));
        expect(find.text(loc.signOutFailedTitle), findsOneWidget);
        await tap(tester, find.text('OK'));
        expect(openVaults(), {'Personal'});
        expect(recent('Personal'), isNotNull);
        expect(find.text(loc.mailSignOut), findsOneWidget);
      },
    );
  });

  testAccounts(
    'signing out says if there is no copy to open the vault later',
    prepare: () async {
      final provider = await add('one.example');
      await vaults.close(await open(provider, one, 'Personal'));
      await recent('Personal')!.deleteCache();
    },
    (tester) async {
      await signOut(tester, 'one.example');
      expect(find.text(loc.storageSignOutKeepNoCopy(1)), findsOneWidget);
      expect(find.text(loc.storageSignOutKeepText(1)), findsNothing);
    },
  );

  testAccounts(
    'signing out says which vaults could not be removed, and goes on',
    prepare: () async {
      final provider = await add('one.example');
      await open(provider, one, 'Family');
      await open(provider, one, 'Personal');
    },
    (tester) async {
      await signOut(tester, 'one.example');
      await tap(tester, find.text(loc.storageSignOutRemove(2)));
      appData.failing = 1;
      await tap(tester, button(loc.storageSignOutRemoveButton(2)));
      final left = [
        for (final name in ['Family', 'Personal']) ...[
          if (recent(name) != null) ...[
            name,
          ],
        ],
      ].single;
      expect(find.text(loc.storageNotRemovedText(1, left)), findsOneWidget);
      await tap(tester, find.text('OK'));
      expect(openVaults(), isEmpty);
    },
  );

  testAccounts(
    'signing out says so if a copy is still on the device',
    prepare: () async {
      await open(await add('one.example'), one, 'Personal');
    },
    (tester) async {
      await signOut(tester, 'one.example');
      await tap(tester, find.text(loc.storageSignOutRemove(1)));
      files.keepsCopies = true;
      await tap(tester, button(loc.storageSignOutRemoveButton(1)));
      expect(
        find.text(loc.storageNotRemovedText(1, 'Personal')),
        findsOneWidget,
      );
      await tap(tester, find.text('OK'));
      expect(openVaults(), isEmpty);
    },
  );

  testAccounts(
    'signing out asks before removing if the sign-in can not be read',
    prepare: () async {
      final provider = await add('one.example');
      await vaults.close(await open(provider, one, 'Personal'));
      await vaults.close(await open(provider, one, 'Family'));
      // There is nothing here to lose.
      await recent('Family')!.deleteCache();
      storage.unreadable.addAll(storage.records.keys);
      await start();
    },
    (tester) async {
      await tap(tester, find.text(loc.storageAccountsTitle));
      await tap(tester, find.textContaining('Personal'));
      await tap(tester, find.text(loc.mailSignOut));
      await tap(tester, find.text(loc.storageSignOutRemove(2)));
      await tap(tester, button(loc.storageSignOutRemoveButton(2)));
      expect(
        find.text(loc.storageOnlyHereTitle(1, 'Personal')),
        findsOneWidget,
      );
      await tap(tester, find.text(loc.cancel));
      expect(recent('Personal'), isNotNull);
      expect(recent('Family'), isNotNull);
    },
  );

  group('signing out after the server moved', () {
    /// The new server doesn't have the vault.
    Future<void> move({required bool isOpen}) async {
      final provider = await add('one.example');
      final file = await open(provider, one, 'Personal');
      await open(provider, one, 'Family');
      if (!isOpen) {
        await vaults.close(file);
      }
      two = servers['two.example'] = MemoryDav(user: 'jane')
        ..put('/dav/Family.kdbx', one.files['/dav/Family.kdbx']!);
      await clouds.changeAddress(provider as CloudStorageOnServer, (
        prompt,
      ) async {
        prompt.result(
          UrlUsernamePasswordResult(
            'https://two.example/dav/',
            'ignored',
            two.password,
          ),
        );
      });
      await vaults.followMovedVaults(provider);
    }

    Future<void> ask(WidgetTester tester) async {
      await signOut(tester, 'two.example');
      await tap(tester, find.text(loc.storageSignOutRemove(2)));
      await tap(tester, button(loc.storageSignOutRemoveButton(2)));
      expect(
        find.text(loc.storageOnlyHereText(1, 'Personal', 'two.example')),
        findsOneWidget,
      );
      expect(clouds.providerById('WebDavProvider')!.isAuthenticated, isTrue);
    }

    for (final isOpen in [false, true]) {
      final state = isOpen ? 'open' : 'closed';
      testAccounts(
        'keeps a vault ($state) which is not there, unless somebody says so',
        prepare: () => move(isOpen: isOpen),
        (tester) async {
          final copy = recent('Personal')!;
          final before = openVaults();
          await ask(tester);
          await tap(tester, find.text(loc.cancel));
          expect(openVaults(), before);
          expect(recent('Family'), isNotNull);
          await tap(tester, find.byType(BackButton));
          await tap(tester, find.byType(BackButton));

          await ask(tester);
          await tap(tester, button(loc.storageOnlyHereKeep(1)));
          expect(
            clouds.providerById('WebDavProvider')!.isAuthenticated,
            isFalse,
          );
          expect(openVaults(), isOpen ? {'Personal'} : isEmpty);
          expect(recent('Personal'), isNotNull);
          expect(recent('Family'), isNull);
          expect(await tester.runAsync(copy.copySavedAt), isNotNull);
        },
      );
    }

    testAccounts(
      'also asks about a vault which was found, but not saved there yet',
      prepare: () async {
        await move(isOpen: true);
        // Now an older one is there.
        final file = vaults.openedFiles.values
            .firstWhere((vault) => vault.fileSource.uuid == 'Personal')
            .kdbxFile;
        two.put('/dav/Personal.kdbx', one.files['/dav/Personal.kdbx']!);
        _addEntry(file, 'Second');
        await vaults.followMovedVaults(clouds.providerById('WebDavProvider')!);
        expect(
          (vaults.fileForKdbxFile(file).fileSource as FileSourceCloudStorage)
              .hasNewPlace,
          isTrue,
        );
      },
      (tester) async {
        await signOut(tester, 'two.example');
        await tap(tester, find.text(loc.storageSignOutRemove(2)));
        await tap(tester, button(loc.storageSignOutRemoveButton(2)));
        servers.remove('two.example');
        await tap(tester, button(loc.storageSaveAndSignOut));
        await tap(tester, find.text(loc.storageSignOutWithoutSaving));
        expect(
          find.text(loc.storageOnlyHereTitle(1, 'Personal')),
          findsOneWidget,
        );
        await tap(tester, button(loc.storageOnlyHereKeep(1)));
        expect(openVaults(), {'Personal'});
        expect(recent('Personal'), isNotNull);
        expect(recent('Family'), isNull);
      },
    );

    testAccounts(
      'removes it if somebody says so',
      prepare: () => move(isOpen: true),
      (tester) async {
        final copy = recent('Personal')!;
        await ask(tester);
        await tap(tester, find.text(loc.storageOnlyHereRemove));
        expect(openVaults(), isEmpty);
        expect(recent('Personal'), isNull);
        expect(await tester.runAsync(copy.copySavedAt), isNull);
      },
    );
  });

  group('signing out with unsaved changes', () {
    Future<void> prepare() async {
      _addEntry(
        await open(await add('one.example'), one, 'Personal'),
        'Second',
      );
    }

    /// Up to the question whether to save.
    Future<void> ask(WidgetTester tester, {required bool removes}) async {
      await signOut(tester, 'one.example');
      if (removes) {
        await tap(tester, find.text(loc.storageSignOutRemove(1)));
      }
      await tap(
        tester,
        button(removes ? loc.storageSignOutRemoveButton(1) : loc.mailSignOut),
      );
      expect(find.text(loc.storageSaveFirstTitle('Personal')), findsOneWidget);
      // Only after it didn't work.
      expect(find.text(loc.storageSignOutWithoutSaving), findsNothing);
    }

    void expectAsBefore() {
      expect(openVaults(), {'Personal'});
      expect(
        vaults.openedFiles.values.single.kdbxFile.hasChangesToSave,
        isTrue,
      );
      expect(recent('Personal'), isNotNull);
      expect(clouds.providerById('WebDavProvider')!.isAuthenticated, isTrue);
    }

    for (final removes in [false, true]) {
      testAccounts(
        'saves them first and ${removes ? 'removes' : 'keeps'} the vault',
        prepare: prepare,
        (tester) async {
          await ask(tester, removes: removes);
          await tap(tester, button(loc.storageSaveAndSignOut));
          expect(
            await tester.runAsync(() => titles(one, 'Personal')),
            ['First', 'Second'],
          );
          expect(
            clouds.providerById('WebDavProvider')!.isAuthenticated,
            isFalse,
          );
          expect(openVaults(), removes ? isEmpty : {'Personal'});
          expect(recent('Personal'), removes ? isNull : isNotNull);
        },
      );

      testAccounts(
        'without a connection, only signs out if somebody says so '
        '(${removes ? 'remove' : 'keep'})',
        prepare: prepare,
        (tester) async {
          await ask(tester, removes: removes);
          servers.remove('one.example');
          await tap(tester, button(loc.storageSaveAndSignOut));
          expect(
            find.text(loc.storageNotSavedTitle(1, 'Personal')),
            findsOneWidget,
          );
          expect(
            find.textContaining(loc.storageNotSavedOffline('one.example')),
            findsOneWidget,
          );
          expect(
            find.textContaining(
              removes
                  ? loc.storageChangesLostClosed('Personal')
                  : loc.storageChangesLostLater(1, 'Personal'),
            ),
            findsOneWidget,
          );
          expectAsBefore();
          await tap(tester, find.text(loc.cancel));
          expectAsBefore();
          await tap(tester, find.byType(BackButton));
          await tap(tester, find.byType(BackButton));

          await ask(tester, removes: removes);
          await tap(tester, button(loc.storageSaveAndSignOut));
          await tap(tester, find.text(loc.storageSignOutWithoutSaving));
          expect(openVaults(), removes ? isEmpty : {'Personal'});
          expect(recent('Personal'), removes ? isNull : isNotNull);
          if (!removes) {
            expect(
              vaults.openedFiles.values.single.kdbxFile.hasChangesToSave,
              isTrue,
            );
          }
        },
      );
    }

    testAccounts(
      'keeps a vault which got a change meanwhile',
      prepare: () async {
        await open(await add('one.example'), one, 'Personal');
      },
      (tester) async {
        final file = vaults.openedFiles.values.single.kdbxFile;
        await signOut(tester, 'one.example');
        await tap(tester, find.text(loc.storageSignOutRemove(1)));
        // Like AutoFill, after the last look at what has to be saved.
        final changes = clouds.accountsChanged.listen((_) {
          if (!file.hasChangesToSave) {
            _addEntry(file, 'Second');
          }
        });
        addTearDown(changes.cancel);
        await tap(tester, button(loc.storageSignOutRemoveButton(1)));
        expect(
          clouds.providerById('WebDavProvider')!.isAuthenticated,
          isFalse,
        );
        expect(openVaults(), {'Personal'});
        expect(file.hasChangesToSave, isTrue);
        expect(
          vaults.offlineCopies.value.values.single.reason,
          OfflineReason.noAccess,
        );
      },
    );

    testAccounts(
      'stays signed in if somebody leaves while it is saved',
      prepare: prepare,
      (tester) async {
        await ask(tester, removes: true);
        final gate = Completer<void>();
        beforeAnswer = () => gate.future;
        await tester.tap(button(loc.storageSaveAndSignOut));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text(loc.cancel));
        await tester.pump();
        gate.complete();
        // It is saved before the question has disappeared.
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 1));
        }
        expect(
          find.text(loc.storageSaveFirstTitle('Personal')),
          findsOneWidget,
        );
        await settle(tester);
        expect(page, findsOneWidget);
        expect(clouds.providerById('WebDavProvider')!.isAuthenticated, isTrue);
        expect(openVaults(), {'Personal'});
        expect(recent('Personal'), isNotNull);
        expect(await tester.runAsync(() => titles(one, 'Personal')), [
          'First',
          'Second',
        ]);
      },
    );

    testAccounts('can be cancelled', prepare: prepare, (tester) async {
      await ask(tester, removes: true);
      await tap(tester, find.text(loc.cancel));
      expectAsBefore();
      expect(await tester.runAsync(() => titles(one, 'Personal')), ['First']);
    });

    testAccounts(
      'offers to sign in again if the server refuses to save',
      prepare: prepare,
      (tester) async {
        await ask(tester, removes: false);
        one.password = 'changed';
        await tap(tester, button(loc.storageSaveAndSignOut));
        expect(
          find.textContaining(loc.storageNotSavedSignIn('one.example')),
          findsOneWidget,
        );
        expectAsBefore();
        await tap(tester, button(loc.storageSignInAgain).last);
        await tester.enterText(find.byType(TextFormField), 'changed');
        await tap(tester, find.text('OK'));
        expect(await tester.runAsync(() => titles(one, 'Personal')), [
          'First',
          'Second',
        ]);
        expect(
          find.text(loc.storageSignedOutTitle('one.example')),
          findsOneWidget,
        );
      },
    );
  });

  for (final size in [const Size(1000, 900), const Size(1300, 900)]) {
    testAccounts(
      'a screen of $size shows the page next to the overview',
      size: size,
      prepare: () async {
        await open(await add('one.example'), one, 'Personal');
      },
      (tester) async {
        await openAccount(tester, 'one.example');
        expect(find.text(loc.settingsAppearance), findsOneWidget);
        await tap(tester, find.byType(BackButton));
        expect(list, findsOneWidget);
        await tap(tester, find.text('one.example'));
        await tap(tester, find.text(loc.mailSignOut));
        expect(find.byType(Dialog), findsOneWidget);
      },
    );
  }

  test('the user name is not said twice', () {
    String summary(String name) => StorageInUse(
      provider: FakeWebDav()..accountName = name,
      signIn: StorageSignIn.signedIn,
      vaults: const [],
      account: const StorageAccount(
        identity: 'synthetic',
        name: 'one.example',
        user: 'jane',
        address: 'https://one.example/dav/',
      ),
    ).summary(loc);
    expect(summary('one.example'), 'jane');
    expect(summary('one.example · jane'), loc.storageAccountNoVaults);
  });

  testWidgets('a storage with one account is only there if it is used', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final harness = await UpgradeHarness.create(
        UpgradeFileSource(Uint8List.fromList(await file.save())),
      );
      await harness.bloc
          .openFile(harness.source, kdbx3FixtureCredentials())
          .last;
      return harness;
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      appData: recentVaults([
        OpenedFile(
          (b) => b
            ..uuid = 'vault'
            ..name = 'Travel'
            ..sourceType = OpenedFilesSourceType.CloudStorage
            ..sourcePath = json.encode({
              OpenedFile.SOURCE_CLOUD_STORAGE_ID: 'Third',
              OpenedFile.SOURCE_CLOUD_STORAGE_DATA: {'id': 'synthetic'},
            })
            ..lastOpenedAt = DateTime.utc(2026),
        ),
      ]),
      storages: {
        _OneAccount('First', signedIn: true),
        _OneAccount('Second'),
        _OneAccount('Third'),
        _OneAccount('Fourth'),
        FakeAuthPassCloud(),
      },
    );
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.storageAccountsTitle));
    expect(find.text('First'), findsOneWidget);
    expect(find.text(loc.storageAccountNoVaults), findsOneWidget);
    expect(find.text('Second'), findsNothing);
    expect(find.text('Third'), findsOneWidget);
    expect(find.text('For Travel'), findsOneWidget);
    expect(find.text('AuthPass Cloud'), findsNothing);

    // Only what isn't there yet.
    await tap(tester, find.text(loc.storageAddAccount));
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Fourth'), findsOneWidget);
    expect(find.text('First'), findsOneWidget, reason: 'only in the list');
    expect(find.text('AuthPass Cloud'), findsNothing);
  });

  testWidgets('without anything to add, nothing is offered', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final harness = await UpgradeHarness.create(
        UpgradeFileSource(Uint8List.fromList(await file.save())),
      );
      await harness.bloc
          .openFile(harness.source, kdbx3FixtureCredentials())
          .last;
      return harness;
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      storages: {_OneAccount('First', signedIn: true), FakeAuthPassCloud()},
    );
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.storageAccountsTitle));
    expect(find.text('First'), findsOneWidget);
    expect(find.text(loc.storageAddAccount), findsNothing);
  });
}
