# Agent access, Mode A — trusted fill

Status: proposal, 2026-11-21, revised 2026-12-20; owner decisions recorded
2026-12-21 in design.md. **No code yet.**

This is the preferred mode. Agent identities, policies, standing grants, the
response contract, the shared threat model and every open question live in
[design.md](design.md). This doc covers what is specific to filling through
AuthPass's own browser extension.

## Goal

Owner-approved credential filling for trusted agents: an AI agent driving a
browser asks AuthPass to log it into a site, without AuthPass ever handing it
a secret. The agent asks; the owner approves each login in AuthPass (or,
after the first release and for TOTP only, has created a standing grant);
AuthPass writes the values into the page; the agent is told only whether the
fill happened and which fields were filled. An agent that can read the page
can still read a password it had filled (P19), so this is for agents you
trust, ideally with dedicated accounts of limited privilege.

## What it guarantees, and what it does not

1. **No secret value in any AuthPass message or tool result.** This one is
   unconditional: nothing AuthPass, the bridge or the extension sends towards
   the agent carries a password or TOTP value, whether masked, partial, hashed
   or as a length. Whether the value later reaches the transcript through the
   page is guarantee 3.
2. **No fill into a site other than the entry's.** This holds against an agent
   confined to browser tools and MCP. Against an agent that also has an
   unsandboxed shell running as the owner, it does not hold, and only the Touch
   ID prompt stands in the way (see *Same-user shell*). The precondition is a
   sandboxed agent shell.
3. **Not guaranteed: the agent never sees the value.** Once a password is in
   the right page, an agent that can run script in that page can read
   `input.value`, and Claude in Chrome always can (`javascript_tool`). An agent
   without script tools can still press the site's own "show password" button
   and take a screenshot. A TOTP field is plain text, so a screenshot shows the
   code; that is why a TOTP fill submits before the tool returns, and a failed
   submit still leaves it on screen. So this design prevents accidental
   exposure and wrong-site fills. It does not contain a prompt-injected agent
   that wants the password of the site it is on, unless the agent's runtime
   provides the *exclusive handoff* below. Fills ship without it, as an
   opt-in that states this (design.md, P19).

## Tool

One MCP tool in v1:

`request_credential_fill(origin, fields, tab_id?)`

- `origin`: what the agent believes the page is, e.g. `https://github.com`.
  It **selects a tab and nothing else**.
- `tab_id` (optional): the browser tab the agent is driving, where its
  tools know it. Like `origin`, it only selects; the origin that counts is
  still the one the browser reports for that tab.
- `fields`: either a non-empty subset of `username` and `password`, or
  `totp` alone, or, once passkeys ship, `passkey` alone
  (autofill-and-save.md, *Passkeys for agents*). **A request that mixes
  `totp` with other fields is refused** (`not_filled`, before any lookup),
  so the TOTP prompt of P3 cannot be folded into a login approval.

A form that asks for the password and the TOTP code together takes two
requests: username and password under the login approval, without
submitting; then `totp`, with its own prompt, which revalidates the same
live form before it writes the code and submits. Denying the second prompt
releases no code and submits nothing.

Result: `status` is one of `filled`, `not_filled`, `origin_mismatch`,
`no_fields_found`, `unsupported_form`, `unavailable` or `busy`. `filled`
lists the field kinds actually written, and `valid_until` accompanies a
filled TOTP code. `unavailable` carries a `reason`, since it never depends on
the entry or origin: `locked`, `disabled`, `not_paired`, `no_approver`,
`wrong_profile` or `log_unreachable` (required cloud audit offline).
`unsupported_form` is a page status like `no_fields_found`: the form would
send the password somewhere a fill is not allowed (step 4), decided from the
page alone, before the vault is consulted. The result never names the
entry. The MCP bridge connects as a paired agent (design.md, *Agent
identities*).

**Cancelling**: the agent's MCP client may cancel a pending request
(`notifications/cancelled`). The bridge passes it on, the app withdraws the
prompt (an approval already given is not used), the pending slot is freed,
and the activity log records "withdrawn by the agent". A cancelled request
returns nothing further, so cancelling during a no-match delay reveals no
more than waiting would. The 90 seconds at the Mac against three minutes
through the phone is deliberate: the phone is usually locked when the
request arrives. A second session of the same agent meanwhile gets `busy`.

