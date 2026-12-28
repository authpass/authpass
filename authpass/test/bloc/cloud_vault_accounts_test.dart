import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';

import '../util/memory_cloud_helper.dart';
import '../util/test_util.dart';

const _alex = (id: '00000000-0000-4000-8000-000000000001', name: 'alex');
const _sam = (id: '00000000-0000-4000-8000-000000000002', name: 'sam');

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

/// AuthPass Cloud with two accounts, whose keys are their names.
class _Server {
  /// The vaults, with the name of their account.
  final vaults = <String, String>{};

  /// The codes which open a vault without an account.
  final shareCodes = <String>{};

  final addresses = {
    for (final user in [_alex, _sam]) ...{
      user.name: '${user.name}@example.com',
    },
  };

  /// What a new vault gets.
  String? createdId;

  /// Whether it tells the id of an account.
  bool knowsIds = true;
  bool isDown = false;

  /// The next vaults are sent after this.
  Future<void>? delay;
  final paths = <String>[];

  static http.Response _json(Object data) => http.Response(
    json.encode(data),
    200,
    headers: {'content-type': 'application/json'},
  );

  static Map<String, Object> _file(String id) => {
    'fileToken': id,
    'versionToken': 'v1',
    'name': 'vault.kdbx',
    'createdAt': '2026-01-01T00:00:00.000Z',
    'updatedAt': '2026-01-01T00:00:00.000Z',
    'readOnly': false,
    'size': 3,
  };

  http.Response answer(http.Request request) {
    paths.add(request.url.path);
    if (isDown) {
      throw http.ClientException('synthetic');
    }
    final name = request.headers['authorization']?.split(' ').last;
    final user = [
      _alex,
      _sam,
    ].where((user) => user.name == name).firstOrNull;
    switch (request.url.path) {
      case '/user':
        return _json({
          if (knowsIds) ...{'id': user!.id},
          'emails': [
            {
              'address': addresses[name],
              'confirmedAt': '2026-01-01T00:00:00.000Z',
            },
          ],
        });
      // From before there were codes.
      case '/user/signin':
        return http.Response('', 404);
      case '/user/register':
        return _json({
          'userUuid': _sam.id,
          'authToken': _sam.name,
          'status': 'created',
        });
      case '/email/status':
        return _json({'status': 'confirmed'});
      case '/filecloud/file' when request.method == 'GET':
        return _json({
          'files': [
            for (final MapEntry(key: id, value: owner) in vaults.entries) ...[
              if (owner == name) ...[_file(id)],
            ],
          ],
        });
      case '/filecloud/file':
        return createdId == null
            ? http.Response('', 404)
            : _json({'fileToken': createdId!, 'versionToken': 'v1'});
      case '/filecloud/file/retrieve' || '/filecloud/file/metadata':
        final id = (json.decode(request.body) as Map)['fileToken'] as String;
        if (vaults[id] != name && !shareCodes.contains(id)) {
          return http.Response('', 404);
        }
        return request.url.path.endsWith('metadata')
            ? _json(_file(id))
            : http.Response.bytes(
                [1, 2, 3],
                200,
                headers: {
                  'content-type': 'application/octet-stream',
                  'etag': 'v1',
                },
              );
    }
    return http.Response('', 200);
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('biometric_storage');
  const storageName = 'AuthPassCloudVaults';

  late Map<String, String> stored;
  late bool storageFails;
  late _Server server;
  late List<LogRecord> logs;

  setUp(() {
    stored = {};
    storageFails = false;
    server = _Server()..vaults['vault'] = _sam.name;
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
      if (storageFails && name.endsWith(storageName)) {
        throw PlatformException(code: 'test');
      }
      switch (call.method) {
        case 'read':
          return stored[name];
        case 'write':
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
      expect(
        logs.map((log) => '${log.message} ${log.error}'),
        everyElement(isNot(contains('@example.com'))),
      );
    });
  });

  String? accounts() => stored[storageName];

