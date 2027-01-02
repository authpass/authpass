import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_browser_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../util/google_drive_util.dart';
import '../util/memory_cloud_helper.dart';
import '../util/secure_storage_util.dart';
import '../util/test_util.dart';

/// AuthPass with two made-up accounts of Google Drive.
void main() {
  late FakeSecureStorage storage;
  late CloudStorageBloc clouds;
  late MemoryGoogle google;
  late GoogleAccount anna;
  late GoogleAccount team;

  /// The vaults in the list, by the id of their account.
  late Map<String, List<String>> vaults;

  List<Map<String, String?>> files(String id) => [
    for (final file in vaults[id] ?? const <String>[]) ...[
      {'id': file, 'name': '$file.kdbx'},
    ],
  ];

  /// New objects, like after a start.
  Future<void> start() async {
    clouds = CloudStorageBloc(
      GoogleEnv(),
      MemoryCloudHelper().pathUtil,
      MockAnalytics() as Analytics,
    );
    // A client belongs to the zone in which somebody signed in.
    await http.runWithClient(clouds.loadAccounts, () => google.client());
  }

  setUp(() async {
    // The sign-in waits for the browser on this computer.
    HttpOverrides.global = null;
    storage = FakeSecureStorage();
    vaults = {};
    anna = GoogleAccount('anna@example.com', identity: '1')
      ..files['family'] = 'family.kdbx';
    team = GoogleAccount('team@example.com', identity: '2')
      ..files['work'] = 'work.kdbx';
    google = MemoryGoogle({'anna': anna, 'team': team});
    await start();
  });

  CloudStorageProvider kind() => clouds.providerById(googleType)!;
  Set<String> used() => vaults.keys.toSet();
  List<CloudStorageProvider> accounts() =>
      clouds.accountsOf(kind(), used: used());
  List<String> names() => [
    for (final account in accounts()) ...[
      account.nameOnScreen,
    ],
  ];

  void testWith(String name, Future<void> Function() body) =>
      test(name, () => http.runWithClient(body, () => google.client()));

  Future<CloudStorageProvider> add(String who) async {
    final adding = await clouds.startAdding(kind(), used: used());
    google
      ..choice = who
      ..onAsked = (data) async =>
          await clouds.matchSignIn(adding.provider, data, files: []) ==
          AccountMatch.same;
    expect(await adding.provider.startAuth(google.prompt), isTrue);
    return (await adding.finish(files: files)).provider;
  }

  /// Signs in to an account which is there, and returns what AuthPass thinks of
  /// it, or null if it didn't have to ask.
  Future<AccountMatch?> signInTo(
    CloudStorageProvider provider,
    String who, {
    bool takesUnknown = false,
  }) async {
    AccountMatch? match;
    google
      ..choice = who
      ..onAsked = (data) async {
        match = await clouds.matchSignIn(
          provider,
          data,
          files: files(provider.id),
        );
        return match == AccountMatch.same || takesUnknown;
      };
    final isSignedIn = await provider.startAuth(google.prompt);
    expect(
      isSignedIn,
      match == null || match == AccountMatch.same || takesUnknown,
    );
    await clouds.loadAccounts();
    return match;
  }

  Future<List<String?>> list(CloudStorageProvider provider) async => [
    for (final file in (await provider.list()).results) ...[
      file!.name,
    ],
  ];

  /// An earlier version signed in, and nobody knows to which account.
  Future<void> startWithOld(String who) async {
    storage.records['CloudProviderCreds'] = json.encode({
      googleType: google.oldSignIn(who),
    });
    await start();
  }

  test('is Google Drive in the browser', () {
    expect(kind(), isA<GoogleDriveBrowserProvider>());
  });

  testWith('two accounts, each with its own files', () async {
    final first = await add('anna');
    expect(first.id, googleType);
    // One account needs no name in a text.
    expect(names(), ['Google Drive']);
    expect(first.inList, (title: 'Google Drive', detail: anna.email));

    final second = await add('team');
    expect(CloudStorageProvider.isFurtherAccount(second.id), isTrue);
    expect(names(), [
      'Google Drive (${anna.email})',
      'Google Drive (${team.email})',
    ]);
    expect(second.inList, (title: team.email, detail: 'Google Drive'));
    for (final page in google.pages) {
      expect(page.queryParameters['prompt'], 'select_account consent');
    }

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
    expect(one.isAuthenticated, isFalse);
    // It is still clear whose vaults these are.
    expect(names(), contains('Google Drive (${anna.email})'));
  });

  testWith('the same account exists only once', () async {
    final first = await add('anna');
    anna.email = 'anna.new@example.com';
    expect(await add('anna'), same(first));
    expect(accounts(), [first]);
    expect(first.inList.detail, anna.email);
  });

  testWith('an account which was there is found by its vault if Google '
      'changed its id', () async {
    final first = await add('anna');
    vaults = {
      first.id: ['family'],
    };
    anna.identity = 'changed';
    expect(await signInTo(first, 'anna'), AccountMatch.same);
    expect(clouds.accountById(first.id)!.identity, 'changed');

    anna.identity = 'changed again';
    expect(await add('anna'), same(first));
    expect(clouds.accountById(first.id)!.identity, 'changed again');

    // The same address can belong to somebody else later.
    anna
      ..identity = 'somebody else'
      ..files.clear();
    expect(await signInTo(first, 'anna'), AccountMatch.other);
    expect(clouds.accountById(first.id)!.identity, 'changed again');
  });

  testWith('another account changes nothing for the vaults', () async {
    final first = await add('anna');
    vaults = {
      first.id: ['family'],
    };
    // Even if both have the file, as two people can share it.
    team.files['family'] = 'family.kdbx';
    final before = {...storage.records};
    expect(await signInTo(first, 'team'), AccountMatch.other);
    expect(google.pages.last.queryParameters['login_hint'], anna.email);
    expect(storage.records, before);
    expect(await list(first), ['family.kdbx']);

    final added = await clouds.addSignedIn(
      google.asked.last.signedIn,
      instead: first,
      used: used(),
      files: files,
    );
    expect(added.isStored, isTrue);
    expect(accounts(), [first, added.provider]);
    expect(await list(added.provider), ['work.kdbx', 'family.kdbx']);
    expect(
      clouds.isThere(
        google.asked.last.signedIn.account,
        besides: first,
      ),
      isTrue,
    );
  });

  testWith('signing in does not bring back an account which was removed '
      'meanwhile', () async {
    await add('anna');
    final second = await add('team');
    final before = {...storage.records};
    // So that AuthPass has to ask.
    team.identity = 'changed';
    clouds.enteredAccount(second.id);
    google
      ..choice = 'team'
      ..onAsked = (_) async {
        await clouds.signOut(second);
        await clouds.leftAccount(second.id, used: () async => {});
        return true;
      };
    expect(await second.startAuth(google.prompt), isFalse);
    expect(second.isAuthenticated, isFalse);
    await clouds.loadAccounts();
    expect(accounts(), [kind()]);
    expect(storage.records, isNot(before));
    expect(storage.records.values, everyElement(isNot(contains(team.email))));
  });

  testWith('signing out wins while a sign-in is stored', () async {
    final first = await add('anna');
    anna.identity = 'changed';
    google
      ..choice = 'anna'
      ..onAsked = (_) async {
        // The next one is reading the record which gets the sign-in.
        storage.beforeRead = (_) async {
          storage.beforeRead = null;
          unawaited(first.logout());
        };
        return true;
      };
    expect(await first.startAuth(google.prompt), isFalse);
    await pumpEventQueue();
    expect(storage.beforeRead, isNull);
    expect(first.isAuthenticated, isFalse);
    expect(storage.records.values, everyElement(isNot(contains('refresh-'))));
  });

  testWith('a new token does not bring back an account', () async {
    for (final isSignedOut in [false, true]) {
      await add('anna');
      await start();
      google
        ..changesTokens = true
        ..beforeAnswer = (request) async {
          if (isSignedOut && request.url.path == '/token') {
            await clouds.signOut(kind());
          }
        };
      try {
        await list(kind());
      } catch (_) {
        // The client is closed by then.
        expect(isSignedOut, isTrue);
      }
      await pumpEventQueue();
      expect(
        storage.records.values,
        isSignedOut
            ? everyElement(isNot(contains('refresh-')))
            : contains(contains('refresh-changed-anna')),
      );
    }
  });

  testWith('going back to an earlier version and signing in to another account '
      'there', () async {
    await add('anna');
    vaults = {
      googleType: ['work'],
    };
    // Keeps what it doesn't know.
    await startWithOld('team');
    final added = await add('anna');
    expect(accounts(), [kind(), added]);
    expect(names(), [
      'Google Drive (${team.email})',
      'Google Drive (${anna.email})',
    ]);
    expect(await list(kind()), ['work.kdbx']);
    expect(await list(added), ['family.kdbx']);
  });

  testWith('the same address without vaults is the same account', () async {
    final first = await add('anna');
    anna.identity = 'changed';
    expect(await signInTo(first, 'anna'), AccountMatch.same);
  });

  testWith('choosing a vault of another account opens nothing', () async {
    final first = await add('anna') as GoogleDriveBrowserProvider;
    google
      ..choice = 'team'
      ..chosenFile = 'work'
      ..onAsked = (_) async => false;
    expect(await first.chooseFile(google.prompt), isNull);
    expect(await list(first), ['family.kdbx']);
  });

  group('the sign-in of an earlier version', () {
    setUp(() {
      vaults = {
        googleType: ['family'],
      };
    });

    testWith('is an account without a name', () async {
      vaults = {};
      await startWithOld('anna');
      // Although no vault needs it, nobody may replace it.
      expect(names(), ['Google Drive']);
      final second = await add('team');
      expect(second.id, isNot(googleType));
      // AuthPass asked Google whose the first one is, to compare the two.
      expect(names(), [
        'Google Drive (${anna.email})',
        'Google Drive (${team.email})',
      ]);
    });

    testWith('tells whose it is before somebody chooses another', () async {
      await startWithOld('anna');
      await clouds.startAdding(kind(), used: used());
      await pumpEventQueue();
      expect(google.pages, isEmpty);
      await clouds.loadAccounts();
      expect(clouds.accountById(googleType)!.name, anna.email);
    });

    testWith('still tells whose it was after Google refused it', () async {
      await startWithOld('anna');
      await list(kind());
      await pumpEventQueue();
      anna.isRevoked = true;
      await expectLater(
        list(kind()),
        throwsA(isA<StorageSignInRequiredException>()),
      );
      await start();
      expect(clouds.accountById(googleType)!.name, anna.email);
      expect(await signInTo(kind(), 'team'), AccountMatch.other);
    });

    testWith('is found if somebody adds the same account', () async {
      await startWithOld('anna');
      expect(await add('anna'), same(kind()));
      expect(accounts(), [kind()]);
    });

    for (final isForgotten in [false, true]) {
      group('which ${isForgotten ? 'is gone' : 'expired'}', () {
        setUp(() async {
          await startWithOld('anna');
          if (isForgotten) {
            await kind().logout();
            await clouds.loadAccounts();
          }
          google.accounts['again'] = GoogleAccount(anna.email, identity: '1')
            ..files.addAll(anna.files);
          anna.isRevoked = true;
        });

        testWith('is the same account if it has a vault', () async {
          expect(await signInTo(kind(), 'again'), AccountMatch.same);
          expect(clouds.accountById(googleType)!.name, anna.email);
          expect(await list(kind()), ['family.kdbx']);
        });

        testWith('is found by a vault if somebody adds it', () async {
          expect(await add('again'), same(kind()));
          expect(accounts(), [kind()]);
        });

        testWith('asks if only one of two vaults is there', () async {
          vaults = {
            googleType: ['family', 'private'],
          };
          // Somebody shared it.
          team.files['family'] = 'family.kdbx';
          expect(await signInTo(kind(), 'team'), AccountMatch.unknown);
          expect(await add('team'), isNot(kind()));
          expect(accounts(), hasLength(2));
          expect(clouds.accountById(googleType), isNull);
        });

        testWith('asks if it has no vault', () async {
          expect(await signInTo(kind(), 'team'), AccountMatch.unknown);
          expect(clouds.accountById(googleType), isNull);
          expect(kind().isAuthenticated, isFalse);
          expect(
            await signInTo(kind(), 'team', takesUnknown: true),
            AccountMatch.unknown,
          );
          expect(clouds.accountById(googleType)!.name, team.email);
        });

        testWith('is another one if that is already there', () async {
          await add('team');
          expect(accounts(), hasLength(2));
          // Nobody can know more about the first one.
          expect(names(), ['Google Drive', 'Google Drive (${team.email})']);
          expect(await signInTo(kind(), 'team'), AccountMatch.other);
          expect(clouds.accountById(googleType), isNull);
          // Even if somebody shared the vault.
          team.files['family'] = 'family.kdbx';
          expect(await signInTo(kind(), 'team'), AccountMatch.other);
          expect(clouds.accountById(googleType), isNull);
        });
      });
    }

    testWith('needs no question without vaults', () async {
      vaults = {};
      await startWithOld('anna');
      anna.isRevoked = true;
      expect(await signInTo(kind(), 'team'), AccountMatch.same);
    });
  });

  testWith('takes nothing if it can not compare', () async {
    await startWithOld('anna');
    vaults = {
      googleType: ['family'],
    };
    await kind().logout();
    final before = {...storage.records};
    google
      ..choice = 'team'
      ..onAsked = (data) async {
        google.isOffline = true;
        return await clouds.matchSignIn(
              kind(),
              data,
              files: files(googleType),
            ) ==
            AccountMatch.same;
      };
    await expectLater(
      kind().startAuth(google.prompt),
      throwsA(isA<http.ClientException>()),
    );
    expect(kind().isAuthenticated, isFalse);
    expect(storage.records, before);
  });
}
