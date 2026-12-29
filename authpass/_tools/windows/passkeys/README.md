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
