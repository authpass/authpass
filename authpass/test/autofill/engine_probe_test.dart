import 'package:authpass/autofill/engine_probe.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:rxdart/rxdart.dart';

import '../util/test_util.mocks.dart';

class _Files extends Fake implements OpenedKdbxFiles {
  _Files(this.length);

  @override
  final int length;
}

void main() {
  testWidgets('probe replies from the live bloc and stops after disposal', (
    tester,
  ) async {
    const channel = MethodChannel('app.authpass/autofill_probe/v1');
    final messenger = tester.binding.defaultBinaryMessenger;
    final updates = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      updates.add(call);
      return null;
    });
    final files = BehaviorSubject<OpenedKdbxFiles>.seeded(_Files(0));
    final bloc = MockKdbxBloc();
    when(bloc.openedFilesChanged).thenAnswer((_) => files);
    when(bloc.openedFiles).thenAnswer((_) => files.value);

    Future<Object?> ping(int seq) async {
      final response = await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('ping', seq)),
        null,
      );
      return response == null ? null : channel.codec.decodeEnvelope(response);
    }

    final probe = AndroidEngineProbe(bloc);
    await tester.pump();
    expect(await ping(1), [1, tester.binding.lifecycleState?.name, false]);
    files.add(_Files(1));
    await tester.pump();
    files.add(_Files(2));
    await tester.pump();
    expect(await ping(2), [2, tester.binding.lifecycleState?.name, true]);
    files.add(_Files(0));
    await tester.pump();
    expect(await ping(3), [3, tester.binding.lifecycleState?.name, false]);
    expect(updates.map((call) => call.method), everyElement('ready'));
    expect(updates.map((call) => call.arguments), [false, true, false]);
    probe.dispose();
    expect(await ping(4), isNull);
    expect(files.hasListener, isFalse);
    await files.close();
  });
}
