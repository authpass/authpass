import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/bloc/cloud_code.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';

import '../util/test_util.dart';

const _alex = 'alex@example.com';
const _sam = 'sam@example.com';

class _Env extends TestEnv {
  _Env() : super(EnvSecretsFake(null));

  @override
  Future<AppInfo> getAppInfo() async => AppInfo(
    (b) => b
      ..appName = 'AuthPass'
      ..version = '1.0.0'
      ..buildNumber = 1
      ..packageName = 'test',
  );
}

/// AuthPass Cloud, whose keys are the addresses.
class _Server {
  /// From the secret to who asked.
  final waiting = <String, ({String email, String linkId, String code})>{};
  final requests = <http.Request>[];

  /// Whether it is from before there were codes.
  bool isOld = false;
  int triesLeft = 5;
  bool hasRunOut = false;
  int _count = 0;

  /// The next answer to a code waits for this.
  Future<void>? delay;

  /// The keys which don't work any more, and whether the device was lost.
  final ended = <String, bool>{};
  bool isOffline = false;

  /// It can't say why a key doesn't work any more.
  bool isInTrouble = false;

  /// What the account has instead of the one of its key.
  String? address;
  Map<String, Object?>? change;
  Map<String, Object?>? deletion;

  /// Whether the account was deleted, and can still come back.
  bool isDeleted = false;

  /// Nothing is left of it.
  bool isErased = false;

  bool userFails = false;

  /// Nobody could be warned about deleting it.
  bool deletionIsFull = false;

  /// The next answers about the account wait for this.
  Future<void>? userDelay;

  http.Response _user(String? key) => _json({
    'emails': [
      {'address': address ?? key, 'confirmedAt': '2026-01-01T00:00:00.000Z'},
    ],
    'emailChange': ?change,
    'deletion': ?deletion,
  });

  static http.Response _json(Object data, [int status = 200]) => http.Response(
    json.encode(data),
    status,
    headers: {'content-type': 'application/json'},
  );

  static http.Response _refused(String reason, [int triesLeft = 0]) =>
      _json({'reason': reason, 'triesLeft': triesLeft}, 403);

  Iterable<http.Request> to(String path) =>
      requests.where((request) => request.url.path == path);

