# Passkeys on Windows

The package in the Microsoft Store provides passkeys to Windows 11, see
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

## Browser AutoFill

The MSIX contains separate native messaging helpers for Firefox and for
Chrome, Edge and Brave. On Windows 11, **Pair browser** registers the selected manifest next to the
installed executable. Windows 10 keeps browser setup hidden because the
browser cannot see the registration there.

The package keeps the execution alias for `authpass-bridge.exe`. Windows
allows only one such extension per app, so the manifest declares
`authpass-firefox.exe` as a separate `windows.fullTrustProcess` under AuthPass.
Windows can deny a browser access to an undeclared executable,
and a separate hidden application requires a Store waiver. The browser
still starts the exact executable next to the manifest. It never searches
the user's PATH for the alias.

Open AuthPass once after each update. Each browser family keeps a separate
private record of its last registered path. AuthPass updates a public path
only if both the path and its ownership marker still match that record.
Only one profile can be paired at a time. The package family identifies
the saved pairing across upgrades. Each connection still checks the exact
installation path. Before uninstalling, choose **Disconnect browser**, then
**Remove registration**. Windows can leave the public path behind on
uninstall. A later installation can offer to repair a missing helper.

### Firefox after reinstalling the same Store version

Windows can keep the public Firefox registration but discard the private
record on uninstall. Even if the path is identical, AuthPass cannot verify
ownership. If another copy is installed, disconnect and remove its
registration from that copy first. Otherwise, install the next Store update.
Once Windows has removed the previous version’s files, open **Settings →
AutoFill**, select **Firefox** and choose **Pair browser**. Confirm **Repair
registration** only if you recognize the previous installation. If repair
is unavailable, contact [AuthPass support](https://authpass.app/docs/contact/).
Leave the registry and WindowsApps files intact.

### Store submission

Before tagging a beta, check the [restricted capability declaration](https://learn.microsoft.com/windows/apps/package-and-deploy/app-capability-declarations)
in Partner Center. The tag workflow submits a flight to testers. Include
the following justification for `unvirtualizedResources` in the submission.

> When a user connects a browser, AuthPass registers its native messaging
> manifest under HKEY_CURRENT_USER\Software\Google\Chrome\NativeMessagingHosts\app.authpass.demo
> for Chromium browsers or HKEY_CURRENT_USER\Software\Mozilla\NativeMessagingHosts\app.authpass.demo
> for Firefox.
> Browsers run outside the package and must read this registration to start
> the packaged helper. Only these two keys are excluded from virtualization.
> They contain paths to the installed manifests. Vault data and pairing
> information stay outside this key. The user can remove the registration
> in AuthPass settings.

### Checks

`check.ps1` requires Node 22 and machine-wide Edge. It adds a test program
only to the locally signed test package, calls the DLL with synthetic data,
upgrades through a package missing the Firefox manifest and verifies both
registrations from outside. Chromium must still update. It checks
that a different registration or a missing or changed owner is left alone, removing
Firefox preserves the Chromium registration and Edge can reach the
installed app. The release package contains no test program.

On a Windows 11 flight with a PIN, follow the [test login steps](../../chrome_fill/BETA.md#windows-desktop-beta)
using the Store app. Repeat with machine-wide Firefox and the
[Firefox toolbar flow](../../../../browser_extensions/autofill/firefox/README.md#build-and-try-it).
Verify Windows Hello, fill, restart and unlock. Close AuthPass completely,
start it from the Firefox add-on and verify that the same profile connects. After
an update open AuthPass once, check that the same profile still works, then
disconnect and remove the registration.
