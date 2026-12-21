# Choose a demo login in AuthPass

This macOS prototype runs an unpacked Chrome extension, a native messaging
host and the AuthPass Flutter Runner against a loopback HTTPS page.
Only the [demo entry point](main.dart) can open the demo socket. It builds
four synthetic KeePass entries in memory, uses the
[human matcher](../../../autofill_shared/lib/human_autofill_matcher.dart)
and never opens a database or registers vault plugins.

## Try it

Use Apple Silicon, macOS 15 or later, Xcode, the project's Flutter SDK,
Node 22 or later and OpenSSL. Set `out` to an absolute scratch directory
and `chrome` to the [Chrome for Testing executable from S11](../s11/README.md#reproduce).
Run from `authpass/` with a fresh build directory.

```sh
flutter pub get --enforce-lockfile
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
4. Try Cancel or switch tabs while the chooser is open. Quit Chrome for
   Testing or the demo to end the run and remove its temporary profile.

## Repeat the checks

```sh
node _tools/chrome_fill/run.mjs "$chrome" "$out/demo" --smoke
node _tools/chrome_fill/run.mjs "$chrome" "$out/demo" --smoke-headed
```

Both modes use Chrome's private debugging pipe to click the field button,
exercise keyboard access and call the toolbar handler. They reject a
page-scripted click. They use pointer events on rendered Flutter controls and
exercise Chrome native messaging, the Unix socket, field writes and browser
events. For a related account, the checks wait for the rendered **Fill once**
button, verify that Chrome has no reply and the fields are still empty,
then exercise approval and cancellation in separate requests.
The headed run also exercises showing and hiding the chooser.
The manual path above covers clicking the Chrome menu itself.

## Boundaries

- The launcher generates a per-run extension ID, socket directory, run ID and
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
- The Runner is ad hoc signed. This experiment uses a Node bridge and
  local plaintext IPC. It does **not** establish peer identity, protected
  pairing, database scope, device presence or release sandbox compatibility.
  Keep it isolated from real credentials. See the
  [Phase 1 plan](../../../docs/agent-access/design.md#phases) and
  [human fill policy](../../../docs/agent-access/autofill-and-save.md#what-a-persons-fill-checks-p23).