Denied, timed out and no matching entry all return the same `not_filled`.
The tool's description tells the agent what to say about it: "AuthPass
declined, the owner did not answer, or there is no login AuthPass may use
here. Ask the owner to look at AuthPass's activity." A no-match request is
held back by a short randomised delay (in Mode A a few seconds, bounded,
since the screen gives the match away anyway; Mode B's is longer) and holds
the pending slot meanwhile, so the result itself does not reveal whether an
account exists (design.md, *What the agent is told*). In Mode A the page
and the screen can, as the threat model says. It is recorded in the audit
log rather than announced on screen, where an agent with screen access
could see it.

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
| macOS credential provider | planned, [autofill plan](../autofill/plan.md) phase 5 | Safari and AppKit apps only, not Chrome; not built |
| Browser extension | none | — |

There is **no browser extension and no IPC** today. The autofill plan already
names the missing piece: "Chrome/Firefox on macOS (needs a WebExtension +
native messaging — separate project)". This design is part of that project.
The **first prototype** is the bare fill path, for spike S1 (and S12 once
agent fills follow; design.md, *Phases*, lists the gate per feature);
the **first shipped extension** is human autofill with its toolbar popup
(P16), and agent fills follow on it.

Reused:

- **`CredentialMatcher`** (`autofill_shared/`), the eTLD+1 matcher with the
  vendored public suffix list and `KP2A_URL*` urls, already shared by Android
  and iOS. It ignores scheme and port, so the agent path adds its own checks:
  https only, the port must match (an entry without a port matches only 443),
  and no `localhost` or IP-literal origins. It also strips `www.`, so the
  agent path compares raw hosts for its exact-host default.
  Agent fills match the exact host by default (design.md, *What an agent may
  ask for*).
- **`KdbxBloc.openedFilesChanged`**: only open databases are searched, and a
  locked app answers `unavailable`. A database's existing `autofillEnabled`
  switch defaults to **on**, so agent access has its own per-database opt-in,
  defaulting off (design.md).
- **TOTP** uses the pure Dart package `authpass_totp/`. `KdbxTotp.read` selects
  the entry's preferred field, and `Totp.at` generates the code and timing for
  a supplied instant. The entry screen uses `KdbxTotp.readField` to display
  each field separately.
- **Biometrics** for the approval, through `biometric_storage` or a new
  `local_auth` dependency (an implementation choice).

## Where the extension fits beyond agent fills

The Chrome extension and its native-messaging link are the piece AuthPass
is missing on the desktop for its own sake, not only for agents.

**Passwords.** The planned macOS credential provider fills passwords in Safari
and in native apps that tag their login fields, nowhere else. Chrome, Edge,
Brave, Arc and Firefox draw their own autofill menu and never ask the system
provider ([research](../autofill/research.md)). A browser extension is the only
way to get passwords into Chrome, on any OS.

**Passkeys.** A passkey is not filled into a field. The site calls WebAuthn,
and the browser hands the request to an authenticator. There are two routes:

