import 'dart:io';

import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

const _unknown = 'unknown'; // NON-NLS
const _other = 'other'; // NON-NLS

/// The names which may be reported. A rare or home-made system could point to
/// one person, so everything else becomes `other`.
@NonNls
const _distributions = {
  'almalinux',
  'arch',
  'bazzite',
  'cachyos',
  'debian',
  'elementary',
  'endeavouros',
  'fedora',
  'gentoo',
  'kali',
  'linuxmint',
  'manjaro',
  'neon',
  'nixos',
  'opensuse-leap',
  'opensuse-tumbleweed',
  'pop',
  'raspbian',
  'rhel',
  'rocky',
  'ubuntu',
  'zorin',
};

/// `XDG_CURRENT_DESKTOP` in lower case, and the name to report.
@NonNls
const _desktops = {
  'budgie': 'budgie',
  'cosmic': 'cosmic',
  'deepin': 'deepin',
  'dde': 'deepin',
  'gnome': 'gnome',
  'hyprland': 'hyprland',
  'i3': 'i3',
  'kde': 'kde',
  'lxde': 'lxde',
  'lxqt': 'lxqt',
  'mate': 'mate',
  'pantheon': 'pantheon',
  'sway': 'sway',
  'unity': 'unity',
  'x-cinnamon': 'cinnamon',
  'cinnamon': 'cinnamon',
  'xfce': 'xfce',
};

/// Finds the distribution in the text of an `os-release` file.
@NonNls
String linuxDistribution(String? osRelease) {
  final id = RegExp(
    r'''^ID=(["']?)([^"'\s]+)\1\s*$''',
    multiLine: true,
  ).firstMatch(osRelease ?? '')?.group(2)?.toLowerCase();
  if (id == null) {
    return _unknown;
  }
  return _distributions.contains(id) ? id : _other;
}

/// Finds the desktop in `XDG_CURRENT_DESKTOP`, for example `ubuntu:GNOME`. The
/// most specific name comes first.
@NonNls
String linuxDesktop(String? currentDesktop) {
  if (currentDesktop == null || currentDesktop.trim().isEmpty) {
    return _unknown;
  }
  for (final name in currentDesktop.toLowerCase().split(':')) {
    final desktop = _desktops[name.trim()];
    if (desktop != null) {
      return desktop;
    }
  }
  return _other;
}

/// Where the `os-release` of the computer is. Inside of a Snap or Flatpak,
/// `/etc/os-release` describes the sandbox instead.
@NonNls
List<String> osReleasePaths(String? installer) => switch (installer) {
  'snap' => const [
    '/var/lib/snapd/hostfs/etc/os-release',
    '/var/lib/snapd/hostfs/usr/lib/os-release',
  ],
  'flatpak' => const ['/run/host/os-release'],
  _ => const ['/etc/os-release', '/usr/lib/os-release'],
};

/// Reads the first file of [paths] which is there and may be read. It has only a
/// few lines.
String? readOsRelease(List<String> paths) {
  for (final path in paths) {
    try {
      return File(path).readAsStringSync();
    } on Exception {
      // A sandbox may not allow it, or it isn't text.
    }
  }
  return null;
}
