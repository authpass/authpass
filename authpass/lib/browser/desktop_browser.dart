import 'dart:io';

import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Supported stable installations. Names are also used by the macOS channel
/// and in the pairing record. Never take a path from the browser.
@NonNls
enum DesktopBrowser {
  chrome('Chrome'), // NON-NLS
  edge('Microsoft Edge'), // NON-NLS
  brave('Brave'), // NON-NLS
  firefox('Firefox') // NON-NLS
  ;

  const DesktopBrowser(this.label);

  final String label;

  // The Store package has its own registry and launcher rules for Chromium.
  static const firefoxRelease = bool.fromEnvironment(
    'AUTHPASS_FIREFOX_RELEASE', // NON-NLS
  );
  static const _firefoxPreview = bool.fromEnvironment(
    'AUTHPASS_FIREFOX_PREVIEW', // NON-NLS
  );

  bool get available =>
      this != firefox ||
      ((Platform.isMacOS || Platform.isLinux || Platform.isWindows) &&
          !const bool.fromEnvironment('AUTHPASS_MSIX') && // NON-NLS
          (firefoxRelease || _firefoxPreview));

  @NonNls
  String get guide => this == firefox
      ? 'https://authpass.app/docs/firefox-autofill/'
      : 'https://authpass.app/docs/chrome-autofill/';

  String get linuxExecutable => switch (this) {
    chrome => '/opt/google/chrome/chrome', // NON-NLS
    edge => '/opt/microsoft/msedge/msedge', // NON-NLS
    brave => '/opt/brave.com/brave/brave', // NON-NLS
    firefox => '/opt/firefox/firefox', // NON-NLS
  };

  String get linuxProfile => switch (this) {
    chrome => 'google-chrome', // NON-NLS
    edge => 'microsoft-edge', // NON-NLS
    brave => 'BraveSoftware/Brave-Browser', // NON-NLS
    firefox => '.mozilla', // NON-NLS
  };

  String get windowsExecutable => switch (this) {
    chrome =>
      r'C:\Program Files\Google\Chrome\Application\chrome.exe', // NON-NLS
    edge =>
      File(_edge).existsSync()
          ? _edge
          : r'C:\Program Files\Microsoft\Edge\Application\msedge.exe', // NON-NLS
    brave =>
      r'C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe', // NON-NLS
    firefox => r'C:\Program Files\Mozilla Firefox\firefox.exe', // NON-NLS
  };

  static const _edge =
      r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'; // NON-NLS
}
