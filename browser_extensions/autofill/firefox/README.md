# Firefox desktop preview

This is a temporary add-on for the interactive AuthPass Mac test kit.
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

1. Build the [interactive Mac kit](../../../authpass/_tools/chrome_fill/README.md#install-the-demo)
   on Apple Silicon with macOS 15 or later. Follow the build instructions
   through opening AuthPass. Skip the Chrome sample command. Only the
   interactive kit enables Firefox. The release and simulated-authentication
   launchers reject Firefox arguments.
2. In Mozilla-signed Firefox Stable, open `about:debugging#/runtime/this-firefox`,
   choose **Load Temporary Add-on** and select `$out/firefox/manifest.json`.
   Keep the pairing page open. The manifest requires Firefox 153 or later.
   The browser test ran on 162.0.2.
3. Open a test vault in AuthPass. In **Settings → AutoFill**, select
   **Firefox** and choose **Pair browser**. One profile can be paired at a
   time. Use a separate test account if you have an existing pairing.
   Select or create `~/Library/Application Support/Mozilla/NativeMessagingHosts`
   in the Mac folder picker. This registration applies to the OS user.
4. Click **Compare codes** in Firefox within 90 seconds. Compare the code
   with AuthPass, choose a test vault and confirm only if they match.
5. On a top-level HTTPS sign-in page, click AuthPass in the extensions
   menu or pin it to the toolbar. Check the origin and choose a login in
   AuthPass. Each username, password and code step needs its own click.
   A marked new-password form asks AuthPass to create and save a login
   before filling. A cancelled fill can therefore leave a saved login.
6. Disconnect in AuthPass and remove the registration before deleting the
   kit. Removing the temporary add-on alone leaves the app's grant in place.

## Checks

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

Run the app tests from `authpass/` with the preview flag and again without
it to check the selector, locked restore and existing browser paths.

```sh
flutter test --dart-define=AUTHPASS_FIREFOX_PREVIEW=true test/autofill/chrome_open_files_test.dart test/autofill/chrome_pairing_test.dart
flutter test test/autofill/chrome_open_files_test.dart test/autofill/chrome_pairing_test.dart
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
- The [native host](../../../authpass/_tools/chrome_fill/Host.swift) permits
  only `autofill@authpass.app` using Mozilla's
  [native messaging format](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_messaging).
  The helper requires the exact per-user manifest path, ID and signed
  Firefox parent. The app acknowledges the selected browser family on
  its authenticated socket. The separate bookmark leaves Chromium
  registration alone.
- Verify the signed, sandboxed helper and Runner together with the actual
  folder picker, device authentication, lock, restart, disconnect, saved
  vault contents and recovery. Confirm the minimum Firefox version and
  review Mozilla's signing, permission and privacy requirements before
  distribution. Windows and Linux still need their own registration and
  parent checks. Embedded forms, field buttons, passkeys, agent fills,
  automatic step chaining and capture of submitted passwords are outside
  this preview.
