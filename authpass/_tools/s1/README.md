# S1 · macOS native messaging

**Local Release test, 2026-12-21.** Xcode exported a timestamped Developer ID
app and a signed Mac App Store package from one test archive. With separate
test containers, both channels registered the embedded helper through a
folder grant and returned `pong` to Chrome for Testing in Default and
Profile 1. See [Release boundary](#release-boundary) for the channel
switching problem and remaining distribution checks.

This is a stand-alone build of AuthPass's macOS AppDelegate, MainFlutterWindow
and MainMenu with a test-only Flutter entry point and installer in place of
plugin registration. No production target imports it. It has no vault, keys,
network listener or pairing. The Runner and launcher check each other's
identity. The ping fixture permits direct launches with the extension
origin for testing. Never send secrets over this protocol.

## Socket peer check

The launcher opens the App Group socket before replacing itself with the
bundled Dart runtime. The Runner gets the peer's audit token directly from
the accepted socket using Darwin's
[`LOCAL_PEERTOKEN`](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/un.h)
and passes it to Security.framework as
[`kSecGuestAttributeAudit`](https://developer.apple.com/documentation/security/ksecguestattributeaudit).
It checks the signing category, team, launcher identifier and bundle
location. Only then does it send a zero byte allowing the launcher to
continue. The launcher reads the Runner's audit token from that same socket
and requires the signing category, team, build's Runner identifier and enclosing
app path. It uses `kSecGuestAttributeDynamicCode` to look up running code
from inside the nested sandbox. Only a verified connection passes through `exec`.
After the AOT program writes its ping, the Runner repeats the check for
the runtime identifier and executable location before replying.

[PeerIdentity.swift](PeerIdentity.swift) uses the system-validated team
`64ZPC769JY` and signing identifier for all three processes. It accepts
Developer ID, TestFlight and App Store validation categories. A local
Apple Distribution upload package is not evidence of an installed Store
signature. Follow the [installed build check](../chrome_fill/README.md#installed-testflight-and-mac-app-store-check)
after distribution. The separate Chrome parent check still requires
Google's Developer ID signature.

The signed tests cover an unrelated same-team group member, a copy of the
genuine helper outside the app, and otherwise valid bundles with changed
launcher, runtime or Runner signing identifiers. In the last case the
substitute Runner still acknowledges the genuine launcher. Each identifier
test requires a signature rejection from the checking side. A failed
connection alone cannot pass them.

The ping fixture carries only a one-byte ping and reply after the handshake.
The [synthetic chooser](../chrome_fill/README.md) uses the same socket checks
with a separate App Group, extension ID, entry point and framed messages.
Only the chooser requires a Google-signed Chrome parent (P24). Neither
fixture authenticates a browser profile.

## Support decision

The macOS browser integration requires **macOS 15 Sequoia or later on
Apple Silicon (arm64)**. This covers Sequoia 15, Tahoe 26 and Golden Gate
27 with one architecture. Even the 2020 M1 models are on Apple's
[macOS 27 compatibility list](https://support.apple.com/en-us/127255).
Intel and older macOS releases are outside the integration's scope.
The production AuthPass deployment target and architectures are unchanged.
When integrating into the full app, gate the browser setup and socket
startup on this capability. Keep the rest of the app available independently.

The original S1 build picked up macOS 27 from the build machine. The new
build targets `arm64-apple-macosx15.0` for the prototype Runner, launcher
and group library. Both app bundles declare `LSMinimumSystemVersion` 15.0.
The Runner and launcher check the OS directly because the shell and Chrome
can execute the binaries without Launch Services.

| Signed S1 component | Architecture | Observed Mach-O minimum |
|---|---|---|
| Runner, native launcher and both copies of group.dylib | arm64 | 15.0 |
| dartaotruntime | arm64 | 14.0 |
| FlutterMacOS.framework and App.framework in the Runner | arm64 | 12.0 |
| bridge.dylib | arm64 | 10.15 |

The SDK components already fit the 15.0 minimum. No custom Dart runtime
build was needed. `build.sh` runs `check_platform.py` after signing to
inspect both plists and all eight binaries with `lipo` and `vtool`. The
check rejected a missing minimum, the old 27.0 target and an Intel binary
in separate negative tests. The table describes build compatibility.
**Execution was tested on macOS 27.0.1 only.** Repeat the browser tests on
macOS 15 and 26 before release.

## Earlier connectivity results

- macOS 27.0.1 (26A434), arm64, Flutter 3.50.3 / Dart 3.14.3 (the repo
  pins Flutter 3.50.0), Chrome for Testing 159.0.8154.112 headless. The Runner
  used Flutter release AOT. The helper used standalone Dart AOT.
- `codesign --verify --deep --strict` passed. The Runner and launcher reported
  `runtime`, team `64ZPC769JY`, App Sandbox and group
  `64ZPC769JY.authpass.s1`. The bridge had only those two entitlements.
  The Runner retained release JIT, network client, Downloads, user-selected
  read/write and app-scoped bookmarks. S1 omits production keychain groups.
  The bundled Dart runtime had only App Sandbox and sandbox inheritance.
  All three executables had hardened runtime enabled and no network server
  entitlement.
- The user selected the empty test profile's `NativeMessagingHosts` directory
  in NSOpenPanel. The app saved a security-scoped bookmark in its test
  container and wrote `app.authpass.s1.json` there. The sole allowed origin was
  `chrome-extension://hemoldkfafeobimnghkipdlfgbkpnpcj/`. The extension uses
  a fixed public test key and only the nativeMessaging permission.
- Both processes independently resolved the same `ping.sock` with
  NSFileManager under `~/Library/Group Containers/64ZPC769JY.authpass.s1`.
  The Runner's `lsof -a -p "$pid" -U` showed that socket and
  `lsof -nP -a -p "$pid" -i` showed no IP sockets.
- On the new 15.0-targeted build, Runner 6508 restored the saved grant and
  rewrote the manifest. Two Chrome launches started helpers 6656 and 6700.
  Each returned `pong` to the worker. After SIGTERM, helper 6743 got errno 61
  and returned `unavailable` without launching the app. Restarting the Runner
  as PID 6751 recovered the stale socket and helper 6793 returned `pong`.
  The Runner locks a sibling file before removing a stale socket.
- In the earlier relocation test, moving `S1 Test` to `S1 Dart ü` left the old absolute
  path in the manifest. Chrome found the manifest but reported
  `Specified native messaging host not found.` Launching the moved app with
  `--restore` rewrote the path without another picker and Chrome got `pong`.
- A direct framed ping returned `06 00 00 00 22 70 6f 6e 67 22`. A wrong
  first argument exited 64 without a reply. A 0xffffffff length returned
  `invalid`. The helper accepts one exact JSON string per port and sends one
  byte over the socket (1 for ping, 2 for pong). Diagnostics go to stderr.

## Why `dart compile exe` failed

Two independent failures occurred before Dart main on this Mac.

1. A bare executable in `Contents/MacOS` trapped in libsystem_secinit.
   The signed Info.plist lacked CFBundleIdentifier. Passing an identifier
   to codesign was insufficient. A nested `S1Bridge.app` fixed this.
2. Even inside that bundle, macOS killed the signed executable (exit 137).
   The kernel reported an invalid executable page with file `<nil>`,
   `signed:0` and `wpmapped:1`. The outer signature verified on disk.

In Dart 3.14.3, `otool -l` showed an `LC_NOTE` named `__dart_app_snap`
pointing to a Mach-O dylib at byte 4734976. The nonzero offset selects
[Dart's own loader](https://github.com/dart-lang/sdk/blob/a1c36d80a694895d4174b7229251261d7d524d2d/runtime/bin/snapshot_utils.cc#L338-L387).
It [reserves non-executable memory](https://github.com/dart-lang/sdk/blob/a1c36d80a694895d4174b7229251261d7d524d2d/runtime/bin/macho_loader.cc#L288-L293)
and [passes that address](https://github.com/dart-lang/sdk/blob/a1c36d80a694895d4174b7229251261d7d524d2d/runtime/bin/macho_loader.cc#L356-L405)
to the [macOS file mapper](https://github.com/dart-lang/sdk/blob/a1c36d80a694895d4174b7229251261d7d524d2d/runtime/bin/file_macos.cc#L80-L159).
For executable segments, the mapper copies bytes into that reservation and
calls `mprotect` to make them executable. The existing reservation skips
the fresh `mmap` branch. The copied pages lose their signed file backing.

As a control, I extracted the 1131952-byte payload from the failed bare
executable, signed it separately and passed it to a sandboxed, hardened
`dartaotruntime`. It returned `pong` with the original Dart code. The key
difference is that a standalone library starts at offset zero, so the SDK
uses the native dynamic loader and macOS can validate the signed library.

## Running without a Flutter engine

`build.sh` uses `dart compile aot-snapshot` and signs the resulting
`bridge.dylib` and the matching SDK's `dartaotruntime`. Chrome launches
`AuthPass.app/Contents/Helpers/S1Bridge.app/Contents/MacOS/authpass-bridge`.
This tiny Foundation launcher establishes its own sandbox and replaces
itself via `execl`, preserving PID and stdio. It supplies the fixed bundled
snapshot path before Chrome's origin. Only the runtime uses
[sandbox inheritance](https://developer.apple.com/documentation/xcode/embedding-a-helper-tool-in-a-sandboxed-app).
Neither helper executable needs JIT or unsigned executable memory permission.

With the helper waiting for stdin, `lsof -a -p "$helper_pid" -d txt` showed
`dartaotruntime` and `bridge.dylib` and no Flutter framework. The earlier
helper in commit `797537e7` loaded FlutterMacOS and App.framework.
The new nested bundle occupied 5972 KiB versus 1128 KiB for the old one,
which shared the Runner's engine. Median launch-to-pong time was 144 ms
versus 179 ms over 16 direct launches each, alternating which ran first
with a 250 ms pause before each launch. Ranges overlapped (64–155 and
120–235 ms). These are local pipe timings, excluding Chrome and teardown.

## Reproduce

Use a native arm64 shell on macOS 15+ with Xcode, Flutter on PATH, Python 3 and an existing
local Developer ID Application identity for this team. Use a fresh, private
session scratch directory for `out`. Keep the test browser closed between
runs. Run from `authpass/`. The build uses the offline package cache. If
needed first run `flutter pub get` inside `_tools/s1`.

```bash
set -e
out='/absolute/path/to/session-scratch'
export S1_SIGN='Developer ID Application: … (64ZPC769JY)'
curl -fsSL https://storage.googleapis.com/chrome-for-testing-public/159.0.8154.112/mac-arm64/chrome-mac-arm64.zip -o "$out/chrome.zip"
ditto -x -k "$out/chrome.zip" "$out"
bash _tools/s1/build.sh "$out" --fresh-direct >"$out/build.log" 2>&1
cat "$out/build.log"
(cd _tools/s1 && dart format --output=none --set-exit-if-changed bridge.dart group.dart main.dart && dart analyze)
python3 _tools/s1/check_peers.py "$out" >"$out/peers.log" 2>&1

folder="$out/S1 Chrome/NativeMessagingHosts"
app="$out/S1 Test/AuthPass.app"
python3 _tools/s1/check_platform.py "$app"
"$app/Contents/MacOS/AuthPass" --install "$folder" >"$out/runner.log" 2>&1 &
pid=$!
```

Click **Open** on that exact folder. Check the log for both `listening` and
`installed`. The script starts a fresh browser process per assertion with
the same isolated user-data directory, waits for a worker console message
from the expected ID and terminates that browser. Each run prints its log path.

```bash
cat "$out/runner.log" "$folder/app.authpass.s1.json"
bash _tools/s1/chrome.sh "$out" pong
bash _tools/s1/chrome.sh "$out" pong 'Profile 1'
host="$app/Contents/Helpers/S1Bridge.app/Contents/MacOS/authpass-bridge"
origin=chrome-extension://hemoldkfafeobimnghkipdlfgbkpnpcj/
printf '\006\000\000\000"ping"' | "$host" "$origin" | xxd
printf '\377\377\377\377' | "$host" "$origin" | xxd
if "$host" wrong-origin; then exit 1; else test "$?" = 64; fi
kill -TERM "$pid"
wait "$pid" || true
bash _tools/s1/chrome.sh "$out" unavailable
mv "$out/S1 Test" "$out/S1 Dart ü"
bash _tools/s1/chrome.sh "$out" 'Specified native messaging host not found.'
"$out/S1 Dart ü/AuthPass.app/Contents/MacOS/AuthPass" --restore "$folder" >"$out/moved.log" 2>&1 &
pid=$!
```

After `installed` appears in `moved.log`, inspect the new manifest and run
`bash _tools/s1/chrome.sh "$out" pong` again. Stop the fixture with
`kill -TERM "$pid"`. The profile and binaries stay in scratch. macOS retains
the test app containers, bookmark and group directory across runs.
`--restore` scopes bookmark lookup to the expected test folder and asks
again on missing, stale, moved or unwritable grants. To test a moved grant,
rename the test folder with Chrome closed, create an empty replacement
at the original location, and run `--restore "$folder"` again. Cancel the
picker and verify neither directory changed. Restore the original folder
and move the app back to `S1 Test` before archiving.

## Local Xcode export

`archive.sh` uses a scratch copy of the committed macOS project. It needs
CocoaPods and Ruby's `xcodeproj`. It substitutes the fixture registrant,
removes production URL schemes and uses S1 entitlements, the test bundle
ID and the integration's 15.0 / arm64 target. Xcode embeds the signed
helper and group library in copy phases before signing the Runner.
Run from `authpass/` with the same `S1_SIGN` and absolute `out`.

```bash
work="$out/archive"
bash _tools/s1/archive.sh "$out" "$work" >"$out/archive.log" 2>&1
bash _tools/s1/export.sh "$work" developer-id >"$out/direct.log" 2>&1
./_tools/ship.sh keychain exec --profile macos_appstore -- \
  bash authpass/_tools/s1/export.sh "$work" app-store-connect >"$out/store.log" 2>&1
```

Both exports are local. Only the Store command needs the repository's
temporary distribution and installer signing identities. The scripts use
manual signing without production profile mappings, uploading, notarizing
or installing. They verify the signed binaries, identifiers, sandbox
entitlements, deployment targets and architectures after export. The
Developer ID export also requires timestamps.

For the direct test, run `$work/developer-id/AuthPass.app/Contents/MacOS/AuthPass`
with `--restore "$folder"`, verify the manifest path and repeat both Chrome
checks. For a fresh Store test, use a separate output directory, build
with `--fresh-store`, archive it and export the Store package **before
running any Developer ID fixture with those identifiers**. The signed
payload is in
`$work/app-store-connect/expanded/design.codeux.authpass.s1.store.pkg/Payload/AuthPass.app`.
Use the install and Chrome checks above with this app. The two build flags
select fixed test identities and groups. Neither clears existing app data.
Omitting both selects the original S1 identifier.

## Mac App Store assessment

The archive uses the separate signed AOT library. Apple
[documents embedded command-line tools](https://developer.apple.com/documentation/xcode/embedding-a-helper-tool-in-a-sandboxed-app).
I found no blanket prohibition on bundling an AOT runtime in
[App Review Guidelines 2.4.5 and 2.5.2](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility).
The launcher fixes the snapshot path and loads only code shipped in the
bundle. The user needs no Dart installation. The runtime can load other
AOT snapshots in general, so keep external code selection out of the
integration and review the runtime's redistribution notices and API use.

The open question is how review treats the per-user Chrome manifest.
The folder grant establishes sandbox access. It cannot settle whether Apple
treats the JSON file as browser configuration or an installed resource
outside the bundle. Keep setup opt-in, provide removal of the app's own
registration and describe the Chrome launch flow in Review Notes. S1
currently installs and repairs the test registration only.

## Release boundary

The Xcode tests used the Runner Release configuration and a synthetic Dart
entry point without production keychain groups. Repeat with production
profiles and the intended extension installation method. This ran unpacked in
[Chrome for Testing](https://googlechromelabs.github.io/chrome-for-testing/)
with a custom user-data directory. See Chrome's
[native messaging rules](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging).

- **Registration.** A real picker grant, replacement at the same path,
  bookmark repair after relocation, and a new profile passed. A moved
  folder caused a fresh prompt without a write. Explicit revocation via
  macOS privacy settings is still untested.
- **Direct download.** The timestamped export restored the existing grant,
  rewrote the helper path and returned `pong` in both profiles. Gatekeeper
  after notarization and installation remains untested.
- **Mac App Store.** The expanded Apple Distribution payload returned
  `pong` in both profiles using the separate Store test IDs. After an
  initial test with a supplied manifest, the Store app wrote its own
  through the picker. Both profiles passed again. After restart the app
  restored the grant without prompting and Profile 1 passed. App Review
  and installation through the Store remain open.
- **Changing channels.** Running the Store payload against the original
  Developer ID test containers stalled in `_libsecinit_appsandbox` before
  Flutter started. Subsequent Developer ID startup also timed out on
  those IDs. Separate test containers isolate fresh installation. Test
  migration explicitly before relying on shared identifiers. Apple
  [describes container permission prompts](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)
  when signing requirements differ. The exact cause here remains open.

## Other desktop platforms

The Chrome extension and framing can be shared. Neither port needs a TCP
listener. The macOS 15 and Apple Silicon decision applies only to macOS.

- **Linux.** An earlier offline Linux arm64 Docker smoke test compiled
  the pre-handshake `bridge.dart` with `dart compile exe` and a test socket locator
  under [XDG_RUNTIME_DIR](https://specifications.freedesktop.org/basedir/latest/).
  Framed pipes and a test server produced `unavailable`, `pong`, `pong`,
  `unavailable` across startup, restart and shutdown. Linux Chrome discovery
  and the strictly confined Snap remain untested.
- **Windows.** Feasibility only. [Dart Unix sockets](https://api.dart.dev/dart-io/InternetAddressType-class.html)
  exclude Windows. Use a local-only [named pipe with a logon SID access list](https://learn.microsoft.com/en-us/windows/win32/ipc/named-pipe-security-and-access-rights)
  and Chrome's registry-based host discovery. Test the Inno Setup build
  first, then portable moves and [MSIX registry visibility](https://learn.microsoft.com/en-us/windows/msix/desktop/desktop-to-uwp-behind-the-scenes#registry).

No distribution scripts, accounts, browser profiles outside scratch or
production defaults were changed. No archive was submitted.
