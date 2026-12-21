# Agent access — reuse for autofill, saving and creating logins

Status: proposal, 2026-12-20. **Awaiting owner review; no code yet.**
**Not part of the agent-access decision.** Approving design.md and Modes A
and B does not approve anything here. This doc shows where the same pieces
lead, and carries its own decisions (P13–P17) and spikes (S7–S9, S14–S16).

The pieces built for agent access serve more than agents:

- the Chrome extension, with native messaging and pairing (Mode A);
- the socket to the running app;
- the approval prompt, the matcher and the audit log.

This doc covers four uses:

- human autofill in Chrome;
- saving logins back into AuthPass from Chrome and macOS;
- letting an agent **create** a login without seeing its password;
- passkeys in Chrome, for people and for agents.

It also covers the new risks that writing brings. Shared rules are in
[design.md](design.md) and the fill path is in
[mode-a-trusted-fill.md](mode-a-trusted-fill.md).

## How this compares with other password managers

The transport is the common one:

- **KeePassXC-Browser** talks to the running desktop app through native
  messaging. Its extension and the app exchange keys, the app names the
  "association", and messages are encrypted
  ([protocol](https://github.com/keepassxreboot/keepassxc-browser/blob/develop/keepassxc-protocol.md)).
- Desktop credential-provider extensions commonly reach their app over a Unix
  socket ([research](../autofill/research.md)).

Building the human extension on the same core as agent fills is therefore not
exotic.

Where this design differs is the UI and policy layer:

| | Common practice | Here |
|---|---|---|
| Fill UI | An inline menu injected into the page, plus the toolbar popup and a shortcut; no fill without a user action | Toolbar popup and shortcut only; no injected menu |
| Agent-driven tabs | Agent integrations announced in 2026 hide the human fill UI and save prompts in a tab the agent drives, and approve agent fills in the desktop app | Same goal: "agent tabs" get no human UI and no save offers (below) |
| Matching | Base domain by default; warnings on untrusted iframes and http | Exact host, https only, frame origin, and no fill into a form posting elsewhere |
| Pairing | Key exchange, association named in the app | Key exchange plus a code derived from both keys, confirmed with Touch ID |

Dropping the injected menu is the unusual choice, and it has a reason beyond
agents. DOM-based clickjacking of extension UI injected into the page worked
against the inline menus of eleven password managers (Marek Tóth, DEF CON 33,
August 2025;
[report](https://thehackernews.com/2025/08/dom-based-extension-clickjacking.html)).

## What carries over

| Piece | Human fill in Chrome | Save from Chrome | macOS autofill | iOS autofill | Agent creates a login |
|---|---|---|---|---|---|
| Chrome extension + native messaging + pairing | yes | yes | — | — | yes |
| Socket to the running app | yes | yes | yes, as the plan's IPC path, with peer code-signature checks | **no** (no IPC to the app) | yes |
| Browser-reported frame origin, documentId, form-action check | yes | yes; the frame origin is the url stored | the system supplies the origin | the system supplies the origin | yes |
| Approval prompt with Touch ID | for saves, and for agent fills | yes | for saves | same design, native UI | yes |
| `CredentialMatcher`, the shared TOTP utility | yes | no: updates compare the full origin against one stored url | yes | yes (already) | yes, to show existing entries in the prompt |
| Password generator | — | — | for generate-password requests | for generate-password requests | yes, once moved and extended (below) |

iOS gets the shared logic but none of the transport: its extension cannot talk
to the app ([research](../autofill/research.md)). iOS saving stays as
[decision 8 of the autofill plan](../autofill/plan.md) designs it: a staging
mini-kdbx that the app merges on its next open. P17 is a change to how that
merge treats edits.

## Agent tabs

One state underlies everything below. A tab is an **agent tab** if any of
these holds:

- an agent's fill or create request has targeted it, for the rest of the tab's
  life;
- a known agent integration declares it;
- the extension detects automation in it (spike S7; a supplement, never the
  only signal).

In an agent tab:

- there is no human fill UI;
- there are no save offers;
- every fill goes through the agent path (design.md), with prompt and Touch ID.

A tab detected as automated with no paired agent and no opted-in database gets
no fills at all.

## Human autofill in Chrome

This is the extension the autofill plan set aside as "a separate project". A
person's fills use Mode A's fill path and rules:

- the frame's browser-reported origin, exact host by default;
- the fill is bound to the documentId;
- no fill into a form that posts to another origin;
- https only.

What changes is who asks. Instead of an MCP call there is the extension's
toolbar popup, listing the entries that match the frame, and a keyboard
shortcut. AuthPass must be unlocked. There is no Touch ID per fill, as with any
password manager.

Why not an injected menu: inside the page, a dropdown cannot tell your click
from an agent's (agents click with trusted events) or from a clickjacking
overlay. The toolbar popup and the shortcut are outside the page.

They are not out of reach for everything, though:

- An agent with OS-level control can click the toolbar or press the shortcut.
  That is why agent tabs exist, and why P14 gives the agent its own Chrome
  profile: detection is unproven.
- Whether a CDP client can open the popup page as an ordinary tab is unverified
  (S9). If it can, the popup must refuse to act when it is not the action
  popup.

The extension's field icon only hints where AuthPass can help. Clicking it
fills nothing; it points to the popup or the shortcut. It appears on every
login field, matched or not, so the page cannot learn from it whether you have
an account there.

## Saving back from Chrome

1. The content script notices a login being submitted, or a password change:
   a `new-password` field, or a changed `current-password`.
   - In an agent tab it notices nothing.
2. It sends the frame origin, the username and the password to the app,
   encrypted over the paired channel.
   - The form-action origin is used only to refuse a form that posts to another
     origin; it is never stored.
3. **The offer appears in the extension**, as a badge and in the popup. It does
   not open an AuthPass window, which any page could otherwise raise. Offers
   are kept per tab, and a page cannot block another tab's offer.
4. When you open the offer, AuthPass shows the save prompt:
   - **New login**: an entry for this exact origin, in a database and group you
     pick.
   - **Changed password**: only for an entry with the **exact origin** (scheme,
     host and port) and the same username, shown as a diff. The old password
     goes to the entry's history. That AuthPass's saves keep history is to be
     confirmed in `kdbx.dart`.
   - **A save never adds a url to an existing entry.** Matching for updates
     compares the full origin against one stored url. It never uses the
     matcher, which ignores scheme and port, strips `www.` and can match the
     registrable domain. So `user.example.com`, or a second service on another
     port of the same host, cannot propose a change to the `login.example.com`
     entry. Several candidates are resolved by you in the prompt.
5. **Touch ID for every save**, new or changed. "A click is enough" would let
   an agent that slipped past the agent-tab rule plant an entry with a password
   it knows. Without usable Touch ID, the save goes to your paired phone, never
   to the Mac's password (design.md, P22).
6. The app writes through `KdbxBloc` as a normal save. The extension never
   writes the database, which keeps the autofill plan's rule that only the main
   app writes the main kdbx.

There is never a silent save, no standing grant covers writes, and offers are
rate-limited per site.

### Text the page chose

The username in a save prompt, and in a create prompt, comes from the page,
which means from the agent or the site. It is shown:

- on a single line, with a length cap;
- with control and bidi characters stripped;
- labelled "as entered on the page".

It is never used to label anything else in the dialog.

## Saving back on macOS

The macOS credential provider extension ([plan](../autofill/plan.md) phase 5)
can use the same socket:

- **Filling**: when the database is already open in the app, the extension
  asks it instead of unlocking a mirror again with biometrics. This is the
  plan's "optional fast path".
- **Saving**: the system save and generate-password requests listed in plan
  decision 8 go to the running app, through the same save prompt, and into the
  open database. Those requests are iOS 26.2 in the plan; what exists on macOS
  is spike S8. The staging mini-kdbx remains the fallback when the app is not
  running.
- **Who may connect**: the app checks the connecting process's code signature
  (team id and bundle id of the appex) before treating it as the macOS
  extension. Mode A's precondition already keeps the agent's shell off the
  socket; this check keeps any other local process off the extension's role.

A FlutterEngine cannot boot in a macOS `.appex`, so the extension is native
Swift either way. The socket lets it delegate matching, prompts and writes to
the app instead of rebuilding them.

## Creating a login for an agent

This was the original use case: an agent signing up for sites on your behalf.
AuthPass generates the password, fills it into the sign-up form and saves the
entry. The agent never sees the password.

```text
request_credential_create(origin) -> { status, filled }
status: created | not_created | origin_mismatch | no_fields_found | unavailable | busy
```

Mode A only. It needs a verified origin and AuthPass's own extension, and
Mode B is TOTP only.

1. The agent fills in the rest of the sign-up form itself, including the
   username or email it is registering with.
2. It calls `request_credential_create`. The extension finds the
   `new-password` field, and a confirmation field if there is one, in a frame
   whose form posts to its own origin. It refuses (`not_created`) when the
   form also has a `current-password` field, because that is a password
   change, not a sign-up. That check reads only the page.
3. AuthPass shows the prompt **whether or not an entry exists**. Refusing
   early when one did would tell the agent, which chose the username, that you
   have that account. The prompt shows:
   - "Set a new password on *verified origin*";
   - the username from the form, as page-chosen text (above);
   - the database and group (an opted-in database, default group
     configurable);
   - if an entry already exists for this origin and username: that entry, and
     only a Deny button;
   - if an entry exists for this origin at all: "If you already have an
     account here, this replaces its password."

   Every outcome other than `created` is the same `not_created`, on the same
   schedule.

   A `new-password` field without `current-password` can also be a password
   reset in a logged-in session, so the prompt does not promise a sign-up.

   Touch ID.
4. AuthPass generates the password and **saves the entry before filling**, so
   a crash cannot lose a password the site may have accepted. The entry is
   tagged "unconfirmed". The agent's name goes into the local audit log, not
   into the KDBX file, which may sync to other devices (P6, P13). Until you
   confirm it, an unconfirmed entry is left out of ordinary matching, standing
   grants and save offers, so a registration the site rejected does not
   steer later fills.
5. The extension fills the password fields, with the same documentId and
   form-action checks as a login fill. The agent gets `{status: created,
   filled: ["new_password"]}` and submits the form itself.

Rules:

- **It creates only.** It never changes an existing entry, never adds a url to
  one, and never fills a `current-password` field.
- The agent sees neither the password nor the entry's uuid.
- The entry's url is the verified frame origin, never the agent's string.
- TOTP setup is not part of this. A site that shows a TOTP seed or QR code
  during sign-up shows it to the agent's screen too. Enrolling the seed stays
  with you, in AuthPass's entry editor.
- The page-script residual (design.md) applies: an agent that can script the
  page can read the password it just had filled.

### The generator needs work first

`PasswordGenerator` (`authpass/lib/utils/password_generator.dart`) exists, but
is not ready for this:

- **It lives in the Flutter app.** It has to move to `autofill_shared/` before
  the iOS extension or the create tool can share it.
- **Its settings are partly widget state.** The length defaults inside
  `ui/screens/password_generator.dart`, and `AppData.passwordGeneratorLength`
  is nullable, so "your default settings" needs a real home first.
- **It samples uniformly from the chosen sets**, with no guarantee of each
  class, and can include `'`, `\` and umlauts. Many sign-up forms, and the
  rules that system generate-password requests carry, will reject some of what
  it produces.

The create tool needs a site-safe profile: guaranteed classes, a conservative
symbol set, the field's `maxlength`, and the `passwordrules` attribute where a
page offers one.

## Passkeys in Chrome

Chrome on the desktop does not pass passkey requests to third-party password
managers itself, as it does not for passwords
([research.md](../autofill/research.md)); whether they reach one through the
operating system's passkey providers is spike S15. Browser-extension
password managers step in front of the page's WebAuthn call instead;
KeePassXC-Browser does this with KeePassXC. AuthPass's extension can do the
same, and nearly everything it needs is already in this plan.

**How it works:**

1. A script that runs in the page's own context before any page script
   (`document_start`, main world) replaces `navigator.credentials.create` and
   `navigator.credentials.get`.
2. The replacement hands the request to the extension's isolated content
   script, which passes it through the service worker and native messaging to
   the app, as a fill request travels.
3. The app answers with the **authenticator core** already planned in
   [plan.md](../autofill/plan.md) ("Later — passkeys"): pure Dart, ES256,
   stored in the `KPEX_PASSKEY_*` fields KeePassXC uses, so the same passkeys
   work in KeePassXC and on Android and Apple later. The private key never
   leaves the app.
4. If you choose another passkey instead (your phone, a security key,
   Chrome's own), the call goes on to the browser's own implementation.

Spike S14 compares this with Chrome's `webAuthenticationProxy` extension API,
which is meant for remote-desktop tools.

**Origin.** A passkey is bound to a site, and here the binding is AuthPass's
job, not the browser's. The app builds the signed client data
(`clientDataJSON`) from the origin Chrome reports for the sending document
(`MessageSender.origin`, as in Mode A), never from anything the page sends,
and refuses a relying-party id that is not that origin's host or a
registrable suffix of it, as WebAuthn requires. A phishing page therefore
gets nothing it could replay at the real site. Top-level documents only in
v1, like fills; passkey calls inside frames are passed on to the browser.

**Using a passkey (people).** Part of human autofill, the first extension
phase (P16). The prompt names the site and the account; Touch ID is the
passkey's user verification, so AuthPass sets the "user verified" flag only
after it. Several passkeys for one site get a picker. The browser's
autofill-style passkey offer (`mediation: "conditional"`) is left out of v1,
as the KeePass-family apps did.

**Creating a passkey** is a write, so it follows *Saving back from Chrome*:
Touch ID for every save, never in an agent tab, never adding a url to an
existing entry. It is added to the entry for this exact origin and username
if there is one, otherwise saved as a new entry. Credentials the site lists
as already registered (`excludeCredentials`) are honoured.

**Passkeys for agents.** This is where passkeys help most. With a password,
the residual that remains (design.md, P19) is that an agent can read what was
filled and send it elsewhere, and a password does not expire. A passkey gives
the page nothing to read: the agent's browser receives a signature over one
challenge from that site, usable once and only there. What the agent ends up
with is the logged-in session, as with any login method.

- The agent asks first, through the fill tool with `passkey` as the field.
  That makes the tab an agent tab, and the request goes through the normal
  Mode A prompt, naming the agent, with Touch ID.
- The approval then answers **one** `navigator.credentials.get` from that
  tab's top-level document at the approved origin, within 60 seconds. The
  agent triggers it by pressing the site's own "sign in with a passkey"
  button.
- A passkey request from an agent tab without such an approval is passed on
  to the browser, which shows its own dialog.
- Creating a passkey for an agent is not offered: it would need the create
  flow's rules first, and a passkey the agent registers is one it can use
  again only through AuthPass anyway.

**What is hard:**

- Page script sees the replaced functions and can call them. That is the
  page's own passkey call, still origin-checked and prompted. A page that
  keeps the original functions simply uses the browser's own passkeys.
- Other password-manager extensions replace the same functions; which one
  wins depends on load order.
- Site compatibility has a long tail: one KeePass-family app spent about a
  year on site-specific fixes. Spike S16.
- If Chrome on macOS passes passkey requests to the system's credential
  providers, the macOS AutoFill extension from plan.md would cover passkeys in
  Chrome without the browser extension. Spike S15 decides which to build first.

## Writes: what is new in the threat model

Filling only ever reads the vault. Saving and creating write to it, and one
kind of write undermines the origin binding itself.

| Threat | Defence |
|---|---|
| **Widening an entry's urls.** Add `evil.example` to your bank entry, then request a fill there, which now matches | Saves and creates never add a url to an existing entry; updates match on exact origin and username only |
| An agent saving an entry with a password it knows | No save offers in agent tabs; Touch ID for every save |
| **Create on a reset or change-password form** replaces an existing account's password | Refused when `current-password` is present; when an entry for this origin and username exists, the prompt offers only Deny; the prompt says it may replace a password |
| **Probing for accounts through create** (the agent picks the username) | The prompt appears whether or not an entry exists, and every refusal is the same `not_created` on the same schedule |
| Overwriting a password | Touch ID; exact origin and username; old value to history |
| Page-chosen text in a trusted dialog | Single line, capped, control and bidi characters stripped, labelled as page-supplied |
| A local process injecting saves | Saves come only over the paired, encrypted extension channel or from the code-signed macOS extension, and are prompted |
| A page faking submissions to spam prompts | Offers live in the extension, per tab and rate-limited; no AuthPass window is raised |
| An agent creating entries in bulk | Every create is prompted with Touch ID, rate-limited and audit-logged |
| An agent-made password the site rejected | The entry is tagged unconfirmed; you can see and delete it (P13) |
| A human-fill path used by an agent | No injected menu; agent tabs get the agent path; OS-level control remains (P14, S7, S9) |
| A staged edit from the iOS or macOS extension merging silently | P17: staged edits to existing entries are shown as a diff at merge |
| A page asking for a passkey that belongs to another site | The relying-party id is checked against the origin Chrome reports, and the client data is built from that origin, never from the page |
| A page spamming passkey prompts | Prompts only for a top-level document, per tab and rate-limited, like save offers |
| An agent using a passkey without approval | In an agent tab, only an approved request answers one passkey call; anything else goes to the browser's own dialog |

## Not covered yet

What users of other password-manager extensions will expect, and this doc does
not yet design:

- TOTP fill for people, not only for agents;
- a password generator on sign-up forms for people;
- choosing among several accounts for one site, in the popup;
- a "never offer to save here" list;
- HTTP basic-auth prompts;
- what the extension shows when AuthPass is locked or not running;
- for people, the registrable-domain (eTLD+1) matching that other managers
  default to: whether it stays an opt-in, as for agents;
- which per-database switch governs human fills in Chrome: the existing
  AutoFill switch, which defaults on, or the agent opt-in, which defaults off.

## Open questions

### Product decisions

- **P13. Unconfirmed entries. Decided 2026-12-21: the tag clears only by
  hand.** Saved before the fill and tagged unconfirmed. A submitted fill does
  not show that the login worked, so it cannot clear the tag.
- **P14. Human fills while an agent is connected. Decided 2026-12-21: a
  separate Chrome profile for the agent.** Detection can never be
  complete: a tab a person used can be automated before the agent's first
  request, with no debugger attached, and a disconnected MCP server does not
  mean automation stopped. Agent fills work only in the profile paired for
  agents, which has no human fill UI, and human fills only in the others. The
  alternative, one profile for both with a biometric prompt for every password
  fill while an agent is paired, was not chosen.
- **P15. Save prompts. Decided 2026-12-21: Touch ID for every save**, new or
  changed. A click for new entries would let an agent plant an entry whose
  password it knows.
- **P16. Order. Decided 2026-12-21: human autofill first, then agent fills
  (Mode A), then saving.** Human autofill exercises the same extension,
  pairing and socket at lower risk and is useful on its own; agent fills then
  add only the MCP bridge and the prompt; saving brings the write risks and
  comes last.
- **P17. Staged edits at merge. Decided 2026-12-21: shown as a diff.** Plan
  decision 8 changes accordingly: staged edits from the iOS and macOS
  extensions to existing entries are shown as a diff at merge; new entries
  and passkeys still import silently.

### Platform spikes

- **S7. Automation detection in Chrome**: does `chrome.debugger.getTargets()`
  (its `attached` flag), or anything else, reliably show that a tab is driven
  by CDP or an agent extension? It cannot see OS-level control, and the flag
  reports a debugger, not an agent or the absence of a person, so it is a hint
  and never a security decision. And is the `debugger` permission's install
  warning acceptable?
- **S8. macOS save flows**: which of the system save and generate-password
  requests in plan decision 8 exist on macOS, and from which version?
- **S9. Popup reachability**: can a CDP client open the extension's popup page
  as a tab, and can the popup tell when it was not opened as the action popup?
  `runtime.getContexts` (Chrome 116) reports a `POPUP` context with its
  document, so the service worker can check who is asking. A real popup can
  still be clicked through desktop control, so this does not replace
  authorization.
- **S14. Passkey interception**: replacing `navigator.credentials` in the
  page's main world, as KeePassXC-Browser does, against Chrome's
  `webAuthenticationProxy` API. Can a password manager on the Chrome Web Store
  use the proxy API at all, and how does either coexist with other extensions
  and with Chrome's own passkey dialog?
- **S15. Chrome on macOS and system passkey providers** (the same question
  as S6 in design.md, with the test in mode-a-trusted-fill.md): does current
  Chrome on macOS pass passkey requests to third-party credential providers
  through the system? If so, the macOS AutoFill extension covers passkeys in
  Chrome, and the browser extension's passkey support can wait.
- **S16. Passkey site compatibility**: a test list of real sites, covering
  sign-in and registration, `excludeCredentials`, and sites that call WebAuthn
  from a frame.
