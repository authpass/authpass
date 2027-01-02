import 'dart:convert';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_helper.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/storage_account_records.dart';
import 'package:authpass/cloud_storage/webdav/webdav_models.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart' show Credentials, ProtectedValue;
import 'package:logging/logging.dart';

import '../util/kdbx4_upgrade_util.dart';
import '../util/memory_cloud_helper.dart';
import '../util/secure_storage_util.dart';
import '../util/test_util.dart';

const _type = 'WebDavProvider';
const _shared = 'CloudProviderCreds';
const _list = 'CloudAccounts';
const _unfinished = 'CloudAccountsUnfinished';

/// Without storages of others, which need plugins.
class _WebDavEnv extends TestEnv {
  _WebDavEnv() : super(EnvSecrets.nullSecrets);

  @override
  bool get featureCloudStorageProprietary => false;
}

/// Like a version which only knows one account of each storage.
class _OlderBloc extends CloudStorageBloc {
  _OlderBloc()
    : super(
        _WebDavEnv(),
        MemoryCloudHelper().pathUtil,
        MockAnalytics() as Analytics,
      );

  @override
  CloudStorageProvider? providerById(String? id) =>
      id != null && CloudStorageProvider.isFurtherAccount(id)
      ? null
      : super.providerById(id);
}

String _signIn(String host) => json.encode(
  UserNamePasswordCredentials(
    baseUrl: 'https://$host/dav/',
    username: 'somebody',
    password: 'synthetic',
  ),
);

StorageAccount _account(String host) => UserNamePasswordCredentials(
  baseUrl: 'https://$host/dav/',
  username: 'somebody',
  password: 'synthetic',
).account!;

StorageAccount? _accountAt(String url, {String? user = 'somebody'}) =>
    UserNamePasswordCredentials(
      baseUrl: url,
      username: user,
      password: 'synthetic',
    ).account;

