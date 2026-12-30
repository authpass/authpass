import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../_tools/windows/passkeys/manifest.dart';

const _manifest = '''
<Package xmlns:com="http://schemas.microsoft.com/appx/manifest/com/windows10"
    xmlns:desktop="http://schemas.microsoft.com/appx/manifest/desktop/windows10"
    xmlns:uap3="http://schemas.microsoft.com/appx/manifest/uap/windows10/3"
    xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
    IgnorableNamespaces="uap3 desktop">
  <Properties><DisplayName>AuthPass</DisplayName></Properties>
  <Capabilities><rescap:Capability Name="runFullTrust" /></Capabilities>
  <Applications>
    <Application Id="authpass" Executable="authpass.exe">
      <uap:VisualElements DisplayName="AuthPass" />
      <Extensions>
        <uap:Extension Category="windows.fileTypeAssociation" />
      </Extensions>
    </Application>
  </Applications>
</Package>''';

void main() {
  test('exposes just the two browser keys and preserves passkeys', () {
    final changed = addBrowserRegistration(addPasskeyProvider(_manifest));
    expect(changed, contains('Arguments="-PasskeyProvider"'));
    expect(changed, contains('uap3 desktop virtualization'));
    expect(changed, contains('Name="runFullTrust"'));
    expect(changed, contains('Name="unvirtualizedResources"'));
    expect(
      changed,
      contains(
        '<uap3:Extension Category="windows.appExecutionAlias" '
        'EntryPoint="Windows.FullTrustApplication" Executable="authpass-bridge.exe">'
        '<uap3:AppExecutionAlias>'
        '<desktop:ExecutionAlias Alias="authpass-bridge.exe"',
      ),
    );
    expect('windows.appExecutionAlias'.allMatches(changed), hasLength(1));
    expect('windows.fullTrustProcess'.allMatches(changed), hasLength(1));
    expect(
      changed,
      contains(
        '<desktop:Extension Category="windows.fullTrustProcess" '
        'EntryPoint="Windows.FullTrustApplication" Executable="authpass-firefox.exe"',
      ),
    );
    expect('<Application '.allMatches(changed), hasLength(1));
    expect(changed, isNot(contains('AppListEntry="none"')));
    expect('windows.comServer'.allMatches(changed), hasLength(1));
    expect('windows.fileTypeAssociation'.allMatches(changed), hasLength(1));
    expect(changed, isNot(contains('FileSystemWriteVirtualization')));
    expect(
      RegExp(
        '<virtualization:ExcludedKey>([^<]+)</virtualization:ExcludedKey>',
      ).allMatches(changed).map((match) => match[1]),
      [
        r'HKEY_CURRENT_USER\Software\Google\Chrome\NativeMessagingHosts\app.authpass.demo',
        r'HKEY_CURRENT_USER\Software\Mozilla\NativeMessagingHosts\app.authpass.demo',
      ],
    );
    expect(() => addBrowserRegistration(changed), throwsFormatException);
  });

  test('rejects unexpected Store packaging changes', () {
    for (final other in [
      _manifest.replaceAll('Properties>', 'Other>'),
      _manifest.replaceAll('Capabilities>', 'Other>'),
      _manifest.replaceAll('uap:VisualElements', 'uap:Other'),
      _manifest.replaceAll('xmlns:desktop', 'xmlns:other'),
      _manifest.replaceAll('xmlns:uap3', 'xmlns:other'),
      _manifest.replaceAll('Extensions>', 'Other>'),
      _manifest.replaceAll(
        'windows.fileTypeAssociation',
        'windows.appExecutionAlias',
      ),
      _manifest.replaceAll(
        'windows.fileTypeAssociation',
        'windows.fullTrustProcess',
      ),
      _manifest.replaceAll('xmlns:rescap', 'xmlns:other'),
      _manifest.replaceAll('runFullTrust', 'unvirtualizedResources'),
    ]) {
      expect(() => addBrowserRegistration(other), throwsFormatException);
    }
  });

  test('adds the provider next to the other extensions', () {
    final changed = addPasskeyProvider(_manifest);
    expect(changed, contains('windows.fileTypeAssociation'));
    expect(changed, contains('Arguments="-PasskeyProvider"'));
    expect(
      changed.indexOf('com:ComServer'),
      lessThan(changed.indexOf('</Extensions>')),
    );
    // Twice would be wrong.
    expect(() => addPasskeyProvider(changed), throwsFormatException);
  });

  test('fails if the manifest looks different', () {
    for (final other in [
      _manifest.replaceAll('Extensions>', 'Other>'),
      _manifest.replaceAll('authpass.exe', 'other.exe'),
      _manifest.replaceAll('xmlns:com', 'xmlns:other'),
    ]) {
      expect(() => addPasskeyProvider(other), throwsFormatException);
    }
  });

  test('names the class of the app', () {
    final header = File(
      'windows/runner/passkey_provider.h',
    ).readAsStringSync();
    final id = RegExp(
      r'CLSID kProvider = \{([^;]+)\};',
    ).firstMatch(header)!.group(1)!;
    final parts = [
      for (final number in RegExp('0x([0-9a-f]+)').allMatches(id)) ...[
        number.group(1)!,
      ],
    ];
    expect(parts.join(), passkeyProviderClass.replaceAll('-', ''));
  });
}