  /// AuthPass after a start, while [user] is signed in.
  Future<void> runAs(
    ({String id, String name}) user,
    Future<void> Function(AuthPassCloudBloc bloc, AuthPassCloudProvider cloud)
    body,
  ) async {
    stored['AuthPassCloud'] = json.encode({
      'authToken': user.name,
      'isConfirmed': true,
      'createdAt': '2026-01-01T00:00:00.000Z',
    });
    await http.runWithClient(
      () async {
        final bloc = AuthPassCloudBloc(
          env: _Env(),
          featureFlags: FeatureFlags(
            (b) => b
              ..authpassCloud = true
              ..authpassCloudUri = 'https://cloud.example.com/',
          ),
        );
        await bloc.client;
        await body(
          bloc,
          AuthPassCloudProvider(helper: MemoryCloudHelper())
            ..authPassCloudBloc = bloc,
        );
        await pumpEventQueue();
        bloc.dispose();
      },
      () => MockClient((request) async {
        final answer = server.answer(request);
        if (request.url.path.startsWith('/filecloud')) {
          await server.delay;
        }
        return answer;
      }),
    );
  }

  Map<String, String?> info(String id) => {'id': id, 'name': 'vault.kdbx'};

  FileSourceCloudStorage source(AuthPassCloudProvider cloud, String id) =>
      FileSourceCloudStorage(
        provider: cloud,
        fileInfo: info(id),
        uuid: 'uuid-$id',
      );

  Future<void> load(AuthPassCloudProvider cloud, [String id = 'vault']) async {
    await cloud.loadFile(info(id));
    await pumpEventQueue();
  }

  test('a vault of another account tells whose it is', () async {
    await runAs(_sam, (_, cloud) => load(cloud));
    await runAs(_alex, (_, cloud) async {
      final vault = source(cloud, 'vault');
      final notThere = throwsA(isA<StorageOtherAccountException>());
      await expectLater(vault.load().drain<void>(), notThere);
      await expectLater(vault.loadVersion(), notThere);
      await expectLater(
        vault.write(Uint8List(3), {
          'name': 'vault.kdbx',
          'fileToken': 'vault',
          'versionToken': 'v1',
        }),
        notThere,
      );
      expect(
        OfflineReason.of(StorageOtherAccountException(vault)),
        OfflineReason.otherAccount,
      );
      final account = await cloud.loadFileAccount(vault.fileInfo);
      expect(account.owner, 'sam@example.com');
      expect(account.current, 'alex@example.com');
      expect(account.isGone, isFalse);
    });
  });

  test('knows only the address which was there last', () async {
    await runAs(_sam, (_, cloud) => load(cloud));
    server.addresses[_sam.name] = 'new@example.com';
    await runAs(_sam, (bloc, _) => bloc.loadAccountEmail());
    await runAs(_alex, (_, cloud) async {
      final account = await cloud.loadFileAccount(info('vault'));
      expect(account.owner, 'new@example.com');
    });
  });

  test('without knowing the account it is only not there', () async {
    await runAs(_alex, (_, cloud) async {
      await expectLater(
        cloud.loadFile(info('vault')),
        throwsA(isA<FileNotInAccountException>()),
      );
      final account = await cloud.loadFileAccount(info('vault'));
      expect(account.owner, isNull);
      expect(account.current, 'alex@example.com');
      expect(account.isGone, isFalse);
    });
  });

  test('a vault which was deleted belongs to nobody else', () async {
    await runAs(_sam, (_, cloud) async {
      await load(cloud);
      server.vaults.clear();
      await expectLater(
        cloud.loadFile(info('vault')),
        throwsA(isA<FileNotInAccountException>()),
      );
      expect((await cloud.loadFileAccount(info('vault'))).isGone, isTrue);
    });
  });

