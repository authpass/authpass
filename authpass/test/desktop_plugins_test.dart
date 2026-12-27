import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The plugins in the list which Flutter writes before each build.
List<String> _pluginsOf(String platform) {
  final file = File('$platform/flutter/generated_plugins.cmake');
  final list = RegExp(
    r'FLUTTER_PLUGIN_LIST\n(.*?)\)',
    dotAll: true,
  ).firstMatch(file.readAsStringSync().replaceAll('\r', ''))!;
  return list.group(1)!.trim().split(RegExp(r'\s+'));
}

/// The desktop apps link every plugin, so they don't start without the
/// libraries of each. Before adding one here, check that all of our users have
/// them: `objdump -p` lists them. See also empty_plugins/README.md.
void main() {
  test('Linux links no other plugins', () {
    expect(
      _pluginsOf('linux'),
      unorderedEquals([
        'biometric_storage',
        'file_selector_linux',
        'open_file_linux',
        'url_launcher_linux',
        'window_manager',
      ]),
    );
  });

  test('Windows links no other plugins', () {
    expect(
      _pluginsOf('windows'),
      unorderedEquals([
        'file_selector_windows',
        'url_launcher_windows',
        'share_plus',
        'window_manager',
        'winsparkle_flutter',
      ]),
    );
  });
}
