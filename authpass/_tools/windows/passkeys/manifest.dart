import 'dart:io';

/// Has to be the same as `kProvider` in windows/runner/passkey_provider.h.
const passkeyProviderClass = 'bf919d9e-6a6e-4c78-b68e-d9d0f364744a';

/// Tells Windows how to start AuthPass when somebody needs a passkey. The
/// package msix has no setting for this.
String addPasskeyProvider(String manifest) {
  if (manifest.contains('windows.comServer')) {
    throw const FormatException('The manifest has a COM server already');
  }
  if (!manifest.contains('xmlns:com=')) {
    throw const FormatException('The manifest does not know the namespace com');
  }
  final end = RegExp(r'</Extensions>').allMatches(manifest).toList();
  if (end.length != 1) {
    throw FormatException('Expected one list of extensions, not ${end.length}');
  }
  if (!RegExp(r'Executable="authpass\.exe"').hasMatch(manifest)) {
    throw const FormatException('The manifest does not start authpass.exe');
  }
  return manifest.replaceRange(end.single.start, end.single.start, '''
  <com:Extension Category="windows.comServer">
            <com:ComServer>
              <com:ExeServer Executable="authpass.exe" Arguments="-PasskeyProvider" DisplayName="AuthPass">
                <com:Class Id="$passkeyProviderClass" DisplayName="AuthPass" />
              </com:ExeServer>
            </com:ComServer>
          </com:Extension>
        ''');
}

void main(List<String> args) {
  final file = File(args.single);
  file.writeAsStringSync(addPasskeyProvider(file.readAsStringSync()));
  stdout.writeln('Added the passkey provider to ${file.path}');
}
