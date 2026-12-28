import 'package:authpass/utils/logging_utils.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';

const _formatter = ConsoleLogFormatter(DefaultLogRecordFormatter());

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('design.codeux.file_picker_writable');

  test('a link reaches its handler, but not the console', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Logger.root.level = Level.ALL;
    final lines = <String>[];
    final subscription = Logger.root.onRecord.listen(
      (record) => lines.add(_formatter.format(record)),
    );
    addTearDown(subscription.cancel);

    final links = <Uri>[];
    FilePickerWritable().init().registerUriHandler((uri) {
      links.add(uri);
      return true;
    });
    const link = 'authpass://links/app/oauth/code?code=sample-code&state=x';
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('handleUri', link)),
      (_) {},
    );

    expect(links, [Uri.parse(link)]);
    expect(lines, contains(contains('handleUri <private>')));
    expect(lines.join('\n'), isNot(contains('sample-code')));
  });

  test('other messages stay as they are', () {
    final record = LogRecord(Level.FINE, 'handleUri(test)', 'other');
    expect(
      _formatter.format(record),
      const DefaultLogRecordFormatter().format(record),
    );
  });
}
