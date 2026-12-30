import 'dart:io';

import 'package:xml/xml.dart';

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

/// Browsers outside the package must be able to read their registrations.
/// Leave the pairing data and all file writes virtualized.
String addBrowserRegistration(String manifest) {
  const namespace =
      'http://schemas.microsoft.com/appx/manifest/virtualization/windows10';
  const host =
      r'HKEY_CURRENT_USER\Software\Google\Chrome\NativeMessagingHosts\app.authpass.demo';
  const firefox =
      r'HKEY_CURRENT_USER\Software\Mozilla\NativeMessagingHosts\app.authpass.demo';
  final document = XmlDocument.parse(manifest);
  final package = document.rootElement;
  final properties = package.findElements('Properties');
  final capabilities = package.findElements('Capabilities');
  final applications = package.findElements('Applications');
  final ignored = package.getAttribute('IgnorableNamespaces');
  if (package.name.local != 'Package' ||
      properties.length != 1 ||
      capabilities.length != 1 ||
      applications.length != 1 ||
      applications.single.findElements('Application').length != 1 ||
      ignored == null ||
      package.getAttribute('xmlns:rescap') == null ||
      manifest.contains('RegistryWriteVirtualization') ||
      manifest.contains('unvirtualizedResources') ||
      manifest.contains('xmlns:virtualization=')) {
    throw const FormatException('Unexpected MSIX virtualization settings');
  }
  package.setAttribute('xmlns:virtualization', namespace);
  package.setAttribute('IgnorableNamespaces', '$ignored virtualization');
  properties.single.children.add(
    XmlDocument.parse('''
      <virtualization:RegistryWriteVirtualization>
        <virtualization:ExcludedKeys>
          <virtualization:ExcludedKey>$host</virtualization:ExcludedKey>
          <virtualization:ExcludedKey>$firefox</virtualization:ExcludedKey>
        </virtualization:ExcludedKeys>
      </virtualization:RegistryWriteVirtualization>''').rootElement.copy(),
  );
  capabilities.single.children.add(
    XmlDocument.parse(
      '<rescap:Capability Name="unvirtualizedResources" />',
    ).rootElement.copy(),
  );
  // Windows can deny an external launch of an undeclared EXE. Declare the
  // helpers under AuthPass. A separate hidden app requires a Store waiver.
  final app = applications.single.findElements('Application').single;
  final extensions = app.findElements('Extensions');
  final visuals = app.childElements.where(
    (element) => element.name.qualified == 'uap:VisualElements',
  );
  if (app.getAttribute('Executable') != 'authpass.exe' ||
      visuals.length != 1 ||
      extensions.length != 1 ||
      package.getAttribute('xmlns:desktop') == null ||
      package.getAttribute('xmlns:uap3') == null ||
      manifest.contains('windows.appExecutionAlias') ||
      manifest.contains('windows.fullTrustProcess')) {
    throw const FormatException('Unexpected AuthPass application');
  }
  // MakeAppx permits a single appExecutionAlias extension per application.
  // Keep the existing alias and declare the second executable separately.
  extensions.single.children.add(
    XmlDocument.parse(
      '<uap3:Extension Category="windows.appExecutionAlias" '
      'EntryPoint="Windows.FullTrustApplication" Executable="authpass-bridge.exe">'
      '<uap3:AppExecutionAlias>'
      '<desktop:ExecutionAlias Alias="authpass-bridge.exe" />'
      '</uap3:AppExecutionAlias>'
      '</uap3:Extension>',
    ).rootElement.copy(),
  );
  // Without an explicit entry point MakeAppx succeeds, but a browser
  // outside the package gets access denied when it launches the helper.
  extensions.single.children.add(
    XmlDocument.parse(
      '<desktop:Extension Category="windows.fullTrustProcess" '
      'EntryPoint="Windows.FullTrustApplication" Executable="authpass-firefox.exe" />',
    ).rootElement.copy(),
  );
  return document.toXmlString();
}

void main(List<String> args) {
  final file = File(args.single);
  final manifest = addPasskeyProvider(file.readAsStringSync());
  file.writeAsStringSync(addBrowserRegistration(manifest));
  stdout.writeln('Added passkeys and browser registration to ${file.path}');
}