void main() {
  late FakeSecureStorage storage;
  late CloudStorageHelper helper;

  /// New objects, like after a start.
  CloudStorageHelper createHelper() => CloudStorageHelper(
    _WebDavEnv(),
    MemoryCloudHelper().pathUtil,
    MockAnalytics(),
  );

  CloudStorageBloc createBloc() => CloudStorageBloc(
    _WebDavEnv(),
    MemoryCloudHelper().pathUtil,
    MockAnalytics() as Analytics,
  );

  Future<void> add(String id, String host) => helper.accounts.add(
    id,
    account: _account(host),
    signIn: _signIn(host),
  );

  Set<String> namesWith(String id) => {
    for (final name in storage.records.keys) ...{
      if (name.contains(id.split(':').last)) ...{
        name,
      },
    },
  };

  setUp(() {
    storage = FakeSecureStorage();
    helper = createHelper();
  });

  group('records', () {
    test('a further account has its own ones', () async {
      await helper.saveCredentials(_type, _signIn('one.example'));
      final shared = storage.records[_shared];
      await add('$_type:a1', 'two.example');
      await add('$_type:b2', 'three.example');

      expect(storage.records[_shared], shared);
      expect(json.decode(storage.records[_list]!), ['$_type:a1', '$_type:b2']);
      expect(storage.records, isNot(contains(_unfinished)));
      expect(storage.records.keys, everyElement(isNot(contains(':'))));

      final started = createHelper();
      expect(await started.loadCredentials(_type), _signIn('one.example'));
      expect(
        await started.loadCredentials('$_type:a1'),
        _signIn('two.example'),
      );
      expect(
        await started.accounts.loadAccount('$_type:b2'),
        _account('three.example'),
      );
    });

    test('signing out keeps who it is', () async {
      await add('$_type:a1', 'two.example');
      await helper.deleteCredentials('$_type:a1');
      expect(await helper.loadCredentials('$_type:a1'), isNull);
      expect(await helper.accounts.loadIds(), ['$_type:a1']);
      expect(
        await helper.accounts.loadAccount('$_type:a1'),
        _account('two.example'),
      );
    });

    test('removing an account leaves nothing of it', () async {
      await add('$_type:a1', 'two.example');
      await add('$_type:b2', 'three.example');
      await helper.accounts.remove('$_type:a1');
      expect(namesWith(':a1'), isEmpty);
      expect(await helper.accounts.loadIds(), ['$_type:b2']);
      await helper.accounts.remove('$_type:b2');
      expect(storage.records, isEmpty);
    });

    // Adding needs 5 changes: the second list, the sign-in, who it is, the
    // list, and the second list again.
    for (var count = 0; count <= 5; count++) {
      test('closing after $count changes of adding loses nothing', () async {
        await helper.saveCredentials(_type, _signIn('one.example'));
        await add('$_type:a1', 'two.example');
        storage
          ..restart()
          ..closedAfter = count;
        if (count < 4) {
          await expectLater(add('$_type:b2', 'three.example'), throwsException);
        } else {
          await add('$_type:b2', 'three.example');
        }

        storage.restart();
        helper = createHelper();
        await helper.accounts.removeLeftovers();
        expect(await helper.loadCredentials(_type), _signIn('one.example'));
        expect(
          await helper.loadCredentials('$_type:a1'),
          _signIn('two.example'),
        );
        expect(storage.records, isNot(contains(_unfinished)));
        final isThere = count >= 4;
        expect(await helper.accounts.loadIds(), [
          '$_type:a1',
          if (isThere) ...[
            '$_type:b2',
          ],
        ]);
        expect(namesWith(':b2'), hasLength(isThere ? 2 : 0));
      });

      test('closing after $count changes of removing is finished', () async {
        await add('$_type:a1', 'two.example');
        await add('$_type:b2', 'three.example');
        storage
          ..restart()
          ..closedAfter = count;
        try {
          await helper.accounts.remove('$_type:b2');
        } on Exception catch (_) {
          expect(count, lessThan(2));
        }

        storage.restart();
        helper = createHelper();
        await helper.accounts.removeLeftovers();
        final isThere = count < 2;
        expect(await helper.accounts.loadIds(), [
          '$_type:a1',
          if (isThere) ...[
            '$_type:b2',
          ],
        ]);
        expect(namesWith(':a1'), hasLength(2));
        expect(namesWith(':b2'), hasLength(isThere ? 2 : 0));
        expect(storage.records, isNot(contains(_unfinished)));
      });
    }

    for (final afterwards in [false, true]) {
      final how = afterwards ? 'fails afterwards' : 'fails';
      for (var change = 1; change <= 4; change++) {
        test('if change $change of adding $how, all is as before', () async {
          await add('$_type:a1', 'two.example');
          final before = {...storage.records};
          storage
            ..restart()
            ..failsAfterwards = afterwards
            ..failingChange = change;
          await expectLater(add('$_type:b2', 'three.example'), throwsException);
          // The second list can still have it, which the next start cleans up.
          await helper.accounts.removeLeftovers();
          expect(storage.records, before);
          // It works the next time.
          await add('$_type:b2', 'three.example');
          expect(await helper.accounts.loadIds(), ['$_type:a1', '$_type:b2']);
        });
      }

      // The second list, the list, the sign-in, who it is, the second list.
      for (var change = 1; change <= 5; change++) {
        test('if change $change of removing $how, nothing is left', () async {
          await add('$_type:a1', 'two.example');
          final before = {...storage.records};
          await add('$_type:b2', 'three.example');
          storage
            ..restart()
            ..failsAfterwards = afterwards
            ..failingChange = change;
          try {
            await helper.accounts.remove('$_type:b2');
          } on Exception catch (_) {
            expect(change, lessThan(3));
          }
          await helper.accounts.removeLeftovers();
          if ((await helper.accounts.loadIds()).contains('$_type:b2')) {
            // It is still complete, and can be removed again.
            expect(namesWith(':b2'), hasLength(2));
            await helper.accounts.remove('$_type:b2');
          }
          expect(storage.records, before);
        });
      }
    }

    test('a late sign-in does not bring back an account', () async {
      await add('$_type:a1', 'two.example');
      await add('$_type:b2', 'three.example');
      await helper.saveCredentials('$_type:a1', 'renewed');
      expect(await helper.loadCredentials('$_type:a1'), 'renewed');
      await helper.accounts.remove('$_type:a1');
      final before = {...storage.records};
      await expectLater(
        helper.saveCredentials('$_type:a1', 'late'),
        throwsA(isA<RemovedAccountException>()),
      );
      expect(storage.records, before);
    });

    for (final name in [_list, _unfinished]) {
      test('removes nothing if $name can not be read', () async {
        await add('$_type:a1', 'two.example');
        storage.records[_unfinished] = json.encode(['$_type:a1', '$_type:c3']);
        storage.records['CloudSignIn-$_type-c3'] = 'left over';
        final before = {...storage.records};
        storage.unreadable.add(name);
        await expectLater(helper.accounts.removeLeftovers(), throwsException);
        await expectLater(add('$_type:b2', 'three.example'), throwsException);
        expect(storage.records, before);

        storage.unreadable.clear();
        for (final malformed in ['', '{"a": ', '{}', '[1]']) {
          storage.records[name] = malformed;
          await expectLater(
            helper.accounts.removeLeftovers(),
            throwsA(isA<UnreadableAccountsException>()),
          );
          expect(storage.records, {...before, name: malformed});
        }

        storage.records.addAll(before);
        await helper.accounts.removeLeftovers();
        expect(await helper.accounts.loadIds(), ['$_type:a1']);
        expect(namesWith(':a1'), hasLength(2));
        expect(namesWith(':c3'), isEmpty);
      });
    }

    test('a full list is noticed before the sign-in', () async {
      storage.maxLength = 2560;
      // The longest name of a storage, and a real random part.
      String id(int i) =>
          'GoogleDriveProvider:00000000-0000-4000-8000-${'$i'.padLeft(12, '0')}';
      for (var i = 0; i < StorageAccountRecords.maxAccounts; i++) {
        await helper.accounts.checkSpace();
        await add(id(i), 'server$i.example');
      }
      final before = {...storage.records};
      await expectLater(
        helper.accounts.checkSpace(),
        throwsA(isA<TooManyAccountsException>()),
      );
      await expectLater(
        add(id(99), 'another.example'),
        throwsA(isA<TooManyAccountsException>()),
      );
      expect(storage.records, before);
    });

    test('changes at the same time do not overlap', () async {
      await Future.wait([
        helper.saveCredentials(_type, _signIn('one.example')),
        add('$_type:a1', 'two.example'),
        helper.saveCredentials('DropboxProvider', 'token'),
        add('$_type:b2', 'three.example'),
        helper.accounts.remove('$_type:a1'),
      ]);
      expect(await helper.accounts.loadIds(), ['$_type:b2']);
      expect(await helper.loadCredentials(_type), _signIn('one.example'));
      expect(await helper.loadCredentials('DropboxProvider'), 'token');
      expect(namesWith(':a1'), isEmpty);
    });
  });

  group('the bloc', () {
    test('has one provider for each account', () {
      final bloc = createBloc();
      final first = bloc.providerById(_type);
      final further = bloc.providerById('$_type:a1');
      expect(further, isA<WebDavProvider>());
      expect(further!.id, '$_type:a1');
      expect(further.type, _type);
      expect(further, isNot(same(first)));
      expect(bloc.storageOfVault('$_type:a1'), same(further));
      expect(bloc.providerById('$_type:b2'), isNot(same(further)));
      expect(first!.type, _type);
    });

    test('knows nothing about other ids', () {
      final bloc = createBloc();
      for (final id in [
        null,
        '',
        ':',
        ':a1',
        '$_type:',
        '$_type:a1:b2',
        '$_type:../a1',
        'AuthPassCloudProvider:a1',
        'OtherProvider:a1',
      ]) {
        expect(bloc.providerById(id), isNull, reason: '$id');
      }
    });

    test('a sign-in of one account is not that of another one', () async {
      final bloc = createBloc();
      await helper.saveCredentials(_type, _signIn('one.example'));
      await add('$_type:a1', 'two.example');
      for (final (id, host) in [
        (_type, 'one.example'),
        ('$_type:a1', 'two.example'),
      ]) {
        final provider = bloc.providerById(id)! as WebDavProvider;
        expect(await provider.loadAccount(), _account(host));
      }
      await bloc.providerById('$_type:a1')!.logout();
      expect(bloc.providerById(_type)!.isAuthenticated, isTrue);
      expect(await createBloc().providerById(_type)!.loadSavedAuth(), isTrue);
      expect(
        await createBloc().providerById('$_type:a1')!.loadSavedAuth(),
        isFalse,
      );
    });

    test('finds the accounts, and tells about it', () async {
      final bloc = createBloc();
      final webDav = bloc.providerById(_type)!;
      final cloud = bloc.providerById('AuthPassCloudProvider')!;
      var changes = 0;
      final subscription = bloc.accountsChanged.listen((_) => changes++);
      addTearDown(subscription.cancel);

      await bloc.loadAccounts();
      await pumpEventQueue();
      expect(bloc.accountsOf(webDav, used: {}), isEmpty);
      expect(bloc.accountsOf(cloud, used: {}), [cloud]);
      expect(changes, 0);

      await add('$_type:a1', 'two.example');
      // Of a newer version.
      await add('OtherProvider:c3', 'other.example');
      await bloc.loadAccounts();
      await pumpEventQueue();
      expect(bloc.accountsOf(webDav, used: {}), [
        bloc.providerById('$_type:a1'),
      ]);
      expect(bloc.accountById('$_type:a1'), _account('two.example'));
      expect(changes, 1);

      await bloc.loadAccounts();
      await pumpEventQueue();
      expect(changes, 1);
    });

    test('remembers who the first account belongs to', () async {
      // An earlier version only stored the sign-in.
      await helper.saveCredentials(_type, _signIn('one.example'));
      await add('$_type:a1', 'two.example');
      final bloc = createBloc();
      await bloc.loadAccounts();
      final webDav = bloc.providerById(_type)!;
      expect(bloc.accountsOf(webDav, used: {}), [
        webDav,
        bloc.providerById('$_type:a1'),
      ]);

      await webDav.logout();
      final started = createBloc();
      await started.loadAccounts();
      expect(started.accountById(_type), _account('one.example'));
    });

    test('believes the sign-in of the first account', () async {
      await helper.saveCredentials(_type, _signIn('one.example'));
      await createBloc().loadAccounts();
      // With an older version, which doesn't know that it is another one.
      await helper.saveCredentials(_type, _signIn('two.example'));
      final bloc = createBloc();
      await bloc.loadAccounts();
      expect(bloc.accountById(_type), _account('two.example'));
      expect(
        await helper.accounts.loadAccount(_type),
        _account('two.example'),
      );
    });

    test('stays signed out if it was still loading the sign-in', () async {
      await helper.saveCredentials(_type, _signIn('one.example'));
      await add('$_type:a1', 'two.example');
      for (final (id, record) in [
        (_type, _shared),
        ('$_type:a1', 'CloudSignIn-$_type-a1'),
      ]) {
        final provider = createBloc().providerById(id)!;
        Future<void>? signedOut;
        storage.beforeRead = (name) async {
          if (name == record) {
            storage.beforeRead = null;
            signedOut = provider.logout();
          }
        };
        expect(await provider.loadSavedAuth(), isFalse, reason: id);
        await signedOut;
        expect(provider.isAuthenticated, isFalse, reason: id);
        expect(await provider.loadSavedAuth(), isFalse, reason: id);
      }
    });

    test('tries again to clean up, but only until that worked', () async {
      await add('$_type:a1', 'two.example');
      storage.records[_unfinished] = json.encode(['$_type:c3']);
      storage.records['CloudSignIn-$_type-c3'] = 'left over';
      storage.unreadable.add(_unfinished);
      final bloc = createBloc();
      await bloc.loadAccounts();
      expect(namesWith(':c3'), hasLength(1));

      storage.unreadable.clear();
      await bloc.loadAccounts();
      expect(namesWith(':c3'), isEmpty);

      final read = <String>[];
      storage.beforeRead = (name) async => read.add(name);
      await bloc.loadAccounts();
      expect(read, contains(_list));
      expect(read, isNot(contains(_unfinished)));
    });

    test('changes nothing in AutoFill on Android', () async {
      const channel = MethodChannel('app.authpass/popup/v1');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await AndroidPopupSession.initialize();
      });
      messenger.setMockMethodCallHandler(channel, (_) async => 'picker');
      await AndroidPopupSession.initialize();
      expect(AndroidPopupSession.isAutofill, isTrue);

      await helper.saveCredentials(_type, _signIn('one.example'));
      await add('$_type:a1', 'two.example');
      // The app is adding one right now.
      storage.records[_unfinished] = json.encode(['$_type:c3']);
      storage.records['CloudSignIn-$_type-c3'] = 'new';
      final before = {...storage.records};
      final bloc = createBloc();
      await bloc.loadAccounts();
      expect(storage.records, before);
      expect(bloc.accountById(_type), _account('one.example'));
      expect(
        bloc.accountsOf(bloc.providerById(_type)!, used: {}),
        hasLength(2),
      );
    });

    test('forgets no account because of a locked keyring', () async {
      await add('$_type:a1', 'two.example');
      final bloc = createBloc();
      await bloc.loadAccounts();
      storage.unreadable.addAll([...storage.records.keys, _unfinished]);
      await bloc.loadAccounts();
      expect(
        bloc.accountsOf(bloc.providerById(_type)!, used: {}),
        hasLength(1),
      );
      expect(bloc.accountById('$_type:a1'), _account('two.example'));
    });

    test('cleans up at the start, and keeps secrets out of the log', () async {
      final log = StringBuffer();
      final level = Logger.root.level;
      Logger.root.level = Level.ALL;
      final subscription = Logger.root.onRecord.listen(
        (record) => log.writeln('${record.message} ${record.error}'),
      );
      addTearDown(() async {
        Logger.root.level = level;
        await subscription.cancel();
      });
      await helper.saveCredentials(_type, '{"baseUrl": "https://one.example');
      await add('$_type:a1', 'two.example');
      storage.records['CloudAccount-$_type-a1'] = '{"name": "two.example';
      storage.records[_unfinished] = json.encode(['$_type:c3']);
      storage.records['CloudSignIn-$_type-c3'] = 'left over';
      final bloc = createBloc();
      await bloc.loadAccounts();
      expect(namesWith(':c3'), isEmpty);
      // Its sign-in says whose it is.
      expect(bloc.accountsOf(bloc.providerById(_type)!, used: {}), [
        bloc.providerById('$_type:a1'),
      ]);
      expect(
        bloc.accountById('$_type:a1')?.address,
        'https://two.example/dav/',
      );
      expect(
        json.decode(storage.records['CloudAccount-$_type-a1']!),
        containsPair('address', 'https://two.example/dav/'),
      );
      expect(log.toString(), isNot(contains('example')));
    });
  });

  test('going back to an older version only costs the vault its Quick '
      'Unlock', () async {
    OpenedFile vault(String name, String storageId) => OpenedFile(
      (b) => b
        ..uuid = name
        ..name = name
        ..sourceType = OpenedFilesSourceType.CloudStorage
        ..sourcePath = json.encode({
          OpenedFile.SOURCE_CLOUD_STORAGE_ID: storageId,
          OpenedFile.SOURCE_CLOUD_STORAGE_DATA: {'id': '/dav/$name.kdbx'},
        }),
    );
    final appData = FakeAppDataBloc()
      ..appData = AppData(
        (b) => b.previousFiles.addAll([
          vault('Family', _type),
          vault('Work', '$_type:a1'),
          vault('Home', _type),
        ]),
      );
    Future<QuickUnlockStorage> quickUnlock(CloudStorageBloc bloc) async =>
        QuickUnlockStorage(
          storageFile: await BiometricStorage().getStorage('QuickUnlock'),
          cloudStorageBloc: bloc,
          env: _WebDavEnv(),
          analytics: MockAnalytics() as Analytics,
        );
    Future<List<String>> unlocked(CloudStorageBloc bloc) async => [
      ...(await (await quickUnlock(bloc)).loadQuickUnlockFile(
        appData,
      )).keys.map((source) => source.uuid),
    ];
    Future<void> enable(CloudStorageBloc bloc, List<String> names) async =>
        await (await quickUnlock(bloc)).updateQuickUnlockFile({
          for (final file in appData.appData.previousFiles) ...{
            if (names.contains(file.uuid)) ...{
              file.toFileSource(bloc): Credentials(
                ProtectedValue.fromString('synthetic'),
              ),
            },
          },
        });

    await enable(createBloc(), ['Family', 'Work']);
    expect(await unlocked(createBloc()), ['Family', 'Work']);

    final older = _OlderBloc();
    expect(await unlocked(older), ['Family']);
    await enable(older, ['Family', 'Home']);

    final updated = createBloc();
    expect(await unlocked(updated), ['Family', 'Home']);
    final work = appData.appData.recentFileByUuid('Work')!;
    final source = work.toFileSource(updated) as FileSourceCloudStorage;
    expect(source.isStorageUnknown, isFalse);
    expect(source.provider.id, '$_type:a1');
  });

  group('statistics', () {
    test('count a further account as its storage', () {
      final provider = createBloc().providerById('$_type:a1')!;
      expect(
        StorageBackend.of(
          FileSourceCloudStorage(
            provider: provider,
            fileInfo: const {'id': '/dav/a.kdbx'},
            uuid: 'vault',
          ),
        ),
        StorageBackend.webDav,
      );
      expect(
        CloudStorageSelector.route<CloudStorageSelectorResult>(
          provider,
        ).settings.name,
        '/cloudStorage/selector/$_type',
      );
    });
  });

  group('the same WebDAV account', () {
    test('has the same address and user name', () {
      final account = _accountAt('https://cloud.example/dav/');
      for (final url in [
        'https://cloud.example/dav',
        'https://cloud.example/dav//',
        'https://Cloud.Example/dav/',
        'HTTPS://cloud.example:443/dav/',
        'https://cloud.example/other/../dav/',
      ]) {
        expect(_accountAt(url)?.identity, account!.identity, reason: url);
      }
      expect(account!.name, 'cloud.example');
    });

    test('is not another one', () {
      final account = _accountAt('https://cloud.example/dav/')!;
      for (final other in [
        _accountAt('https://cloud.example/Dav/'),
        _accountAt('https://cloud.example:8443/dav/'),
        _accountAt('http://cloud.example/dav/'),
        _accountAt('https://cloud.example/dav/', user: 'Somebody'),
        _accountAt('https://cloud.example/dav/', user: null),
      ]) {
        expect(other!.identity, isNot(account.identity));
      }
    });

    test('has no password in its address', () {
      final account = _accountAt('https://user:secret@cloud.example/dav/')!;
      expect(account.toStored(), isNot(contains('secret')));
      expect(account.toString(), isNot(contains('example')));
    });

    test('needs a host', () {
      expect(_accountAt('https:///dav/'), isNull);
      expect(_accountAt('https://[broken/'), isNull);
    });
  });
}
