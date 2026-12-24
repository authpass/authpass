import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'pairing.dart';
import 'presence.dart';

// Only the isolated synthetic test build runs this driver. Exercise the
// rendered controls through Flutter's pointer hit testing, including Cancel.
const smoke = bool.fromEnvironment('AUTHPASS_CHROME_TEST'); // NON-NLS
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

@NonNls
Future<void> startDriver(
  Demo demo, {
  Future<void> Function()? closeSample,
  Future<void> Function()? reopenSample,
}) async {
  var pointer = 0;
  final commands = utf8.decoder.bind(stdin).transform(const LineSplitter());
  await for (final command in commands) {
    if (command == 'enable-fixture' || command == 'disable-fixture') {
      final enabled = command == 'enable-fixture';
      for (var i = 0; i < 100 && demo.busy; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      demo.setOtherSites(enabled);
      if (demo.otherSites != enabled) {
        exit(8);
      }
      stdout.writeln(command);
      continue;
    }
    if (command.startsWith('simulate ')) {
      await demoChannel.invokeMethod<void>(
        'simulate',
        command.substring(9),
      );
      stdout.writeln('simulated');
      continue;
    }
    if (command == 'wait-for-chrome') {
      await _rendered('waiting');
      stdout.writeln('waiting');
      continue;
    }
    if (command.startsWith('compare ')) {
      await _rendered('comparison');
      final label = _keys['comparison']!.currentWidget! as Text;
      if (label.data != command.substring(8)) {
        exit(3);
      }
      stdout.writeln('matched');
      continue;
    }
    if (command == 'check-personal') {
      await _rendered('personal@example.com');
      if (demo.label(demo.databases.keys.single) != Database.personal.label ||
          _keys['work@example.com']?.currentContext != null ||
          _keys['shared@example.com']?.currentContext != null ||
          demo.pending!.entries.length != 2) {
        exit(4);
      }
      stdout.writeln('scoped');
      continue;
    }
    if (command == 'close-sample') {
      if (closeSample == null) {
        demo.databases.values.single.dispose();
      } else {
        await closeSample();
      }
      continue;
    }
    if (command == 'reopen-sample' && reopenSample != null) {
      await reopenSample();
      await WidgetsBinding.instance.endOfFrame;
      if (!demo.requestedUnlock || !demo.locked) {
        exit(7);
      }
      stdout.writeln('reopened');
      continue;
    }
    if (command == 'wait-for-reset') {
      await _rendered('start');
      stdout.writeln('idle');
      continue;
    }
    if (command == 'wait-locked' ||
        command == 'wait-requested' ||
        command == 'wait-reset') {
      final state = command.substring(5);
      await _rendered(state);
      if (!demo.locked || demo.pending != null || demo.databases.isNotEmpty) {
        exit(5);
      }
      stdout.writeln(state);
      continue;
    }
    if (command == 'wait-every') {
      for (var i = 0; i < 100 && demo.saving; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      if (demo.saving ||
          demo.storageError ||
          demo.profile?.presence.frequency != Frequency.every) {
        exit(6);
      }
      stdout.writeln('every');
      continue;
    }
    if (command.startsWith('query ')) {
      await _rendered('query');
      final field = _keys['query']!.currentWidget! as TextField;
      field.controller!.text = command.substring(6);
      await WidgetsBinding.instance.endOfFrame;
      continue;
    }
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
