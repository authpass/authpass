# Passkeys on Windows

The Store package and the signed installer provide passkeys to Windows 11. See
[passkeys.md](../../../../docs/autofill/passkeys.md).

- `manifest.dart` adds the entry with which Windows starts AuthPass to the
  manifest of the package. `_tools/release.sh` calls it.
- `check.ps1` tests this on Windows 11. `provider_test.cpp` checks the rules of
  `windows/runner/passkey_provider.cpp` with made-up keys. Then it installs the
  package, and `client.cpp` calls it from outside. The workflow "windows
  passkeys" runs it.

Use `check.ps1` only on a disposable machine, as it trusts a certificate made on
the spot. It has to be Windows 11, because Windows Server 2025 has the functions
but refuses with `E_NOTIMPL`.

## Standalone installer

The installer keeps the ordinary Win32 app and WinSparkle. A signed
[identity package](https://learn.microsoft.com/windows/apps/desktop/modernize/grant-identity-to-nonpackaged-apps)
points at that installation. Its name, publisher and COM class must stay
stable across releases. The Store edition has its own identity and class.
Keep the portable ZIP free of both packages.

On a trusted Windows release builder, install the x64
[Artifact Signing client](https://learn.microsoft.com/azure/artifact-signing/how-to-signing-integrations)
and authenticate a signer scoped to the Public Trust certificate profile.
Set these environment variables for the `windows` flavor of `_tools/release.sh`.

| Variable | Value |
|---|---|
| `AUTHPASS_SIGN_DLIB` | Absolute path to the x64 Azure.CodeSigning.Dlib.dll |
| `AUTHPASS_SIGN_METADATA` | Absolute path to the client metadata JSON with endpoint, account and certificate profile |

Neither file should contain credentials. An incomplete configuration or a
failed signature stops the release. With both variables absent the existing
unsigned build continues without a passkey identity. The public workflow
currently has no signing profile. Keep test certificates out of releases.

`setup.ps1` signs the browser helper and pipe DLL, embeds the actual signer
subject in the runner manifest, signs the runner and identity package, then
signs the finished installer. Inno registers the identity in the original
user's session on Windows 11 build 26100 and later. Passkeys require a recent
24H2 or later with the WebAuthn plugin APIs. Windows policy may block
registration. Check Setup's `/LOG` output and `Get-AppxPackage CodeUX.AuthPass.Standalone`.
Registration is per user even for an administrator install. Use the same
account to uninstall. Other accounts need their own registration.

`check.ps1 -Standalone` tests the real installer on a disposable Windows 11
runner with a short-lived certificate. For the interactive check, open
AuthPass, turn on passkeys and enable **AuthPass (Standalone)** under
**Settings → Accounts → Passkeys → Advanced options**. Create a test passkey,
sign in with Windows Hello after closing the app, and cancel a second request.
Repeat with the extension paired. Disable the provider and check that the
extension can handle requests again.

## Browser AutoFill

The MSIX also contains the native messaging helper for Chrome, Edge and
Brave. On Windows 11, **Pair browser** registers the manifest next to the
installed executable. Windows 10 keeps browser setup hidden because the
browser cannot see the registration there.

The package declares `authpass-bridge.exe` as an app execution alias under
AuthPass. Windows can deny a browser access to an undeclared executable,
and a separate hidden application requires a Store waiver. The browser
still starts the exact executable next to the manifest. It never searches
the user's PATH for the alias.

Open AuthPass once after each update. This updates the path if the last
registration still belongs to this package. The package family identifies
the saved pairing across upgrades. Each connection still checks the exact
installation path. Before uninstalling, choose **Disconnect browser**, then
**Remove registration**. Windows can leave the public path behind on
uninstall. A later installation can offer to repair a missing helper.

### Store submission

Before tagging a beta, check the [restricted capability declaration](https://learn.microsoft.com/windows/apps/package-and-deploy/app-capability-declarations)
in Partner Center. The tag workflow submits a flight to testers. Include
the following justification for `unvirtualizedResources` in the submission.

> When a user connects a browser, AuthPass registers its native messaging
> manifest under HKEY_CURRENT_USER\Software\Google\Chrome\NativeMessagingHosts\app.authpass.demo.
> Browsers run outside the package and must read this registration to start
> the packaged helper. Only this key is excluded from virtualization.
> It contains paths to the installed manifest. Vault data and pairing
> information stay outside this key. The user can remove the registration
> in AuthPass settings.

### Checks

`check.ps1` requires Node 22 and machine-wide Edge. It adds a test program
only to the locally signed test package, calls the DLL with synthetic data,
upgrades the package and verifies the registration from outside. It checks
that a different registration is left alone and that Edge can reach the
installed app. The release package contains no test program.

On a Windows 11 flight with a PIN, follow the [test login steps](../../chrome_fill/BETA.md#windows-desktop-beta)
using the Store app. Verify Windows Hello, fill, restart and unlock. After
an update open AuthPass once, check that the same profile still works, then
disconnect and remove the registration.
