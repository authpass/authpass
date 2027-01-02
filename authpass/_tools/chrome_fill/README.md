# Browser autofill in AuthPass

## Desktop releases

The Windows installer and portable ZIP and both Mac exports include the
native host. The extension has its own version and distribution. The
[reviewer guide](../../../browser_extensions/autofill/chrome/store/README.md#test-instructions-tab)
covers a regular install. Use only synthetic logins during testing.

Open **Settings → AutoFill** or use **Ctrl+Shift+Y** on Windows
or **⇧⌘Y** on Mac. Installation does not register a host, pair a profile
or share databases. Choose Chrome, Microsoft Edge or Brave and install
[AuthPass from the Chrome Web Store](https://chromewebstore.google.com/detail/ihihmaghjcnhlgihikkiopeikigoicli)
in that browser. Extension 0.8.0 still says Chrome in its instructions.
For Firefox, follow the [separate add-on instructions](../../../browser_extensions/autofill/firefox/README.md).
AuthPass pairs one profile at a time. Disconnect before switching browsers.
The selector chooses where to register and open the guide. The matching
codes identify the actual profile, so compare them in the intended window.
**Pair browser** first registers the helper for the
current OS user if needed. Opening the settings only reads the registration.
**Register helper** appears only while a paired browser can't reach this copy.
If it belongs to another copy, AuthPass asks
before replacing it. Pairing requires device authentication and explicit database
selection. Access starts locked after an app restart. Disconnect before
removing registration or switching installations.

- Windows x64 requires a machine-wide stable browser and Windows Hello.
  Chrome, Edge and Brave can read Chrome's native messaging registry key.
  Firefox has its own Mozilla key and a separate helper in the installer,
  portable and Windows 11 Store builds.
  A browser-specific registration or administrator policy may override it.
  Use the [latest beta installer](https://data.authpass.app/data/artifacts/AuthPass-setup-latest.exe)
  or [portable ZIP](https://data.authpass.app/data/artifacts/AuthPass-portable-latest.zip).
  See the [Windows beta guide](BETA.md#windows-desktop-beta) for build numbers
  and setup with a test database.
  [Release staging](../windows/create_release.sh) compiles the helper with
  MSVC and writes its manifest beside AuthPass. The installer removes
  the current user's registration only if it still points at this install.
  Other users and portable users should remove registration in the app.
  If you moved a registered portable folder, select **Pair browser**
  at the new location and confirm **Repair registration**. AuthPass checks
  for its own registration marker and that both old files are missing on
  a connected local drive. An intact second installation keeps its registration.
  Finish pairing at the new location. Disconnect before moving when possible
  because returning to the original path can restore its saved pairing.
  For the Microsoft Store package on Windows 11, see the
  [MSIX installation and upgrade checks](../windows/passkeys/README.md#browser-autofill).
  Store build 3173 predates the helper. After updating a paired Store
  installation, open AuthPass once to refresh the registration.
- On Apple Silicon with macOS 15 or later, select or create
  `~/Library/Application Support/Google/Chrome/NativeMessagingHosts` for Chrome
  and Brave, or `~/Library/Application Support/Microsoft Edge/NativeMessagingHosts`
  for Edge. [Brave uses Chrome's folder on Mac](https://github.com/brave/brave-core/blob/master/app/brave_main_delegate.cc).
  AuthPass remembers each folder as a separate security-scoped bookmark
  and does not ask again. The [archive build](../build-macos.sh) stages a signed
  helper for App Group `64ZPC769JY.authpass.chrome` before Xcode seals
  the app. Build on Apple Silicon with macOS 15+, Node 22+ and the release
  signing keychain. [Checks](check_release.py) verify the archive, the
  unpacked Mac App Store package and the timestamped Developer ID export.
  The rest of the app retains its existing system requirements.
- Linux x64 requires the publisher's stable desktop package and polkit, see
  [Linux](#linux).

All platforms use the [registered public key](../../../browser_extensions/autofill/README.md#registered-identity)
and keep `app.authpass.demo` for compatibility with the extension. The
release builds set `AUTHPASS_CHROME_BETA=true` and `AUTHPASS_CHROME_TEST=false`.
None ships the unpacked extension, sample databases or launcher.

### Installed TestFlight and Mac App Store check

[Apple re-signs Store downloads](https://developer.apple.com/documentation/technotes/tn3161-inside-code-signing-certificates/).
The local archive checks verify the upload signature. To check a downloaded
build without starting it, set `app` to the installed app path and `out`
to a scratch directory. From `authpass/` run on Apple Silicon with macOS 15+:

```sh
swiftc -target arm64-apple-macosx15.0 _tools/s1/PeerIdentity.swift \
  _tools/chrome_fill/CheckInstalled.swift -o "$out/check-installed"
"$out/check-installed" "$app"
```

Expect both signing identifiers to pass. The tool applies the live
bridge’s identity rule to files on disk. It also accepts Developer ID.
Record the installation channel and build separately. Then launch the
downloaded build in a clean macOS test account with Chrome Stable, register
the helper and follow the [reviewer guide](../../../browser_extensions/autofill/chrome/store/README.md#test-instructions-tab)
with a synthetic database. Verify discovery, matching pairing codes, scoped
fill and lock after restart. This exercises the sandbox and the live peer
checks that the offline tool cannot test.

## Standalone test kits

For a prebuilt kit see [the tester guide](BETA.md). Both test kits use
`lib/env/development.dart` with `AUTHPASS_CHROME_BETA=true`.
The [workspace](../../lib/browser/desktop.dart) and
[open database adapter](../../lib/browser/open_files.dart) use the
running app's open files. Test only with synthetic files and the local
HTTPS sign-in page. The Mac build uses a sandboxed Flutter app and the signed
[S1 bridge](../s1/README.md).

## Install the demo

The [Firefox test kit](../../../browser_extensions/autofill/firefox/README.md)
uses the interactive Mac build below or the Windows and Linux preview
scripts with an explicit Firefox flag. Follow the Firefox instructions for
loading the add-on, registering the helper and running real-app checks.

Use Apple Silicon, macOS 15 or later, Xcode, the project's Flutter SDK,
CocoaPods, Ruby with the xcodeproj gem, Node 22 or later, OpenSSL and an
existing Developer ID Application identity for team `64ZPC769JY`. Set
`out` to an absolute scratch directory.
Use Google-signed Chrome Stable (tested with 159.0.8154.59).
Run from `authpass/` with a fresh build directory.

```sh
flutter pub get --enforce-lockfile
export S1_SIGN='Developer ID Application: … (64ZPC769JY)'
chrome='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
bash _tools/chrome_fill/build.sh "$out/demo"
open "$out/demo/AuthPass.app"
node "$out/demo/sample.mjs"
```

The build produces a signed app and a separate `extension` folder. Keep
both in place. The interactive Node command serves the sample website
and opens Chrome with a dedicated `demo-profile`. It does not install
anything, start AuthPass or enable remote debugging.

1. In that Chrome window open `chrome://extensions`, enable **Developer
   mode** and choose **Load unpacked**. Select `$out/demo/extension`.
   Look for **AuthPass Password Manager** with ID
   `ihihmaghjcnhlgihikkiopeikigoicli`.
2. Open `personal.kdbx` and `work.kdbx` from `$out/demo/samples` in the
   beta app. The passwords are `sample-personal` and
   `sample-work`. Choose **Settings → AutoFill → Pair browser**.
   Choose **Test profile** and select `$out/demo/demo-profile/NativeMessagingHosts`.
   The [installer](Host.swift) writes `app.authpass.demo.json` there.
   Repeat this step if the app moves. The kit remembers the folder until you
   remove the registration, so you can then choose the other profile.
   In AuthPass, use **⇧⌘Y** to switch between the vault and Chrome preview.
   **F6** focuses the switch. Press Enter or Space to activate it.
3. Open **Extension options**. Choose **Check connection** after
   starting the app or repairing the registration.

## Pair and fill

1. In the extension options, click **Open AuthPass**, and then **Pair browser** in
   AuthPass. The code appears in Chrome by itself. You can also click
   **Pair browser** first, and **Compare codes** in Chrome within 90 seconds. Cancel if the codes differ.
2. Select **Personal**, **Work** or both in AuthPass. With two open databases, neither is preselected.
   Choose when to authenticate. Click **Codes match · Pair** and confirm with
   Touch ID or Apple Watch. A Mac with neither asks for the login password.
   Then click **Open test page** in Chrome, which opens the sample page in
   the kit. If you have an older
   sample-only pairing, reset it in the app and pair again.
3. Press **⇧⌘Y** (Shift-Command-Y) on the sample page to open the AuthPass
   chooser. Or focus an empty username or password field. Click **AuthPass** at its
   right edge or move to the button with Tab and press Enter. Escape hides
   the button and returns focus to the field. Typing hides the button and
   clearing the field brings it back. **AuthPass** in Chrome's
   Extensions menu still works. If the shortcut is taken, open
   `chrome://extensions/shortcuts` and assign a free key to AuthPass.
4. AuthPass shows the destination above its password list. Check it and
   choose a login. Personal offers **personal**. Work offers **work** and
   **shared**. The latter requires **Fill once** because it belongs to a
   different host. An unrelated login only appears when you search or choose
   **Search all logins**. A deleted login and one in a search-disabled group
   should never appear.
5. Check the filled fields. The extension never submits. The page blocks
   submissions as well. Reload to try another account, or follow the
   username-only and password-only links and make a fresh choice on each.
   Try **Dynamic sign-in** and leave the chooser open for a few seconds.
   The username has no autocomplete marker and the page updates every second.
   Both fields should still fill when you choose an account.
   Try **One-time code** too. **personal** has a normal code. The one of
   **work** changes every 15 seconds. If you choose it in its last five
   seconds, AuthPass says that it waits for the next one. **Separate digits**
   should fill all six boxes for **personal** and stay empty for an eight-digit code.
6. Click **Lock browser access** or quit and reopen just the app. After
   restarting, reopen at least one paired file and return to
   **AutoFill**. The others say **Not open in AuthPass** there.
   Click **Check connection** in the extension. Expect **Ready to fill** and that AuthPass will ask to unlock first.
   To restart Chrome alone, quit the test browser and run the same
   `node` command again. Leave AuthPass running. No new pairing is needed.
   Open the sample page and request a fill with the button in the password
   field. AuthPass comes to the front and asks for Touch ID right away, before
   showing any accounts. Cancel that once, and go on with **Unlock**. Cancel or
   navigate away to stop the request.
7. While the chooser is open, press **⇧⌘Y** in AuthPass to switch to
   **AutoFill** and try **Disconnect browser**. This cancels the request and
   revokes access. To only change the selection, use **Add…** and **Remove**
   next to the databases instead.

The [manifest key](../../../browser_extensions/autofill/chrome/manifest.json)
gives the interactive unpacked build the registered Chrome Web Store ID.
This public key does not authenticate a browser profile or prove the
extension came from the Store. Use the dedicated test profile for the
sample launcher. The interactive Mac build also offers
[regular Google Chrome](BETA.md#use-regular-google-chrome-on-mac).
The user must select the exact per-user Google Chrome native messaging
folder. Registration makes the helper available across that user's
Chrome profiles. Pairing and approval still apply to just one profile.
The simulated presence build only offers the test profile.
When moving from the old development ID, disconnect and remove its
registration with the old app, remove the old extension, then rebuild
and pair again. Alternatively use a fresh demo profile and reset the
previous pairing in the app. Each new build creates new encrypted files
that require explicit approval. See the
[extension release guide](../../../browser_extensions/autofill/README.md).

To uninstall, **Disconnect browser** in AuthPass to revoke the pairing,
then click **Remove registration** and select the same folder. Remove
the extension in Chrome before deleting the build. Removing the host
registration by itself does not revoke a pairing.

### Platform scope

The Manifest V3 package uses Chrome's [native messaging API](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging).
The Store package has no site access when installed. Only the kit's unpacked
extension may use the local sample site. After pairing, the extension asks
once whether to show its button in login fields on all websites. The same
choice is a switch in the options. **Add site** requests optional access
for one HTTPS hostname instead. Chrome's grant covers all ports. The client
limits the extra field button to port 443, and a single grant to that exact
hostname. Reload the page after granting access. Turning off all websites
keeps single sites. Removing the last grant for a page cancels its in-flight
field request. The toolbar action
uses [activeTab](https://developer.chrome.com/docs/extensions/develop/concepts/activeTab)
and `scripting` to check the current document. AuthPass allows
these requests by default once paired and unlocked. The user can turn off
**Fill logins on websites**. The choice survives a restart. Disconnecting
restores the default. The automated test exercises this branch
on the local site at port 8444. Linux has no native host yet.
The Store item is an unpublished draft.

### Windows preview with open databases

Use an isolated Windows 11 x64 test account with Windows Hello, machine-wide
Google Chrome Stable, the Flutter SDK, Visual Studio 2022 C++ tools and
Windows 11 SDK, Node 22+ and OpenSSL on PATH. Use synthetic data only.
This is an unsigned development build. Run from `authpass/` in PowerShell
with a fresh absolute scratch directory in `$work`.

```powershell
flutter pub get --enforce-lockfile
& .\_tools\chrome_fill\windows\preview.ps1 -Work $work
```

The [script](windows/preview.ps1) launches a portable development build
and starts the sample site. Add `-BuildOnly` to prepare just the kit in
`$work\portable`. Run `App\AuthPass\authpass.exe` and `node sample.mjs`
from the kit. In the dedicated Chrome profile, load the unpacked extension
from `$work\portable\extension`. The interactive build uses the registered
ID and leaves remote debugging off.

1. In AuthPass, open `personal.kdbx` and `work.kdbx` from the adjacent
   `Resources` directory using `sample-personal` and `sample-work`.
2. Select **Settings → AutoFill → Pair browser**. This also registers
   the helper for all Chrome profiles of the test user. Compare codes
   in the extension and the app. Select only **Personal** and confirm with
   Windows Hello. The preview blocks pairing if Hello is unavailable.
3. Use the field button or **Ctrl+Shift+Y** on the sample site. Verify that
   only Personal appears. Use the back arrow or **Ctrl+Shift+Y**
   in AuthPass to manage open files.
   Close the selected file during a request and check the form stays empty.
4. Restart `authpass.exe` from the same directory while Chrome stays open.
   Request a login while locked, then reopen the original vault, from Recent
   or with the file picker. A copy in another folder must not count.
   Return to **AutoFill** and require a fresh Hello check
   to unlock the waiting request. **Lock browser access** leaves the app's own open
   files alone. **Disconnect browser** revokes the grant. Disconnect and
   choose **Remove registration** before removing the extension.

The [open-file adapter](../../lib/browser/open_files.dart) borrows saved, autofill-enabled
files from the same KdbxBloc as the rest of the app. See
[Pairing and database scope](#pairing-and-database-scope) for how a grant
finds them. Closing, editing or excluding a file in use locks Chrome access.
The chooser
shows the database name, local filename and a short identifier to distinguish
copies. If the native listener stops, Chrome access locks and the app stays
open so you can save your changes before restarting. The preview
never unlocks the user's files itself. It uses a separate storage namespace
with automatic updates, proprietary cloud integrations and website icon
fetching disabled by default.

The [Windows integration](windows/security.cpp) stores one current-user
[DPAPI](https://learn.microsoft.com/en-us/windows/win32/api/dpapi/nf-dpapi-cryptprotectdata)
record under HKCU per extension ID and installation directory. Each copy
uses the resolved directory in both the registry value name and the DPAPI
binding. Upgrades at the same path retain the pairing. Legacy unscoped
preview records are ignored and require pairing again. The record contains
the scoped grant, the browser's public signing key and the reply key.
It contains no database password.
It replaces the grant with an invalid record before deletion. A failed
deletion then requires reset. If a change can't be written, the grant is
cleared the same way. There is no separate marker as on the Mac: if Windows
refuses every write, the previous grant stays and returns after a restart, with
a database that was just removed. AuthPass locks access and reports the error.
A reset needs to write, too, so it only helps once Windows allows that again.
DPAPI does not isolate programs running as
the same user. The desktop
[verification prompt](https://learn.microsoft.com/en-us/windows/win32/api/userconsentverifierinterop/nf-userconsentverifierinterop-iuserconsentverifierinterop-requestverificationforwindowasync)
accepts Windows Hello including a PIN. Session lock, disconnection and
suspend notifications invalidate approvals and pending fills.

### Windows Chrome test on AWS

Use the [disposable Windows GUI controller](../windows/vm/README.md)
from the repository root with an authorized AWS session. This provisions
billable resources, signs in once as the VM's limited test user, then
deletes the stack. Choose a new absolute scratch directory for `run` and
use a trusted public commit containing the bridge and scenario.

```sh
revision=$(git rev-parse HEAD)
AWS_PROFILE=authpass-windows AWS_REGION=eu-north-1 \
  authpass/_tools/windows/windows-vm-run.sh --allow-desktop "$run" \
  --revision "$revision" \
  --scenario "$PWD/authpass/_tools/chrome_fill/windows/scenario.ps1" \
  > "$run.log" 2>&1
```

Check the exit status, `DELETE_COMPLETE` in the controller log, `result.json`,
`run.log`, `driver.log` and `restart.log` under `$run/evidence`, and the captures.
The images show the connection screens and the empty form before filling.
Check `app.png` and `hello.png` for the interactive kit launch and
unavailable Windows Hello state. The
[scenario](windows/scenario.ps1) checks the machine-installed Chrome
publisher and a pinned Node download. It builds a test variant,
generates fresh encrypted KDBX samples and compiles a random test extension
origin into the native host. It registers only that origin under the test
user's Chrome NativeMessagingHosts key and removes its registration on exit.
The test never grants the Store extension access to simulated authentication.

For the installer check use [release_scenario.ps1](windows/release_scenario.ps1)
as the scenario instead. It compiles a release build with the development
entry point, packages it with Inno Setup and checks installation, Chrome
discovery with another copy already running, upgrade and removal. It also
moves a registered portable folder and checks that only a confirmed repair
replaces the registration. **Pair browser** needs an open database, so a small
program beside the app makes the same registration calls, after the script
has verified that installation and startup left the registry untouched.
Inspect `installed.png` and `chrome.png`. A successful probe does not test
Windows Hello approval. Repeat pairing on an enrolled machine.

On a disposable Windows desktop with all three browsers and Node 22 on PATH,
run [check_browsers.ps1](windows/check_browsers.ps1) with `-Work` pointing
to a fresh directory after `flutter pub get`. It builds the desktop app
with the development entry point, registers the release helper and probes
discovery in fresh browser profiles with the pinned 0.8.0 sources and store ID.
This tests the bridge without opening a vault or approving a Windows Hello prompt.

The [host](windows/pipe.cpp) checks both standard streams against the same
supported browser process in this session. It accepts a direct browser parent
or the system command processor launched by that same browser process.
The driver leaves the browser's native messaging launch policy unchanged.
It checks the argument, limits each message to 16 KB and
withdraws requests if Chrome disconnects. The reader and host check the
local named pipe's peer process against the expected sibling executable.
These path checks assume an isolated, trusted VM. They do not authenticate
the unsigned test binaries against a hostile process running as the same
user. The [channel](../../lib/browser/windows/channel.dart) uses the same signed requests
and encrypted replies as the Mac preview. The VM probes Hello availability
but simulates consent for the two pinned fixtures. It tests a native session
lock notification, restart, policy restoration, denial, closing and reopening
an app vault, revocation and failed deletion. Test real Hello approval and
cancellation on an enrolled Windows device before release.

### Linux

It needs x64, polkit and a keyring such as GNOME Keyring. Use a vendor package
with one of the following paths. Snap and Flatpak layouts are unsupported.

| Browser | Executable | Profile directory under `~/.config` |
| --- | --- | --- |
| Chrome | `/opt/google/chrome/chrome` | `google-chrome` |
| Microsoft Edge | `/opt/microsoft/msedge/msedge` | `microsoft-edge` |
| Brave | `/opt/brave.com/brave/brave` | `BraveSoftware/Brave-Browser` |

The [release build](../release.sh) puts the helper and the polkit policy next
to the app. The .deb installs the policy as well, see
[build_deb.sh](../linux/build_deb.sh). Whoever uses the tarball has to do that
once, in the folder of AuthPass:

```bash
sudo install -m 644 app.authpass.policy /usr/share/polkit-1/actions/
```

Without the policy, AuthPass can't ask for the password and refuses to pair.

The Snap and Flatpak don't offer any of this. They can't write to the folder of
Chrome, and don't see which program is at the other end of the socket.

For a preview with synthetic vaults, install clang and Node 22+. From
`authpass/`:

```bash
sudo install -m 644 _tools/chrome_fill/linux/app.authpass.policy /usr/share/polkit-1/actions/
_tools/chrome_fill/linux/preview.sh /path/to/new-folder
```

Start `authpass` in there, and load its `extension` folder in Chrome.

The parts that differ from Windows are in [lib/browser/linux](../../lib/browser/linux):

- AuthPass listens on a Unix socket in `$XDG_RUNTIME_DIR`. Both ends ask the
  kernel for the program at the other end and compare its path. The
  [helper](linux/host.cpp) also requires Chrome as its parent. This keeps out
  accidents and simple imitations. Any program of the same user can get around
  it, for example by loading its own code into Chrome with `LD_PRELOAD`.
- The pairing is in the keyring, under a name for the installation folder. An
  unlocked keyring doesn't keep out other programs of the same user either.
  They could read the keys in there, or change how often AuthPass asks.
- Access ends when the screen locks, another user takes over the screen or the
  computer sleeps, see [session.dart](../../lib/browser/linux/session.dart).
  AuthPass asks the desktop every few seconds as well. It asks every running
  screen saver, because with several desktops installed only one of them knows,
  and never starts one. It doesn't offer Chrome autofill on desktops that can't
  answer, such as Sway or i3. If a screen saver of another desktop runs there
  anyway, it always says "not locked", and AuthPass doesn't notice the lock.
- The desktop also needs a polkit agent, which shows the password prompt.
- polkit shows the text of the policy, not the website. AuthPass shows that.
- The administrator can set up polkit to approve without a password. AuthPass
  asks polkit first whether it would, and doesn't take that for a check. Chrome
  can't be paired then. If polkit remembers a password for a few minutes
  instead, checks fail until it has forgotten it.
- Wayland doesn't let AuthPass come to the front when Chrome asks for a login.
  GNOME shows a notification that it is ready. Hiding and showing the window
  would work, but Flutter 3.50 leaves it black.
- After an update of the package, Chrome reaches AuthPass again once AuthPass
  was restarted.

For the automated test, use a disposable machine with a graphical session,
D-Bus and an unlocked keyring:

```bash
_tools/chrome_fill/linux/preview.sh /path/to/smoke --smoke
node _tools/chrome_fill/run.mjs /opt/google/chrome/chrome /path/to/smoke/authpass --smoke-headed
node _tools/chrome_fill/run.mjs /opt/google/chrome/chrome /path/to/smoke/authpass --smoke-restart
```

It simulates the approval, for passkeys as well. Test the polkit dialog, a real
screen lock and Wayland by hand before a release.

## Mac sample databases

The [Mac build](mac_runner.sh) stages a separate copy of the Runner project,
links the Chrome channel alongside the Flutter plugins and removes the app's
URL schemes. Only the test kits show a permanent workspace switch. The
[generator](generate.dart) creates two encrypted synthetic KDBX files.
Use the copies in `samples` to avoid changing the signed app. The automated
build opens only its bundled fixtures and checks the encrypted file digests
before allowing access. It uses a separate App Group and extension ID.

In the interactive build, open files yourself in AuthPass. The chooser
checks that the selected saved files remain open and eligible before
returning a login. The [human matcher](../../../autofill_shared/lib/human_autofill_matcher.dart)
checks the URL and additional KP2A URLs. The chooser skips deleted entries,
search-disabled groups, protected previews and field references.

The chooser is AuthPass's own [password list](../../lib/ui/screens/password_list.dart),
limited to the logins of the paired databases that can be filled. It opens
over whatever AuthPass has open and gives that back afterwards. Logins saved
for the site come first. Without any, all are listed. Searching works as it
does everywhere in AuthPass, and the request never fills in a search.
A login saved for another registrable domain, or for none, needs its own
confirmation showing both addresses. That approval covers one request.
**Remember this website for this login** saves the origin after the fill, as
the main URL if there is none and otherwise as the next free `KP2A_URL` alias.
It is offered only for a login without a website, or with one on the same
registrable domain. A login of another website can be filled once, so that one
wrong choice on a fake page doesn't give it the login for good.

**New login** saves an entry for the requesting origin before filling it. On a
form that asks for a new password it is all that the chooser shows, and no saved
password can be filled there. If the vaults have a login for this website and
username already, the chooser names it and doesn't save another one.
Both saves refuse a database with unsaved edits, an open editor or no write
access, and never merge. While AuthPass saves, status requests are answered
and fills wait. A failed save removes the change again. **New login** then
stays open for another try. The next request shows that a website could not
be remembered.
If Chrome disconnects or the request times out during a save, the login can
still end up saved without being filled. For a form with a new password AuthPass
then says so, because nobody could fill it there later. The smoke build pins its databases,
so it tests search but not saving.

## Mac presence (P24)

The [interactive Runner](Presence.swift) uses a fresh LocalAuthentication
context for pairing, for reducing how often it asks, and when a fill requires
a check. It uses Touch ID alone or Apple's
[biometrics or companion policy](https://developer.apple.com/documentation/localauthentication/lapolicy/deviceownerauthenticationwithbiometricsorcompanion)
when the paired companion type is Apple Watch. Only a Mac with neither uses
[device owner authentication](https://developer.apple.com/documentation/localauthentication/lapolicy/deviceownerauthentication),
which asks for the login password. Where Touch ID or a Watch is set up, the
password is never offered, even after a lockout. Any program that knows the
login password can pass this check, so it protects less than Touch ID.
A failed or cancelled prompt denies the operation.

The choice applies to this pairing. You can change it in the connected
AuthPass window. Tightening takes effect immediately.

- **Every 15 minutes** is the default if AuthPass never locks by itself, and in
  the preview. Pairing counts as a successful check. So does opening a paired
  vault in AuthPass.
  The first fill at or beyond 15 minutes since the last successful check
  prompts again. Fills inside the window do not extend it. A continuous
  clock counts time asleep.
- **Before every fill** asks after choosing the login, including after a
  **Fill once** confirmation for a related host.
- **Never** skips fill authentication. It is the default for new pairings, as
  AuthPass [locks by itself](../../docs/auto-lock.md). Anyone controlling this
  profile and the desktop could request and approve fills while a vault is
  open. Pairing and saving still require device authentication.

Saving a new login and remembering a website ask every time, whatever this is set
to. That check also covers the fill that belongs to it. In the preview, unlocking
access comes first if it is locked, and asks separately.

To check the real prompt, pair and choose **Before every fill**. Cancel a
fill and verify both fields remain empty. Try changing to **Never**, cancel,
and verify **Before every fill** remains selected. On a Watch-equipped Mac,
follow the system prompt on the Watch. Hardware approval requires a person.

## Repeat the checks

Automated tests use a second signed build with its own bundle identifier
and App Group (`.chooser.smoke`). It compiles in simulated authentication and
a controllable clock. The interactive build excludes that implementation.
The launcher rejects a mismatch between the requested mode and build.

```sh
bash _tools/chrome_fill/build.sh "$out/smoke" --smoke
node ../browser_extensions/autofill/chrome/extension_test.mjs "$out"
node _tools/chrome_fill/check_fields.mjs "$chrome" "$out"
node _tools/chrome_fill/check_frames.mjs "$chrome" "$out"
node _tools/chrome_fill/run.mjs "$chrome" "$out/smoke" --smoke
node _tools/chrome_fill/run.mjs "$chrome" "$out/smoke" --smoke-headed
AUTHPASS_TEST_UPGRADE=1 node _tools/chrome_fill/run.mjs "$chrome" "$out/smoke" --smoke-restart
flutter test test/autofill/autofill_page_test.dart test/autofill/chrome_frame_test.dart test/autofill/chrome_chooser_test.dart test/autofill/chrome_codes_test.dart test/autofill/chrome_new_login_test.dart test/autofill/chrome_pairing_test.dart test/autofill/chrome_presence_test.dart test/autofill/chrome_open_files_test.dart test/autofill/chrome_databases_test.dart test/autofill/chrome_windows_test.dart
```

Keep `out` off `/tmp` and `/private/tmp`. The folder and peer checks compare real paths and
reject its symbolic link. The app waits for drawn frames, so leave the Mac
alone while a test runs.

The upgrade check requires commit `0366ccb7911916de34a95de2104a08ae0752475f`
in local Git history for the 0.4.0 client. The test pairs that client and
loads the current extension at the same path with the same test key,
checking the running worker version. Omit the variable to use the current
client throughout. The test uses a single disposable profile. It restarts AuthPass
while Chrome stays open, verifies the unavailable state and rejects a
pre-restart signed request. It then restarts Chrome alone and fills after
unlock. The smoke harness uses the same [registration code](Host.swift)
with a test directory in place of the interactive folder picker. CDP loads
the same extension directory at each browser launch. Verify **Load unpacked**
persistence and the folder picker separately using the manual steps above.
The test also checks persistence of Personal-only scope and
the every-fill setting, denial and withdrawal during unlock, locking during
approval, closing a KDBX file with the chooser open and a successful fill
after reopening it. It simulates a failed Keychain deletion,
checks that the next launch requires a reset, and verifies that the old
Chrome keys still fail after another restart. The smoke build has its own Keychain record. The tests
reset it on a fresh run and disconnect after the final fill.

The headless and headed smoke tests check direct launches fail even with the pinned
extension ID. They compare the two displayed codes without logging them,
cancel a pairing, simulate a failed key write, check Personal-only access,
disconnect mid-fill, and pair again with both databases. They exercise
authentication denial, revocation and navigation during authentication,
invalid signatures, obsolete keys, wrong origins, extra fields, oversized
messages, replay, response binding and withdrawal on port close. The Dart
tests cover the time window, setting changes, late approvals, pairing
expiry, database scope, stale runs, request policy and frame parsing.

For the negative browser check, set `cft` to the ad hoc signed
[Chrome for Testing executable from S11](../s11/README.md#reproduce).
Use the same build that passed the smoke tests. The browser must reach the
host and disconnect without opening the chooser or receiving a reply.

```sh
node _tools/chrome_fill/run.mjs "$cft" "$out/smoke" --reject-parent
```

The browser tests use Chrome's private debugging pipe to click the field button,
exercise keyboard access and call the toolbar handler. They reject a
page-scripted click. They use pointer events on rendered Flutter controls and
exercise Chrome native messaging, the Unix socket, field writes and browser
events. For a related account, the checks wait for the rendered **Fill once**
button, verify that Chrome has no reply and the fields are still empty,
then exercise approval and cancellation in separate requests.
The headed run also exercises showing and hiding the chooser.
The tests check the shortcut that Chrome assigned with `commands.getAll()`.
The [action command](https://developer.chrome.com/docs/extensions/reference/api/commands#action_commands)
invokes the toolbar action without a page key listener. The manual path
above covers the actual keystroke and clicking the Chrome menu.

## Pairing and database scope

The demo has one human profile per build. AuthPass opens a 90-second pairing
window, which starts over once when the comparison code appears. The Runner
generates a new X25519 key and first sends only a commitment, the SHA-256 of
that public key and the run ID. The extension setup tab then generates Ed25519
signing and X25519 key agreement keys and sends their public parts with the
commitment. The Runner accepts one such offer and answers with its public key,
which the extension checks against the commitment before it shows a code.
Neither side can choose a key that depends on the other one.
Both sides use HKDF-SHA256 with the run ID and all three public keys in the
salt. Separate labels derive the displayed comparison code and the AES-GCM
reply key. The comparison code never crosses the native messaging bridge.
The [setup page](../../../browser_extensions/autofill/src/pair.js)
and [Runner](Demo.swift) use Web Crypto and
[CryptoKit](https://developer.apple.com/documentation/cryptokit/curve25519).

The extension signs a pairing request. AuthPass waits for the person to
compare codes and approve a nonempty selection before sending an encrypted
challenge. The extension stores its non-exportable signing and reply keys in
the demo profile's IndexedDB, reads them back and signs the challenge.
Access starts only after this receipt. Otherwise the attempt expires 90
seconds after the code appeared.
The [Runner](../../lib/browser/pairing.dart) selects entries only from the allowed files before matching and
checks membership again before release. Database names, account lists and
scope choices stay in AuthPass.

The [AutoFill page](../../lib/browser/page.dart) lists every open or paired
database and why Chrome can't use it: closed, unsaved changes, signed out of
its cloud storage or AutoFill turned off. The others work without it. On a Mac
the same list says whether Safari and other apps can use a database, see
[the Mac extension](../../../docs/autofill/macos.md#phases-1-and-2-as-built).
Only the list and its switch are shared. Turning on AutoFill for the Mac gives
Chrome nothing, and the switch never adds a database to a pairing. An
approval covers only the paired databases that were ready at that moment.
When another one becomes ready, access locks and asks again. During a request
this waits until the request ends.

**Add…** asks for Touch ID or Windows Hello with the name of the database.
**Remove** works at once. Removing the last one disconnects Chrome. Both work
while access is locked, and Chrome keeps its keys.

A grant binds the source UUID and the root group UUID. Choosing a file again
in the cloud list or the file picker creates a new source, so the grant also
remembers a fingerprint of the location: the path of a local file, or the
file ID of the cloud provider, together with the root group UUID. For WebDAV
that ID is the full address and the user name. While AuthPass can't tell the
file ID, for example when signed out, Chrome can't use or be given that file.
AuthPass checks again whenever the AutoFill page is shown. A copy stored
elsewhere does not match and has to be added. A file that replaces the
paired one at the same place and has the same root group does match.

Names and locations are stored with the grant, never full paths. Pairings
from AuthPass 1.10.0 and older have none. They keep working and get them with
the next unlock. AuthPass 1.10.0 can't read a pairing with names, so going
back to it needs a reset. On Windows the whole record has to fit into 4096
bytes. With many databases, names are shortened, then left out. With about 30 or
more, locations are left out, too. A database chosen again then has to be added
again.

Each signed request includes the run, Runner public key, origin, step and
a single-use nonce. The bridge can see this metadata. The encrypted reply
uses the original signed request body as associated data. A disconnect
invalidates the grant even if the old keys remain in the test profile.

### Restart and lock

After verifying the storage receipt, the Runner uses [SecItem](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains)
to store one generic-password item in the local Mac Keychain. Its service
uses the bundle ID and its account is the hash of the pinned extension key.
It holds the Chrome verification key, public app identity, reply key, scope,
identifiers derived from the source and root UUIDs, database names,
location fingerprints, presence configuration and frequency. No login values
or authentication times are saved in this item. If the record is unreadable or the presence
configuration changes, reset the pairing in AuthPass. An empty marker in
the Runner sandbox blocks restoration during a Keychain write or deletion.
If the operation fails or is interrupted, the marker stays until reset.
If the marker itself cannot be written, the change fails. Keep the demo
open and reset the pairing before quitting if AuthPass reports an error.

The Runner generates a fresh run ID on startup. The extension asks the
native host for this public ID before each new operation. This probe
reveals no account, pairing or lock state. Chrome checks the connection
using a signed status request and an encrypted reply with the lock state.
The extension never retries an interrupted fill. A status check never
unlocks Chrome access. Each restart begins locked. The app must have
at least one paired database open before Chrome gets access.

AuthPass on a Mac has only one lock: opening a paired vault also opens it for
Chrome, and locking AuthPass locks both, see
[auto-lock.md](../../docs/auto-lock.md). The preview, Windows and Linux have a
separate lock for Chrome, which works as follows.

A request for a login asks for that by itself if one is open. If the person
opens it only then, they choose **Unlock**. The same goes for 30 seconds after
such a question ended without an approval, because a website can have its
visitors click again and again.
A successful unlock starts a fresh 15-minute window. **Before every fill**
still asks again at selection.

Locking Chrome access releases the chooser's references, clears recent
approval and cancels pending requests. AuthPass keeps ownership of the
open files. The preview also locks Chrome access on Mac sleep, display
sleep and session deactivation.

## Signed transport

The build embeds a public extension key in the signed app and pins its
extension ID in the launcher. The test harness
registers the nested helper in the dedicated Chrome profile. It enables extension
debugging only for that child process and uses
[`Extensions.loadUnpacked`](https://chromedevtools.github.io/devtools-protocol/tot/Extensions/#method-loadUnpacked)
over its private pipe. Node serves the loopback page and coordinates tests.
Chrome starts `authpass-bridge` for each request.

Before connecting, the chooser launcher checks the live direct parent against
the Apple Developer ID certificate chain and a matching stable identifier and
team pair. Chrome uses `com.google.Chrome` / `EQHXZ8M8AV`, Edge uses
`com.microsoft.edgemac` / `UBF8T346G9` and Brave uses `com.brave.Browser` /
`KL8N8XSYF4`. The release launcher and interactive Mac kit also accept Firefox with
`org.mozilla.firefox` / `43AQ936H96` only for Mozilla's manifest path and
the add-on ID `autofill@authpass.app`. The launcher checks the same parent
again after the socket handshake. The standalone S1 ping build alone permits
direct launches.

The Runner and launcher use the dedicated `64ZPC769JY.authpass.s1.chooser`
App Group. The Runner checks the launcher before acknowledging the
connection. The launcher checks the Runner's socket audit token, signature
and enclosing bundle path before it reads the request. The Runner checks the
launcher again on that same socket before decoding it.

These checks keep out accidents and simple imitations. Another program of the
same user can connect first and then turn itself into the real launcher with
`exec`, which keeps the socket. It gets no logins that way, because every
request for them needs the key from pairing.

The [helper](Channel.c) relays a single length-prefixed
message in each direction, capped at 16 KB. It answers only `{"start":true}`
itself, by starting the AuthPass around it. That must not inherit Chrome's pipe,
because Chrome would keep the connection open until AuthPass ends. While the
chooser is open it monitors Chrome's pipe for disconnects and extra input.
Only one demo Runner can own the listener at a time.

## Boundaries

- Each site launch creates a new loopback port and short-lived
  certificate. Only the child browser maps `login.example.com:8443`
  (also port 8444, `accounts.example.com` and `sub.accounts.example.com`
  during automation) to that port on loopback and
  accepts the certificate's public key. Mac registration lives in
  that browser's profile. Windows uses a per-user registry entry.
- The field button depends only on the form. It contains no account data.
  The page can see or imitate it. A trusted click (including a browser
  automation click) can request the chooser, so the worker rate-limits
  requests. The person still chooses an account in the AuthPass window.
  The compact icon on other sites leaves room for password visibility
  controls. Unusual layouts can still overlap the icon. Use the toolbar
  for those forms.
- The extension checks the origin, document ID and lifecycle that Chrome
  reports, and the active tab. For an embedded page, it does so for every
  page above it too, and AuthPass checks that all belong to
  [the same site](../../../docs/agent-access/autofill-and-save.md#embedded-sign-in-forms). It holds the original fields and submission controls
  across the choice. It checks them again after DOM updates and immediately
  before writing. Unrelated updates can continue. Detaching a bound element,
  editing a bound input, changing the destination, hiding the page,
  navigation, a disconnect or a five-minute timeout cancels the request.
- Prefer explicit username and email autocomplete tokens. Following
  [S11](../s11/README.md), infer a username only alongside a password in
  the same form. The only usable text, email or telephone field must be
  an email input or a text input with a login-like name or ID, such as
  `user_login`. A conflicting autocomplete purpose rules out inference.
  A username-only page needs an explicit `username` token. An email
  field by itself could be a newsletter subscription. Each step needs
  its own user request and account selection.
- A one-time code goes only into a single field marked `one-time-code`. It
  is created after the approval, just before the encrypted reply. In its last
  five seconds, or half of a very short period, AuthPass waits for the next
  one. Cancelling, locking or leaving the page ends the wait. The token's key
  never crosses the socket.
- Only the requested fields of one chosen entry cross the socket. The demo
  never changes nonempty fields and refuses ambiguous forms, explicit GET and
  cross-origin actions. Beside a filled username, it asks only for the
  password. It has no shadow-root support, popup
  account list, clipboard, submission or multi-page approval.
- This is a local Developer ID build with synthetic accounts. Between
  checks, a process controlling the paired profile and desktop could
  request fills and choose an account. The protocol is a
  prototype. Keep it isolated from real credentials. See the
  [Phase 1 plan](../../../docs/agent-access/design.md#phases) and
  [human fill policy](../../../docs/agent-access/autofill-and-save.md#what-a-persons-fill-checks-p23).
