import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_account_records.dart';
import 'package:authpass/cloud_storage/webdav/webdav_models.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../util/fast_argon2.dart';
import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';
import '../util/memory_cloud_helper.dart';
import '../util/secure_storage_util.dart';
import '../util/setup_util.dart';
import '../util/test_util.dart';
import '../util/webdav_server_util.dart';

const _type = 'WebDavProvider';
const _path = '/dav/vault.kdbx';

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

final _format = KdbxFormat(FastArgon2());

Future<Uint8List> _vault(String title) async {
  final file = _format.create(kdbx3FixtureCredentials(), 'Vault');
  _addEntry(file, title);
  return await file.save();
}

void _addEntry(KdbxFile file, String title) => file.body.rootGroup.addEntry(
  KdbxEntry.create(file, file.body.rootGroup)
    ..setString(KdbxKeyCommon.TITLE, PlainValue(title)),
);

List<String?> _titles(KdbxFile file) => [
  for (final entry in file.body.rootGroup.entries) ...[
    entry.label,
  ],
];

Future<List<String?>> _titlesOn(MemoryDav server) async => _titles(
  await _format.read(server.files[_path]!, kdbx3FixtureCredentials()),
);

/// AuthPass with two servers, which are real ones on this computer.
void main() {
  late FakeSecureStorage storage;
  late PathUtil paths;
  late CloudStorageBloc clouds;
  late KdbxBloc vaults;
  late MemoryDav one;
  late MemoryDav two;
  late String addressOne;
  late String addressTwo;

  /// New objects, like after a start.
  Future<void> start() async {
    clouds = CloudStorageBloc(
      _WebDavEnv(),
      paths,
      MockAnalytics() as Analytics,
    );
    vaults = KdbxBloc(
      env: await TestUtil.createEnv(),
      appDataBloc: FakeAppDataBloc(),
      analytics: _Analytics(),
      cloudStorageBloc: clouds,
      kdbxFormat: _format,
      quickUnlockStorage: UntouchedQuickUnlock(),
      autofillMirror: RecordingMirror(),
    );
    await clouds.loadAccounts();
  }

  CloudStorageProvider kind() => clouds.providerById(_type)!;

  Future<CloudStorageProvider> add(
    String address,
    MemoryDav server, {
    Set<String> used = const {},
  }) async {
    final adding = await clouds.startAdding(kind(), used: used);
    await signInToDav(adding.provider, address, server);
    return (await adding.finish(files: (_) => [])).provider;
  }

  Future<FileSourceCloudStorage> find(CloudStorageProvider provider) async {
    final files = (await provider.list()).results;
    return FileSourceCloudStorage(
      provider: provider,
      fileInfo: files.single!.toSimpleFileInfo(),
      uuid: 'vault of ${provider.id}',
    );
  }

  /// The same vault after a start, from the list of recent vaults.
  FileSourceCloudStorage recent(FileSourceCloudStorage source) =>
      FileSourceCloudStorage(
        provider: clouds.storageOfVault(source.provider.id),
        fileInfo: source.fileInfo,
        uuid: source.uuid,
      );

  /// The way unlocking does: whoever opens a vault gets its copy, and the
  /// current version is loaded in the background.
  Future<KdbxFile> open(FileSourceCloudStorage source) async {
    final results = StreamIterator(
      vaults.openFile(source, kdbx3FixtureCredentials()),
    );
    await results.moveNext();
    await vaults.continueLoadInBackground(
      results,
      debugName: 'test',
      fileSource: source,
    );
    // The copy is written in the background.
    await pumpEventQueue();
    return vaults.fileForFileSource(source)!.kdbxFile;
  }

  setUp(() async {
    storage = FakeSecureStorage();
    // The binding of the tests refuses every connection.
    HttpOverrides.global = null;
    paths = MemoryCloudHelper().pathUtil;
    one = MemoryDav();
    two = MemoryDav(user: 'somebody else');
    addressOne = await one.listen();
    addressTwo = await two.listen();
    await start();
  });

  for (final isCopy in [false, true]) {
    group(
      isCopy
          ? 'a copy of the same vault on both servers'
          : 'different vaults at the same path',
      () {
        late FileSourceCloudStorage sourceOne;
        late FileSourceCloudStorage sourceTwo;

        setUp(() async {
          one.put(_path, await _vault('One'));
          two.put(_path, isCopy ? one.files[_path]! : await _vault('Two'));
          sourceOne = await find(await add(addressOne, one));
          sourceTwo = await find(await add(addressTwo, two));
          one.requests.clear();
          two.requests.clear();
        });

        final titleTwo = isCopy ? 'One' : 'Two';

        test('each one is opened and saved where it is', () async {
          expect(sourceOne.fileInfo, sourceTwo.fileInfo);
          final onTwo = two.files[_path];

          final first = await open(sourceOne);
          _addEntry(first, 'New on one');
          await vaults.saveFile(first);
          expect(await _titlesOn(one), ['One', 'New on one']);
          expect(two.files[_path], same(onTwo));
          expect(two.requests, isEmpty);

          await vaults.close(first);
          one.requests.clear();
          final onOne = one.files[_path];
          final second = await open(sourceTwo);
          expect(_titles(second), [titleTwo]);
          _addEntry(second, 'New on two');
          await vaults.saveFile(second);
          expect(await _titlesOn(two), [titleTwo, 'New on two']);
          expect(one.files[_path], same(onOne));
          expect(one.requests, isEmpty);
        });

        test('only different ones can be open at once', () async {
          await open(sourceOne);
          if (!isCopy) {
            expect(_titles(await open(sourceTwo)), ['Two']);
            expect(vaults.openedFiles.length, 2);
            return;
          }
          await expectLater(
            open(sourceTwo),
            throwsA(
              isA<FileAlreadyOpenException>()
                  .having(
                    (e) => e.openFileSource.pathOnScreen,
                    'open',
                    allOf(contains('somebody: '), endsWith('/vault.kdbx')),
                  )
                  .having(
                    (e) => e.newFileSource.pathOnScreen,
                    'new',
                    allOf(contains('somebody else: '), endsWith('/vault.kdbx')),
                  )
                  .having(
                    (e) => '$e',
                    'for a log',
                    isNot(contains('somebody')),
                  ),
            ),
          );
        });

        for (final signsOutOfFirst in [true, false]) {
          test('signing out of the ${signsOutOfFirst ? 'first' : 'second'} '
              'one leaves the other, and its vault can be read', () async {
            await vaults.close(await open(sourceOne));
            await vaults.close(await open(sourceTwo));
            final (source, server, title) = signsOutOfFirst
                ? (sourceOne, one, 'One')
                : (sourceTwo, two, titleTwo);
            final (other, otherServer, otherTitle) = signsOutOfFirst
                ? (sourceTwo, two, titleTwo)
                : (sourceOne, one, 'One');
            final otherId = other.provider.id;
            final address = signsOutOfFirst ? addressOne : addressTwo;

            await source.provider.logout();
            // Also after a start.
            await start();
            server.requests.clear();
            otherServer.requests.clear();
            expect(await recent(source).provider.loadSavedAuth(), isFalse);

            final copy = await open(recent(source));
            expect(_titles(copy), [title]);
            expect(
              vaults.offlineCopies.value.values.single.reason,
              OfflineReason.noAccess,
            );
            _addEntry(copy, 'Not saved');
            await expectLater(
              vaults.saveFile(copy),
              throwsA(isA<StorageAccessRequiredException>()),
            );
            expect(server.requests, isEmpty);
            expect(otherServer.requests, isEmpty);

            // Signing in again knows which account the vault needs.
            final data = await signInToDav(
              recent(source).provider,
              address,
              server,
            );
            expect(data.account?.address, address);
            expect(data.account?.user, server.user);
            await vaults.saveFile(copy);
            expect(await _titlesOn(server), [title, 'Not saved']);
            expect(otherServer.requests, isEmpty);
            await vaults.close(copy);

            expect(clouds.providerById(otherId)!.id, otherId);
            expect(_titles(await open(recent(other))), [otherTitle]);
            expect(vaults.offlineCopies.value, isEmpty);
          });
        }

        test('a changed password only matters for its own server', () async {
          await vaults.close(await open(sourceOne));
          await vaults.close(await open(sourceTwo));
          one.password = 'changed';
          await start();
          final copy = await open(recent(sourceOne));
          expect(_titles(copy), ['One']);
          expect(vaults.offlineCopies.value, hasLength(1));
          await vaults.close(copy);
          await open(recent(sourceTwo));
          expect(vaults.offlineCopies.value, isEmpty);
        });
      },
    );
  }

  test('the names tell the accounts of a server apart', () async {
    final first = await add(addressOne, one);
    final host = Uri.parse(addressOne).host;
    expect(first.nameOnScreen, host);
    expect(first.displayName, 'WebDAV');
    final second = await add(addressTwo, two);
    expect(first.nameOnScreen, '$host · somebody');
    expect(second.nameOnScreen, '$host · somebody else');
    expect(second.displayName, 'WebDAV');
  });

  test('the port or the path tells servers with the same user apart', () {
    StorageAccount account(String address) => UserNamePasswordCredentials(
      baseUrl: address,
      username: 'somebody',
      password: 'synthetic',
    ).account!;
    List<String> names(List<String> addresses) {
      final accounts = addresses.map(account).toList();
      return [
        for (final account in accounts) ...[
          account.nameAmong(
            accounts.where((other) => other.identity != account.identity),
          ),
        ],
      ];
    }

    expect(
      names([
        'https://dav.example/',
        'https://dav.example:8443/',
        'https://dav.example/team/',
        'https://other.example/team/',
      ]),
      [
        'dav.example',
        'dav.example:8443',
        'dav.example/team',
        'other.example',
      ],
    );
  });

  test('a recent vault which makes no sense does not hide the others', () {
    OpenedFile vault(String path) => OpenedFile(
      (b) => b
        ..uuid = path
        ..name = 'Vault'
        ..sourceType = OpenedFilesSourceType.CloudStorage
        ..sourcePath = path
        ..lastOpenedAt = DateTime.utc(2026),
    );
    expect(
      recentVaults([
        vault('not json'),
        vault(json.encode({OpenedFile.SOURCE_CLOUD_STORAGE_ID: _type})),
      ]).cloudStorageIds,
      {_type},
    );
  });

  test('adding an account again only updates its sign-in', () async {
    final first = await add(addressOne, one);
    final second = await add(addressTwo, two);
    expect(first.id, _type);
    expect(second.id, startsWith('$_type:'));

    one.password = 'new';
    two.password = 'newer';
    // The same address, only written in another way.
    expect(await add(addressOne.replaceFirst('/dav/', '/./dav'), one), first);
    expect(await add(addressTwo, two), second);
    expect(clouds.accountsOf(kind(), used: {}), [first, second]);

    await start();
    for (final id in [first.id, second.id]) {
      await clouds.providerById(id)!.list();
    }
    expect(one.refused, 0);
    expect(two.refused, 0);
  });

  test('a vault of an unknown account keeps its id for itself', () async {
    // It must never lead to another account.
    expect((await add(addressOne, one, used: {_type})).id, isNot(_type));
  });

  for (final earlier in [0, 2]) {
    for (final closes in [false, true]) {
      test('whatever fails${closes ? ', also if AuthPass is closed' : ''}, '
          '$earlier earlier accounts are as before', () async {
        final before = [
          if (earlier > 0) ...[
            (await add(addressOne, one), one),
            (await add(addressTwo, two), two),
          ],
        ];
        final ids = [
          for (final (provider, _) in before) ...[
            provider.id,
          ],
        ];
        final records = {...storage.records};
        final three = MemoryDav();
        final addressThree = await three.listen();
        for (var step = 1; ; step++) {
          storage
            ..restart()
            ..records.clear()
            ..records.addAll(records);
          await start();
          storage.changes = 0;
          if (closes) {
            storage.closedAfter = step;
          } else {
            storage.failingChange = step;
          }
          var failed = false;
          try {
            await add(addressThree, three);
          } catch (_) {
            failed = true;
          }
          // Also a failure which was no problem.
          final isOver = storage.changes < step;
          List<String> accounts() => [
            for (final account in clouds.accountsOf(kind(), used: {})) ...[
              account.id,
            ],
          ];
          if (failed && !closes) {
            expect(accounts(), ids, reason: 'step $step');
          }
          storage.restart();
          await start();
          expect(accounts().take(earlier), ids, reason: 'step $step');
          // Whatever is there works, and there is never half an account.
          for (final id in accounts().skip(earlier)) {
            await clouds.providerById(id)!.list();
          }
          if (failed && !closes) {
            expect(accounts(), ids, reason: 'step $step');
          }
          for (final (provider, server) in before) {
            server.requests.clear();
            await clouds.providerById(provider.id)!.list();
            expect(server.requests, hasLength(1), reason: 'step $step');
          }
          if (isOver) {
            expect(step, greaterThan(1));
            break;
          }
        }
      });
    }
  }

  test('a full list is noticed before somebody signs in', () async {
    final first = await add(addressOne, one);
    storage.records['CloudAccounts'] = json.encode([
      for (var i = 0; i < StorageAccountRecords.maxAccounts; i++) ...[
        '$_type:$i',
      ],
    ]);
    await expectLater(
      clouds.startAdding(kind(), used: {}),
      throwsA(isA<TooManyAccountsException>()),
    );
    await first.list();
  });

  group('once somebody leaves the list of files', () {
    test('an account without sign-in and vaults is gone', () async {
      for (final _ in [1, 2]) {
        final first = await add(addressOne, one);
        final second = await add(addressTwo, two);
        for (final provider in [second, first]) {
          await clouds.leftAccount(provider.id, used: () async => {});
          expect(
            clouds.accountsOf(kind(), used: {}),
            contains(provider),
            reason: 'is signed in',
          );
          await provider.logout();
          await clouds.leftAccount(
            provider.id,
            used: () async => {provider.id},
          );
          expect(
            clouds.accountsOf(kind(), used: {}),
            contains(provider),
            reason: 'has a vault',
          );
          await clouds.leftAccount(provider.id, used: () async => {});
          expect(
            clouds.accountsOf(kind(), used: {}),
            isNot(contains(provider)),
          );
        }
        expect(clouds.accountsOf(kind(), used: {}), isEmpty);
        expect(storage.records.values, everyElement(isNot(contains('http'))));
      }
    });
  });

  group('a sign-in which is answered late', () {
    /// Starts to sign in again, and runs [meanwhile] before the server answers.
    Future<bool> signInLate(
      CloudStorageProvider provider,
      Future<void> Function() meanwhile,
    ) => provider
        .startAuth<UrlUsernamePasswordResult, UrlUsernamePasswordPromptData>((
          prompt,
        ) async {
          await meanwhile();
          prompt.result(
            UrlUsernamePasswordResult(addressTwo, two.user, two.password),
          );
        });

    for (final isFurther in [false, true]) {
      test('does not bring back a removed '
          '${isFurther ? 'further' : 'first'} account', () async {
        if (isFurther) {
          await add(addressOne, one);
        }
        final provider = await add(addressTwo, two);
        expect(CloudStorageProvider.isFurtherAccount(provider.id), isFurther);
        await provider.logout();
        final signedIn = await signInLate(
          provider,
          () => clouds.leftAccount(provider.id, used: () async => {}),
        );
        expect(signedIn, isFalse);
        expect(provider.isAuthenticated, isFalse);
        expect(
          clouds.accountsOf(kind(), used: {}),
          hasLength(isFurther ? 1 : 0),
        );
        await start();
        expect(
          clouds.accountsOf(kind(), used: {}),
          hasLength(isFurther ? 1 : 0),
        );
      });
    }

    test('does not count while it is being stored either', () async {
      final provider = await add(addressTwo, two);
      await provider.logout();
      Future<void>? left;
      storage.beforeRead = (_) async {
        // The server has answered, and the sign-in is about to be stored.
        if (two.requests.length == 2) {
          left ??= provider.logout();
        }
      };
      two.requests.removeRange(1, two.requests.length);
      final signedIn = await signInLate(provider, () async {});
      storage.beforeRead = null;
      expect(left, isNotNull);
      await left;
      expect(signedIn, isFalse);
      expect(provider.isAuthenticated, isFalse);
      expect(await provider.loadSavedAuth(), isFalse);
    });

    test('counts if somebody opened the list again', () async {
      final provider = await add(addressTwo, two);
      await provider.logout();
      clouds
        ..enteredAccount(provider.id)
        ..enteredAccount(provider.id);
      final signedIn = await signInLate(
        provider,
        () => clouds.leftAccount(provider.id, used: () async => {}),
      );
      expect(signedIn, isTrue);
      expect(clouds.accountsOf(kind(), used: {}), [provider]);
    });
  });

  test('signing in again never leads to another account', () async {
    final provider = await add(addressOne, one);
    final before = {...storage.records};
    await expectLater(
      signInToDav(provider, addressTwo, two),
      throwsA(
        isA<StateError>().having(
          (e) => '$e',
          'for a log',
          isNot(contains('127.0.0.1')),
        ),
      ),
    );
    expect(two.requests, isEmpty);
    expect(storage.records, before);
    await provider.list();
  });

  test('a vault from the backup of a phone gets its account back', () async {
    final first = await add(addressOne, one);
    final second = await add(addressTwo, two);
    final ids = [first.id, second.id];
    // The backup has no records of the encrypted storage.
    storage.records.clear();
    await start();
    for (final (id, address, server) in [
      (ids[0], addressOne, one),
      (ids[1], addressTwo, two),
    ]) {
      final provider = clouds.storageOfVault(id);
      expect(await provider.loadSavedAuth(), isFalse);
      final data = await signInToDav(provider, address, server);
      expect(data.account, isNull);
    }
    await start();
    expect(
      [
        for (final provider in clouds.accountsOf(kind(), used: {})) ...[
          provider.id,
        ],
      ],
      ids,
    );
    await clouds.providerById(ids[1])!.list();
  });

  test('AutoFill on Android adds no account to the list', () async {
    await add(addressOne, one);
    final second = await add(addressTwo, two);
    const channel = MethodChannel('app.authpass/popup/v1');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await AndroidPopupSession.initialize();
    });
    messenger.setMockMethodCallHandler(channel, (_) async => 'picker');
    await AndroidPopupSession.initialize();
    await start();
    expect(clouds.canAdd(kind(), used: {}), isFalse);

    // Signing in again is fine.
    final provider = clouds.providerById(second.id)!;
    await signInToDav(provider, addressTwo, two);

    // But the app removed it in the meantime.
    storage.records['CloudAccounts'] = '[]';
    await expectLater(
      signInToDav(provider, addressTwo, two),
      throwsA(isA<RemovedAccountException>()),
    );
    expect(storage.records['CloudAccounts'], '[]');
  });

  test('an unreachable server only has its name on the screen', () async {
    final provider = await add(addressOne, one);
    expect(provider.nameOnScreen, isNot('WebDAV'));
    await expectLater(
      provider.reach(() async => throw const SocketException('synthetic')),
      throwsA(
        isA<StorageUnreachableException>()
            .having(
              (e) => e.storageName,
              'storageName',
              'WebDAV',
            )
            .having((e) => '$e', 'for a log', isNot(contains('127.0.0.1')))
            .having((e) => e.nameOnScreen, 'on screen', provider.nameOnScreen),
      ),
    );
  });
}
