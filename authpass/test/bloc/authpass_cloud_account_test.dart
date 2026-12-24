import 'dart:convert';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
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
  late List<http.Request> requests;
  late http.Response Function() respond;

  setUp(() {
    requests = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'init':
          return true;
        case 'read':
          return storedToken;
        case 'delete':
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
          return respond();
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

  test('sends no request before the address is confirmed', () async {
    storedToken = token(confirmed: false);
    await withBloc((bloc) async {
      expect(await bloc.loadAccountEmail(), isNull);
      expect(requests, isEmpty);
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