1. **Through macOS.** Chrome on macOS already uses Apple's system API, which
   is how it offers iCloud Keychain passkeys. Apple has said third-party
   provider extensions are served to Chrome and Firefox through that prompt
   too ([Mondello, 2023](https://hachyderm.io/@rmondello/110509448037547578)).
   If that holds, one macOS provider extension that declares passkey support
   covers Safari *and* Chrome.
   - **Likely, not yet tested.** Chrome's source and Apple's documentation
     support it ([macos.md](../autofill/macos.md#7-chrome-on-macos-s15)).
     Google's docs name only Google Password Manager and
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
   easy to get wrong. The details, and passkeys for agents, are in
   [autofill-and-save.md](autofill-and-save.md) (*Passkeys in Chrome*).

**The same socket can serve macOS autofill.** The macOS extension opens the
vault itself and needs the app only to create passkeys and on Macs without
Touch ID ([macos.md](../autofill/macos.md)). The code of the app-side socket
proposed below can serve that extension, on a socket of its own, as well as the
browser extension and the MCP bridge.

The passkey authenticator core stays in shared Dart, over the `KPEX_PASSKEY_*`
fields ([plan](../autofill/plan.md), "Later — passkeys"), whichever transport
delivers the request.

Likely split:

- **macOS provider extension:** passwords in Safari and native apps; passkeys
  in Safari, plus Chrome if route 1 is confirmed.
- **Browser extension:** passwords in Chrome on every desktop OS, passkeys
  wherever the system route does not reach, and agent fills.

So the extension's design should not treat agent fills as its only client. In
v1 it fills only on request, but its native-messaging protocol and pairing are
the ones a human-facing fill UI and WebAuthn handling will reuse.
[autofill-and-save.md](autofill-and-save.md) covers that reuse:

- human autofill in Chrome;
- saving logins back from Chrome and macOS;
- an agent creating a login without AuthPass returning its password;
- the new risks that writing to the vault brings.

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
  with two roles. (Not possible on the Mac: Apple rejects apps with Dart's
  own runtime, see the [S1 README](../../authpass/_tools/s1/README.md#why-the-helper-has-no-dart).
  The helper is native since December 2026.) `--mcp` is the stdio MCP server that Claude Code launches
  (`package:dart_mcp`). The native host is what Chrome launches. Chrome runs
  the manifest's absolute path and passes the calling extension's origin as
  the first argument; the manifest cannot add arguments of its own. So the
  binary recognises that calling convention (or ships as a second executable)
  and accepts only AuthPass's extension id, which the manifest's
  `allowed_origins` also pins. The extension opens the port with
  `connectNative()`; a lost port cancels the fill and is never retried.
  Neither role opens a vault.
- **The running app** holds the only decrypted vault, listens on a Unix
  socket in its app-group container, shows the prompt, and decides everything.
  **Who may connect**: on every connection the app reads the peer's audit
  token and checks its code signature: AuthPass's team, the
  `authpass-bridge` identifier, and the role it claims (the macOS AutoFill
  extension is checked the same way for its own role, autofill-and-save.md).
  A process outside the group cannot reach the socket at all; inside it,
  only the bridge gets the bridge's protocol. A valid signature says which
  binary connected, not who started it: for the native-host role the bridge
  also checks that Chrome is its parent (autofill-and-save.md, P24), and
  for the MCP role the pairing dialog shows the parent (design.md, *Agent
  identities*). Socket path, permissions and the check are part of spike
  S1.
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
2. App asks the extension paired with the **agent-role profile** (P14) for
   the tab given by `tab_id`, or else the **active tab of that profile's
   last-focused window**, so it works while you are in a terminal or in
   your own profile. It checks that the tab's **browser-reported** top-level
   origin (`chrome.tabs`, committed state, no pending navigation) equals
   `origin`. Never "the most recently used matching tab". A missing or
   ambiguous target is `origin_mismatch`, decided before the vault is
   consulted. (Chrome's `pendingUrl` exists only with the `tabs`
   permission, and Firefox and Safari have none; the adapter must show
   there is no pending navigation some other way, or refuse.)
3. Extension finds fillable fields by `autocomplete` (`username`, `email`,
   `current-password`, `one-time-code`) and by `type=password`, skipping hidden
   fields. **v1 fills top-level documents only**; frames come later, under the
   frame rules in design.md. The document's origin is the security origin
   Chrome reports for the content script's connection (`MessageSender.origin`),
   checked against the tab, the `documentId` and a `documentLifecycle` of
   `active`. A URL alone is not enough: an https page can have an opaque
   origin (CSP `sandbox`). An absent, opaque or inconsistent origin, or a
   non-https page, is refused. The report is signed and carries the app's
   nonce for this request.
4. **Before the vault is consulted**, the extension checks the form's
   **effective submission**, taking the submit button's `formaction` and
   `formmethod` into account. It must be an https `POST` to the document's
   own origin. A form with no method defaults to `GET`, which would put the
   credentials into the URL, history and the agent's view, so it is refused
   (spike S11 measures what that costs). The agent can steer the browser to
   user-hosted pages on the entry's own host, and no human is judging the
   page. A refusal here is `unsupported_form`, which reveals nothing about
   the vault. Only then does the app match the document's origin against
   the open, opted-in databases in the profile's scope. If nothing matches,
   the result is `not_filled` (delayed, as above) and **no prompt is
   shown**, so lookalike domains stop here.
5. App shows the approval prompt. **Nothing on the page changes before you
   approve**: no outline and no focus moved within the page, since the page
   and an agent that takes screenshots would see a match. The prompt
   describes the fields instead. The prompt itself is a window that comes to
   the front, so the page loses focus, and an agent watching the screen sees
   that a prompt appeared (see *Threat model*, account probing).
6. Deny or 90 s returns `not_filled` (three minutes when the request went
   to your phone, P22). Approve requires a fresh Touch ID or Watch check.
7. Right before release, the app rechecks the approval (design.md, *Approval
   prompt*). Only then does it read the values, encrypt them to the paired
   extension and send them.
8. Extension fills via `chrome.scripting.executeScript` with
   `target: {tabId, documentIds: [...]}` (documentIds only; the API forbids
   combining them with `frameIds`). A documentId alone does not bind the
   transaction: Chrome keeps it across prerender activation and back/forward
   cache restores, and a single-page app can swap the login form for a reset
   form in the same document. So the content script keeps references to the
   exact elements found in step 3, and the fill is cancelled if any of them,
   their form, the submit button or the effective submission changed, or the
   document's lifecycle did. Fields are never rediscovered under an old
   approval. **The target must have stayed eligible without a break**, not
   only be eligible again: a pending fill is invalidated when its tab starts
   a navigation, when the page is hidden or leaves (`pagehide`, including
   entering the back/forward cache), when the port to the content script
   disconnects, when the tab is replaced, or when the service worker
   restarts. A restored page needs a fresh approval. The AuthPass prompt
   taking focus is expected and does not count as leaving; switching tabs
   does. Where a browser cannot show an unbroken lifetime, it gets no fill
   (S12). The injected function sets values with the native setter plus
   `input`/`change` events, and drops its references. A TOTP code is submitted
   in the same step, before the tool returns, so that on a page that moves on
   it is gone before the agent's next screenshot. Submission is attempted,
   not guaranteed: a page that rejects the code or does not navigate leaves
   it visible (design.md, P19), and the audit log records that the page did
   not move on.
9. The agent gets `{status: filled, filled: [...]}`, plus `valid_until` for a
   TOTP code. `filled` means written, and for a TOTP code that submission
   was attempted; whether the page then navigated is reported separately
   (`navigated: true | false`), since a page can cancel its own submit.

**What AuthPass promises about the destination** is what it checked at write
time and, for a submit it starts itself, again right before that submit. A
form the page changes after a fill, and then the page or the agent submits,
is outside that promise.

Logins split across pages (a username page, then a password page) are one
request per page, but one approval: **Approve login** covers the password
page reached by submitting the username form AuthPass filled, at the same
origin (design.md, *Approval prompt*, P3). A TOTP page always gets its own
prompt.

### The approval prompt

A modal AuthPass window, brought to the front, shows only things the agent
cannot choose:

- the frame's origin as the browser reports it, with the scheme, the host in
  **punycode** for IDNs (and, once frames are supported after v1, the
  top-level origin too when it differs);
- the matched entry's title, username and database, with a picker when several
  match;
- the fields it covers: the entry's username and password for this login, on
  this page and the page that follows from submitting it, or, for a TOTP
  request, the TOTP code alone (design.md, *Approval prompt*);
- "Requested by *agent*", using the name you gave it at pairing, and no free
  text from the agent, since an agent-supplied "reason" would be attacker copy
  inside a trusted dialog;
- for username and password, the warning of P19: "*agent* can read this
  password once it is filled." It is part of the prompt, not only of the
  pairing screens.

The prompt appears without taking the keyboard, and names the request in
the system's Touch ID or Watch prompt too (design.md, *Approval prompt*).
**Approve login** asks for a fresh Touch ID
check, or a double-press on your paired Apple Watch (a separate macOS policy,
not a biometric, which also excludes the password), with no password
fallback, because an agent with screen control can click a button but cannot
press a finger on the sensor or a button on your wrist. When neither is
available, the request goes to your paired phone instead (design.md, P22).
**Deny and block for 15 minutes**, in a secondary menu, ends a prompt
storm. Only one request per agent is pending at a time; any other gets
`busy`.

### Pairing the extension

- Pairing is **started from the AuthPass UI only**, never by a connecting
  client. The extension can ask for the page where that happens. AuthPass then
  comes to the front with it, unless a request is open, and answers with nothing
  but its run id. The extension waits until somebody clicks **Pair Chrome** and then
  shows the code by itself, also if they come back to its page after that.
- On a Mac, `authpass://open/autofill` opens the same page, also if AuthPass was
  closed. Every website can open that link, so it must never do more than that.
  Links that open a page start with `authpass://open/`. Those that start with
  `authpass://links/` bring back the answer of a sign-in.
- If AuthPass is closed, a click in Chrome can start it: the toolbar, the button
  in a field, a passkey, or **Open AuthPass** on the page of the extension. The
  extension sends `{"start":true}` to the helper, which answers this itself and
  starts only the AuthPass it belongs to. AuthPass never gets that message. The
  helper starts nothing if a copy already runs, and nothing is ever started
  because a page loads or the extension checks the connection. The request goes
  on once AuthPass answers, with the usual questions. It ends if somebody leaves
  the page meanwhile. Whoever gets this far could have started AuthPass anyway.
- The extension generates a keypair. Both sides display a short code
  **derived from both public keys** (a SAS), so an intercepted exchange shows
  a different code. The owner confirms with Touch ID or the paired Watch.
  On a Mac without either, the extension is paired **after** the approver
  phone (design.md, P22), and the phone confirms; it is the one setting a
  phone approves that comes before any agent can ask for anything. Without
  Touch ID, a Watch or a paired phone, the extension can be paired for human
  autofill only, with each database's master password (below), and serves
  no agent.
- **Pairing installs the extension; it does not open every database to
  it.** The pairing records the extension's key, the Chrome profile's role
  (human or agent, P14) and the exact databases it may serve, chosen in the
  pairing dialog. The app enforces that scope on every listing, fill, save
  and role change, whatever the extension asks. Adding a database later, or
  changing the role, needs that database's authorization again (a
  profile first paired for people that later becomes the agent profile
  goes through the agent-profile setup in autofill-and-save.md, *Agent
  tabs*, so the two pairing stories stay one):
  - with Touch ID or the Watch, your confirmation on the Mac;
  - with the phone, only for databases the phone is enrolled for (design.md,
    P22), so an approver enrolled for a shared database cannot open a
    private one to the extension;
  - for human autofill on a Mac with neither and agent access off, that
    database's master password, as for phone enrollment.

  Removing a database needs none and works at once. For what the Chrome
  extension does today, see
  [Pairing and database scope](../../authpass/_tools/chrome_fill/README.md#pairing-and-database-scope).
- After that, origin reports are signed and bound to the request's nonce, and
  fill payloads are encrypted to the extension's key. The native host only
  relays ciphertext. This follows the KeePassXC-Browser association model.

The pairing key sits in the Chrome profile. WebCrypto's "non-extractable" flag
limits the API, not the disk, so the key is only as safe as the profile
directory. That is one reason for the sandbox precondition below.

### Enabling it

Off by default: a Preferences switch (its text is below), plus the
per-database opt-in. These live on **one "Agent access" screen**
with a checklist, because an agent fill needs several pieces in place (the
switch, the database opted in, the database in the agent profile's pairing
scope, the agent paired, a way to approve) and a missing one would
otherwise fail without explanation. Opting a database in offers to add it
to the agent profile's scope in the same step. A direct-release origin is
picked from the entry's urls, never typed. Turning the switch on, and
pairing each agent, shows the residual in plain words: an agent you pair
can see the passwords it has AuthPass fill and send them elsewhere, and a
password does not expire. The UI never says or implies that the agent
cannot see a filled password; "trusted fill" is the design's name for who
writes the value, not a promise about who reads it, and it never appears in
the app. The feature is called **Agent access** there. Requests, including
no-match probes, go to the audit log in design.md.

The text that carries this consent is reviewed as text, here, before it is
code:

- **The switch**: "Allow AI agents to ask AuthPass to sign in for you".
  Below it: "An agent you allow can read a password after AuthPass fills
  it, and could send it elsewhere. Passwords do not expire. Allow only
  agents you trust, ideally with accounts that have limited rights."
- **Opting a database in**: "Let agents ask for logins from *database*?
  You approve each request with Touch ID or your Apple Watch."
- **Pairing an agent**: "Pair *name*? *name* can ask for logins from the
  databases you allowed. You approve each one, and *name* can read a
  password once it is filled." For an agent that also has a shell on
  this Mac: "AuthPass cannot check how *name* is sandboxed. Without the
  configuration below, a program it runs could fake the site shown in the
  approval prompt (P10)."
- **The prompt**: as in design.md, *Approval prompt*.

Standing grants are not in the first release. When they come, they follow
design.md: TOTP only, created only in AuthPass's UI.
The extension's signed origin report makes every Mode A origin verified, so a
grant is possible here. It also removes the Touch ID prompt, the last defence
against an unsandboxed shell. Mode A standing grants therefore wait for spike
S2, and are offered only after you have read and accepted the sandbox
precondition in their own dialog, which is not a check (P10).

## The exclusive handoff

Everything above keeps secrets out of AuthPass's own messages. Whether the
agent can see the page during and after the fill is decided elsewhere: by the
runtime that controls the agent's other tools. A pending MCP call gives
AuthPass no authority over those. Telling the model to wait, a hidden tab, a
foreground AuthPass window or a detached debugger are all insufficient.

A full guarantee needs a cooperating runtime that:

1. ties the request to one browser instance and one active top-level tab;
2. **takes exclusive control** before the vault is consulted: it stops new
   observations and actions, drains outstanding ones, and drops buffered
   events, covering parallel tasks, recordings and every other path it
   exposes;
3. uses a **clean target**: a fresh browser context the agent has never
   instrumented, opened at an approved https login page. Pausing cannot undo a
   script or service worker the agent planted earlier;
4. sends AuthPass a direct, authenticated `protected` acknowledgement for this
   request and target, which the extension's own report must agree with. A
   token passed through the model has no authority;
5. keeps protection while AuthPass's normal flow runs (match, prompt,
   biometrics, a fill and submit for passwords as well as TOTP);
6. hands back only a **clean successor page**, never the login page, its
   history or its recordings. A failed submit, an unexpected page or a second
   challenge stay protected. Expiry of protection cancels the fill; it never
   unblocks the old tab.

This is a direction and a spike, not a roadmap commitment. A clean target has
real costs: a fresh browser context lacks the cookies, device trust and session
state of the agent's tab, so the site may ask for a CAPTCHA or a new device
check, and the agent may not get back the logged-in context it was working
in.

AuthPass can build its side alone: the `protected` check, refusing to release
without it, and a test controller that exercises the protocol with dummy
credentials (spike S10). A passing test controller shows how AuthPass behaves,
not that any platform isolates its agent. The other side must come from each
agent platform; none documents one for third-party password managers today.

Without a cooperating runtime, two safer workflows remain: you log in yourself
before handing the browser to the agent, or the agent works in a separate
browser it can reach only through a controller you trust.

Agent fills ship without the handoff anyway, as an opt-in (design.md, P19):
the feature is off by default, and the switch and the pairing dialog say that
a paired agent can see the passwords it has filled and send them elsewhere.
When a runtime provides the handoff, AuthPass uses it.

## Threat model

Assets: the secret values (password, TOTP seed and codes), and the list of
sites the owner has accounts at.

### Prompt-injected agent, browser tools and MCP only

| Attack | Defence |
|---|---|
| Fill the github.com password into `evil.example` | The frame's browser-reported origin is matched, and `evil.example` matches nothing, so no prompt appears |
| `origin: https://github.com` while the tab is on evil | The string only selects a tab, and the tab must really be at that origin |
| Navigate away, or swap the form, between approval and fill | The fill targets the approved documentId and the exact elements found before approval; any change to them, their form or the document's lifecycle cancels it |
| Steer the form to `GET`, or to another origin via the submit button | The effective submission must be an https `POST` to the document's own origin |
| Serve its own login page on `localhost` | localhost and IP origins are refused |
| Fill into a same-site frame the entry was not matched for | v1 fills top-level documents only; once frames come, each frame is matched on its own origin |
| Click Approve via screen control | Approve needs Touch ID, the Watch or the approver phone (P22) |
| Probe which accounts exist | **Weak in Mode A.** No list tool, one status for denial and no match, nothing on the page before approval, and tested timing. But the prompt taking focus tells an agent that sees the screen whether an entry matched. What remains is rate limits, deny-and-block, and the audit log showing the probes |
| Prompt storm | One pending request, Deny by default, deny-and-block, feature off by default |
| Social-engineer the prompt | No agent text in the prompt; punycode origins |
| Create or extend a standing grant | Not possible through MCP |
| **Read the value from the page after the fill** | **Not defended**, see guarantee 3. A listener planted before the fill reads `.value` synchronously, so neither auto-submit nor clearing on `type` change helps. Only the exclusive handoff, with a clean target, would |
| **Press the site's "show password" button and take a screenshot** | **Not defended** without the exclusive handoff |
| Drive the unlocked AuthPass app with desktop control, and reveal or copy a password there | Not through this API; an agent with desktop control must not be granted AuthPass (S2) |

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
- no running `authpass-bridge` from the shell (Claude Code itself launches
  `--mcp` as an MCP server, outside the shell), and no relaunching Chrome.

Claude Code's sandbox looks like the natural tool for this (design.md, spike
S2).

### Malicious page

A malicious page at an origin other than the entry's gets nothing: no match
and no prompt. A page *at* the entry's origin is trusted with that credential,
as with any password manager. User content under a shared parent is kept apart
by the private section of the public suffix list (`github.io`).

User content on the entry's *own* host is different: a site that serves
user-uploaded HTML from its login host. A human would not log in there, but
the agent can steer the browser to it. The extension therefore refuses a field
whose form action posts to another origin. A per-entry path prefix (fill only
under `/login`) is an optional further check.

### Spoofed origin

- **Agent string**: selects a tab, never matched.
- **`history.pushState`**: cannot change the origin.
- **Content script lying about `location`**: the document's origin is the
  one Chrome reports for the connection (`MessageSender.origin`), checked
  against the tab (`chrome.tabs`), never the page's say-so.
- **IDN homographs**: shown in punycode, and they match no stored url.
- **Downgrade**: non-https pages are refused.
- **eTLD+1 breadth**: an entry for `login.example.com` would match any
  `*.example.com`. Exact host is therefore the default for agents, and
  eTLD+1 is a per-entry opt-in.
- **DNS or TLS spoofing through Chrome flags**: needs the shell, see above.

**Out of scope**: malware that is not the agent but runs as the owner, a
compromised browser, and a compromised extension-store account.

## Packaging and code layout (when approved)

- `authpass_bridge/`: a new top-level Dart package like `autofill_shared/`,
  built into `AuthPass.app/Contents/MacOS/authpass-bridge`.
- `browser_extension/`: the MV3 extension.
- `authpass/lib/agent_access/`: the shared core from design.md (policies,
  approval screen as a named route, as `AnalyticsNavigatorObserver` requires,
  and the audit log) plus Mode A's socket server. Strings go in `app_en.arb`,
  and a feature-flag getter on `Env` lets F-Droid and web leave the feature
  out.
- v1 is macOS + Chrome. Windows, Linux, Firefox and the other Chromium
  browsers come later (see *Other browsers*).

**The riskiest part is the sandbox, so spike it first.** Both macOS builds
are sandboxed: the notarized direct download comes out of the same
`build-macos.sh` run as the App Store build. Writing the host manifest into
Chrome's directory needs a user-granted folder (a security-scoped bookmark).
The Chrome-launched helper needs its own sandbox entitlements and an app group
shared with the app before it can reach the app's socket. The release
scripts (`build-macos.sh`, and `release.sh macos` from PR #505) then build,
embed and sign `authpass-bridge` with the app.

### Other browsers

v1 is Chrome only (P8). The extension is written so that porting it later is
a new adapter plus its security review, not a rewrite. Rough estimates,
assuming the Chrome extension exists. API support was checked against MDN's
browser compatibility data on 2026-12-21
([browser-compat-data](https://github.com/mdn/browser-compat-data),
`webextensions/`; [native messaging](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_messaging)).

What Mode A's origin binding needs, by browser:

| Feature | Chrome | Firefox | Safari |
|---|---|---|---|
| `MessageSender.origin` | 80 | 126 | 14 |
| `MessageSender.documentId` | 106 | 153 | 18.4 |
| `MessageSender.documentLifecycle` | 106 | no | no |
| `scripting.executeScript` with `documentIds` | 106 | 153 | 18.4 |
| Content scripts in the page's main world (`world`) | 111 | 128 | 18 |
| `webNavigation` transition types and qualifiers (incl. `form_submit`) | yes | 48, with gaps | no |
| `webNavigation.onHistoryStateUpdated`, `onReferenceFragmentUpdated` | yes | 47, 45 | no |
| `runtime.getContexts` / its contexts' `documentId` (S9) | 116 / 116 | 127 / 153 | no |
| `tabs.Tab.pendingUrl` | 79 (with the `tabs` permission) | no | no |
| Background service worker | yes | no: event page (`background.scripts`) | 15.4 |

The main-world row is for statically declared content scripts. Data from
MDN's browser-compat-data as of 2026-12-21; the snapshot was not pinned to
a commit.

- **Other Chromium browsers** (Edge, Brave): the same extension. Each needs
  its native-messaging host manifest in its own directory. Both install
  from the Chrome Web Store, so a separate store listing is a distribution
  choice, not a requirement.
- **Firefox, about 3–6 weeks**, requiring Firefox 153 or later for agent
  fills and for identifying the toolbar popup (S9), so in practice for both.
  The estimates are planning assumptions; proving agent isolation and the
  page lifecycle on each port is estimated separately.
  - Human autofill and saving mostly carry over (2–4 weeks): manifest
    differences, an event page instead of a service worker, and signing on
    addons.mozilla.org.
  - The native host manifest goes in
    `~/Library/Application Support/Mozilla/NativeMessagingHosts/`, lists
    extensions by id (`allowed_extensions`) instead of by origin
    (`allowed_origins`), and the host is started with two arguments, the
    manifest's path and the extension's id, where Chrome passes the
    extension's origin. So `authpass-bridge` needs a second way to recognise
    its caller.
  - Agent fills: the origin, `documentId` and injection by document all
    exist. Only `documentLifecycle` is missing, which Mode A uses to refuse
    a document that is not active (prerendered or in the back-forward
    cache). The adapter needs another way to establish that, and that part
    gets its own security review (1–2 weeks).
  - Username-to-password chaining (S12) has to be proven again: Firefox reports
    `form_submit`, but reports `link` by default for top-level navigations,
    gives `server_redirect` only for top-level frames, and does not mark
    redirects made by script as `client_redirect`.
  - Most browser agents drive Chromium today, so Firefox matters mainly for
    people's own autofill.
- **Safari, about 4–8 weeks, and probably not soon.**
  - A Safari web extension ships inside an app, here the AuthPass macOS app,
    built and signed with Xcode.
  - There is no native-messaging host: messages go to a small Swift handler
    in that app, which reaches the running app over the same app-group
    socket. Code signing replaces the caller check, which is arguably
    stronger.
  - The origin, `documentId` and injection by document exist (Safari 18.4);
    `documentLifecycle` is missing, as in Firefox.
  - Safari has **no** navigation transition types and no history or
    fragment events, so username-to-password chaining would have to rest
    on content scripts alone. Until that is proven, each login page gets its
    own prompt in Safari.
  - Content scripts in the page's main world exist (Safari 18), so passkey
    interception is possible in principle.
  - People's passwords in Safari are planned to be covered by the system
    AutoFill extension (`docs/autofill/plan.md`; not built yet, and passkeys
    are outside its first version). Once that ships, a Safari web extension
    would add mainly agent fills and in-page save offers, and few agents
    drive Safari.

**What this asks of v1, at almost no cost:** keep every browser-specific
piece behind one small adapter, so the security-critical code has one place
per browser:

- the identity and origin of the document a message comes from;
- injecting into exactly that document;
- whether a target stayed eligible without a break: pending navigation, the
  page leaving or entering the back/forward cache, the port disconnecting,
  the tab being replaced, the background restarting;
- navigation events, for username-to-password chaining;
- the profile's role and the identity of the toolbar popup (S9);
- recognising which browser started the native host.

Each adapter reports what it **cannot** establish, and the shared code then
refuses that fill. The rest of the extension uses the promise-based
`browser.*` API through a compatibility shim; the shim changes the calling
style, it cannot supply a guarantee a browser lacks. Each port keeps one
prompt per page until S12 passes on that browser.

## Open questions

All open questions are in [design.md](design.md#open-questions), except
P13–P17, P23, P24, S7–S9 and S14–S16, which are in
[autofill-and-save.md](autofill-and-save.md).
Those that concern Mode A:

- **P1**, decided: the two residuals are accepted in this sense: page-script
  reads are a risk you take for agents you trust; a sandboxed shell is a
  precondition AuthPass cannot verify, stated at pairing and required
  before standing grants (P10). Agents with an unsandboxed shell are not
  supported, only not detectable.
- **P19**, decided: agent fills ship without an exclusive handoff, as an
  opt-in with the residual stated.
- **P10**, decided: pairing does not wait for a sandbox confirmation; the
  pairing dialog states the precondition, and only standing grants are gated
  on it.
- **P12**, deferred to phase 4: whether agents that can script the page or
  take screenshots may have standing grants at all. Claude in Chrome can
  always do both.
- **P3**, decided, revised 2026-12-21: one approval covers username and
  password across the login's pages; every TOTP code gets its own prompt.
- **P4**, decided: Touch ID or the Watch on the Mac; the phone is only the
  fallback (design.md, *Who approves what*).
- **P22**, decided: without Touch ID or the Watch, the paired phone
  approves, never the Mac's password.
- **P8**, decided: Chrome only in v1, on the Chrome Web Store, unlisted at
  first. The Claude desktop app's built-in browser pane cannot take an
  extension, and an unpacked install is editable by a same-user shell.
- **P18**, decided for phase 4: a workflow approval for a counted number of
  TOTP codes.
- **S1** the macOS sandbox (the release entitlements have no app group yet),
  **S2** the agent sandbox, **S15** Chrome passkeys via macOS
  (autofill-and-save.md, formerly S6), **S10** the
  exclusive handoff, **S11** login forms in the wild, **S12**
  username-to-password chaining, and **S13** the approver phone.

Settled since the first draft, as defaults proposed in design.md:

- exact-host matching;
- a per-database opt-in, off by default;
- biometrics on every approval;
- no list tool, and no entry named in any result.
