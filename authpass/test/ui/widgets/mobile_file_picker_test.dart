import 'dart:io';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/ui/widgets/mobile_file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  const channel = MethodChannel('design.codeux.file_picker_writable');
  const events = MethodChannel('design.codeux.file_picker_writable/events');
  const uri = 'content://synthetic/document/chosen';
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Directory directory;
  late AndroidCredentialLock lock;
  late VoidCallback whilePicking;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('mobile_file_picker');
    lock = AndroidCredentialLock();
    whilePicking = () {};
    messenger.setMockMethodCallHandler(events, (_) async => null);
    messenger.setMockMethodCallHandler(channel, (call) async {
      whilePicking();
      final file = File('${directory.path}/copy')..writeAsBytesSync([1, 2]);
      return {
        'path': file.path,
        'identifier': uri,
        'persistable': 'true',
        'uri': uri,
        'fileName': 'synthetic.kdbx',
      };
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(events, null);
    lock.dispose();
    directory.deleteSync(recursive: true);
  });

  Future<(PickedDocument?, List<String>)> pick(WidgetTester tester) async {
    await tester.pumpWidget(
      ListenableProvider<AndroidCredentialLock?>.value(
        value: lock,
        child: const SizedBox(),
      ),
    );
    final context = tester.element(find.byType(SizedBox));
    final done = <String>[];
    final picked = await tester.runAsync(
      () => MobileFilePicker(context).pick(
        context,
        onDone: (info) async => done.add(info.identifier),
      ),
    );
    return (picked, done);
  }

  testWidgets('tells once the file was read', (tester) async {
    final (picked, done) = await pick(tester);
    expect(picked?.bytes, [1, 2]);
    expect(done, [uri]);
  });

  testWidgets('also tells if a lock made it useless', (tester) async {
    whilePicking = () => lock.reset(forFilePicker: false, hasVault: true);
    final (picked, done) = await pick(tester);
    expect(picked, isNull);
    expect(done, [uri]);
  });
}
