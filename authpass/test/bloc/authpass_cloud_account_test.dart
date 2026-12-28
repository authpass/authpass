import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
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
  late bool deleteFails;
  late List<http.Request> requests;
  late FutureOr<http.Response> Function() respond;
  late Map<String, FutureOr<http.Response>> responses;
  http.Response Function(http.Request request)? server;

  setUp(() {
    requests = [];
    responses = {};
    server = null;
    deleteFails = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'init':
          return true;
        case 'read':
          return storedToken;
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
      expect(mailboxes.value.mailboxes, isEmpty);
      expect(status.value, isNull);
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
