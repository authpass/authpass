# Agent access — reuse for autofill, saving and creating logins

Status: proposal, 2026-12-20. **Awaiting owner review; no code yet.**

The pieces built for agent access serve more than agents:

- the Chrome extension, with native messaging and pairing (Mode A);
- the socket to the running app;
- the approval prompt, the matcher and the audit log.

This doc covers three uses:

- human autofill in Chrome;
- saving logins back into AuthPass from Chrome and macOS;
- letting an agent **create** a login without seeing its password.

It also covers the new risks that writing brings. Shared rules are in
[design.md](design.md) and the fill path is in
[mode-a-trusted-fill.md](mode-a-trusted-fill.md).

## What carries over

| Piece | Human fill in Chrome | Save from Chrome | macOS autofill | iOS autofill | Agent creates a login |
|---|---|---|---|---|---|
| Chrome extension + native messaging + pairing | yes | yes | — | — | yes |
| Socket to the running app | yes | yes | yes, as the plan's IPC path | **no** (no IPC to the app) | yes |
| Browser-reported frame origin, documentId, form-action check | yes | yes, as the url to store | the system supplies the origin | the system supplies the origin | yes |
| Approval prompt | for saves, and for fills in automated tabs | yes | for saves | same design, native UI | yes |
| `CredentialMatcher`, the shared TOTP utility | yes | yes, to find the entry to update | yes | yes (already) | yes, to warn about existing entries |
| `PasswordGenerator` (`lib/utils/password_generator.dart`) | — | — | for generate-password requests | for generate-password requests | yes |

iOS gets the shared logic but none of the transport: its extension cannot talk
to the app ([research](../autofill/research.md)). iOS saving stays as
[decision 8 of the autofill plan](../autofill/plan.md) designs it: a staging
mini-kdbx that the app merges on its next open.

## Human autofill in Chrome

This is the extension the autofill plan set aside as "a separate project",
now built anyway for agents. Filling for a person reuses Mode A's fill path,
with the same rules:

- the frame's browser-reported origin, exact host by default;
- the fill is bound to the documentId;
- no fill into a form that posts to another origin;
- https only.

What changes is who asks. Instead of an MCP call, there is a menu in the
extension listing the entries that match the frame. AuthPass must be unlocked.
No Touch ID per fill, as with any password manager.

**The catch: an agent can click that menu.** An agent driving Chrome clicks
inside the page with trusted events, so a dropdown the extension injects into
the page cannot tell your click from an agent's. A human-fill menu would
otherwise be a way around the approval prompt.

- The fill menu lives in extension-owned UI, the toolbar popup or a keyboard
  shortcut, not in a dropdown injected into the page.
- **In a tab under automation, every fill goes through the agent path**,
  prompt and all. Spike S7: can the extension detect automation, for example
  through `chrome.debugger.getTargets()`?
- Until that detection is proven, your choice (P14): a prompt for every
  password fill while an agent is connected, or accept that a computer-use
  agent could open the toolbar menu.
- The extension shows its field icon on every login field, matched or not, so
  the page cannot learn from it whether you have an account there.

## Saving back from Chrome

1. The content script notices a login being submitted, or a password change:
   a `new-password` field, or a changed `current-password`.
2. It sends the browser-reported frame origin, the form-action origin, the
   username and the password to the app, encrypted to the app over the paired
   channel.
3. AuthPass shows the save prompt:
   - **New login**: create an entry for this exact origin, in a database and
     group you pick.
   - **Changed password** for a matching entry: a diff of what changes. The
     old password goes to the entry's history, as every edit already does.
4. You confirm. A click is enough for a new entry; **Touch ID is required for
   a change** to an existing entry.
5. The app writes through `KdbxBloc` as a normal save. The extension never
   writes the database, which keeps the autofill plan's rule that only the
   main app writes the main kdbx.

There is one pending save prompt at a time, and the rate is limited, so a page
cannot flood you by faking submissions. Never a silent save, and no standing
grant covers writes.

A save from a tab under automation is labelled as such in the prompt. The
agent typed that password itself, so it already knows it; the prompt says so.

## Saving back on macOS

The macOS credential provider extension ([plan](../autofill/plan.md) phase 5)
can use the same socket:

- **Filling**: when the database is already open in the app, the extension
  asks it instead of unlocking a mirror again with biometrics. This is the
  plan's "optional fast path".
- **Saving**: the system save and generate-password flows listed in plan
  decision 8 go straight to the running app, through the same save prompt, and
  into the open database. The staging mini-kdbx remains the fallback when the
  app is not running.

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
   whose form posts to its own origin.
3. AuthPass shows the prompt:
   - "Create a login for *verified origin*";
   - the username read from the form;
   - the database and group (an opted-in database, default group configurable);
   - a warning when an entry for this host already exists.

   Touch ID.
4. AuthPass generates the password with `PasswordGenerator`, using your
   default generator settings, and **saves the entry before filling**, so a
   crash cannot lose a password the site may have accepted. The entry is
   tagged "created by *agent*, unconfirmed" (P13).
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

## Writes: what is new in the threat model

Filling only ever reads the vault. Saving and creating write to it, and one
kind of write undermines the origin binding itself.

| Threat | Defence |
|---|---|
| **Widening an entry's urls.** Add `evil.example` to your bank entry, then request a fill there, which now matches | No write adds a url to an existing entry without your approval, with the added url highlighted in the diff. Agents can never change an existing entry's urls |
| Overwriting a password | Touch ID for changes; the old value goes to history |
| A local process injecting saves | Saves come only over the paired, encrypted extension channel or the macOS extension, and are still prompted |
| A page faking submissions to spam prompts | One pending save, rate limits, deny-and-block |
| An agent creating entries in bulk | Every create is prompted, with rate limits and the audit log |
| An agent-made password the site rejected | The entry is tagged unconfirmed; you can see and delete it (P13) |
| A human-fill menu used by an agent | Extension-owned UI only, and automated tabs go through the agent path (S7, P14) |

## Open questions

### Product decisions

- **P13. Unconfirmed entries.** Saved before the fill and tagged unconfirmed
  (proposed): should the tag clear itself when the next agent fill for that
  entry logs in successfully, or only by hand?
- **P14. Human fills while an agent is connected.** Until automation can be
  detected per tab (S7), should every password fill need a prompt while an
  agent is paired and connected, or only fills in tabs known to be automated?
- **P15. Save prompts.** A click for new entries and Touch ID for changes
  (proposed), or Touch ID for both?
- **P16. Order.** Human autofill and saving in Chrome are useful on their own,
  and would test the extension with you before any agent uses it. Ship them
  first, or with Mode A?

### Platform spikes

- **S7. Automation detection in Chrome**: does `chrome.debugger.getTargets()`,
  or anything else, reliably show that a tab is driven by an agent extension or
  CDP? And is the `debugger` permission's install warning acceptable?
- **S8. macOS save flows**: which of the system save and generate-password
  requests in plan decision 8 exist on macOS, and from which version?