  Future<http.Response> answer(http.Request request) async {
    requests.add(request);
    final key = request.headers['authorization']?.split(' ').last;
    final path = request.url.path;
    if (isOffline) {
      throw http.ClientException('offline');
    }
    if (isOld &&
        (path.startsWith('/user/signin') || path == '/user/device/ended')) {
      return http.Response('Route not found', 404);
    }
    if (path == '/user/device/ended') {
      if (isInTrouble) {
        return http.Response('', 500);
      }
      return switch (ended[key]) {
        final isLost? => _json({'isLost': isLost}),
        null => http.Response('', 401),
      };
    }
    if (ended.containsKey(key)) {
      return http.Response('', 401);
    }
    switch (path) {
      case '/email/status':
        return _json({'status': key == 'link' ? 'created' : 'confirmed'});
      case '/user/register':
        return _json({
          'userUuid': '00000000-0000-4000-8000-000000000001',
          'authToken': 'link',
          'status': 'created',
        });
      case '/user/signin':
        final body = json.decode(request.body) as Map<String, dynamic>;
        final email = body['email'] as String;
        var secret = body['secret'] as String?;
        if (waiting[secret]?.email != email) {
          waiting.remove(secret);
          _count++;
          secret = 'secret-$_count';
          waiting[secret] = (
            email: email,
            linkId: 'link-id-$_count',
            code: '48291$_count',
          );
        }
        return _json({
          'secret': secret,
          'linkId': waiting[secret]!.linkId,
          'codeLength': 6,
          'expiresInSeconds': 600,
        });
      case '/user/signin/code':
        await delay;
        final body = json.decode(request.body) as Map<String, dynamic>;
        final signIn = waiting[body['secret']];
        if (signIn == null) {
          return _refused('ended');
        } else if (hasRunOut) {
          return _refused('expired');
        } else if (signIn.code != body['code']) {
          return --triesLeft > 0
              ? _refused('wrongCode', triesLeft)
              : _refused('ended');
        }
        waiting.remove(body['secret']);
        return _json({
          'authToken': signIn.email,
          'isNewAccount': false,
          if (isDeleted && body['asksAboutDeleted'] == true) ...{
            'deletedAccount': {
              'deletedAt': '2026-05-04T14:00:00.000Z',
              'erasedAt': '2026-05-11T15:00:00.000Z',
              'vaultCount': 2,
              'mailboxCount': 1,
            },
          },
        });
      case '/user/account/restore' || '/user/account/erase' when isErased:
        return http.Response('', 401);
      case '/user/account/restore':
        isDeleted = false;
      case '/user/account/erase':
        isErased = true;
      case '/user/account/delete':
        final body = json.decode(request.body) as Map<String, dynamic>;
        switch (body['code']) {
          case null when deletionIsFull:
            return _json({'nextAt': '2026-05-04T18:00:00.000Z'}, 429);
          case null:
            deletion = {
              'requestedAt': '2026-05-04T15:00:00.000Z',
              'closesAt': '2026-05-07T15:00:00.000Z',
              'system': 'macos',
              'isCurrentDevice': true,
            };
            return _json({
              'isClosed': false,
              'closesAt': '2026-05-07T15:00:00.000Z',
              'erasedAt': '2026-05-14T15:00:00.000Z',
            });
          case '482911':
            isDeleted = true;
            ended[key!] = false;
            return _json({
              'isClosed': true,
              'closesAt': '2026-05-04T15:00:00.000Z',
              'erasedAt': '2026-05-11T15:00:00.000Z',
            });
          case _:
            return _refused('wrongCode', 3);
        }
      case '/user/account/delete/cancel':
        deletion = null;
      case '/user' when userFails:
        return http.Response('', 500);
      case '/user':
        final body = _user(key);
        await userDelay;
        return body;
      case '/user/code' || '/user/email/change':
        final body = json.decode(request.body) as Map<String, dynamic>;
        return switch (body['email']) {
          'full@example.com' => _json({
            'nextAt': '2026-05-04T18:00:00.000Z',
          }, 429),
          'inside@mail.example' => _json({'reason': 'ownAddress'}, 403),
          'alex' => http.Response('', 400),
          _ => _json({
            'secret': 'secret-$path',
            'codeLength': 6,
            'expiresInSeconds': 600,
          }),
        };
      case '/user/email/change/confirm':
        final body = json.decode(request.body) as Map<String, dynamic>;
        if (body['code'] != '482911') {
          return _json({
            'reason': 'wrongCode',
            'isCurrentAddress': false,
            'triesLeft': 3,
          }, 403);
        }
        if (body['currentCode'] == null) {
          change = {
            'address': _sam,
            'requestedAt': '2026-05-04T15:00:00.000Z',
            'changesAt': '2026-05-07T15:00:00.000Z',
            'system': 'macos',
            'isCurrentDevice': true,
          };
        } else {
          address = _sam;
        }
        return _user(key);
      case '/user/email/change/cancel':
        change = null;
      case '/mailbox':
        return _json({
          'data': [
            {
              'id': '00000000-0000-4000-8000-000000000002',
              'address': 'x@mail.example',
              'label': '',
              'entryUuid': '',
              'createdAt': '2026-01-01T00:00:00.000Z',
              'isDisabled': false,
            },
          ],
        });
    }
    return http.Response('', 200);
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('biometric_storage');

  late Map<String, String> stored;
  late bool writeFails;
  late _Server server;
  late List<LogRecord> logs;
  late DateTime now;

  setUp(() {
    stored = {};
    writeFails = false;
    server = _Server();
    now = DateTime.utc(2026, 5, 4, 15);
    logs = [];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    final subscription = Logger.root.onRecord.listen(logs.add);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'init') {
        return true;
      }
      final arguments = call.arguments as Map;
      final name = '${arguments['name']}'.split(RegExp('[^A-Za-z]')).last;
      switch (call.method) {
        case 'read':
          return stored[name];
        case 'write':
          if (writeFails) {
            throw PlatformException(code: 'test');
          }
          stored[name] = arguments['content'] as String;
          return null;
        case 'delete':
          return stored.remove(name) != null;
      }
      throw UnimplementedError(call.method);
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      Logger.root.level = level;
      await subscription.cancel();
      for (final secret in ['@example.com', 'secret-', 'link-id-', '48291']) {
        expect(
          logs.map((log) => '${log.message} ${log.error}'),
          everyElement(isNot(contains(secret))),
        );
      }
    });
  });

  /// AuthPass after a start.
  Future<void> run(
    Future<void> Function(AuthPassCloudBloc bloc) body, {
    String? language,
    Future<void> Function()? onLost,
  }) => withClock(
    Clock(() => now),
    () => http.runWithClient(() async {
      final bloc = AuthPassCloudBloc(
        env: _Env(),
        featureFlags: FeatureFlags(
          (b) => b
            ..authpassCloud = true
            ..authpassCloudUri = 'https://cloud.example.com/',
        ),
        language: () => language,
        onLost: onLost,
      );
      await bloc.client;
      final before = server.requests.length;
      await body(bloc);
      await pumpEventQueue();
      // Without a request there is nothing to close.
      if (server.requests.length > before) {
        bloc.dispose();
      }
    }, () => MockClient(server.answer)),
  );

  CloudSignInLink link(int number) =>
      CloudSignInLink(id: 'link-id-$number', code: '48291$number');

  Matcher refused(CloudCodeRefusal reason, [int triesLeft = 0]) => throwsA(
    isA<CloudCodeRefusedException>()
        .having((error) => error.reason, 'reason', reason)
        .having((error) => error.triesLeft, 'triesLeft', triesLeft),
  );

  group('a link', () {
    for (final (uri, isRight) in [
      ('https://in.authpass.app/signin#abcdefgh_-12.482913', true),
      ('authpass://signin#abcdefgh_-12.482913', true),
      ('authpass://signin/#abcdefgh.4829134567', true),
      ('https://in.authpass.app/signin', false),
      ('https://in.authpass.app/signin#abcdefgh.48291', false),
      ('https://in.authpass.app/signin#abcdefgh.48291345', false),
      ('https://in.authpass.app/signin#482913', false),
      ('https://in.authpass.app/other#abcdefgh.482913', false),
      ('https://links.authpass.app/signin#abcdefgh.482913', false),
      ('http://in.authpass.app/signin#abcdefgh.482913', false),
      ('authpass://links/app/oauth/code?code=abcdefgh.482913', false),
    ]) {
      test('$uri: $isRight', () {
        final link = CloudSignInLink.parse(Uri.parse(uri));
        expect(link != null, isRight);
        if (link != null) {
          expect(uri, endsWith('${link.id}.${link.code}'));
          expect('$link', isNot(contains(link.code)));
        }
      });
    }
  });

  test('a code signs in', () async {
    await run((bloc) async {
      await bloc.authenticate(_alex);
      expect(bloc.tokenStatus, TokenStatus.created);
      expect(bloc.pendingEmail, _alex);
      expect(bloc.waitingCode!.length, 6);
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.waiting);
      await bloc.signInWithCode('482911');
      expect(bloc.tokenStatus, TokenStatus.confirmed);
      expect(bloc.waitingCode, isNull);
      expect(await bloc.loadAccountEmail(), _alex);
      expect(await bloc.loadLastEmail(), _alex);
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.used);
      await expectLater(
        bloc.signInWithCode('482911'),
        refused(CloudCodeRefusal.ended),
      );
      expect(bloc.tokenStatus, TokenStatus.confirmed);
    }, language: 'de-AT');
    final [request] = server.to('/user/signin').toList();
    expect(request.headers['accept-language'], 'de-AT');
    expect(request.headers['user-agent'], startsWith('AuthPass/'));
    await run((bloc) async {
      expect(bloc.tokenStatus, TokenStatus.confirmed);
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.used);
      await bloc.clearToken();
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.older);
    });
  });

  test('goes on after a restart', () async {
    await run((bloc) => bloc.authenticate(_alex));
    now = now.add(const Duration(minutes: 9));
    await run((bloc) async {
      expect(bloc.tokenStatus, TokenStatus.created);
      expect(bloc.pendingEmail, _alex);
      expect(bloc.waitingCode!.hasRunOut, isFalse);
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.waiting);
      final sentAt = bloc.tokenCreatedAt;
      await bloc.signInWithCode('482911');
      expect(await bloc.loadAccountEmail(), _alex);
      // The page for a second place looks for that.
      expect(bloc.tokenCreatedAt, sentAt);
    });
  });

  test('sending it again brings the same code and more time', () async {
    await run((bloc) async {
      await bloc.authenticate(_alex);
      now = now.add(const Duration(minutes: 9));
      await bloc.authenticate(_alex);
      now = now.add(const Duration(minutes: 9));
      expect(bloc.waitingCode!.hasRunOut, isFalse);
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.waiting);
      now = now.add(const Duration(minutes: 1));
      expect(bloc.waitingCode!.hasRunOut, isTrue);
    });
  });

  test('another address ends the code before', () async {
    await run((bloc) async {
      await bloc.authenticate('typo@example.com');
      await bloc.cancelSignIn();
      expect(bloc.tokenStatus, TokenStatus.none);
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.older);
      await bloc.authenticate(_alex);
      expect(server.waiting.keys, ['secret-2']);
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.older);
      expect(await bloc.stateOfLink(link(2)), CloudSignInLinkState.waiting);
      expect(await bloc.stateOfLink(link(3)), CloudSignInLinkState.unknown);
    });
    await run((bloc) async {
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.older);
    });
  });

  test('a wrong code can be typed again, but not for ever', () async {
    await run((bloc) async {
      await bloc.authenticate(_alex);
      for (final triesLeft in [4, 3, 2, 1]) {
        await expectLater(
          bloc.signInWithCode('000000'),
          refused(CloudCodeRefusal.wrong, triesLeft),
        );
        expect(bloc.waitingCode!.hasRunOut, isFalse);
      }
      await expectLater(
        bloc.signInWithCode('000000'),
        refused(CloudCodeRefusal.ended),
      );
      expect(bloc.waitingCode!.hasRunOut, isTrue);
      expect(bloc.tokenStatus, TokenStatus.created);
    });
  });

  test('says if the code had its time', () async {
    server.hasRunOut = true;
    await run((bloc) async {
      await bloc.authenticate(_alex);
      await expectLater(
        bloc.signInWithCode('482911'),
        refused(CloudCodeRefusal.expired),
      );
      expect(bloc.waitingCode!.hasRunOut, isTrue);
    });
  });

  test('whoever is signed in stays so until the code counts', () async {
    await run((bloc) async {
      await bloc.authenticate(_alex);
      await bloc.signInWithCode('482911');
      final marker = bloc.signInMarker;
      await bloc.authenticate(_sam);
      expect(bloc.tokenStatus, TokenStatus.confirmed);
      expect(bloc.signInMarker, marker);
      expect(await bloc.loadAccountEmail(), _alex);
      await bloc.signInWithCode('482912');
      expect(await bloc.stateOfLink(link(1)), CloudSignInLinkState.older);
      expect(await bloc.stateOfLink(link(2)), CloudSignInLinkState.used);
      expect(bloc.signInMarker, isNot(marker));
      expect(await bloc.loadAccountEmail(), _sam);
      await pumpEventQueue();
      // Or else this device would be there twice.
      expect(server.to('/user/device/signout').single.headers, {
        ...server.to('/user/device/signout').single.headers,
        'authorization': 'Bearer $_alex',
      });
    });
  });

  test('a sign-in which somebody gave up meanwhile does not count', () async {
    final gate = Completer<void>();
    server.delay = gate.future;
    await run((bloc) async {
      await bloc.authenticate(_alex);
      final signingIn = expectLater(
        bloc.signInWithCode('482911'),
        refused(CloudCodeRefusal.ended),
      );
      await pumpEventQueue();
      await bloc.cancelSignIn();
      gate.complete();
      await signingIn;
      await pumpEventQueue();
      expect(bloc.tokenStatus, TokenStatus.none);
      expect(server.to('/user/device/signout'), hasLength(1));
    });
  });

  test('an older server only sends a link', () async {
    server.isOld = true;
    await run((bloc) async {
      await bloc.authenticate(_alex);
      expect(bloc.tokenStatus, TokenStatus.created);
      expect(bloc.waitingCode, isNull);
      expect(bloc.pendingEmail, _alex);
      // The next one is already new.
      server.isOld = false;
      await bloc.authenticate(_alex);
      expect(bloc.waitingCode, isNotNull);
      await bloc.signInWithCode('482911');
      expect(await bloc.loadAccountEmail(), _alex);
    });
  });

  test('an older version of AuthPass does not see the code', () async {
    await run((bloc) => bloc.authenticate(_alex));
    expect(stored.keys, ['AuthPassCloudCode']);
  });

  test('works if nothing can be stored', () async {
    await run((bloc) async {
      writeFails = true;
      await bloc.authenticate(_alex);
      await bloc.signInWithCode('482911');
      expect(await bloc.loadAccountEmail(), _alex);
    });
  });

  for (final malformed in ['{', '[]', '{"older": 1, "waiting": {}}']) {
    test('ignores what it can not read: $malformed', () async {
      stored['AuthPassCloudCode'] = malformed;
      await run((bloc) async {
        expect(bloc.tokenStatus, TokenStatus.none);
        await bloc.authenticate(_alex);
      });
      await run((bloc) async {
        expect(bloc.tokenStatus, TokenStatus.created);
      });
    });
  }

  group('the address', () {
    Future<void> runSignedIn(
      Future<void> Function(AuthPassCloudBloc bloc) body,
    ) => run((bloc) async {
      await bloc.authenticate(_alex);
      await bloc.signInWithCode('482911');
      await pumpEventQueue();
      await body(bloc);
    });

    Future<({TypedCloudCode newAddress, TypedCloudCode current})> codes(
      AuthPassCloudBloc bloc,
    ) async => (
      newAddress: (
        sent: await bloc.sendNewAddressCode(_sam),
        code: '482911',
      ),
      current: (
        sent: await bloc.sendAccountCode(AccountCodeRequestPurpose.changeEmail),
        code: '482911',
      ),
    );

    test('changes with both codes, here and for the vaults', () async {
      await runSignedIn((bloc) async {
        final typed = await codes(bloc);
        expect(typed.current.sent.hasRunOut, isFalse);
        final account = await bloc.changeAddress(
          newAddress: typed.newAddress,
          current: typed.current,
        );
        expect(account!.email, _sam);
        expect(bloc.account!.email, _sam);
        await pumpEventQueue();
        expect(await bloc.loadLastEmail(), _sam);
        now = now.add(const Duration(minutes: 10));
        expect(typed.current.sent.hasRunOut, isTrue);
      });
    });

    test('waits without the code of the current one, and stays', () async {
      await runSignedIn((bloc) async {
        final typed = await codes(bloc);
        final account = await bloc.changeAddress(newAddress: typed.newAddress);
        expect(account!.email, _alex);
        expect(account.addressChange!.address, _sam);
        expect((await bloc.keepAddress())!.addressChange, isNull);
        expect(bloc.account!.addressChange, isNull);
      });
    });

    test('says why it does not change', () async {
      await runSignedIn((bloc) async {
        for (final (email, reason) in [
          ('full@example.com', EmailRefusal.tooMany),
          ('inside@mail.example', EmailRefusal.ownAddress),
          ('alex', EmailRefusal.invalid),
        ]) {
          await expectLater(
            bloc.sendNewAddressCode(email),
            throwsA(
              isA<EmailRefusedException>().having(
                (error) => error.reason,
                'reason',
                reason,
              ),
            ),
          );
        }
        final typed = await codes(bloc);
        await expectLater(
          bloc.changeAddress(
            newAddress: (sent: typed.newAddress.sent, code: '123456'),
          ),
          throwsA(
            isA<CloudAccountRefusedException>()
                .having(
                  (error) => error.reason,
                  'reason',
                  CloudAccountRefusal.wrongCode,
                )
                .having((error) => error.triesLeft, 'triesLeft', 3),
          ),
        );
        expect((await bloc.loadAccount())!.email, _alex);
      });
    });

    test('deletes the account, and forgets it here', () async {
      await runSignedIn((bloc) async {
        final sent = await bloc.sendAccountCode(
          AccountCodeRequestPurpose.deleteAccount,
        );
        await expectLater(
          bloc.deleteAccount(code: (sent: sent, code: '123456')),
          throwsA(
            isA<CloudAccountRefusedException>().having(
              (error) => error.triesLeft,
              'triesLeft',
              3,
            ),
          ),
        );
        expect(bloc.tokenStatus, TokenStatus.confirmed);
        expect(
          await bloc.deleteAccount(code: (sent: sent, code: '482911')),
          DateTime.utc(2026, 5, 11, 15),
        );
        expect(bloc.tokenStatus, TokenStatus.none);
        expect(await bloc.loadLastEmail(), isNull);
      });
    });

    test('deletes it later without a code, unless it is stopped', () async {
      await runSignedIn((bloc) async {
        server.deletionIsFull = true;
        await expectLater(
          bloc.deleteAccount(),
          throwsA(
            isA<EmailRefusedException>().having(
              (error) => error.reason,
              'reason',
              EmailRefusal.tooMany,
            ),
          ),
        );
        server.deletionIsFull = false;
        expect(await bloc.deleteAccount(), isNull);
        expect(bloc.tokenStatus, TokenStatus.confirmed);
        expect(
          bloc.account!.deletion!.closesAt,
          DateTime.utc(2026, 5, 7, 15),
        );
        expect((await bloc.keepAccount())!.deletion, isNull);
      });
    });

    test(
      'knows that it waits, also if the account can not be loaded',
      () async {
        await runSignedIn((bloc) async {
          await bloc.loadAccount();
          server.userFails = true;
          expect(await bloc.deleteAccount(), isNull);
          expect(
            bloc.account!.deletion!.closesAt,
            DateTime.utc(2026, 5, 7, 15),
          );
          // The server doesn't tell anything about a closed account.
          now = DateTime.utc(2026, 5, 7, 15);
          expect(bloc.account!.deletion, isNull);
        });
      },
    );

    test('signs out if it is too late to keep the account', () async {
      await runSignedIn((bloc) async {
        await bloc.deleteAccount();
        server.ended[_alex] = false;
        await expectLater(
          bloc.keepAccount(),
          throwsA(isA<CloudAccountGoneException>()),
        );
        expect(bloc.tokenStatus, TokenStatus.none);
        // For taking it back.
        expect(await bloc.loadLastEmail(), _alex);
      });
    });

    test('an answer from before the change does not count', () async {
      await runSignedIn((bloc) async {
        final typed = await codes(bloc);
        final delay = Completer<void>();
        server.userDelay = delay.future;
        final earlier = bloc.reloadAccount();
        await pumpEventQueue();
        await bloc.changeAddress(
          newAddress: typed.newAddress,
          current: typed.current,
        );
        delay.complete();
        expect((await earlier)!.email, _sam);
        expect(bloc.account!.email, _sam);
      });
    });

    test('another device finds out when somebody comes back', () async {
      await runSignedIn((bloc) async {});
      await run((bloc) async {
        await pumpEventQueue();
        expect(bloc.account!.addressChange, isNull);
        expect(bloc.hasOwnMailAddress, isFalse);
        server.change = {
          'address': 's…@example.com',
          'requestedAt': '2026-05-04T15:00:00.000Z',
          'changesAt': '2026-05-07T15:00:00.000Z',
          'system': 'android',
          'isCurrentDevice': false,
        };
        await bloc.checkSignIn();
        expect(bloc.account!.addressChange, isNull);
        now = now.add(const Duration(minutes: 5));
        await bloc.checkSignIn();
        expect(bloc.account!.addressChange, isNotNull);
      }, onLost: () async {});
    });

    test('knows if its mail arrives in AuthPass Cloud itself', () async {
      server.address = 'me@mail.example';
      await runSignedIn((bloc) async {});
      await run((bloc) async {
        await pumpEventQueue();
        expect(bloc.hasOwnMailAddress, isTrue);
      }, onLost: () async {});
    });
  });

  group('reported as lost', () {
    late int locked;
    Future<void> lock() async => locked++;

    setUp(() async {
      locked = 0;
      await run((bloc) async {
        await bloc.authenticate(_alex);
        await bloc.signInWithCode('482911');
      }, onLost: lock);
      expect(locked, 0);
    });

    test('it locks at the next start, once', () async {
      server.ended[_alex] = true;
      await run((bloc) async {
        await pumpEventQueue();
        expect(locked, 1);
        expect(bloc.tokenStatus, TokenStatus.none);
      }, onLost: lock);
      server.requests.clear();
      await run((bloc) => pumpEventQueue(), onLost: lock);
      expect(locked, 1);
      expect(server.to('/user/device/ended'), isEmpty);
    });

    test('whoever can not lock leaves it to the app', () async {
      server.ended[_alex] = true;
      // Signed in, and after signing out without a connection.
      for (final isSignedOut in [false, true]) {
        if (isSignedOut) {
          server.isOffline = true;
          await run((bloc) async {
            await pumpEventQueue();
            await bloc.clearToken();
            await pumpEventQueue();
          }, onLost: lock);
          server.isOffline = false;
        }
        await run((bloc) => pumpEventQueue());
        expect(locked, 0);
      }
      await run((bloc) => pumpEventQueue(), onLost: lock);
      expect(locked, 1);
    });

    test('it locks when somebody comes back to AuthPass', () async {
      await run((bloc) async {
        await pumpEventQueue();
        server.ended[_alex] = true;
        await bloc.checkSignIn();
        await pumpEventQueue();
        // It just asked.
        expect(locked, 0);
        now = now.add(const Duration(minutes: 5));
        await bloc.checkSignIn();
        await pumpEventQueue();
        expect(locked, 1);
      }, onLost: lock);
    });

    test('it locks after any refused request', () async {
      await run((bloc) async {
        await pumpEventQueue();
        server.ended[_alex] = true;
        await expectLater(bloc.reloadAccount(), throwsA(anything));
        await pumpEventQueue();
        expect(locked, 1);
      }, onLost: lock);
    });

    test('it also locks if somebody signs out first', () async {
      server
        ..ended[_alex] = true
        ..isOffline = true;
      await run((bloc) async {
        await pumpEventQueue();
        await bloc.clearToken();
        await pumpEventQueue();
        expect(locked, 0);
      }, onLost: lock);
      server.isOffline = false;
      await run((bloc) => pumpEventQueue(), onLost: lock);
      expect(locked, 1);
    });

    test('it asks again if the server could not say', () async {
      server
        ..ended[_alex] = true
        ..isInTrouble = true;
      await run((bloc) async {
        await pumpEventQueue();
        expect(bloc.tokenStatus, TokenStatus.confirmed);
        expect(locked, 0);
        server.isInTrouble = false;
        await expectLater(bloc.reloadAccount(), throwsA(anything));
        await pumpEventQueue();
        expect(locked, 1);
      }, onLost: lock);
    });

    test('it tries again if locking fails', () async {
      server.ended[_alex] = true;
      await run((bloc) async {
        await pumpEventQueue();
        expect(bloc.tokenStatus, TokenStatus.confirmed);
      }, onLost: () => throw StateError('synthetic'));
      await run((bloc) async {
        await pumpEventQueue();
        expect(bloc.tokenStatus, TokenStatus.none);
      }, onLost: lock);
      expect(locked, 1);
    });

    for (final (description, prepare) in [
      ('signed out elsewhere', () => server.ended[_alex] = false),
      (
        'an older server',
        () {
          server
            ..ended[_alex] = true
            ..isOld = true;
        },
      ),
      ('a sign-in which works', () {}),
      ('no connection', () => server.isOffline = true),
    ]) {
      test('$description is not that', () async {
        prepare();
        await run((bloc) async {
          await pumpEventQueue();
          expect(bloc.tokenStatus, TokenStatus.confirmed);
        }, onLost: lock);
        expect(locked, 0);
      });
    }

    test('it does not ask while the link was not opened', () async {
      server.isOld = true;
      await run((bloc) async {
        await bloc.clearToken();
        await bloc.authenticate(_sam);
        await pumpEventQueue();
        server.requests.clear();
        server
          ..isOld = false
          ..ended['link'] = true;
        await expectLater(bloc.checkConfirmed(), throwsA(anything));
        await pumpEventQueue();
        expect(server.to('/user/device/ended'), isEmpty);
      }, onLost: lock);
      expect(locked, 0);
    });
  });

  group('a deleted account', () {
    Future<void> signIn(
      Future<void> Function(AuthPassCloudBloc, DeletedCloudAccount) body,
    ) async {
      server.isDeleted = true;
      await run((bloc) async {
        await bloc.authenticate(_alex);
        final deleted = await bloc.signInWithCode('482911');
        expect(deleted!.vaults, 2);
        expect(deleted.mailAddresses, 1);
        expect(deleted.erasedAt, DateTime.utc(2026, 5, 11, 15));
        // Nobody is signed in before they decided.
        expect(bloc.tokenStatus, TokenStatus.none);
        await body(bloc, deleted);
      });
    }

    test('can come back', () async {
      await signIn((bloc, deleted) async {
        await bloc.takeBack(deleted);
        expect(bloc.tokenStatus, TokenStatus.confirmed);
        expect(server.isDeleted, isFalse);
        expect(
          server.to('/user/account/restore').single.headers['authorization'],
          endsWith(_alex),
        );
      });
      await run((bloc) async {
        expect(bloc.tokenStatus, TokenStatus.confirmed);
      });
    });

    test('can be erased, once', () async {
      await signIn((bloc, deleted) async {
        await bloc.eraseDeleted(deleted);
        expect(server.isErased, isTrue);
        expect(bloc.tokenStatus, TokenStatus.none);
        await expectLater(
          bloc.takeBack(deleted),
          throwsA(isA<CloudAccountGoneException>()),
        );
        expect(bloc.tokenStatus, TokenStatus.none);
      });
    });

    test('nothing is stored while nobody decided', () async {
      await signIn((bloc, deleted) async {});
      await run((bloc) async {
        expect(bloc.tokenStatus, TokenStatus.none);
      });
    });
  });

  test('hands a link to the newest page which takes it', () async {
    await run((bloc) async {
      final taken = <String>[];
      bool first(CloudSignInLink link) {
        taken.add('first');
        return true;
      }

      bool second(CloudSignInLink link) => link.id == 'link-id-2';

      expect(bloc.handOver(link(1)), isFalse);
      bloc
        ..addLinkHandler(first)
        ..addLinkHandler(second);
      expect(bloc.handOver(link(2)), isTrue);
      expect(taken, isEmpty);
      expect(bloc.handOver(link(1)), isTrue);
      expect(taken, ['first']);
      bloc.removeLinkHandler(first);
      expect(bloc.handOver(link(1)), isFalse);
    });
  });
}
