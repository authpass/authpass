@TestOn('linux || mac-os')
library;

import 'dart:io';

import 'package:authpass/browser/linux/system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('chrome_polkit'));
  tearDown(() => root.deleteSync(recursive: true));

  String script(String name, String content) {
    final file = File(p.join(root.path, name))
      ..writeAsStringSync('#!/bin/sh\n$content\n');
    expect(Process.runSync('chmod', ['+x', file.path]).exitCode, 0);
    return file.path;
  }

  /// The exit codes of pkcheck: 0 approved, 1 refused, 2 would have to ask,
  /// 3 dismissed by the user.
  LinuxSystem polkit({int action = 0, required int silent, int asked = 0}) =>
      LinuxSystem(
        pkaction: script('pkaction', 'exit $action'),
        pkcheck: script(
          'pkcheck',
          'echo "\$@" >> "${root.path}/calls"\n'
              'case "\$*" in\n'
              '  *--allow-user-interaction*) exit $asked ;;\n'
              'esac\n'
              'exit $silent',
        ),
        subject: () => '1,2,3',
      );

  List<String> calls() => File(p.join(root.path, 'calls')).readAsLinesSync();

  test('needs the rule, and a polkit that asks', () async {
    expect(await polkit(silent: 2).canVerify(), 1);
    expect(await polkit(silent: 0).canVerify(), 0);
    expect(await polkit(action: 1, silent: 2).canVerify(), 0);
    expect(await LinuxSystem(pkaction: '/missing').canVerify(), 0);
  });

  test('can still be used later from a session in the background', () async {
    expect(await polkit(silent: 1).canVerify(), 1);
  });

  test('takes only an answer of the user for a check', () async {
    expect(await polkit(silent: 2).verify(1, ''), 1);
    const request = '--action-id app.authpass.chrome --process 1,2,3';
    expect(calls(), [request, '$request --allow-user-interaction']);
    for (final refused in [1, 2, 3]) {
      expect(await polkit(silent: 2, asked: refused).verify(1, ''), -1);
    }
  });

  test('does not accept an approval without a question', () async {
    expect(await polkit(silent: 0).verify(1, ''), -1);
    expect(calls(), hasLength(1));
  });

  test('does not ask after a cancellation', () async {
    final system = polkit(silent: 2);
    final result = system.verify(1, '');
    system.cancelVerification(1);
    expect(await result, -1);
    expect(calls(), hasLength(1));
    expect(await system.verify(2, ''), 1);
  });
}
