# Firefox desktop preview

This is a temporary add-on for the AuthPass desktop test kits.
Use a disposable Firefox profile and synthetic vaults. The preview has no
Mozilla signature. A temporary add-on can claim the same ID, so install
only a build you made yourself. Firefox removes temporary installations
on restart. The browser ID alone never authorizes a fill.

## Build and try it

Use Node 22 or later. Run from the repository root with an existing absolute
scratch directory in `out`. The output directory must be new.

```sh
node browser_extensions/autofill/firefox/package.mjs "$out/firefox"
```

1. Build the interactive kit for your system. Firefox is opt-in. The
   regular releases do not include these Firefox helpers.
   - On Apple Silicon with macOS 15 or later, follow the
     [interactive Mac kit](../../../authpass/_tools/chrome_fill/README.md#install-the-demo)
     through opening AuthPass. Skip the Chrome sample command.
   - On Windows x64, use the [Windows build prerequisites](../../../authpass/_tools/chrome_fill/README.md#windows-preview-with-open-databases)
     and run `_tools\chrome_fill\windows\preview.ps1 -Work $work -FirefoxPreview`
     from `authpass/` in PowerShell. Install Firefox Stable in
     `C:\Program Files\Mozilla Firefox`. Windows Hello must be available.
   - On Linux x64, follow the [keyring and polkit setup](../../../authpass/_tools/chrome_fill/README.md#linux).
     Run `_tools/chrome_fill/linux/preview.sh "$out/kit" --firefox-preview`
     from `authpass/`, then open `$out/kit/authpass/authpass`. Use Mozilla's
     unpacked Firefox in `/opt/firefox`, owned by root. Snap, Flatpak and
     distribution-specific paths are unsupported.
2. In Mozilla-signed Firefox Stable, open `about:debugging#/runtime/this-firefox`,
   choose **Load Temporary Add-on** and select `$out/firefox/manifest.json`.
   Keep the pairing page open. The manifest requires Firefox 153 or later.
   The browser test ran on 162.0.2.
3. Open a test vault in AuthPass. In **Settings → AutoFill**, select
   **Firefox** and choose **Pair browser**. One profile can be paired at a
   time. Use a separate test account if you have an existing pairing.
   On Mac, select or create `~/Library/Application Support/Mozilla/NativeMessagingHosts`
   in the folder picker. Windows and Linux register automatically when
   pairing. Registration applies to the OS user.
4. Click **Compare codes** in Firefox within 90 seconds. Compare the code
   with AuthPass, choose a test vault and confirm only if they match.
5. On a top-level HTTPS sign-in page, click AuthPass in the extensions
   menu or pin it to the toolbar. Check the origin and choose a login in
   AuthPass. Each username, password and code step needs its own click.
   A marked new-password form asks AuthPass to create and save a login
   before filling. A cancelled fill can therefore leave a saved login.
6. Disconnect in AuthPass and remove the registration before deleting the
   kit. Removing the temporary add-on alone leaves the app's grant in place.

## Browser-only checks

From the repository root, run the first check with Node 22 or later. For
the second, use an isolated test environment with OpenSSL. Set `firefox`
to the executable inside a signed Firefox Stable app bundle on Mac (also
requires the Mac build tools), or to Mozilla's unpacked Firefox binary on
Linux. On Linux, run as an unprivileged user with a short, space-free
path to Node and an executable scratch directory.

```sh
node browser_extensions/autofill/firefox/extension_test.mjs "$out"
node browser_extensions/autofill/firefox/check.mjs "$firefox" "$out"
```

The browser check starts its own headless Firefox with Marionette system
access and a fresh profile. It maps login.example.com to loopback and
accepts the test server's self-signed certificate. On Mac and Linux it
redirects Firefox's native manifest lookup into scratch. Pass an existing
empty directory as a third argument to capture the connected page and
masked login form.

For Windows, generate a self-contained scenario on the development machine.

```sh
node browser_extensions/autofill/firefox/windows_scenario.mjs "$out/firefox.ps1"
```

Use the [disposable Windows runner](../../../authpass/_tools/windows/vm/README.md#source-and-custom-scenarios)
with `--scenario "$out/firefox.ps1"` only on an authorized test VM with
Git for Windows installed. It downloads Firefox, Node and 7zr, checks
the Mozilla signatures and tool hashes, and uses the limited AuthPassTest
account. It refuses an existing per-user Mozilla registration for the demo
host and removes its test registration on exit. Run scenarios serially.

The fixture checks the manifest path and add-on ID. Only the Mac check
verifies the live parent with [the launcher's signing rule](../../../authpass/_tools/s1/Peer.m).
A synthetic endpoint verifies pairing, the signed receipt and requests,
and seals sample answers. The check clicks the real toolbar and delays
replies across tab, document, history, form and back-navigation changes.
The new-login check verifies the request and form fill. No vault is opened
or saved, and the real desktop app and helper are never launched.

## Real app checks

Use only a disposable account without an existing Mozilla registration.
These builds simulate OS approvals, open both generated KDBX files in
AuthPass and allow a test write to the selected sample. Never distribute
them. Use a new kit for each run. Firefox must be installed as above.

On Linux, use the unprivileged test user `fxtest`, a graphical desktop with
an unlocked keyring and D-Bus, and a fresh scratch directory. From `authpass/`

```sh
_tools/chrome_fill/linux/preview.sh "$out/kit" --smoke --firefox-preview
mkdir "$out/evidence"
AUTHPASS_FIREFOX_SMOKE=1 node ../browser_extensions/autofill/firefox/check.mjs \
  /opt/firefox/firefox "$out" "$out/evidence" "$out/kit/authpass"
dart _tools/chrome_fill/check_saved_login.dart "$out/kit/authpass"
```

On a disposable Windows VM with Mozilla-signed Firefox installed machine-wide,
use the [source build controller](../../../authpass/_tools/windows/vm/README.md#source-and-custom-scenarios)
with `--revision`, a reviewed `--patch` for unpublished changes, and
`--scenario "$PWD/browser_extensions/autofill/firefox/scenario.ps1"`.
This builds the profile kit and runs the same driver and vault verifier.

The driver uses Firefox's own native host lookup. It checks refusal of
direct calls, comparison of the two rendered codes, grant scope, individual
and combined fills, the current OTP, cancellation, save and disconnect.
The verifier reopens both files independently to check the saved entry.

Firefox 162.0.2 passed this scenario on Windows Server 2025 x64 and
Ubuntu 24.04 x64 with X11. The tests use a fresh headless Firefox profile,
a real toolbar click, the platform helper and the Flutter app. Automation
compares the codes and operates the chooser. Windows Hello and polkit
are simulated. The shared sample site mentions a button in a field.
Use the toolbar in Firefox.

Run the app tests from `authpass/` with the preview flag and again without
it to check the selector, locked restore and existing browser paths.

```sh
for enabled in true false; do
  flutter test --dart-define=AUTHPASS_FIREFOX_PREVIEW=$enabled \
    test/autofill/chrome_{open_files,pairing,linux,windows,codes,new_login}_test.dart
done
```

## Boundaries and remaining checks

- The Firefox build uses the existing profile and site code, the comparison
  function from the pairing page and the shared form inspector. The packager
  checks its source boundaries and adapts the token reader for Firefox's
  empty autocomplete property on login and code fields. Recheck these when changing
  the Chrome sources. The Chrome package is independent.
- Firefox lacks the [Chrome lifecycle signals](../../../docs/agent-access/mode-a-trusted-fill.md#other-browsers).
  The event page requires an active non-private tab in the last active
  Firefox window, a complete top document, the same URL and origin, matching
  document IDs in the navigation API, script results and port sender, and
  positive visibility in the isolated world. A random port name binds each
  click. Navigation, hiding, pagehide and input changes end the request.
  No outstanding approval survives an event page restart. These checks
  cannot establish that navigation had not already begun before the click
  if Firefox has not signalled it yet. Review lifecycle races, long
  approvals, prerender and back-forward cache behavior before release.
- The [Mac native host](../../../authpass/_tools/chrome_fill/Host.swift) permits
  only `autofill@authpass.app` using Mozilla's
  [native messaging format](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_messaging).
  The helper requires the exact per-user manifest path, ID and signed
  Firefox parent. The app acknowledges the selected browser family on
  its authenticated socket. The separate bookmark leaves Chromium
  registration alone.
- The preview builds separate Firefox and Chromium executables. The app
  checks the connected executable against the selected browser family.
  Windows uses `HKCU\Software\Mozilla\NativeMessagingHosts\app.authpass.demo`.
  The helper checks the manifest path, add-on ID, process ancestry, session
  and both pipe owners. Linux uses `~/.mozilla/native-messaging-hosts/app.authpass.demo.json`.
  The helper checks the manifest path, ID and running parent executable.
  The socket peers check each other's executable paths. These path checks
  rely on the integrity of the installed software and the desktop account.
- Verify the signed, sandboxed Mac helper and Runner together with the actual
  folder picker, device authentication, lock, restart, disconnect, saved
  vault contents and recovery. Confirm the minimum Firefox version and
  review Mozilla's signing, permission and privacy requirements before
  distribution. Test real Windows Hello and polkit approval, session lock,
  updates and recovery before release. Embedded forms, field buttons, passkeys, agent fills,
  automatic step chaining and capture of submitted passwords are outside
  this preview.
