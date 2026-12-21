import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

// Only the isolated synthetic test build runs this driver. Exercise the
// rendered controls through Flutter's pointer hit testing, including Cancel.
final smoke = Platform.environment['DEMO_SMOKE'] == '1';
final _keys = <String, GlobalKey>{};

Key? smokeKey(String name) =>
    smoke ? _keys.putIfAbsent(name, () => GlobalKey()) : null;

void startDriver() {
  var pointer = 0;
  utf8.decoder.bind(stdin).transform(const LineSplitter()).listen((
    command,
  ) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      final box = _keys[command]?.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        final center = box.localToGlobal(box.size.center(Offset.zero));
        final binding = WidgetsBinding.instance;
        binding.handlePointerEvent(
          PointerDownEvent(pointer: ++pointer, position: center),
        );
        binding.handlePointerEvent(
          PointerUpEvent(pointer: pointer, position: center),
        );
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    exit(2);
  });
}
