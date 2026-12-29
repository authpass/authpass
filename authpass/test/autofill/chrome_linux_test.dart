import 'dart:convert';
import 'dart:io';

import 'package:authpass/browser/desktop_browser.dart';
import 'package:authpass/browser/linux/registration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('chrome_linux'));
  tearDown(() => root.deleteSync(recursive: true));

  HostRegistration install(String name) {
    final directory = Directory(p.join(root.path, name))..createSync();
    File(p.join(directory.path, 'authpass-bridge')).createSync();
    File(p.join(directory.path, 'app.authpass.demo.json')).writeAsStringSync(
      jsonEncode({
        'name': 'app.authpass.demo',
        'path': 'authpass-bridge',
        'allowed_origins': ['chrome-extension://test/'],
      }),
    );
    return HostRegistration(directory.path, {'HOME': root.path});
  }

  test('Firefox uses only the Mozilla path and its own executable', () {
    final chrome = install('a')..update(0);
    final firefox = HostRegistration(chrome.directory, {
      'HOME': root.path,
      'CHROME_CONFIG_HOME': p.join(root.path, 'elsewhere'),
    }, DesktopBrowser.firefox);
    expect(firefox.update(0), 0);
    final helper = File(p.join(chrome.directory, 'authpass-firefox'));
    helper.createSync();
    expect(firefox.update(0), 1);
    expect(
      firefox.file.path,
      p.join(
        root.path,
        '.mozilla/native-messaging-hosts/app.authpass.demo.json',
      ),
    );
    final manifest = jsonDecode(firefox.file.readAsStringSync()) as Map;
    expect(manifest['path'], helper.path);
    expect(manifest['allowed_extensions'], ['autofill@authpass.app']);
    expect(manifest.containsKey('allowed_origins'), isFalse);
    expect(firefox.update(1), 1);
    expect(firefox.status(), 3);
    expect(chrome.status(), 1);
  });

  test('Firefox leaves malformed and foreign manifests untouched', () {
    final chrome = install('a');
    final host = HostRegistration(
      chrome.directory,
      chrome.environment,
      DesktopBrowser.firefox,
    );
    File(p.join(chrome.directory, 'authpass-firefox')).createSync();
    expect(host.update(0), 1);
    final valid =
        jsonDecode(host.file.readAsStringSync()) as Map<String, dynamic>;
    for (final manifest in [
      for (final key in [
        'name',
        'description',
        'path',
        'type',
        'allowed_extensions',
      ]) ...[
        {...valid}..remove(key),
      ],
      {...valid, 'name': 'another.host'},
      {...valid, 'description': 42},
      {...valid, 'unknown': true},
      {...valid, 'type': 'unknown'},
      {...valid, 'allowed_extensions': 'autofill@authpass.app'},
      {
        ...valid,
        'allowed_extensions': ['other@example.org'],
      },
      {
        ...valid,
        'allowed_extensions': ['autofill@authpass.app', 'other'],
      },
      {...valid, 'allowed_origins': []},
      {...valid, 'path': p.join(root.path, 'foreign')},
    ]) {
      final contents = jsonEncode(manifest);
      host.file.writeAsStringSync(contents);
      expect(host.status(), 0);
      for (final operation in [0, 1, 2]) {
        expect(host.update(operation), 0);
        expect(host.file.readAsStringSync(), contents);
      }
    }
  });

  test('registers Edge and Brave independently of Chrome', () {
    final chrome = install('a');
    final edge = HostRegistration(
      chrome.directory,
      chrome.environment,
      DesktopBrowser.edge,
    );
    final brave = HostRegistration(
      chrome.directory,
      chrome.environment,
      DesktopBrowser.brave,
    );
    expect(
      edge.file.path,
      endsWith('/microsoft-edge/NativeMessagingHosts/app.authpass.demo.json'),
    );
    expect(
      brave.file.path,
      endsWith(
        '/BraveSoftware/Brave-Browser/NativeMessagingHosts/app.authpass.demo.json',
      ),
    );
    expect(edge.update(0), 1);
    expect(brave.update(0), 1);
    expect(edge.update(1), 1);
    expect(edge.status(), 3);
    expect(brave.status(), 1);
    expect(chrome.status(), 3);
  });

  test('registers and removes itself', () {
    final host = install('a');
    expect(host.status(), 3);
    expect(host.update(0), 1);
    expect(host.status(), 1);
    expect(
      host.file.path,
      endsWith(
        '/.config/google-chrome/NativeMessagingHosts/app.authpass.demo.json',
      ),
    );
    final manifest = jsonDecode(host.file.readAsStringSync()) as Map;
    expect(manifest['path'], p.join(root.path, 'a', 'authpass-bridge'));
    expect(manifest['allowed_origins'], ['chrome-extension://test/']);
    expect(host.file.parent.listSync(), hasLength(1));
    expect(host.update(0), 1);
    expect(host.update(1), 1);
    expect(host.status(), 3);
    expect(host.update(1), 1);
  });

  test('leaves another copy alone while it exists', () {
    final first = install('a')..update(0);
    final second = install('b');
    expect(second.status(), 0);
    for (final operation in [0, 1, 2]) {
      expect(second.update(operation), 0);
    }
    expect(first.status(), 1);

    Directory(first.directory).deleteSync(recursive: true);
    expect(second.status(), 2);
    expect(second.update(0), 2);
    expect(second.update(1), 0);
    expect(second.status(), 2);
    expect(second.update(2), 1);
    expect(second.status(), 1);
  });

  test('does not touch what it does not understand', () {
    final host = install('a')..update(0);
    for (final content in ['', '[]', '{}', '{"path":"relative"}']) {
      host.file.writeAsStringSync(content);
      expect(host.status(), 0, reason: content);
      expect(host.update(0), 0);
      expect(host.update(1), 0);
      expect(host.file.readAsStringSync(), content);
    }
  });

  test('uses the folder that Chrome uses', () {
    String path(Map<String, String> environment) =>
        HostRegistration('/opt/a', environment).file.path;
    const end = 'google-chrome/NativeMessagingHosts/app.authpass.demo.json';
    expect(path({'HOME': '/h'}), '/h/.config/$end');
    expect(path({'HOME': '/h', 'XDG_CONFIG_HOME': '/x'}), '/x/$end');
    expect(path({'HOME': '/h', 'XDG_CONFIG_HOME': 'x'}), '/h/.config/$end');
    expect(
      path({'HOME': '/h', 'XDG_CONFIG_HOME': '/x', 'CHROME_CONFIG_HOME': '/c'}),
      '/c/$end',
    );
  });
}
