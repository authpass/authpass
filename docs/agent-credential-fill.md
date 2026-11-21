# Agent credential fill — design

Status: proposal, 2026-11-21. **Awaiting owner review; no code yet.**
Open questions are at the end.

## Goal

Let an AI agent driving a browser ask AuthPass to log it into a site, without
the agent ever handling a secret. The agent asks; the owner approves each fill
in AuthPass; AuthPass writes the values into the page; the agent is told only
whether the fill happened and which fields were filled.

## What it guarantees, and what it does not

1. **No secret value in any tool result, log or transcript.** Unconditional:
   no message the agent can receive ever carries a password or TOTP value,
   whether masked, partial, hashed or as a length.
2. **No fill into a site other than the entry's.** This holds against an agent
   confined to browser tools and MCP. Against an agent that also has an
   unsandboxed shell running as the owner, it does not hold, and only the Touch
   ID prompt stands in the way (see *Same-user shell*). The precondition is a
   sandboxed agent shell.
3. **Not guaranteed: the agent never sees the value.** Once a password is in
   the right page, an agent that can run script in that page can read
   `input.value`, and Claude in Chrome always can (`javascript_tool`). This
   design prevents accidental exposure and wrong-site fills. It does not
   contain a prompt-injected agent that wants the password of the site it is
   on.

## Tool

One MCP tool in v1:

`request_credential_fill(origin, fields)`

- `origin`: what the agent believes the page is, e.g. `https://github.com`.
  It **selects a tab and nothing else**.
- `fields`: a non-empty subset of `username`, `password`, `totp`.

Result: `status` is one of `filled`, `not_filled`, `origin_mismatch`,
`no_fields_found`, `unavailable` (app locked, browser not paired, feature off)
or `busy`; `filled` lists the field kinds actually written; `entry_title` is
present when filled.

Denied, timed out and no matching entry all return the same `not_filled`. The
no-match case is held back by a randomised delay and shows the owner a
non-modal notice, so the result does not reveal whether an account exists.

**No `list_entries_for_origin`.** The agent drives the browser, so "the
origin of an open tab" is any origin it likes. A list bound to the tab's
origin would still let it loop over domains and collect the owner's accounts
and usernames without one prompt. Usernames are personal data rather than
secrets, and the agent sees a filled username field on screen anyway, so the
harm is enumeration across sites, not any single username. When several entries
match, the owner picks in the approval prompt instead.

## What AuthPass already has

| Path | Where | Reaches a desktop browser the agent drives? |
|---|---|---|
| Android `AutofillService` (`deps/autofill_service`) | Android | no |
| iOS credential provider (`ios/AuthPassAutofill`, `autofill_module`) | iOS Safari / apps | no |
| macOS credential provider | planned, [autofill plan](autofill/plan.md) phase 5 | Safari and AppKit apps only, not Chrome; not built |
| Browser extension | none | — |

There is **no browser extension and no IPC** today. The autofill plan already
names the missing piece: "Chrome/Firefox on macOS (needs a WebExtension +
native messaging — separate project)". This design is the first slice of that
project, an extension that fills on request and has no popup UI of its own yet.

Reused:

- **`CredentialMatcher`** (`autofill_shared/`), the eTLD+1 matcher with the
  vendored public suffix list and `KP2A_URL*` urls, already shared by Android
  and iOS. It ignores scheme and port, so the agent path adds its own checks:
  https only, the port must match, and no `localhost` or IP-literal origins.
  Exactly where the matcher goes stricter is open question 3.
- **`KdbxBloc.openedFilesChanged`**: only open databases are searched, and a
  locked app answers `unavailable`. A database's existing `autofillEnabled`
  switch defaults to **on**, so agent fills get their own per-database opt-in,
  defaulting off (open question 5).
- **TOTP**: the code is generated today inside widget state in
  `ui/screens/entry_details.dart` (`OTP.generateTOTPCodeString`, plus parsing of
  the legacy `TOTP Seed`/`TOTP Settings` fields). `OtpAuth` only holds the
  parameters. That logic moves into a shared utility both callers use.
- **Biometrics** for the approval (open question 6).

## Where the extension fits beyond agent fills

The Chrome extension and its native-messaging link are the piece AuthPass
is missing on the desktop for its own sake, not only for agents.

**Passwords.** The planned macOS credential provider fills passwords in Safari
and in native apps that tag their login fields, nowhere else. Chrome, Edge,
Brave, Arc and Firefox draw their own autofill menu and never ask the system
provider ([research](autofill/research.md)). A browser extension is the only
way to get passwords into Chrome, on any OS.