  test('a share code does not depend on the account', () async {
    server.shareCodes.addAll({'first', 'second'});
    await runAs(_alex, (_, cloud) async {
      await cloud.loadFromShareToken(token: 'first');
      // Opened with an older version of AuthPass.
      await load(cloud, 'second');
      server.shareCodes.clear();
      for (final code in ['first', 'second']) {
        await expectLater(
          cloud.loadFile(info(code)),
          throwsA(isNot(isA<FileNotInAccountException>())),
        );
      }
    });
    expect(accounts(), isNot(contains('alex')));
  });

  test('asks only once whose vault it is', () async {
    for (var i = 0; i < 2; i++) {
      await runAs(_sam, (_, cloud) async {
        await load(cloud);
        await load(cloud);
      });
    }
    expect(server.paths.where((path) => path == '/filecloud/file').length, 1);
  });

  test('knows nothing if the server does not tell ids', () async {
    server.knowsIds = false;
    await runAs(_sam, (_, cloud) => load(cloud));
    expect(accounts(), isNull);
  });

  test('forgets a vault which nobody wants here any more', () async {
    server.vaults['other'] = _sam.name;
    await runAs(_sam, (_, cloud) async {
      await load(cloud);
      await load(cloud, 'other');
      await source(cloud, 'other').deleteCache();
      expect(accounts(), contains('sam@example.com'));
      await source(cloud, 'vault').deleteCache();
      expect(accounts(), isNull);
    });
  });

  test('forgets the address of a deleted account', () async {
    await runAs(_sam, (bloc, cloud) async {
      await load(cloud);
      await bloc.forgetLastEmail();
      expect(accounts(), isNot(contains('@')));
    });
    await runAs(_alex, (_, cloud) async {
      final account = await cloud.loadFileAccount(info('vault'));
      expect(account.owner, isNull);
      expect(account.isGone, isFalse);
    });
  });

  test('never replaces what can not be read', () async {
    await runAs(_sam, (_, cloud) => load(cloud));
    final before = accounts();
    storageFails = true;
    server.vaults['other'] = _sam.name;
    await runAs(_sam, (_, cloud) async {
      await load(cloud, 'other');
      storageFails = false;
      expect(accounts(), before);
      // The next change adds to it.
      await load(cloud, 'other');
    });
    expect(accounts(), contains('"vault"'));
  });

  for (final malformed in ['{', '[]', '{"vaults": 1}']) {
    test('replaces something malformed: $malformed', () async {
      stored[storageName] = malformed;
      await runAs(_sam, (_, cloud) => load(cloud));
      expect(accounts(), contains('"vault"'));
    });
  }

  test('nobody else has it as long as the account is not known', () async {
    await runAs(_sam, (_, cloud) => load(cloud));
    await runAs(_alex, (_, cloud) async {
      server.isDown = true;
      final account = await cloud.loadFileAccount(info('vault'));
      expect(account.owner, isNull);
      expect(account.current, isNull);
      expect(account.isGone, isFalse);
    });
  });

  test('a new account with the same address is not the one before', () async {
    await runAs(_sam, (_, cloud) => load(cloud));
    server.addresses[_alex.name] = server.addresses[_sam.name]!;
    await runAs(_alex, (_, cloud) async {
      final account = await cloud.loadFileAccount(info('vault'));
      expect(account.owner, isNull);
      expect(account.isGone, isFalse);
    });
  });

  for (final isNew in [true, false]) {
    test('another account can sign in meanwhile (new vault: $isNew)', () async {
      server.vaults['vault'] = _alex.name;
      final gate = Completer<void>();
      server
        ..delay = gate.future
        ..createdId = 'vault';
      await runAs(_alex, (bloc, cloud) async {
        final done = isNew
            ? cloud.createEntity(
                CloudStorageSelectorSaveResult(null, 'vault.kdbx'),
                Uint8List(3),
              )
            : cloud.loadFile(info('vault'));
        await pumpEventQueue();
        await bloc.authenticate('sam@example.com');
        expect(await bloc.checkConfirmed(), isTrue);
        gate.complete();
        await done;
        await pumpEventQueue();
        expect(accounts(), isNull);
      });
    });
  }
}
