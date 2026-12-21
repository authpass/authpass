# S1 · macOS native messaging

**Local connectivity passed on 2026-12-21. Distribution remains unverified.**
Chrome for Testing launched a separately sandboxed, hardened, Developer ID
signed helper. Its Dart AOT code reached a running sandboxed Flutter Runner
through a Unix socket in an App Group. The extension received `pong`.

This is a stand-alone build of AuthPass's macOS AppDelegate, MainFlutterWindow
and MainMenu with a test-only Flutter entry point and installer in place of
plugin registration. No production target imports it. It has no vault, keys,
network listener, pairing or authentication. Anyone able to launch the helper
can supply the extension origin. Never send secrets over this protocol.

## What worked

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
- Chrome PID 96590 launched bridge 96634. Runner 96550 logged
  `pong`, and the extension worker logged `AuthPass S1 pong`. After SIGTERM
  Chrome PID 96866 launched bridge 96895. It got errno 61 and the worker
  received `unavailable`. It didn't launch the app. A second Chrome start
  against the same running app and a Runner restart with a stale socket both
  passed. The Runner locks a sibling file before removing a stale socket.
- Moving the bundle from `S1 Test` to `S1 Dart ü` left the old absolute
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

Use an Apple Silicon Mac with Xcode, Flutter on PATH, Python 3 and an existing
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
bash _tools/s1/build.sh "$out" >"$out/build.log" 2>&1
cat "$out/build.log"
(cd _tools/s1 && dart format --output=none --set-exit-if-changed bridge.dart group.dart main.dart && dart analyze)

folder="$out/S1 Chrome/NativeMessagingHosts"
app="$out/S1 Test/AuthPass.app"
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
bash _tools/s1/chrome.sh "$out" pong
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
"$out/S1 Dart ü/AuthPass.app/Contents/MacOS/AuthPass" --restore >"$out/moved.log" 2>&1 &
pid=$!
```

After `installed` appears in `moved.log`, inspect the new manifest and run
`bash _tools/s1/chrome.sh "$out" pong` again. Stop the fixture with
`kill -TERM "$pid"`. The profile and binaries stay in scratch. macOS retains
the test app containers, bookmark and group directory across runs.
Use `--install` again for a new scratch folder or stale grant.

## Release boundary

The next test is a real Runner archive containing this nested helper. Verify
both exports **after** re-signing, including team, sandbox, group, runtime
inheritance, signed snapshot and the helper path. Review redistribution of
the standalone Dart runtime. Repeat in an isolated standard Chrome profile
with the intended extension installation method. This ran unpacked in
[Chrome for Testing](https://googlechromelabs.github.io/chrome-for-testing/)
with a custom user-data directory. See Chrome's
[native messaging rules](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging).

- **Direct download.** This local signature used no timestamp or provisioning
  profile. The production keychain groups require a Developer ID profile.
  Verify the exported, timestamped and notarized app under Gatekeeper after
  installation at its final location. Moving the app requires manifest repair.
- **Mac App Store.** No Apple Distribution identity was available in the
  active signing context. The existing manual export options for both
  channels map only the production Runner. Check the nested identifier,
  entitlements and profile coverage in each channel. Store packaging, review
  and permission to install a browser manifest remain untested.
  This spike used a team-prefixed macOS group without changing the developer
  account. A registered `group.` identifier would require profile authorization.
  See [Apple's App Group guidance](https://developer.apple.com/forums/thread/721701).

No distribution scripts, accounts, browser profiles outside scratch or
production defaults were changed. No archive was submitted.
