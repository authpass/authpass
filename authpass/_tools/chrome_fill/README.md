# Choose a demo login in AuthPass

This macOS prototype runs an unpacked Chrome extension, the signed
[S1 bridge](../s1/README.md) and a sandboxed AuthPass Flutter Runner
against a loopback HTTPS page. The [demo entry point](main.dart) builds
four synthetic KeePass entries in memory, uses the
[human matcher](../../../autofill_shared/lib/human_autofill_matcher.dart)
and never opens a database or registers vault plugins.

## Try it

Use Apple Silicon, macOS 15 or later, Xcode, the project's Flutter SDK,
Node 22 or later, OpenSSL and an existing Developer ID Application identity
for team `64ZPC769JY`. Set `out` to an absolute scratch directory.
Use Google-signed Chrome Stable (tested with 159.0.8154.59).
Run from `authpass/` with a fresh build directory.

```sh
flutter pub get --enforce-lockfile
export S1_SIGN='Developer ID Application: … (64ZPC769JY)'
chrome='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
bash _tools/chrome_fill/build.sh "$out/demo"
node _tools/chrome_fill/run.mjs "$chrome" "$out/demo"
```

1. Focus an empty username or password field. Click **AuthPass** at its
   right edge or move to the button with Tab and press Enter. Escape hides
   the button and returns focus to the field. Typing hides the button and
   clearing the field brings it back. **AuthPass Demo** in Chrome's
   Extensions menu still works.
2. In AuthPass, check the destination and choose **personal** or **work**.
   The **shared** login needs a second click on **Fill once** because it
   belongs to a different host. The unrelated entry stays out of the list.
3. Check the filled fields. The extension never submits. The page blocks
   submissions as well. Reload to try another account, or follow the
   username-only and password-only links and make a fresh choice on each.
4. Try Cancel or switch tabs while the chooser is open. Quit the test
   browser or the demo to end the run and remove its temporary profile.

## Repeat the checks

```sh
node _tools/chrome_fill/run.mjs "$chrome" "$out/demo" --smoke
node _tools/chrome_fill/run.mjs "$chrome" "$out/demo" --smoke-headed
flutter test test/autofill/chrome_frame_test.dart
```

Both smoke modes first check that direct launches fail even with the pinned
extension ID. The disposable extension then tests wrong origins, extra fields,
oversized messages, stale run IDs and withdrawal on port close. The Dart
tests cover fragmented headers and bodies, invalid sizes and surplus bytes.

For the negative browser check, set `cft` to the ad hoc signed
[Chrome for Testing executable from S11](../s11/README.md#reproduce).
Use the same build that passed the smoke tests. The browser must reach the
host and disconnect without opening the chooser or receiving a reply.

```sh
node _tools/chrome_fill/run.mjs "$cft" "$out/demo" --reject-parent
```

The browser tests use Chrome's private debugging pipe to click the field button,
exercise keyboard access and call the toolbar handler. They reject a
page-scripted click. They use pointer events on rendered Flutter controls and
exercise Chrome native messaging, the Unix socket, field writes and browser
events. For a related account, the checks wait for the rendered **Fill once**
button, verify that Chrome has no reply and the fields are still empty,
then exercise approval and cancellation in separate requests.
The headed run also exercises showing and hiding the chooser.
The manual path above covers clicking the Chrome menu itself.

## Signed transport

The build embeds a public extension key in the signed app and pins its
extension ID in the launcher and Dart AOT program. The test harness
registers the nested helper in a new Chrome profile. It enables extension
debugging only for that child process and uses
[`Extensions.loadUnpacked`](https://chromedevtools.github.io/devtools-protocol/tot/Extensions/#method-loadUnpacked)
over its private pipe. Node serves the loopback page and coordinates tests.
Chrome starts `authpass-bridge` for each request.

Before connecting, the chooser launcher checks the live direct parent against
Chrome Stable's signing identifier (`com.google.Chrome`), Apple Developer ID
certificate chain and Google team (`EQHXZ8M8AV`). It checks the same parent
again after the socket handshake. The standalone S1 ping build alone permits
direct launches.

The Runner and launcher use the dedicated `64ZPC769JY.authpass.s1.chooser`
App Group. The Runner checks the launcher before acknowledging the
connection. The launcher checks the Runner's socket audit token, signature
and enclosing bundle path before starting Dart. The Runner checks the
runtime on that same socket before decoding the request.
The [helper](bridge.dart) relays a single length-prefixed
message in each direction, capped at 1024 payload bytes. While the
chooser is open it monitors Chrome's pipe for disconnects and extra input.
Only one demo Runner can own the listener at a time.

## Boundaries

- Each launch creates a new run ID, HTTPS port, browser profile and
  short-lived certificate. Only the child browser maps `login.example.com`
  to loopback and accepts that certificate's public key. The host manifest
  lives in that browser's temporary profile.
- The field button depends only on the form. It contains no account data.
  The page can see or imitate it. A trusted click (including a browser
  automation click) can request the chooser, so the worker rate-limits
  requests. The person still chooses an account in the AuthPass window.
  Button positioning is designed for the static fixture.
- The extension checks Chrome's top-level origin, document ID, lifecycle
  and active tab. It holds the original fields and submission controls
  across the choice. Navigation, hiding the page, editing a field, any
  observed DOM mutation, a disconnect or a 90-second timeout cancels it.
  That mutation rule is deliberately strict for this static fixture.
- For an explicit username or email and a single password input, only
  the requested fields of one chosen entry cross the socket. The demo
  skips nonempty fields and refuses ambiguous forms, explicit GET and
  cross-origin actions. It has no iframe or shadow-root support, popup
  account list, clipboard, saving, submission or multi-page approval.
- This is a local Developer ID build with synthetic accounts. A local
  process can still relaunch signed Chrome with a different profile.
  Pairing, database scope and device presence remain open. Keep it isolated from
  real credentials. See the
  [Phase 1 plan](../../../docs/agent-access/design.md#phases) and
  [human fill policy](../../../docs/agent-access/autofill-and-save.md#what-a-persons-fill-checks-p23).
