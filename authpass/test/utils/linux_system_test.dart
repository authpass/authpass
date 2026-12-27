import 'dart:convert';
import 'dart:io';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/utils/linux_system.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds the distribution, with and without quotes', () {
    expect(
      linuxDistribution(
        'PRETTY_NAME="Ubuntu 26.04.1 LTS"\nNAME="Ubuntu"\n'
        'VERSION_ID="26.04"\nID=ubuntu\nID_LIKE=debian\n',
      ),
      'ubuntu',
    );
    expect(linuxDistribution('ID="opensuse-leap"\r\n'), 'opensuse-leap');
    expect(linuxDistribution("NAME=Fedora\nID='fedora'"), 'fedora');
  });

  test('does not take another field for the distribution', () {
    expect(linuxDistribution('ID_LIKE=debian\nVARIANT_ID=kde'), 'unknown');
    expect(linuxDistribution('NAME="x"\n#ID=arch\nBUILD_ID=arch'), 'unknown');
  });

  test('finds the desktop', () {
    for (final entry in {
      'KDE': 'kde',
      'ubuntu:GNOME': 'gnome',
      'Budgie:GNOME': 'budgie',
      'X-Cinnamon': 'cinnamon',
      'XFCE': 'xfce',
      'Unity:Unity7:ubuntu': 'unity',
      'sway': 'sway',
    }.entries) {
      expect(linuxDesktop(entry.key), entry.value, reason: entry.key);
    }
  });

  test('never reports a name outside of the lists', () {
    expect(
      linuxDimensions(
        osRelease: 'ID=private-distro\nID_LIKE=ubuntu',
        currentDesktop: 'private-desktop',
      ),
      {'dimension7': 'other', 'dimension8': 'other'},
    );
    expect(linuxDimensions(osRelease: null, currentDesktop: null), {
      'dimension7': 'unknown',
      'dimension8': 'unknown',
    });
    expect(linuxDimensions(osRelease: 'ID=', currentDesktop: ' '), {
      'dimension7': 'unknown',
      'dimension8': 'unknown',
    });
  });

  test('a sandbox does not report its own system', () {
    for (final installer in ['snap', 'flatpak']) {
      expect(
        osReleasePaths(installer),
        everyElement(isNot(anyOf(startsWith('/etc'), startsWith('/usr')))),
      );
    }
    expect(osReleasePaths(null).first, '/etc/os-release');
  });

  test('reads the first readable file', () async {
    final directory = await Directory('.dart_tool').createTemp('os-release-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/os-release');
    final missing = '${directory.path}/missing';
    await file.writeAsString('ID=arch');
    expect(await readOsRelease([missing, file.path]), 'ID=arch');
    expect(await readOsRelease([missing]), isNull);
    // Statistics must not stop because of a broken file.
    await file.writeAsBytes([...ascii.encode('ID='), 0xff, 0xfe]);
    expect(await readOsRelease([file.path]), isNull);
  });
}
