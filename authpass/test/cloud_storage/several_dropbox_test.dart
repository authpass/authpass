import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:oauth2/oauth2.dart' as oauth2;

import '../util/dropbox_util.dart';
import '../util/memory_cloud_helper.dart';
import '../util/secure_storage_util.dart';
import '../util/test_util.dart';

/// AuthPass with two made-up accounts of Dropbox. What all storages have in
/// common is in `several_google_test.dart`.
void main() {
  late FakeSecureStorage storage;
  late CloudStorageBloc clouds;
  late MemoryDropbox dropbox;
  late DropboxAccount anna;
  late DropboxAccount team;
  late StringBuffer logs;

  /// The vaults in the list, by the id of their account.
  late Map<String, List<String>> vaults;

  List<Map<String, String?>> files(String id) => [
    for (final file in vaults[id] ?? const <String>[]) ...[
      {'id': file, 'name': 'vault.kdbx'},
    ],
  ];

  /// New objects, like after a start.
  Future<void> start() async {
    clouds = CloudStorageBloc(
      DropboxEnv(),
      MemoryCloudHelper().pathUtil,
      MockAnalytics() as Analytics,
    );
    // A client belongs to the zone in which somebody signed in.
    await http.runWithClient(clouds.loadAccounts, () => dropbox.client());
  }

  setUp(() async {
    storage = FakeSecureStorage();
    vaults = {};
    anna = DropboxAccount('anna@example.com', identity: 'dbid:1')
      ..files['id:family'] = 'family.kdbx';
    team = DropboxAccount('team@example.com', identity: 'dbid:2')
      ..files['id:work'] = 'work.kdbx';
    dropbox = MemoryDropbox({'anna': anna, 'team': team});
    logs = StringBuffer();
    final previousLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final subscription = Logger.root.onRecord.listen(
      (record) => logs.writeln(
        const DefaultLogRecordFormatter().format(record),
      ),
    );
    addTearDown(() async {
      await subscription.cancel();
      Logger.root.level = previousLevel;
    });
    await start();
  });

  CloudStorageProvider kind() => clouds.providerById(dropboxType)!;
  Set<String> used() => vaults.keys.toSet();
  List<CloudStorageProvider> accounts() =>
      clouds.accountsOf(kind(), used: used());
  List<String> names() => [
    for (final account in accounts()) ...[
      account.nameOnScreen,
    ],
  ];

  void testWith(String name, Future<void> Function() body) =>
      test(name, () => http.runWithClient(body, () => dropbox.client()));

  Future<CloudStorageProvider> add(String who) async {
    final adding = await clouds.startAdding(kind(), used: used());
    dropbox
      ..choice = who
      ..onAsked = (data) async =>
          await clouds.matchSignIn(adding.provider, data, files: []) ==
          AccountMatch.same;
    expect(await adding.provider.startAuth(dropbox.prompt), isTrue);
    return (await adding.finish(files: files)).provider;
  }

  /// Signs in to an account which is there, and returns what AuthPass thinks of
  /// it, or null if it didn't have to ask.
  Future<AccountMatch?> signInTo(
    CloudStorageProvider provider,
    String who,
  ) async {
    AccountMatch? match;
    dropbox
      ..choice = who
      ..onAsked = (data) async {
        match = await clouds.matchSignIn(
          provider,
          data,
          files: files(provider.id),
        );
        return match == AccountMatch.same;
      };
    final isSignedIn = await provider.startAuth(dropbox.prompt);
    expect(isSignedIn, match == null || match == AccountMatch.same);
    await clouds.loadAccounts();
    return match;
  }

  Future<List<String?>> list(CloudStorageProvider provider) async => [
    for (final file in (await provider.list()).results) ...[
      file!.name,
    ],
  ];

  bool asksForAccount(Uri page) =>
      page.queryParameters['force_reauthentication'] == 'true';

  /// An earlier version signed in, and nobody knows to which account.
  Future<void> startWithOld(String who) async {
    storage.records['CloudProviderCreds'] = json.encode({
      dropboxType: dropbox.oldSignIn(who),
    });
    await start();
  }

  testWith('two accounts, each with its own files', () async {
    final first = await add('anna');
    expect(first, isA<DropboxProvider>());
    expect(first.id, dropboxType);
    expect(names(), ['Dropbox']);
    expect(first.inList, (title: 'Dropbox', detail: anna.email));

    final second = await add('team');
    expect(second, isNot(same(first)));
    expect(CloudStorageProvider.isFurtherAccount(second.id), isTrue);
    expect(second.type, dropboxType);
    expect(names(), [
      'Dropbox (${anna.email})',
      'Dropbox (${team.email})',
    ]);
    expect(second.inList, (title: team.email, detail: 'Dropbox'));

    for (final isRestarted in [false, true]) {
      if (isRestarted) {
        await start();
      }
      final [one, two] = accounts();
      expect(await list(one), ['family.kdbx']);
      expect(await list(two), ['work.kdbx']);
    }

    final [one, two] = accounts();
    await clouds.signOut(one);
    expect(await list(two), ['work.kdbx']);
    expect(names(), contains('Dropbox (${anna.email})'));
  });

  testWith('only asks for the account if it can be another one', () async {
    dropbox.browser = 'anna';
    final first = await add('anna');
    // It would sign the browser out of Dropbox.
    expect(asksForAccount(dropbox.pages.last), isFalse);
    await add('team');
    expect(asksForAccount(dropbox.pages.last), isTrue);
    await signInTo(first, 'anna');
    expect(asksForAccount(dropbox.pages.last), isTrue);
  });

  testWith('asks for the account after it was another one', () async {
    final first = await add('anna');
    dropbox.browser = 'team';
    expect(await signInTo(first, 'anna'), AccountMatch.other);
    expect(asksForAccount(dropbox.pages.last), isFalse);

    expect(await signInTo(first, 'anna'), isNull);
    expect(asksForAccount(dropbox.pages.last), isTrue);

    await signInTo(first, 'anna');
    expect(asksForAccount(dropbox.pages.last), isFalse);
  });

  test('signing in again does not wait for an answer about before', () {
    fakeAsync((async) {
      final helper = MemoryCloudHelper()
        ..credentials = dropbox.oldSignIn('anna');
      final provider = DropboxProvider(env: DropboxEnv(), helper: helper);
      dropbox
        ..choice = 'anna'
        ..onAsked = ((data) async => data.known == null)
        ..beforeAnswer = (request) =>
            request.body.contains('grant_type=refresh_token')
            ? Completer<void>().future
            : Future.value();
      bool? isSignedIn;
      unawaited(
        http
            .runWithClient(
              () => provider.startAuth(dropbox.prompt),
              () => dropbox.client(),
            )
            .then((value) => isSignedIn = value),
      );
      async.elapse(const Duration(seconds: 4));
      expect(dropbox.pages, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(dropbox.pages, hasLength(1));
      expect(isSignedIn, isTrue);
    });
  });

  test('a late answer about before does not count', () {
    fakeAsync((async) {
      final before = dropbox.oldSignIn('anna');
      final helper = MemoryCloudHelper()..credentials = before;
      final provider = DropboxProvider(env: DropboxEnv(), helper: helper);
      final answer = Completer<void>();
      dropbox
        ..choice = 'team'
        // Somebody is not sure, and cancels.
        ..onAsked = ((_) async => false)
        ..beforeAnswer = (request) =>
            request.body.contains('grant_type=refresh_token')
            ? answer.future
            : Future.value();
      bool? isSignedIn;
      unawaited(
        http
            .runWithClient(
              () => provider.startAuth(dropbox.prompt),
              () => dropbox.client(),
            )
            .then((value) => isSignedIn = value),
      );
      async.elapse(const Duration(seconds: 6));
      expect(isSignedIn, isFalse);
      answer.complete();
      async.elapse(const Duration(seconds: 1));
      expect(
        dropbox.requests.where(
          (request) =>
              request.url.path.endsWith('get_current_account') &&
              request.headers['authorization'] == 'Bearer access-anna',
        ),
        hasLength(1),
      );
      expect(helper.credentials, isNot(contains('dbid:')));
      expect(helper.credentials, contains('refresh-anna'));
    });
  });

  testWith('the same account exists only once', () async {
    final first = await add('anna');
    anna.email = 'anna.new@example.com';
    expect(await add('anna'), same(first));
    expect(accounts(), [first]);
    expect(first.inList.detail, anna.email);
  });

  testWith('another account changes nothing for the vaults', () async {
    final first = await add('anna');
    vaults = {
      first.id: ['id:family'],
    };
    dropbox.browser = 'team';
    // Even if both have the file, as two people can share it.
    team.files['id:family'] = 'family.kdbx';
    final before = {...storage.records};
    expect(await signInTo(first, 'team'), AccountMatch.other);
    expect(storage.records, before);
    expect(await list(first), ['family.kdbx']);

    final added = await clouds.addSignedIn(
      dropbox.asked.last.signedIn,
      instead: first,
      used: used(),
      files: files,
    );
    expect(added.isStored, isTrue);
    expect(accounts(), [first, added.provider]);
    await start();
    expect(await list(accounts().last), contains('work.kdbx'));
  });

  testWith('signing out wins over a sign-in which is not done yet', () async {
    final first = await add('anna');
    anna.identity = 'changed';
    dropbox
      ..choice = 'anna'
      ..onAsked = (_) async {
        await clouds.signOut(first);
        return true;
      };
    expect(await first.startAuth(dropbox.prompt), isFalse);
    expect(first.isAuthenticated, isFalse);
    expect(storage.records.values, everyElement(isNot(contains('refresh-'))));
  });

  testWith('nothing is stored if Dropbox does not say whose it is', () async {
    final before = {...storage.records};
    Future<Object?> errorOf() async {
      final adding = await clouds.startAdding(kind(), used: used());
      dropbox.choice = 'anna';
      try {
        await adding.provider.startAuth(dropbox.prompt);
      } catch (e) {
        expect(adding.provider.isAuthenticated, isFalse);
        return e;
      }
      return null;
    }

    anna.isSilent = true;
    expect(await errorOf(), isA<LoadFileException>());

    anna
      ..isSilent = false
      ..isGarbled = true;
    final garbled = await errorOf();
    expect(garbled, isA<LoadFileException>());
    expect('$garbled', isNot(contains('secret')));

    // Somebody removes the access right after giving it.
    anna.isGarbled = false;
    dropbox.beforeAnswer = (request) async {
      anna.isRevoked = request.url.path.endsWith('get_current_account');
    };
    final error = await errorOf();
    expect(error, isA<LoadFileException>());
    expect('$error', isNot(contains('secret')));
    expect(storage.records, before);
  });

  testWith('never logs who an account belongs to', () async {
    final first = await add('anna');
    await add('team');
    dropbox.browser = 'team';
    await signInTo(first, 'team');
    await start();
    for (final private in ['example.com', 'dbid:', 'refresh-', 'access-']) {
      expect('$logs', isNot(contains(private)));
    }
  });

  group('the sign-in of an earlier version', () {
    setUp(() {
      vaults = {
        dropboxType: ['id:family'],
      };
    });

    testWith('learns whose it is, and keeps working there', () async {
      await startWithOld('anna');
      expect(names(), ['Dropbox']);
      expect(clouds.accountById(dropboxType), isNull);
      expect(await list(kind()), ['family.kdbx']);
      await pumpEventQueue();
      await clouds.loadAccounts();
      expect(clouds.accountById(dropboxType)!.name, anna.email);

      final stored =
          (json.decode(storage.records['CloudProviderCreds']!)
                  as Map)[dropboxType]
              as String;
      // Somebody can go back to that version.
      final credentials = oauth2.Credentials.fromJson(stored);
      expect(credentials.refreshToken, 'refresh-anna');
      expect(credentials.canRefresh, isTrue);

      anna.isRevoked = true;
      await start();
      dropbox.browser = 'team';
      expect(await signInTo(kind(), 'team'), AccountMatch.other);
    });

    testWith('still works if Dropbox does not say whose it is', () async {
      anna.isSilent = true;
      await startWithOld('anna');
      expect(await list(kind()), ['family.kdbx']);
      await pumpEventQueue();
      expect(kind().isAuthenticated, isTrue);
      expect(await list(kind()), ['family.kdbx']);
      // Once is enough.
      expect(
        dropbox.requests.where(
          (request) => request.url.path.endsWith('get_current_account'),
        ),
        hasLength(1),
      );
    });

    testWith('which expired is recognized by its vaults', () async {
      await startWithOld('anna');
      dropbox.accounts['again'] = DropboxAccount(anna.email, identity: 'dbid:1')
        ..files.addAll(anna.files);
      anna.isRevoked = true;
      expect(await signInTo(kind(), 'team'), AccountMatch.unknown);
      expect(await signInTo(kind(), 'again'), AccountMatch.same);
      expect(await list(kind()), ['family.kdbx']);
    });
  });
}