**Passkeys.** A passkey is not filled into a field. The site calls WebAuthn,
and the browser hands the request to an authenticator. There are two routes:

1. **Through macOS.** Chrome on macOS already uses Apple's system API, which
   is how it offers iCloud Keychain passkeys. Apple has said third-party
   provider extensions are served to Chrome and Firefox through that prompt
   too ([Mondello, 2023](https://hachyderm.io/@rmondello/110509448037547578)).
   If that holds, one macOS provider extension that declares passkey support
   covers Safari *and* Chrome.
   - **Unconfirmed.** Google's docs name only Google Password Manager and
     iCloud Keychain on macOS
     ([Google](https://developers.google.com/identity/passkeys/supported-environments)).
     Reports that third-party managers work in Chrome on macOS do not
     separate the system route from those vendors' own browser extensions.
   - **How to settle it:** turn on an existing provider in macOS settings,
     disable its browser extension, and try webauthn.io in Chrome.
2. **Through the extension.** It takes over `navigator.credentials.create/get`
   in the page and answers from the vault through native messaging, the way
   KeePassXC does. This works on macOS, Windows and Linux; Linux has no system
   passkey API at all. The cost is that the extension must do the check the
   browser normally does: it validates the relying-party id against the
   browser-reported origin itself, a check that is security-critical and
   easy to get wrong.

**macOS autofill needs this IPC either way.** A FlutterEngine cannot boot in
a macOS `.appex` ([flutter#124755](https://github.com/flutter/flutter/issues/124755)),
so the phase 5 extension has to reach the running app over IPC. The app-side
socket proposed below can serve that extension, the browser extension and the
MCP bridge alike.

The passkey authenticator core stays in shared Dart, over the `KPEX_PASSKEY_*`
fields ([plan](autofill/plan.md), "Later — passkeys"), whichever transport
delivers the request.

Likely split:

- **macOS provider extension:** passwords in Safari and native apps; passkeys
  in Safari, plus Chrome if route 1 is confirmed.
- **Browser extension:** passwords in Chrome on every desktop OS, passkeys
  wherever the system route does not reach, and agent fills.

So the extension's design should not treat agent fills as its only client. In
v1 it fills only on request, but its native-messaging protocol and pairing are
the ones a human-facing fill UI and WebAuthn handling will reuse.

## Architecture

```
Claude Code ──stdio MCP──▶ authpass-bridge --mcp ──────────┐
                                                           │ Unix socket
Chrome ext ──native messaging──▶ authpass-bridge --native-host ─┤ (app group)
                                                           ▼
                                        AuthPass (running, unlocked)
                                        matcher · approval prompt · vault
```

- **`authpass-bridge`** is one small Dart AOT binary inside the app bundle,
  with two modes. `--mcp` is the stdio MCP server that Claude Code launches
  (`package:dart_mcp`). `--native-host` is what Chrome launches. Both only
  relay; neither opens a vault.
- **The running app** holds the only decrypted vault, listens on a Unix
  socket in its app-group container, shows the prompt, and decides everything.
- **The extension** (MV3, Chrome first) reports origins from the browser's
  own APIs, finds fields, and writes values into the page.

Values go app → native host → extension → page. They never pass through the
process the agent launched.

### Transport: why a stdio shim plus the running app

- **Not a self-contained stdio server that opens the vault.** That would put
  master-password entry and decrypted secrets into a process the agent spawned,
  and duplicate unlock and quick unlock.
- **Not an HTTP MCP endpoint in the app.** A localhost listener is reachable by
  every web page (DNS rebinding, CSRF). It needs a bearer token stored in a
  config file the agent can read. The release macOS build also has no
  `network.server` entitlement.
- **A Unix socket behind a shim** has no network exposure and fits how MCP
  clients are configured (`command` + `args`). It is also the "IPC to the
  running app" that the macOS autofill plan wants later.

### One fill, end to end

1. Agent calls `request_credential_fill(origin, fields)`.
2. App asks the paired extension for a tab whose **browser-reported**
   top-level origin (`chrome.tabs`) equals `origin`. It takes the active one, or
   else the most recently used. If no tab matches, the result is
   `origin_mismatch`.
3. Extension enumerates frames (`chrome.webNavigation.getAllFrames`, giving
   each frame's url and `documentId`) and finds fillable fields by
   `autocomplete` (`username`, `email`, `current-password`, `one-time-code`)
   and by `type=password`. It skips frames with an opaque origin (`about:blank`,
   `data:`, `blob:`, sandboxed), hidden fields, and non-https pages. The report
   is signed and carries the app's nonce for this request.
4. App matches **each candidate frame's own origin** against the open,
   opted-in databases. A frame that matches no entry is not filled. If nothing
   matches, the result is `not_filled` (delayed, as above) and **no prompt is
   shown**, so lookalike domains stop here.
5. App shows the approval prompt. The extension outlines the target fields so
   the owner can see where the fill will land.
6. Deny, Esc or 60 s returns `not_filled`. Approve requires Touch ID.
7. Only now does the app read the values. It encrypts them to the paired
   extension and sends them.
8. Extension fills via `chrome.scripting.executeScript` with
   `target: {tabId, documentIds: [...]}` (documentIds only; the API forbids
   combining them with `frameIds`). A navigation since step 3 invalidates the
   documentId, so the fill fails closed. The injected function re-checks
   `location.origin`, sets values with the native setter plus `input`/`change`
   events, and drops its references.
9. The agent gets `{status: filled, filled: [...], entry_title}`.

Two-step logins (a username page, then a password page) are two requests and
two approvals (open question 4).

### The approval prompt

A modal AuthPass window, brought to the front, shows only things the agent
cannot choose:

- the frame's origin as the browser reports it, with the scheme, the host in
  **punycode** for IDNs, and the top-level origin too when it differs;
- the matched entry's title, username and database, with a picker when several
  match;
- the fields to be filled;
- "Requested by an AI agent", with no free text from the agent, since an
  agent-supplied "reason" would be attacker copy inside a trusted dialog.

**Deny** is the default button. **Approve** asks for Touch ID (fallback: the
account password), because an agent with screen control can click a button but
cannot produce a fingerprint. **Deny and block for 15 minutes** ends a prompt
storm. Only one request is pending at a time; any other gets `busy`.

### Pairing the extension

- Pairing is **started from the AuthPass UI only**, never by a connecting
  client.
- The extension generates a keypair. Both sides display a short code
  **derived from both public keys** (a SAS), so an intercepted exchange shows
  a different code. The owner confirms with Touch ID.
- After that, origin reports are signed and bound to the request's nonce, and
  fill payloads are encrypted to the extension's key. The native host only
  relays ciphertext. This follows the KeePassXC-Browser association model.

The pairing key sits in the Chrome profile. WebCrypto's "non-extractable" flag
limits the API, not the disk, so the key is only as safe as the profile
directory. That is one reason for the sandbox precondition below.

### Enabling it

Off by default: a Preferences switch, "Allow AI agents to request fills",
plus the per-database opt-in. Recent requests (time, origin, entry title,
fields, outcome, including no-match probes) are listed for the app run. There
are no standing grants. If the owner ever wants them, they are created only in
the AuthPass UI behind Touch ID, never through MCP. Each is scoped to one
origin, one entry and one field set, expires, and can be revoked.

## Threat model

Assets: the secret values (password, TOTP seed and codes), and the list of
sites the owner has accounts at.

### Prompt-injected agent, browser tools and MCP only

| Attack | Defence |
|---|---|
| Fill the github.com password into `evil.example` | The frame's browser-reported origin is matched, and `evil.example` matches nothing, so no prompt appears |
| `origin: https://github.com` while the tab is on evil | The string only selects a tab, and the tab must really be at that origin |
| Navigate away between approval and fill | The fill targets the approved documentId, and the injected code re-checks the origin |
| Serve its own login page on `localhost` | localhost and IP origins are refused |
| Fill into a same-site frame the entry was not matched for | Each frame is matched on its own origin |
| Click Approve via screen control | Approve needs Touch ID |
| Probe which accounts exist | No list tool; one status for denial and no match, plus a delay; no-match probes are shown to the owner |
| Prompt storm | One pending request, Deny by default, deny-and-block, feature off by default |
| Social-engineer the prompt | No agent text in the prompt; punycode origins |
| Create a standing grant | Not possible through MCP |
| **Read the value from the page after the fill** | **Not defended**, see guarantee 3. A listener planted before the fill reads `.value` synchronously, so neither auto-submit nor clearing on `type` change helps |

### Same-user shell

An agent with an unsandboxed shell running as the owner can do all of the
following:

- read the pairing key from the Chrome profile's IndexedDB (no TCC prompt),
  run the bundled `authpass-bridge --native-host` itself, and send a signed
  report claiming github.com;
- relaunch Chrome with `--host-resolver-rules` and
  `--ignore-certificate-errors`, so that `chrome.tabs` truthfully reports
  `https://github.com` for a page the agent serves;
- rewrite the native-messaging host manifest and sit in the middle;
- edit an unpacked extension's files.

The prompt would then look genuine, and the owner's Touch ID would release the
secret to the agent. No local userspace scheme fixes this. The design therefore
**requires the agent's shell to be sandboxed**:

- no reads of the Chrome profile;
- no writes to `NativeMessagingHosts/`;
- no connecting to the AuthPass socket;
- no running `authpass-bridge` or relaunching Chrome.

Claude Code's sandbox looks like the natural tool for this (open question 2).

### Malicious page

A malicious page at an origin other than the entry's gets nothing: no match
and no prompt. A page *at* the entry's origin is trusted with that credential,
as with any password manager. User content under a shared parent is kept apart
by the private section of the public suffix list (`github.io`).

### Spoofed origin

- **Agent string**: selects a tab, never matched.
- **`history.pushState`**: cannot change the origin.
- **Content script lying about `location`**: origins come from
  `chrome.tabs`/`webNavigation`, not the page.
- **IDN homographs**: shown in punycode, and they match no stored url.
- **Downgrade**: non-https pages are refused.
- **eTLD+1 breadth**: an entry for `login.example.com` matches any
  `*.example.com` (open question 3).
- **DNS or TLS spoofing through Chrome flags**: needs the shell, see above.

**Out of scope**: malware that is not the agent but runs as the owner, a
compromised browser, and a compromised extension-store account.

## Packaging and code layout (when approved)

- `authpass_bridge/`: a new top-level Dart package like `autofill_shared/`,
  built into `AuthPass.app/Contents/MacOS/authpass-bridge`.
- `browser_extension/`: the MV3 extension.
- `authpass/lib/agent_fill/`: socket server, request queue, approval screen
  (a named route, as `AnalyticsNavigatorObserver` requires) and request list.
  Strings go in `app_en.arb`, and a feature-flag getter on `Env` lets F-Droid
  and web leave the feature out.
- v1 is macOS + Chrome. Windows, Linux, Firefox and the other Chromium
  browsers come later.

**The riskiest part is the sandbox, so spike it first.** Both macOS builds
are sandboxed: the notarized direct download comes out of the same
`build-macos.sh` run as the App Store build. Writing the host manifest into
Chrome's directory needs a user-granted folder (a security-scoped bookmark).
The Chrome-launched helper needs its own sandbox entitlements and an app group
shared with the app before it can reach the app's socket.

## Open questions for the owner

1. **Browser.** Claude in Chrome (your real Chrome) is reachable by an
   extension. The Claude desktop app's built-in browser pane is not: nothing
   can be installed into it. Is Chrome-only acceptable for v1?
2. **The two residuals.** (a) An agent with page-script tools can read the
   value it just had filled, and Claude in Chrome always has them. (b) An agent
   with an unsandboxed shell can forge what the prompt shows. Is a design that
   guarantees "never in a transcript, never into the wrong site, given a
   sandboxed shell" worth building on those terms? If so, should AuthPass refuse
   to pair until you confirm the sandbox is configured, or is the doc warning
   enough?
3. **Match strictness for agent fills**: same registrable domain, as in the
   other autofill paths, or exact host plus the entry's `KP2A_URL*` urls?
   I recommend exact host.
4. **Two-step logins**: two approvals is strict but tiring. Keep it strict for
   v1, or let one approval cover the follow-up steps of the same login (same
   tab, origin and entry, within two minutes)?
5. **Which databases**: a separate per-database "agent fills" opt-in,
   defaulting off (proposed), or reuse the existing AutoFill switch, which
   defaults on?
6. **Touch ID per approval**: required (recommended), or a plain click? And
   through `biometric_storage` or a new `local_auth` dependency?
7. **Distribution**: should the extension go on the Chrome Web Store, or stay
   for your own use until it has a human-facing fill UI? An unpacked install is
   editable by a same-user shell, which is one more reason for the sandbox
   precondition.
8. **Usernames**: settled above by dropping the list tool. Do you want it back
   behind its own approval?
9. **Passkey route**: run the macOS-system-route check (above) before
   choosing how Chrome passkeys are done? Its answer decides whether the
   extension needs a WebAuthn path on macOS at all.
