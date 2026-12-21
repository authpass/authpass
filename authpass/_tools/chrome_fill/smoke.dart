import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

// Only the isolated synthetic test build runs this driver. Exercise the
// rendered controls through Flutter's pointer hit testing, including Cancel.
final smoke = Platform.environment['DEMO_SMOKE'] == '1';
final _keys = <String, GlobalKey>{};

Key? smokeKey(String name) =>
    smoke ? _keys.putIfAbsent(name, () => GlobalKey()) : null;

Future<RenderBox> _rendered(String name) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await WidgetsBinding.instance.endOfFrame;
    final box = _keys[name]?.currentContext?.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize && !box.size.isEmpty) {
      return box;
    }
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
  exit(2);
}

Future<void> startDriver() async {
  var pointer = 0;
  final commands = utf8.decoder.bind(stdin).transform(const LineSplitter());
  await for (final command in commands) {
    if (command == 'wait-for-confirmation') {
      await _rendered('once');
      stdout.writeln('confirm');
      continue;
    }
    final box = await _rendered(command);
    final center = box.localToGlobal(box.size.center(Offset.zero));
    final binding = WidgetsBinding.instance;
    binding.handlePointerEvent(
      PointerDownEvent(pointer: ++pointer, position: center),
    );
    binding.handlePointerEvent(
      PointerUpEvent(pointer: pointer, position: center),
    );
  }
}
