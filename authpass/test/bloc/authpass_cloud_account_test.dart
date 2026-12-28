import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';

import '../util/test_util.dart';

const _email = 'user@example.com';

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

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('biometric_storage');

  late String? storedToken;
  late String? storedAddress;
  late bool addressFails;

  /// The keys which the server still has to hear about.
  late String? storedEnded;
  late bool deleteFails;
  late bool writeFails;
  late List<http.Request> requests;
  late FutureOr<http.Response> Function() respond;
  late Map<String, FutureOr<http.Response>> responses;
  http.Response Function(http.Request request)? server;

  setUp(() {
    requests = [];
    storedAddress = null;
    storedEnded = null;
    addressFails = false;
    responses = {};
    server = null;
    deleteFails = false;
    writeFails = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final arguments = call.arguments;
      if (arguments is Map &&
          call.method != 'init' &&
          '${arguments['name']}'.endsWith('AuthPassCloudAddress')) {
        if (addressFails) {
          throw PlatformException(code: 'test', message: storedAddress);
        }
        switch (call.method) {
          case 'read':
            return storedAddress;
          case 'write':
            storedAddress = arguments['content'] as String;
            return null;
          case 'delete':
            storedAddress = null;
            return true;
        }
      }
      if (arguments is Map &&
          call.method != 'init' &&
          '${arguments['name']}'.endsWith('AuthPassCloudEnded')) {
        switch (call.method) {
          case 'read':
            return storedEnded;
          case 'write':
            storedEnded = arguments['content'] as String;
            return null;
          case 'delete':
            storedEnded = null;
            return true;
        }
      }
      switch (call.method) {
        case 'init':
          return true;
        case 'read':
          return storedToken;
        case 'write':
          if (writeFails) {
            throw PlatformException(code: 'test');
          }
          storedToken = (call.arguments as Map)['content'] as String;
          return null;
        case 'delete':
          if (deleteFails) {
            throw PlatformException(code: 'test');
          }
          storedToken = null;
          return true;
      }
      throw UnimplementedError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    respond = () => http.Response(
      json.encode({
        'emails': [
          {'address': _email, 'confirmedAt': '2026-01-01T00:00:00.000Z'},
        ],
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  });

  String token({required bool confirmed}) => json.encode({
    'authToken': 'synthetic',
    'isConfirmed': confirmed,
    'createdAt': '2026-01-01T00:00:00.000Z',
  });

  Future<void> withBloc(Future<void> Function(AuthPassCloudBloc bloc) body) =>
      http.runWithClient(
        () async {
          final bloc = AuthPassCloudBloc(
            env: _Env(),
            featureFlags: FeatureFlags(
              (b) => b
                ..authpassCloud = true
                ..authpassCloudUri = 'https://cloud.example.com/',
            ),
          );
          await body(bloc);
          bloc.dispose();
        },
        () => MockClient((request) async {
          requests.add(request);
          return server?.call(request) ??
              await (responses[request.url.path] ?? respond());
        }),
      );

  test('loads the address once and forgets it on sign out', () async {
    final logs = <LogRecord>[];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    final subscription = Logger.root.onRecord.listen(logs.add);
    addTearDown(() async {
      Logger.root.level = level;
      await subscription.cancel();
    });
    storedToken = token(confirmed: true);
    await withBloc((bloc) async {
      expect(await bloc.loadAccountEmail(), _email);
      expect(await bloc.loadAccountEmail(), _email);
      expect(requests.single.url.path, '/user');

      await bloc.clearToken();
      expect(await bloc.loadAccountEmail(), isNull);
      expect(requests, hasLength(1));
    });
    expect(logs, isNotEmpty);
    expect(
      logs.map((record) => '${record.message} ${record.error}'),
      everyElement(isNot(contains(_email))),
    );
  });

  group('signing out', () {
    const signOutPath = '/user/device/signout';
    Iterable<http.Request> signOuts() =>
        requests.where((request) => request.url.path == signOutPath);

    test('counts at the server, too', () async {
      storedToken = token(confirmed: true);
      responses = {signOutPath: http.Response('', 200)};
      await withBloc((bloc) async {
        await bloc.client;
        await bloc.clearToken();
        await pumpEventQueue();
        final request = signOuts().single;
        expect(request.headers['authorization'], 'Bearer synthetic');
        // Without ids it is this device.
        expect(json.decode(request.body), isEmpty);
        expect(storedEnded, isNull);
      });
    });

    for (final (name, answer) in <(String, FutureOr<http.Response> Function())>[
      ('without a connection', () => throw http.ClientException('synthetic')),
      ('while the server has a problem', () => http.Response('', 500)),
    ]) {
      test('counts later $name', () async {
        storedToken = token(confirmed: true);
        server = (request) => request.url.path == signOutPath
            ? answer() as http.Response
            : http.Response('', 500);
        await withBloc((bloc) async {
          await bloc.client;
          await bloc.clearToken();
          await pumpEventQueue();
          expect(bloc.tokenStatus, TokenStatus.none);
          expect(storedToken, isNull);
          expect(signOuts(), hasLength(1));
          expect(json.decode(storedEnded!), ['synthetic']);
        });
        // The next start.
        requests.clear();
        server = (_) => http.Response('', 200);
        await withBloc((bloc) async {
          await pumpEventQueue();
          expect(signOuts(), hasLength(1));
          expect(storedEnded, isNull);
          expect(bloc.tokenStatus, TokenStatus.none);
        });
      });
    }

    for (final status in [401, 404]) {
      test('is over if the server answers with $status', () async {
        storedToken = token(confirmed: true);
        responses = {
          signOutPath: http.Response('', status),
          // It says the same if it never knew the key.
          '/user/device/ended': http.Response('', status),
        };
        await withBloc((bloc) async {
          await bloc.client;
          await bloc.clearToken();
          await pumpEventQueue();
          expect(signOuts(), hasLength(1));
          expect(storedEnded, isNull);
        });
      });
    }

    test('one which fails does not hold up the others', () async {
      storedToken = null;
      storedEnded = json.encode(['first', 'second']);
      server = (request) => http.Response(
        '',
        request.headers['authorization'] == 'Bearer first' ? 500 : 200,
      );
      await withBloc((bloc) async {
        await pumpEventQueue();
        expect(signOuts(), hasLength(2));
        expect(json.decode(storedEnded!), ['first']);
      });
    });

    test('does not happen at the server if it fails here', () async {
      storedToken = token(confirmed: true);
      deleteFails = true;
      await withBloc((bloc) async {
        await bloc.loadAccountEmail();
        await expectLater(bloc.clearToken(), throwsA(anything));
        await pumpEventQueue();
        expect(bloc.tokenStatus, TokenStatus.confirmed);
        expect(signOuts(), isEmpty);
        expect(storedEnded, isNull);
      });
    });

    test('ignores what it can not read', () async {
      storedToken = null;
      storedEnded = 'broken';
      await withBloc((bloc) async {
        await pumpEventQueue();
        expect(bloc.tokenStatus, TokenStatus.none);
        expect(signOuts(), isEmpty);
      });
    });
  });

  test('remembers the address after signing out', () async {
    storedToken = token(confirmed: true);
    await withBloc((bloc) async {
      expect(await bloc.loadLastEmail(), isNull);
      await bloc.loadAccountEmail();
      await bloc.clearToken();
      expect(storedToken, isNull);
      expect(await bloc.loadLastEmail(), _email);
    });
    await pumpEventQueue();
    expect(storedAddress, _email);
    await withBloc((bloc) async {
      // After a restart, without asking the server.
      requests.clear();
      expect(await bloc.loadLastEmail(), _email);
      expect(bloc.tokenStatus, TokenStatus.none);
      expect(requests, isEmpty);
    });
  });

  http.Response mails() => http.Response(
    json.encode({
      'page': <String, dynamic>{},
      'data': [
        {
          'id': '00000000-0000-4000-8000-000000000001',
          'subject': 'Synthetic',
          'sender': 'sender@example.com',
          'mailboxEntryUuid': '00000000-0000-4000-8000-000000000002',
          'createdAt': '2026-01-01T00:00:00.000Z',
          'size': 1,
          'isRead': false,
        },
      ],
    }),
    200,
    headers: {'content-type': 'application/json'},
  );

  test('forgets the mail on sign out', () async {
    storedToken = token(confirmed: true);
    respond = mails;
    await withBloc((bloc) async {
      await bloc.loadMessageListMore();
      expect(bloc.messageList.value.messages, hasLength(1));

      await bloc.clearToken();
      expect(bloc.tokenStatus, TokenStatus.none);
      expect(bloc.messageList.value.messages, isEmpty);
    });
  });

  http.Response ok(Object body) => http.Response(
    json.encode(body),
    200,
    headers: {'content-type': 'application/json'},
  );

  test('forgets mailboxes and unread mail on sign out', () async {
    storedToken = token(confirmed: true);
    responses = {
      '/status': ok({
        'mail': {'messagesUnread': 3},
      }),
      '/mailbox': ok({
        'data': [
          {
            'id': '00000000-0000-4000-8000-000000000003',
            'address': 'mailbox@example.com',
            'label': '',
            'entryUuid': '',
            'createdAt': '2026-01-01T00:00:00.000Z',
            'isDisabled': false,
          },
        ],
      }),
    };
    await withBloc((bloc) async {
      await bloc.loadAccountEmail();
      final mailboxes = bloc.mailboxList;
      final status = bloc.cloudStatus;
      await pumpEventQueue();
      expect(mailboxes.value.mailboxes, hasLength(1));
      expect(status.value?.messagesUnread, 3);

      await bloc.clearToken();
      expect(mailboxes.value.mailboxes, isNull);
      expect(status.value, isNull);
    });
  });

  test('loads the account again after a failure', () async {
    storedToken = token(confirmed: true);
    respond = () => http.Response('', 500);
    await withBloc((bloc) async {
      var told = 0;
      bloc.addListener(() => told++);
      final mailboxes = bloc.mailboxList;
      final status = bloc.cloudStatus;
      await expectLater(bloc.loadAccountEmail(), throwsA(anything));
      await bloc.refreshAccount();
      expect(mailboxes.hasValue, isFalse);

      responses = {
        '/status': ok({
          'mail': {'messagesUnread': 3},
        }),
        '/mailbox': ok({'data': <Object>[]}),
        '/user': ok({
          'emails': [
            {'address': _email, 'confirmedAt': '2026-01-01T00:00:00.000Z'},
          ],
        }),
      };
      await bloc.refreshAccount();
      expect(mailboxes.value.mailboxes, isEmpty);
      expect(status.value?.messagesUnread, 3);
      told = 0;
      expect(await bloc.loadAccountEmail(), _email);
      expect(told, 1);
      await bloc.loadAccountEmail();
      expect(told, 1);
    });
  });

  test('loads nothing if a mail was marked after signing out', () async {
    storedToken = token(confirmed: true);
    const id = '00000000-0000-4000-8000-000000000001';
    final marked = Completer<http.Response>();
    responses = {
      '/mailbox/message/$id/read': marked.future,
    };
    respond = mails;
    await withBloc((bloc) async {
      final list = await bloc.loadMessageListMore();
      final marking = bloc.markMail(list.messages.single, isRead: true);
      await pumpEventQueue();
      expect(requests.last.url.path, '/mailbox/message/$id/read');

      final sent = requests.length;
      await bloc.clearToken();
      marked.complete(http.Response('', 200));
      await marking;
      expect(requests, hasLength(sent));
    });
  });

  test('ignores mail which arrives after signing out', () async {
    storedToken = token(confirmed: true);
    final response = Completer<http.Response>();
    respond = () => response.future;
    await withBloc((bloc) async {
      final loading = bloc.loadMessageListMore();
      await pumpEventQueue();
      expect(requests, hasLength(1));

      await bloc.clearToken();
      response.complete(mails());
      expect((await loading).messages, isEmpty);
      expect(bloc.messageList.value.messages, isEmpty);
    });
  });

  group('the list of mail', () {
    String id(int number) =>
        '00000000-0000-4000-8000-${'$number'.padLeft(12, '0')}';

    /// What the server has, the newest first. A page has three of them.
    late List<int> stored;
    late Set<int> read;
    late Set<String> broken;

    /// Runs before the server answers, but after it looked what it has.
    void Function(http.Request request)? meanwhile;

    http.Response serve(http.Request request) {
      final path = request.url.path;
      if (broken.contains('${request.method} $path')) {
        return http.Response('', 500);
      }
      if (path == '/status') {
        return ok({
          'mail': {'messagesUnread': stored.length - read.length},
        });
      }
      if (path == '/mailbox') {
        return ok({'data': <Object>[]});
      }
      if (path == '/mailbox/list') {
        final offset = int.parse(
          request.url.queryParameters['page_token'] ?? '0',
        );
        final page = stored.skip(offset).take(3);
        return ok({
          'page': {
            if (page.length == 3) ...{
              'nextPageToken': '${offset + 3}',
            },
          },
          'data': [
            for (final number in page) ...[
              {
                'id': id(number),
                'subject': '$number',
                'sender': 'sender@example.com',
                'mailboxEntryUuid': id(number.isEven ? 1000 : 1001),
                'createdAt': DateTime.utc(2026, 1, number).toIso8601String(),
                'size': 1,
                'isRead': read.contains(number),
              },
            ],
          ],
        });
      }
      final number = int.parse(request.url.pathSegments[2].split('-').last);
      switch (request.method) {
        case 'DELETE':
          stored.remove(number);
        case 'PUT' when path.endsWith('/read'):
          read.add(number);
        case 'GET':
          return http.Response(
            'Subject: $number\r\n\r\nText',
            200,
            headers: {'content-type': 'text/plain'},
          );
      }
      return http.Response('', 200);
    }

    setUp(() {
      storedToken = token(confirmed: true);
      stored = [for (var number = 8; number > 0; number--) number];
      read = {};
      broken = {};
      meanwhile = null;
      server = (request) {
        final response = serve(request);
        meanwhile?.call(request);
        return response;
      };
    });

    List<int> shown(AuthPassCloudBloc bloc) => [
      for (final message in bloc.messageList.value.messages) ...[
        int.parse(message.subject),
      ],
    ];

    test('keeps the older pages while it looks for new mail', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        await bloc.loadMessageListMore();
        expect(shown(bloc), [8, 7, 6, 5, 4, 3]);

        stored.insert(0, 9);
        read.add(7);
        await bloc.refreshMessageList();
        expect(shown(bloc), [9, 8, 7, 6, 5, 4, 3]);
        expect(bloc.messageList.value.messages[2].isRead, isTrue);

        await bloc.loadMessageListMore();
        expect(shown(bloc), [9, 8, 7, 6, 5, 4, 3, 2, 1]);
      });
    });

    test('starts again if there is a gap', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        stored = [12, 11, 10, 9, ...stored];
        await bloc.refreshMessageList();
        expect(shown(bloc), [12, 11, 10]);
        await bloc.loadMessageListMore();
        expect(shown(bloc), [12, 11, 10, 9, 8, 7]);
      });
    });

    test('misses nothing after something was deleted', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        final message = bloc.messageList.value.messages[1];
        bloc.hideMail(message);
        await bloc.deleteMail(message);
        expect(shown(bloc), [8, 6]);
        await bloc.refreshMessageList();
        // The next page starts one earlier now.
        await bloc.loadMessageListMore();
        expect(shown(bloc), [8, 6, 5, 4, 3, 2]);
      });
    });

    test('hides a mail until it is deleted', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        final message = bloc.messageList.value.messages[1];
        bloc.hideMail(message);
        expect(shown(bloc), [8, 6]);
        await bloc.refreshMessageList();
        expect(shown(bloc), isNot(contains(7)));
        expect(stored, contains(7));

        bloc.restoreMail(message);
        expect(shown(bloc).take(3), [8, 7, 6]);

        broken.add('DELETE /mailbox/message/${id(7)}');
        bloc.hideMail(message);
        await expectLater(bloc.deleteMail(message), throwsA(anything));
        expect(shown(bloc).take(3), [8, 7, 6]);

        broken.clear();
        bloc.hideMail(message);
        await bloc.deleteMail(message);
        expect(shown(bloc), isNot(contains(7)));
        expect(stored, isNot(contains(7)));
      });
    });

    /// Runs [change] while the next page with [offset] is on its way.
    void whilePageLoads(String offset, void Function() change) {
      meanwhile = (request) {
        if (request.url.path == '/mailbox/list' &&
            request.url.queryParameters['page_token'] == offset) {
          meanwhile = null;
          change();
        }
      };
    }

    test('keeps what was read while a page was loading', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        final message = bloc.messageList.value.messages.first;
        late Future<void> marked;
        whilePageLoads('3', () {
          marked = bloc.markMail(message, isRead: true);
        });
        await bloc.loadMessageListMore();
        await marked;
        expect(shown(bloc), [8, 7, 6, 5, 4, 3]);
        expect(bloc.messageList.value.messages.first.isRead, isTrue);
      });
    });

    test('brings back a mail while pages are loading', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        final message = bloc.messageList.value.messages[1];
        bloc.hideMail(message);
        // The pages moved, so it starts again with the first one.
        whilePageLoads('3', () => bloc.restoreMail(message));
        await bloc.loadMessageListMore();
        expect(shown(bloc), [8, 7, 6, 5, 4, 3]);
      });
    });

    test('brings back the oldest mail which is loaded', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        final message = bloc.messageList.value.messages.last;
        bloc
          ..hideMail(message)
          ..restoreMail(message);
        expect(shown(bloc), [8, 7, 6]);
        await bloc.loadMessageListMore();
        expect(shown(bloc), [8, 7, 6, 5, 4, 3]);
      });
    });

    test('new mail does not get in the way of the next page', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        await Future.wait([
          bloc.refreshMessageList(),
          bloc.loadMessageListMore(),
        ]);
        expect(shown(bloc), [8, 7, 6, 5, 4, 3]);
      });
    });

    test('finds out what another device deleted', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        await bloc.loadMessageListMore();
        stored
          ..remove(5)
          ..remove(4);
        await bloc.reloadMessageList();
        expect(shown(bloc), [8, 7, 6, 3, 2, 1]);
      });
    });

    test('deletes nothing after somebody signed out', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        final message = bloc.messageList.value.messages.first;
        bloc.hideMail(message);
        await bloc.clearToken();
        final sent = requests.length;
        await bloc.deleteMail(message);
        expect(requests, hasLength(sent));
        expect(stored, contains(8));
      });
    });

    test('loads a text once, and does not mark it as read', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        final message = bloc.messageList.value.messages.first;
        broken.add('GET /mailbox/message/${id(8)}');
        await expectLater(bloc.loadMail(message), throwsA(anything));
        broken.clear();
        await bloc.loadMail(message);
        final sent = requests.length;
        final mail = await bloc.loadMail(message);
        expect(mail.content.text, 'Text');
        expect(requests, hasLength(sent));
        expect(read, isEmpty);

        await bloc.markMail(message, isRead: true);
        expect(read, {8});
        expect(bloc.messageList.value.messages.first.isRead, isTrue);
        expect(bloc.cloudStatus.value?.messagesUnread, 7);
      });
    });

    test('tells if the server refuses to forward', () async {
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        final message = bloc.messageList.value.messages.first;
        await bloc.forwardMail(message);
        broken.add('POST /mailbox/message/${id(8)}/forward');
        await expectLater(bloc.forwardMail(message), throwsA(anything));
      });
    });
  });

  test('stays signed in if the sign-in can not be deleted', () async {
    storedToken = token(confirmed: true);
    deleteFails = true;
    await withBloc((bloc) async {
      expect(await bloc.loadAccountEmail(), _email);
      await expectLater(
        bloc.clearToken(),
        throwsA(isA<PlatformException>()),
      );
      expect(bloc.tokenStatus, TokenStatus.confirmed);
    });
  });

  group('signing in', () {
    /// The keys whose link was opened.
    late Set<String> confirmed;
    late int sent;

    String keyOf(http.Request request) =>
        request.headers['authorization']!.split(' ').last;

    setUp(() {
      confirmed = {'synthetic'};
      sent = 0;
      server = (request) => switch (request.url.path) {
        // From before there were codes.
        '/user/signin' => http.Response('', 404),
        '/user/register' => ok({
          'userUuid': '00000000-0000-4000-8000-000000000001',
          'authToken': 'new ${++sent}'.replaceAll(' ', '-'),
          'status': 'created',
        }),
        '/email/status' => ok({
          'status': confirmed.contains(keyOf(request))
              ? 'confirmed'
              : 'created',
        }),
        '/user' => ok({
          'emails': [
            {
              'address': '${keyOf(request)}@example.com',
              'confirmedAt': '2026-01-01T00:00:00.000Z',
            },
          ],
        }),
        '/status' => ok({
          'mail': {'messagesUnread': 0},
        }),
        '/mailbox' => ok({'data': <Object>[]}),
        _ => http.Response('', 500),
      };
    });

    test('counts once the link was opened', () async {
      storedToken = null;
      await withBloc((bloc) async {
        await bloc.authenticate(_email);
        expect(bloc.tokenStatus, TokenStatus.created);
        expect(await bloc.checkConfirmed(), isFalse);
        expect(await bloc.loadAccountEmail(), isNull);
        confirmed.add('new-1');
        expect(await bloc.checkConfirmed(), isTrue);
        expect(bloc.tokenStatus, TokenStatus.confirmed);
        expect(await bloc.loadAccountEmail(), 'new-1@example.com');
      });
      await withBloc((bloc) async {
        expect(await bloc.loadAccountEmail(), 'new-1@example.com');
      });
    });

    test('remembers the address of whoever signed in', () async {
      storedToken = null;
      storedAddress = 'before@example.com';
      await withBloc((bloc) async {
        await bloc.authenticate(_email);
        // Not until the link counts, which can go to a wrong address.
        expect(await bloc.loadLastEmail(), 'before@example.com');
        confirmed.add('new-1');
        requests.clear();
        expect(await bloc.checkConfirmed(), isTrue);
        await pumpEventQueue();
        expect(storedAddress, _email);
        await bloc.clearToken();
        expect(await bloc.loadLastEmail(), _email);
        await bloc.forgetLastEmail();
        expect(storedAddress, isNull);
        expect(await bloc.loadLastEmail(), isNull);
      });
    });

    test('asks for the address if AuthPass was closed meanwhile', () async {
      storedToken = token(confirmed: false);
      await withBloc((bloc) async {
        await pumpEventQueue();
        expect(await bloc.checkConfirmed(), isTrue);
        await pumpEventQueue();
        expect(storedAddress, 'synthetic@example.com');
      });
    });

    test('signs in although the address can not be stored', () async {
      final logs = <LogRecord>[];
      final subscription = Logger.root.onRecord.listen(logs.add);
      addTearDown(subscription.cancel);
      storedToken = null;
      storedAddress = 'before@example.com';
      addressFails = true;
      await withBloc((bloc) async {
        expect(await bloc.loadLastEmail(), isNull);
        await bloc.authenticate(_email);
        confirmed.add('new-1');
        expect(await bloc.checkConfirmed(), isTrue);
        await pumpEventQueue();
        // Until AuthPass is closed.
        expect(await bloc.loadLastEmail(), _email);
      });
      expect(logs, isNotEmpty);
      expect(
        logs.map((record) => '${record.message} ${record.error}'),
        everyElement(isNot(contains('@example.com'))),
      );
    });

    test('goes on after a restart', () async {
      storedToken = token(confirmed: false);
      await withBloc((bloc) async {
        await pumpEventQueue();
        expect(bloc.tokenStatus, TokenStatus.created);
        expect(await bloc.checkConfirmed(), isTrue);
        expect(bloc.tokenStatus, TokenStatus.confirmed);
      });
    });

    test('keeps the old key until the new one counts', () async {
      storedToken = token(confirmed: true);
      await withBloc((bloc) async {
        expect(await bloc.loadAccountEmail(), 'synthetic@example.com');
        await bloc.authenticate(_email);
        expect(bloc.tokenStatus, TokenStatus.confirmed);
        expect(await bloc.checkConfirmed(), isFalse);
        expect(await bloc.loadAccountEmail(), 'synthetic@example.com');
      });
      await withBloc((bloc) async {
        expect(await bloc.loadAccountEmail(), 'synthetic@example.com');
        confirmed.add('new-1');
        requests.clear();
        expect(await bloc.checkConfirmed(), isTrue);
        expect(await bloc.loadAccountEmail(), 'new-1@example.com');
        await pumpEventQueue();
        // Or else this device would be there twice.
        final ended = requests.where(
          (request) => request.url.path == '/user/device/signout',
        );
        expect(ended.map(keyOf), ['synthetic']);
      });
    });

    test('keeps the old key if the new one can not be stored', () async {
      storedToken = token(confirmed: true);
      await withBloc((bloc) async {
        await bloc.loadAccountEmail();
        await bloc.authenticate(_email);
        confirmed.add('new-1');
        writeFails = true;
        requests.clear();
        expect(await bloc.checkConfirmed(), isTrue);
        await pumpEventQueue();
        // The next start finds it again.
        expect(
          requests.where(
            (request) => request.url.path == '/user/device/signout',
          ),
          isEmpty,
        );
      });
    });

    test('an older version still finds the old key', () async {
      storedToken = token(confirmed: true);
      await withBloc((bloc) async {
        await bloc.loadAccountEmail();
        await bloc.authenticate(_email);
      });
      final stored = json.decode(storedToken!) as Map<String, dynamic>;
      expect(stored['authToken'], 'synthetic');
      expect(stored['isConfirmed'], isTrue);
    });

    test('can be given up', () async {
      storedToken = token(confirmed: true);
      await withBloc((bloc) async {
        await bloc.loadAccountEmail();
        await bloc.authenticate(_email);
        await bloc.cancelSignIn();
        confirmed.add('new-1');
        expect(await bloc.checkConfirmed(), isTrue);
        expect(await bloc.loadAccountEmail(), 'synthetic@example.com');
        expect(storedToken, isNot(contains('new-1')));
      });
      storedToken = null;
      await withBloc((bloc) async {
        await bloc.authenticate(_email);
        await bloc.cancelSignIn();
        expect(bloc.tokenStatus, TokenStatus.none);
        expect(storedToken, isNull);
        expect(await bloc.checkConfirmed(), isFalse);
      });
    });

    test('shows nothing of the account from before', () async {
      storedToken = token(confirmed: true);
      final register = server!;
      server = (request) =>
          request.url.path == '/mailbox/message' ||
              request.url.path == '/mailbox/list'
          ? mails()
          : register(request);
      await withBloc((bloc) async {
        await bloc.loadMessageListMore();
        expect(bloc.messageList.value.messages, hasLength(1));
        await bloc.authenticate(_email);
        expect(bloc.messageList.value.messages, hasLength(1));
        confirmed.add('new-1');
        await bloc.checkConfirmed();
        expect(bloc.messageList.value.messages, isEmpty);
      });
    });

    test('ignores an answer for a link which was replaced', () async {
      storedToken = null;
      await withBloc((bloc) async {
        await bloc.authenticate(_email);
        confirmed.add('new-1');
        final checking = bloc.checkConfirmed();
        await bloc.cancelSignIn();
        expect(await checking, isFalse);
        expect(bloc.tokenStatus, TokenStatus.none);
      });
    });

    test('takes the link of an earlier email, too', () async {
      storedToken = null;
      await withBloc((bloc) async {
        await bloc.authenticate(_email);
        await bloc.authenticate(_email);
        expect(await bloc.checkConfirmed(), isFalse);
        confirmed.add('new-1');
        expect(await bloc.checkConfirmed(), isTrue);
        expect(await bloc.loadAccountEmail(), 'new-1@example.com');
      });
    });

    test('ignores the link which another address got', () async {
      storedToken = null;
      await withBloc((bloc) async {
        await bloc.authenticate('typo@example.com');
        await bloc.authenticate(_email);
        confirmed.add('new-1');
        expect(await bloc.checkConfirmed(), isFalse);

        await bloc.authenticate(_email);
        await bloc.cancelSignIn();
        await bloc.authenticate(_email);
        confirmed.addAll(['new-2', 'new-3']);
        expect(await bloc.checkConfirmed(), isFalse);
        expect(bloc.tokenStatus, TokenStatus.created);
      });
    });

    test('works if nothing can be stored', () async {
      storedToken = null;
      await withBloc((bloc) async {
        writeFails = true;
        await bloc.authenticate(_email);
        expect(bloc.tokenStatus, TokenStatus.created);
        var changes = 0;
        bloc.addListener(() => changes++);
        confirmed.add('new-1');
        expect(await bloc.checkConfirmed(), isTrue);
        expect(bloc.tokenStatus, TokenStatus.confirmed);
        expect(changes, 1);
      });
    });

    test('a broken link does not sign out', () async {
      for (final pending in ['text', <String, Object>{}]) {
        storedToken = json.encode({
          ...json.decode(token(confirmed: true)) as Map<String, dynamic>,
          'pending': pending,
        });
        await withBloc((bloc) async {
          expect(await bloc.loadAccountEmail(), 'synthetic@example.com');
          expect(await bloc.checkConfirmed(), isTrue);
        });
      }
    });

    test('a mail which was marked before does not come back', () async {
      storedToken = token(confirmed: true);
      final accounts = server!;
      server = null;
      final marked = Completer<http.Response>();
      const id = '00000000-0000-4000-8000-000000000001';
      responses = {'/mailbox/message/$id/read': marked.future};
      respond = mails;
      await withBloc((bloc) async {
        final list = await bloc.loadMessageListMore();
        final marking = bloc.markMail(list.messages.single, isRead: true);
        await pumpEventQueue();

        server = (request) => request.url.path == '/mailbox/list'
            ? ok({'page': <String, Object>{}, 'data': <Object>[]})
            : accounts(request);
        await bloc.authenticate(_email);
        confirmed.add('new-1');
        await bloc.checkConfirmed();
        final loading = bloc.loadMessageListMore();
        marked.complete(http.Response('', 200));
        await marking;
        expect((await loading).messages, isEmpty);
        expect(bloc.messageList.value.messages, isEmpty);
      });
    });

    test('says why there is no email', () async {
      storedToken = null;
      Future<Object> refused(http.Response response) async {
        server = (_) => response;
        late Object result;
        await withBloc((bloc) async {
          try {
            await bloc.authenticate(_email);
            fail('sent');
          } catch (error) {
            result = error;
          }
          expect(bloc.tokenStatus, TokenStatus.none);
        });
        return result;
      }

      TypeMatcher<EmailRefusedException> reason(EmailRefusal reason) =>
          isA<EmailRefusedException>().having(
            (error) => error.reason,
            'reason',
            reason,
          );

      http.Response answer(int status, Object body) => http.Response(
        json.encode(body),
        status,
        headers: {'content-type': 'application/json'},
      );

      expect(
        await refused(answer(429, {'nextAt': '2026-01-01T18:00:00.000Z'})),
        reason(EmailRefusal.tooMany).having(
          (error) => error.nextAt,
          'nextAt',
          DateTime.utc(2026, 1, 1, 18),
        ),
      );
      expect(
        await refused(answer(403, <String, Object>{})),
        reason(EmailRefusal.notWanted),
      );
      expect(
        await refused(http.Response('', 400)),
        reason(EmailRefusal.invalid),
      );
      // From a proxy.
      expect(
        await refused(http.Response('<html></html>', 403)),
        isNot(isA<EmailRefusedException>()),
      );
      expect(
        await refused(http.Response('', 500)),
        isNot(isA<EmailRefusedException>()),
      );
    });
  });

  test('replaces what is just loading', () async {
    final results = [Completer<int>(), Completer<int>()];
    var loads = 0;
    final subject = LazyBehaviorSubject(() => results[loads++].future);
    final stream = subject.streamReloadable();
    subject.reset(0);
    results.first.complete(1);
    await pumpEventQueue();
    expect(stream.value, 0);

    // The next one who needs it loads again.
    subject.streamReloadable();
    results.last.complete(2);
    await pumpEventQueue();
    expect(stream.value, 2);
  });

  test('sends no request before the address is confirmed', () async {
    storedToken = token(confirmed: false);
    await withBloc((bloc) async {
      expect(await bloc.loadAccountEmail(), isNull);
      expect(requests, isEmpty);
    });
  });

  test('tells the version of a vault without downloading it', () async {
    storedToken = token(confirmed: true);
    await withBloc((bloc) async {
      final provider = AuthPassCloudProvider(helper: CloudStorageHelperMock())
        ..authPassCloudBloc = bloc;
      const fileInfo = {'id': 'synthetic', 'name': 'vault.kdbx'};
      respond = () => http.Response(
        json.encode({
          'fileToken': 'synthetic',
          'versionToken': 'v1',
          'name': 'vault.kdbx',
          'createdAt': '2026-01-01T00:00:00.000Z',
          'updatedAt': '2026-01-01T00:00:00.000Z',
          'readOnly': false,
          'size': 3,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
      expect(await provider.loadVersion(fileInfo), 'v1');
      expect(requests.single.url.path, '/filecloud/file/metadata');
      expect(
        provider.versionOf(
          FileContent(Uint8List(3), {
            'name': 'vault.kdbx',
            'fileToken': 'synthetic',
            'versionToken': 'v1',
          }),
        ),
        'v1',
      );
      // Saved by an old AuthPass.
      expect(provider.versionOf(FileContent(Uint8List(3))), isNull);

      respond = () => http.Response('', 401);
      await expectLater(
        provider.loadVersion(fileInfo),
        throwsA(isA<CloudSignInRequiredException>()),
      );
    });
  });

  test('a vault tells apart that the sign in is missing', () async {
    storedToken = null;
    await withBloc((bloc) async {
      final provider = AuthPassCloudProvider(helper: CloudStorageHelperMock())
        ..authPassCloudBloc = bloc;
      final entity = CloudStorageEntity(
        (b) => b
          ..id = 'synthetic'
          ..name = 'vault.kdbx'
          ..type = CloudStorageEntityType.file,
      );
      Future<Object?> save() => provider.saveEntity(entity, Uint8List(0), {
        'name': 'vault.kdbx',
        'fileToken': 'synthetic',
        'versionToken': 'synthetic',
      });

      respond = () => http.Response('', 401);
      final signInRequired = throwsA(isA<CloudSignInRequiredException>());
      await expectLater(save(), signInRequired);
      await expectLater(provider.loadEntity(entity), signInRequired);
      expect(requests, hasLength(2));

      respond = () => http.Response('', 409);
      await expectLater(save(), throwsA(isA<StorageConflictException>()));

      respond = () => http.Response('', 500);
      await expectLater(save(), throwsA(isNot(isA<StorageException>())));

      // The server has no other answer for a download.
      respond = () => http.Response('', 404);
      requests.clear();
      await expectLater(provider.loadEntity(entity), signInRequired);
      expect(requests, hasLength(1));
    });

    storedToken = token(confirmed: true);
    await withBloc((bloc) async {
      final provider = AuthPassCloudProvider(helper: CloudStorageHelperMock())
        ..authPassCloudBloc = bloc;
      final entity = CloudStorageEntity(
        (b) => b
          ..id = 'synthetic'
          ..name = 'vault.kdbx'
          ..type = CloudStorageEntityType.file,
      );
      respond = () => http.Response('', 404);

      // The server no longer accepts the token.
      responses['/email/status'] = http.Response('', 401);
      await expectLater(
        provider.loadEntity(entity),
        throwsA(isA<CloudSignInRequiredException>()),
      );

      // So the copy opens, and says that somebody has to sign in.
      Future<OfflineReason?> problem() => FileSourceCloudStorage(
        provider: provider,
        fileInfo: entity.toSimpleFileInfo(),
        uuid: 'synthetic',
      ).load().drain<OfflineReason?>().catchError(OfflineReason.of);
      expect(await problem(), OfflineReason.noAccess);
      respond = () => http.Response('', 503);
      expect(await problem(), OfflineReason.serverTrouble);
      respond = () => http.Response('', 404);

      // The file is really gone, or nobody knows better.
      for (final status in [
        http.Response(
          json.encode({'status': 'confirmed'}),
          200,
          headers: {'content-type': 'application/json'},
        ),
        http.Response('', 500),
      ]) {
        responses['/email/status'] = status;
        await expectLater(
          provider.loadEntity(entity),
          throwsA(isNot(isA<StorageException>())),
        );
      }
    });
  });

  test('signing in again forgets a sign-in the server refuses', () async {
    for (final (status, stays) in [(401, false), (503, true)]) {
      storedToken = token(confirmed: true);
      responses['/email/status'] = http.Response('', status);
      await withBloc((bloc) async {
        final provider = AuthPassCloudProvider(helper: CloudStorageHelperMock())
          ..authPassCloudBloc = bloc;
        await bloc.loadAccountEmail();
        var asked = 0;
        // Somebody closes the screen without signing in.
        final signedIn = await provider
            .startAuth<
              DummyUserAuthenticationPromptResult,
              AuthPassCloudAuthPromptData
            >((prompt) async {
              asked++;
              expect(provider.isAuthenticated, stays);
              prompt.result(null);
            });
        expect(asked, 1);
        expect(signedIn, stays);
      });
    }
  });

  group('an attachment', () {
    final content = utf8.encode('synthetic content');
    late AuthPassCloudProvider provider;
    late AuthPassExternalAttachment info;
    late Uint8List stored;

    http.Response jsonResponse(Object body) => http.Response(
      json.encode(body),
      200,
      headers: {'content-type': 'application/json'},
    );

    /// With an attachment which was uploaded before.
    Future<void> withAttachment(Future<void> Function() body) async {
      storedToken = token(confirmed: true);
      await withBloc((bloc) async {
        provider = AuthPassCloudProvider(helper: CloudStorageHelperMock())
          ..authPassCloudBloc = bloc;
        await bloc.loadAccountEmail();
        requests.clear();
        responses['/email/status'] = jsonResponse({'status': 'confirmed'});
        respond = () => jsonResponse({'attachmentToken': 'synthetic-id'});
        info = await provider.createAttachment(
          fileSource: FileSourceCloudStorage(
            provider: provider,
            fileInfo: const {
              'id': 'synthetic',
              'name': 'vault.kdbx',
              'fileToken': 'synthetic',
              'versionToken': 'synthetic',
            },
            uuid: 'synthetic',
          ),
          bytes: content,
        );
        stored = requests.single.bodyBytes;
        respond = () => http.Response.bytes(
          stored,
          200,
          headers: {'content-type': 'application/octet-stream'},
        );
        await body();
      });
    }

    AuthPassExternalAttachment changed(Map<String, Object?> values) =>
        AuthPassExternalAttachment.fromJson({
          ...json.decode(json.encode(info)) as Map<String, dynamic>,
          ...values,
        });

    Matcher throwsProblem(AttachmentProblem problem) => throwsA(
      isA<AttachmentUnavailableException>().having(
        (e) => e.problem,
        'problem',
        problem,
      ),
    );

    test('opens again, and the server learns no name', () async {
      await withAttachment(() async {
        expect(
          requests.single.headers.keys.map((name) => name.toLowerCase()),
          isNot(contains('filename')),
        );
        expect(await provider.loadAttachment(info), content);
        // From before there was a checksum.
        final old = changed({'sha256': null});
        expect(old.toJson(), isNot(contains('sha256')));
        expect(await provider.loadAttachment(old), content);
      });
    });

    test('is not opened if somebody has changed it', () async {
      await withAttachment(() async {
        stored = Uint8List.fromList(stored)..last ^= 1;
        await expectLater(
          provider.loadAttachment(info),
          throwsProblem(AttachmentProblem.changed),
        );
      });
    });

    test('without a checksum is not opened if it is cut off', () async {
      await withAttachment(() async {
        stored = Uint8List.sublistView(stored, 0, stored.length - 12);
        await expectLater(
          provider.loadAttachment(changed({'sha256': null})),
          throwsProblem(AttachmentProblem.changed),
        );
      });
    });

    test('with a damaged key does not show it', () async {
      await withAttachment(() async {
        for (final secret in ['not base64!', 'c2hvcnQ=']) {
          await expectLater(
            provider.loadAttachment(changed({'secret': secret})),
            throwsProblem(AttachmentProblem.changed),
          );
        }
      });
    });

    test('says if it is gone', () async {
      await withAttachment(() async {
        respond = () => http.Response('', 404);
        await expectLater(
          provider.loadAttachment(info),
          throwsProblem(AttachmentProblem.missing),
        );
      });
    });

    test('needs a sign in', () async {
      await withAttachment(() async {
        respond = () => http.Response('', 401);
        await expectLater(
          provider.loadAttachment(info),
          throwsA(isA<CloudSignInRequiredException>()),
        );
      });
    });

    test('of a newer version is not even loaded', () async {
      await withAttachment(() async {
        requests.clear();
        await expectLater(
          provider.loadAttachment(changed({'format': 'from the future'})),
          throwsProblem(AttachmentProblem.unknownFormat),
        );
        expect(requests, isEmpty);
      });
    });
  });

  test('lists the vaults, the last changed one first', () async {
    storedToken = token(confirmed: true);
    await withBloc((bloc) async {
      final provider = AuthPassCloudProvider(helper: CloudStorageHelperMock())
        ..authPassCloudBloc = bloc;
      Map<String, Object> vault(String name, String updatedAt) => {
        'fileToken': 'synthetic',
        'versionToken': 'synthetic',
        'name': name,
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': updatedAt,
        'size': 1,
        'readOnly': false,
      };
      responses['/filecloud/file'] = http.Response(
        json.encode({
          'files': [
            vault('old', '2026-02-01T00:00:00.000Z'),
            vault('new', '2026-04-01T00:00:00.000Z'),
            vault('older', '2026-01-01T00:00:00.000Z'),
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
      expect((await provider.listVaults()).map((vault) => vault.name), [
        'new',
        'old',
        'older',
      ]);

      responses['/filecloud/file'] = http.Response('', 401);
      await expectLater(
        provider.listVaults(),
        throwsA(isA<CloudSignInRequiredException>()),
      );
      server = (_) => throw http.ClientException('synthetic');
      await expectLater(
        provider.listVaults(),
        throwsA(isA<StorageUnreachableException>()),
      );
      // Nobody answers.
      server = null;
      responses['/filecloud/file'] = Completer<http.Response>().future;
      provider.listTimeout = const Duration(milliseconds: 10);
      await expectLater(
        provider.listVaults(),
        throwsA(isA<StorageUnreachableException>()),
      );
    });
  });

  test('tries again after a failed request', () async {
    storedToken = token(confirmed: true);
    final success = respond;
    respond = () => http.Response('', 500);
    await withBloc((bloc) async {
      await expectLater(bloc.loadAccountEmail(), throwsA(anything));
      respond = success;
      expect(await bloc.loadAccountEmail(), _email);
    });
  });
}
