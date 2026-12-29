import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import '../desktop_browser.dart';

/// Tells the selected browser where the helper is. It reads a fixed name, so
/// only one copy of AuthPass can be registered.
class HostRegistration {
  HostRegistration(
    this.directory,
    this.environment, [
    this.browser = DesktopBrowser.chrome,
  ]);

  final DesktopBrowser browser;

  /// Of this copy of AuthPass.
  final String directory;
  final Map<String, String> environment;

  @NonNls
  static const _name = 'app.authpass.demo.json';

  bool get _firefox => browser == DesktopBrowser.firefox;

  @NonNls
  String get _helper =>
      p.join(directory, _firefox ? 'authpass-firefox' : 'authpass-bridge');

  /// The selected browser's per-user native messaging manifest.
  @NonNls
  File get file {
    if (_firefox) {
      final home = environment['HOME'];
      if (home == null || !p.isAbsolute(home)) {
        throw const FormatException();
      }
      return File(
        p.join(home, browser.linuxProfile, 'native-messaging-hosts', _name),
      );
    }
    final configuration = [
      environment['CHROME_CONFIG_HOME'],
      environment['XDG_CONFIG_HOME'],
    ].nonNulls.where(p.isAbsolute).firstOrNull;
    return File(
      p.join(
        configuration ?? p.join(environment['HOME']!, '.config'),
        browser.linuxProfile,
        'NativeMessagingHosts',
        _name,
      ),
    );
  }

  /// 1 is this copy, 2 a stale one, 3 none. 0 is an error or another copy.
  @NonNls
  int status() {
    try {
      final type = FileSystemEntity.typeSync(file.path, followLinks: !_firefox);
      if (type == FileSystemEntityType.notFound) {
        return 3;
      }
      if (type != FileSystemEntityType.file) {
        return 0;
      }
      final data = jsonDecode(file.readAsStringSync());
      if (data is! Map<String, dynamic>) {
        return 0;
      }
      if (_firefox) {
        final ours = switch (data) {
          {
            'name': 'app.authpass.demo',
            'description': String(),
            'path': String(),
            'type': 'stdio',
            'allowed_extensions': ['autofill@authpass.app'],
          } =>
            data.length == 5,
          _ => false,
        };
        if (!ours) {
          return 0;
        }
      }
      final path = data['path'];
      if (path is! String || !p.isAbsolute(path)) {
        return 0;
      }
      if (_firefox && p.basename(path) != 'authpass-firefox') {
        return 0;
      }
      if (path == _helper) {
        return 1;
      }
      // Another copy that is still there keeps its registration.
      return File(path).existsSync() ||
              File(p.join(p.dirname(path), _name)).existsSync()
          ? 0
          : 2;
    } on IOException {
      return 0;
    } on FormatException {
      return 0;
    }
  }

  /// 0 registers, 1 removes only this copy, 2 repairs a stale registration.
  /// Returns 1 if that worked and 2 if the registration is stale.
  @NonNls
  int update(int operation) {
    final status = this.status();
    try {
      if (operation == 1) {
        if (status == 1) {
          file.deleteSync();
        }
        return status == 1 || status == 3 ? 1 : 0;
      }
      if (status == 0 || !File(_helper).existsSync()) {
        return 0;
      }
      if (status == 2 && operation != 2) {
        return 2;
      }
      final manifest = _firefox
          ? <String, dynamic>{
              'name': 'app.authpass.demo',
              'description': 'AuthPass for Firefox',
              'type': 'stdio',
              'allowed_extensions': ['autofill@authpass.app'],
            }
          : jsonDecode(File(p.join(directory, _name)).readAsStringSync())
                as Map<String, dynamic>;
      // Both browser families need an absolute path on Linux.
      manifest['path'] = _helper;
      file.parent.createSync(recursive: true);
      // The browser must never find half of it.
      File('${file.path}.$pid')
        ..writeAsStringSync(jsonEncode(manifest), flush: true)
        ..renameSync(file.path);
      return 1;
    } on IOException {
      return 0;
    } on FormatException {
      return 0;
    }
  }
}
