import 'dart:convert';
import 'dart:io';

import 'package:authpass/ui/screens/password_list.dart';
import 'package:flutter/widgets.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'chooser.dart';
import 'desktop_browser.dart';
import 'pairing.dart';
import 'presence.dart';

// Only the isolated synthetic test build runs this driver. Exercise the
// rendered controls through Flutter's pointer hit testing, including Cancel.
const smoke = bool.fromEnvironment('AUTHPASS_CHROME_TEST'); // NON-NLS
final _keys = <String, GlobalKey>{};

Key? smokeKey(String name) =>
    smoke ? _keys.putIfAbsent(name, () => GlobalKey()) : null;

/// Finds a widget of the open request. Its list is the one of AuthPass, which
/// knows nothing about this driver.
Element? _requested<T extends Widget>(bool Function(T widget) test) {
  Element? found;
  void visit(Element element, bool inside) {
    if (found != null) {
      return;
    }
    final widget = element.widget;
    if (inside && widget is T && test(widget)) {
      found = element;
      return;
    }
    element.visitChildren(
      (child) => visit(child, inside || widget is Chooser),
    );
  }

  visit(WidgetsBinding.instance.rootElement!, false);
  return found;
}

Element? _row(String username) => _requested<PasswordEntryTile>(
  (tile) =>
      tile.vm.entry.getString(KdbxKeyCommon.USER_NAME)?.getText() == username,
);

BuildContext? _context(String name) => switch (name) {
  _ when name.contains('@') => _row(name), // NON-NLS
  // The address of the website is selectable text, which never changes.
  'query' => _requested<EditableText>((it) => it.onChanged != null), // NON-NLS
  _ => _keys[name]?.currentContext,
};

Future<RenderBox> _rendered(String name) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await WidgetsBinding.instance.endOfFrame;
    final box = _context(name)?.findRenderObject();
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
  required void Function() showSettings,
  Future<void> Function()? comeBack,
  Future<void> Function()? closeSample,
  Future<void> Function()? reopenSample,
}) async {
  var pointer = 0;
  final commands = utf8.decoder.bind(stdin).transform(const LineSplitter());
  await for (final command in commands) {
    // Test both real helpers against the same running Linux app. Change the
    // selection only before pairing, as in the interactive browser picker.
    if (smoke &&
        Platform.isLinux &&
        DesktopBrowser.firefox.available &&
        (command == 'select-chrome' || command == 'select-firefox')) {
      if (demo.profile != null || demo.busy || demo.saving || !demo.locked) {
        exit(9);
      }
      demo.browser = command == 'select-chrome'
          ? DesktopBrowser.chrome
          : DesktopBrowser.firefox;
      stdout.writeln(command);
      continue;
    }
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
      if (label.data!.replaceAll(' ', '') != command.substring(8)) {
        exit(3);
      }
      stdout.writeln('matched');
      continue;
    }
    if (command == 'check-personal') {
      await _rendered('personal@example.com');
      if (demo.label(demo.databases.keys.single) != Database.personal.label ||
          _row('work@example.com') != null ||
          _row('shared@example.com') != null ||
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
      final field = _context('query')!.widget as EditableText;
      final query = command.substring(6);
      field.controller.text = query;
      field.onChanged!(query);
      await WidgetsBinding.instance.endOfFrame;
      continue;
    }
    if (command == 'wait-for-confirmation') {
      await _rendered('once');
      stdout.writeln('confirm');
      continue;
    }
    if (demo.pending == null) {
      // Nothing has brought AuthPass to the front, so a person has to.
      await comeBack?.call();
    }
    if (command == 'lock' || command == 'disconnect') {
      showSettings();
      await WidgetsBinding.instance.endOfFrame;
    }
    if (command.contains('@') || command.startsWith('passkey-')) {
      // Both ignore clicks at first, see Chooser and PasskeyScreen.
      await _rendered(command);
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    await _rendered(command);
    // The settings scroll in a small window.
    await Scrollable.ensureVisible(
      _context(command)!,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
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
