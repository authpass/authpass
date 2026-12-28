import 'dart:io';

import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/utils/predefined_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

void main() {
  test('screens take their icons from AppIcons', () {
    final other = RegExp(r'(?<!\w)(Icons|CupertinoIcons)\.\w+');
    final uses = [
      for (final file in Directory('lib').listSync(recursive: true)) ...[
        if (file is File && file.path.endsWith('.dart')) ...[
          for (final line in file.readAsLinesSync()) ...[
            if (!line.trimLeft().startsWith('//') && other.hasMatch(line)) ...[
              '${file.path}: ${line.trim()}',
            ],
          ],
        ],
      ],
    ];
    expect(uses, isEmpty);
  });

  test('every icon of the file format has a picture', () {
    expect(PredefinedIcons.icons, hasLength(KdbxIcon.values.length));
    expect(
      PredefinedIcons.iconFor(KdbxIcon.values.first),
      isA<IconDataWrapper>(),
    );
  });
}
