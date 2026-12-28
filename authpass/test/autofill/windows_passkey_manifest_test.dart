import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../_tools/windows/passkeys/manifest.dart';

const _manifest = '''
<Package xmlns:com="http://schemas.microsoft.com/appx/manifest/com/windows10">
  <Applications>
    <Application Id="authpass" Executable="authpass.exe">
      <Extensions>
        <uap:Extension Category="windows.fileTypeAssociation" />
      </Extensions>
    </Application>
  </Applications>
</Package>''';

void main() {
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
