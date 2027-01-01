# AuthPass for Firefox

The release candidate uses the regular Mac desktop builds, Windows x64
installer and portable ZIP, Windows 11 Store package and Linux x64 tarball
and Debian package.
These builds set `AUTHPASS_FIREFOX_RELEASE=true` and include the helper.
For the [Store package](../../../authpass/_tools/windows/passkeys/README.md#browser-autofill),
open AuthPass once after each upgrade. The user must still start pairing
and choose vaults. Existing Chrome installations keep their settings.
One profile can be paired at a time.

The [submission draft](store/README.md) lists the remaining release checks.
Build the unsigned extension and reviewer source ZIPs offline with
`python3 browser_extensions/autofill/firefox/release.py "$out/submission"`.
This does not sign, publish or update an installed extension.

Use a disposable Firefox profile and synthetic vaults. The test add-on has no
Mozilla signature. A temporary add-on can claim the same ID, so install
only a build you made yourself. Firefox removes temporary installations
on restart. The browser ID alone never authorizes a fill.

## Build and try it

Use Node 22 or later. Run from the repository root with an existing absolute
scratch directory in `out`. The output directory must be new.

```sh
node browser_extensions/autofill/firefox/package.mjs "$out/firefox"
```

1. Build the interactive kit for your system. The test kits use the
   preview setting and show temporary installation instructions.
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
   Keep the pairing page open. The manifest requires Firefox 162 or later.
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
   On a separate password page, choose **Continue with the same login**
   in the app. To save a typed pair, click after typing your username
   and again after typing the password, before submitting. Stay on the
   same HTTPS origin and tab. A new tab or a background restart loses the
   first step. The desktop app asks before saving or updating the vault.
   On combined login, sign-up and password-change forms, click after
   typing and before submitting to review a save in the companion app.
   An empty marked sign-up form asks AuthPass to create and save a login
   before filling. A cancelled fill can therefore leave a saved login.
6. To try the field button, grant access to a specific HTTPS host or all
   HTTPS sites in the add-on options, then reload the page. Focus a login
   or code field. A split code needs 6–10 empty boxes and a matching code.
7. Disconnect in AuthPass and remove the registration before deleting the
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
The check also verifies split codes and encrypted login and password-change
requests. Linux exercises an optional field button on a loopback fixture
with automatic permission approval in the disposable profile. No vault is opened
or saved, and the real desktop app and helper are never launched.

## Real app checks

Use only a disposable account without an existing Mozilla registration.
These builds simulate OS approvals, open both generated KDBX files in
AuthPass and allow a test write to the selected sample. Never distribute
them. Use a new kit for each run. Firefox must be installed as above.

On Linux, use the unprivileged test user `fxtest`, a graphical desktop with
an unlocked keyring and D-Bus, and a fresh scratch directory. Install Chrome
Stable at `/opt/google/chrome/chrome` as well. Run from `authpass/`.

```sh
_tools/chrome_fill/linux/preview.sh "$out/kit" --smoke --firefox-preview
mkdir "$out/evidence"
AUTHPASS_FIREFOX_SMOKE=1 node ../browser_extensions/autofill/firefox/check.mjs \
  /opt/firefox/firefox "$out" "$out/evidence" "$out/kit/authpass"
```

Before pairing, the Linux driver starts Chrome with an isolated profile.
Both browsers must reach the same running app through their own helpers.
When the other browser is selected, the app must identify and reject the
wrong helper. The driver removes its Mozilla registration on exit, including
on handled interruptions, and refuses to delete a replacement.

On a disposable Windows VM with Mozilla-signed Firefox installed machine-wide,
use the [source build controller](../../../authpass/_tools/windows/vm/README.md#source-and-custom-scenarios)
with `--revision`, a reviewed `--patch` for unpublished changes, and
`--scenario "$PWD/browser_extensions/autofill/firefox/scenario.ps1"`.
This builds the profile kit and runs the same driver and vault verifier.

The driver uses Firefox's own native host lookup. It checks refusal of
direct calls, comparison of the two rendered codes, grant scope, individual
and combined fills, the current OTP, cancellation, save and disconnect.
The driver checks the two filled password fields agree and sends a digest
over stdin to the Dart verifier. It reopens both vaults independently and
checks that only Personal has the new login with that exact password.

Pairing, fill and save passed with Firefox 162.0.2 on Windows Server 2025
x64 and Ubuntu 24.04 x64 with X11. On Ubuntu, Chrome 159 and Firefox also
passed the helper isolation check. The saved password matched, a wrong
digest failed verification, and the driver cleaned up after both success
and SIGTERM. The Windows run predated the password comparison.

The tests use a fresh headless Firefox profile,
a real toolbar click, the platform helper and the Flutter app. Automation
compares the codes and operates the chooser. Windows Hello and polkit
are simulated. Use the toolbar on the sample site's nonstandard port.

Run the app tests from `authpass/` with the preview flag and again without
it to check the selector, locked restore and existing browser paths.

```sh
for enabled in true false; do
  flutter test --dart-define=AUTHPASS_FIREFOX_PREVIEW=$enabled \
    test/autofill/chrome_{open_files,pairing,linux,windows,codes,new_login}_test.dart
done
```

## Boundaries and remaining checks

- The Firefox build shares the profile, site controls, comparison function,
  field button, form inspector and fill checks with Chromium. The packager
  checks its source boundaries and adapts the token reader for Firefox's
  empty autocomplete property on login and code fields. Recheck these when changing
  the Chrome sources. The Chrome package is independent.
- Firefox lacks the [Chrome lifecycle signals](../../../docs/agent-access/mode-a-trusted-fill.md#other-browsers).
  The event page requires an active non-private tab in the last active
  Firefox window, a complete top document, the same URL and origin, matching
  document IDs in the navigation API, script results and port sender, and
  positive visibility in the isolated world. A random port name binds each
  toolbar click. Inline requests require a trusted click and an active site
  grant, checked again before delivery. Navigation, hiding, pagehide and
  input changes end the request.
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
- Windows and Linux build separate Firefox and Chromium executables. The app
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
  updates and recovery before release. Embedded forms, passkeys, agent fills
  and automatic submission are outside the scope of version 1.1.

## Desktop passkeys

The site must start a WebAuthn request. Clicking the password toolbar
button cannot start a sign-in on the site's behalf. For the first two
platforms below, Firefox can delegate the request to the operating system.
Leave the add-on out of the passkey flow, even when it is paired for
passwords. The system provider has its own vault permissions and verification.

| Platform | Route to validate |
|---|---|
| macOS | [Firefox uses Authentication Services](https://github.com/mozilla-firefox/firefox/blob/main/dom/webauthn/MacOSWebAuthnService.mm). Enable the existing AuthPass AutoFill provider and repeat the [Chrome test](../../../docs/autofill/macos.md#7-chrome-on-macos-s15) in Firefox. AuthPass supports sign-in from macOS 14 and creation from 15. |
| Windows 11 | [Firefox uses Windows WebAuthn](https://github.com/mozilla-firefox/firefox/blob/main/dom/webauthn/WinWebAuthnService.cpp). Use the [packaged AuthPass provider](../../../docs/autofill/passkeys.md#windows) on an updated Windows 11 machine with Hello. The current installer and portable preview lack package identity. The [Server 2025 test VM](../../../authpass/_tools/windows/passkeys/README.md) cannot exercise this API. |
| Linux | Track [Firefox's portal integration](https://bugzilla.mozilla.org/show_bug.cgi?id=1983767) and [third-party provider support](https://github.com/linux-credentials/credentialsd/issues/26). Both are needed for a system route to vaults. |

**Acceptance test.** Use a fresh Firefox profile without extensions,
a synthetic vault and a local test site that verifies WebAuthn responses.
Create a passkey in AuthPass, reopen the vault, sign in both with and
without an allow list and verify the site accepts the assertion. Check
duplicate exclusion, a different relying party, cancellation, a locked
vault and a declined device check. Repeat with the Firefox add-on paired.
Expect only one provider prompt and no passkey messages to the native
messaging helper. The AWS password tests above did not cover this.

### Extension fallback for Linux and unpackaged Windows

Firefox has [no dedicated passkey provider API for add-ons](https://bugzilla.mozilla.org/show_bug.cgi?id=2067055#c8).
The [Chrome implementation](../../../docs/autofill/passkeys.md#chrome-extension)
intercepts `navigator.credentials.get` and `create` at document start.
Porting that would require optional access to each approved HTTPS site,
a reload and a script in the page. The current toolbar grant is temporary.
Treat every message from the page as untrusted.

The blocker is checking the site's **effective Permissions Policy**.
[Firefox checks both operations internally](https://github.com/mozilla-firefox/firefox/blob/main/dom/credentialmanagement/CredentialsContainer.cpp).
The [document API](https://github.com/mozilla-firefox/firefox/blob/main/dom/webidl/Document.webidl)
is [disabled by default in Firefox 162.0.2](https://github.com/mozilla-firefox/firefox/blob/FIREFOX_162_0_2_RELEASE/modules/libpref/init/StaticPrefList.yaml#L4756-L4760).
[AuthPass's isolated script](../src/passkeys.js) requires an explicit
allow decision. A top-level page can itself be denied. Neither a site's
own assertion nor a missing API proves permission. Leave requests with
Firefox and keep the app's Firefox passkey capability off.

Before enabling any fallback, prove from the isolated script that separate
allow and deny cases for both operations are distinguishable on stock
Firefox. Then test sign-in first. Require a trusted gesture, browser-supplied
origin and current top document, the app's relying-party checks and fresh
device verification. Abort on navigation, loss of the port or a background
restart. After AuthPass accepts a request, only an explicit handoff can
start the browser flow. Add creation after testing slow saves and lost
replies so a retry cannot silently create a second passkey.

### Linux policy experiment

Run [check_passkey_policy.mjs](check_passkey_policy.mjs) from the repository
root on disposable Linux as an unprivileged user. It requires Firefox,
Node 22+, OpenSSL, NSS `certutil` and an existing scratch directory.

```sh
node browser_extensions/autofill/firefox/check_passkey_policy.mjs "$firefox" "$out"
```

The test serves one synthetic HTTPS site on loopback. Only its temporary
profiles trust the generated test CA. A temporary extension loads the
unmodified Chrome page and isolated scripts at document start. It records
whether the isolated script accepted a request and always returns control
to Firefox. A WebDriver virtual authenticator handles the native requests.
No native host, vault or real credentials are involved.

On Ubuntu 24.04 x64 with Firefox 162.0.2, each profile tested creation and
sign-in on seven top-level pages. These included no header, explicit self
access, denial of both operations, denial of each operation separately and
two legacy `Feature-Policy` headers. All 56 clicks reached the page bridge
with trusted activation, a focused visible document and a sender document ID.

| Policy preferences | Requests taken by the isolated script | Native requests refused |
|---|---:|---:|
| Defaults | 0 of 14 | 0 |
| Header enforcement only | 0 of 14 | 4 |
| Document API only | 14 of 14 | 0 |
| Both enabled | 10 of 14 | 4 |

The controls vary `dom.security.permissionsPolicy.header.enabled` and
`dom.security.permissionsPolicy.webidl.enabled` independently in fresh
profiles. They are diagnostic only. With just the API enabled, it returned
true even for the four requests denied by the modern header. Only with
both enabled did the script decline exactly those four requests and
Firefox reject them with `NotAllowedError`. The legacy headers did not
produce denials.

Neither `document.featurePolicy` nor `document.permissionsPolicy` was
available by default. `navigator.permissions.query` rejected both WebAuthn
names with `TypeError`. The test add-on also had `webRequest` access to
the fixture only. In the recorded run, 41 navigations had a matching URL
in the header event at inspection time. None of those events, the linked
response-start events or the completions supplied a document ID. The
remaining 15 had no matching header record at inspection time. Matching
by URL or tab alone could apply a previous document's decision after a
reload. Keep the existing guard and repeat this experiment when Firefox
changes the policy APIs.
