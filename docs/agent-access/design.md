# Agent access — design

Status: proposal, 2026-12-20; owner decisions recorded 2026-12-21 (see
*Open questions*). **No code yet.**

This merges two earlier proposals: the local credential-fill design
(2026-11-21) and the agent-access approval protocol (2026-12-19). It is the
shared core. Each delivery mode has its own companion doc:

- [Mode A — trusted fill](mode-a-trusted-fill.md): local, through AuthPass's
  own browser extension. Preferred.
- [Mode B — remote TOTP release](mode-b-remote-totp.md):
  for agents that do not run beside AuthPass. A fallback.
- [Autofill, saving and creating logins](autofill-and-save.md): the same
  pieces used for human autofill and saving in Chrome and on macOS, an agent
  tool that creates a login without AuthPass returning its password, and
  passkeys in Chrome.

## The rule

**Fill, don't return.** Wherever a trusted filler exists, AuthPass fills the
page itself. Only where none exists may AuthPass release a value, and then:

- only a **current TOTP code**, never a password or a TOTP seed;
- to a certified **fill channel**, which fills it;
- **directly to the agent** only through *direct release* (P21): a separate
  feature, with its own switch, permission and tool, for an entry where you
  have allowed it, and only after you approve the request. It is never a
  fallback for a fill;
- otherwise, release is **unavailable**.

A code given to the agent lands in the transcript, where it can be logged,
summarised, replayed while the site still accepts it, or exfiltrated by
prompt injection. Encryption in transit does not help. That is why direct
release is per agent, entry and origin, off by default, approved every time,
and never for a password: a code expires after its time step (30 seconds for
most entries, at most 60 for those direct release allows, plus whatever
tolerance the site adds), a password does not (P21).

What this guarantees: **no secret value in anything AuthPass, the bridge or
the extension sends towards the agent**, except a TOTP code under direct
release; and no **fill** into a site
other than the one you approved, for verified-origin fills and, through the
fill channel's own origin comparison, for claimed-origin fills too (P20),
given the preconditions in the threat model. Direct release fills nothing,
and with a claimed origin it can hand a code to an agent that is on a
phishing page (P21).

With P19, Mode A is **owner-approved credential filling for trusted agents**,
not a way to keep secrets from the agent: AuthPass never hands a password to
the agent, but an agent you trust can read one it had AuthPass fill.

What it does not guarantee, as long as the agent can see or drive the page
after the fill:

- an agent that can run script in the page can read the value;
- an agent that only clicks and takes screenshots can press the site's own
  "show password" button;
- a TOTP code sits in a plain text field, and stays visible if the submit
  fails.

Fills of TOTP codes therefore submit before the tool returns, but that only
narrows the exposure. Against a prompt-injected agent, the owner's first
requirement holds only if something outside the model stops the agent
observing the page from before the fill until a clean page is handed back.
Only the agent's own browser runtime can do that. That is the **exclusive
handoff** in [mode-a-trusted-fill.md](mode-a-trusted-fill.md). No platform
offers one yet, and agent fills ship without it, as an opt-in with this
residual stated (P19).

Two assumptions hold whatever the mode:

- **The destination is trusted.** A site that has your password can show it
  again, and a signed-in site can show a fresh TOTP enrolment QR code. Account
  and security settings pages are out of scope for agent access.
- **An approved login is disclosed.** A successful login shows the agent that
  the account exists. For every account you did not approve, the tool
  results reveal nothing, including for unsuccessful requests. What an agent
  can observe outside them is a residual: in Mode A, the prompt coming to
  the front shows a match to an agent that sees the screen (*Shared threat
  model*, enumeration).

Two terms used throughout:

- **Fill channel**: a component outside the model that receives a value and
  writes it into the page, never passes the value to the model itself, and
  **that AuthPass can tell apart from the agent**. That last part is where a
  key the agent made itself would get in.
  - Mode A: AuthPass's own Chrome extension, paired from AuthPass's UI.
  - Mode B: a browser-runtime component of an agent platform, carrying a
    certificate from an issuer pinned in AuthPass (P11).
  - Later: an OS credential provider.
- **Verified origin**: an origin signed by a paired fill channel, bound to the
  actual page, frame and document, and to this request. Any other origin is a
  **claimed origin**: the agent's word, and no more.

## The two modes

| | Mode A — trusted fill | Mode B — remote TOTP release |
|---|---|---|
| Agent runs | on the Mac, driving Chrome | anywhere, including a cloud or in-app browser |
| Fill channel | AuthPass's Chrome extension | the agent platform's browser runtime, paired with AuthPass |
| Transport | Unix socket + Chrome native messaging | relay (AuthPass Cloud), end-to-end encrypted |
| You approve on | the Mac, with Touch ID or the Watch; your paired phone without either (P22) | your phone (or the Mac), with biometrics |
| Fields | username, password, TOTP | TOTP only |
| Origin | always verified | verified if the fill channel can attest it, otherwise claimed |
| Standing grants | none in the first release; later TOTP only, verified origin, after spike S2 | none in the first release; later TOTP only, verified origin from a certified channel |
| Direct release (P21) | no: the extension always fills | a separate feature and tool (`request_totp_code`): TOTP only, for entries that allow it, approved every time |

In both modes the fill tools return only a status; only direct release's own
tool returns a code. Mode B with a claimed origin is the weakest fill-channel
case the design allows: every request needs your approval, the prompt says
the site is unverified, the channel compares the approved origin with the
page before filling, and a standing grant is never possible.

**On a platform without a certified fill channel, Mode B fills nothing.** A
claimed-origin request also needs a certified channel to receive the code.
Such a platform can use only direct release, for the entries where you allow
it (P21), until it builds a channel (S3, P11).

### Which agents could use it

Once built, as of 2026-12:

"Can use" means the transport works. No agent platform documents an exclusive
handoff that a third-party password manager can request, so the residual in
*The rule* applies to all of them (P19).

- **Claude: yes, through Mode A**, when Claude in Chrome drives your own Chrome
  on the Mac where AuthPass and its extension run. The agent session has to be
  able to call the local MCP bridge: Claude Code with Claude in Chrome
  attached can. Whether the chat panel inside Chrome can is unverified.
  - The Claude desktop app's built-in browser cannot take an extension, so it
    is out.
  - Claude in Chrome can always script the page, so the page-script residual
    applies in full (P12).
- **ChatGPT and Codex: yes, through Mode A**, by their own review, when the
  local desktop host drives your Chrome through its extension and calls a
  local stdio MCP server. The same residuals apply. Their built-in and cloud
  browsers are not your Chrome, and have no Mode B fill channel.
- **Muse: not for fills.** Muse drives its own cloud or in-app browser, not a
  Chrome beside AuthPass, so Mode A cannot reach it. By Muse's own review it
  has no certified fill channel yet, so Mode B cannot fill there (S3). Its
  built-in saved-login filling uses its own credential store, not AuthPass.
  Muse could use **direct release** (P21): it pairs as a Mode B agent, and
  receives a TOTP code you approve on your phone, for entries that allow it.
  The same holds for any remote agent.

## Non-goals

- Exporting the vault or decrypted entries to an agent.
- Giving an agent a TOTP seed, a password, a passkey private key or a KDBX key.
- **Returning a password, a TOTP seed or any other secret to the model**,
  encrypted or not. The one exception is a single TOTP code under direct
  release (P21).
- Letting an agent list or search entries, or telling it which entry was used.
- **Silent release on an unverified site.**
- Creating, changing or extending a grant through MCP or any agent-facing API.
- Letting an agent change an existing entry. It may only create new ones,
  each approved ([autofill-and-save.md](autofill-and-save.md)).
- Handing a passkey, or a signature from one, to the agent through this API.
  Passkeys stay in OS credential-provider flows and the browser extension's
  WebAuthn path (see Mode A). The one link, decided for when passkeys ship
  ([autofill-and-save.md](autofill-and-save.md), *Passkeys in Chrome*), is that
  the fill tool can ask for a `passkey`, which marks the tab as the agent's;
  the prompt appears when the site's WebAuthn call arrives, and the agent
  receives no credential.
- A protocol specific to one agent product.

## Shared policy core

### Agent identities

An agent is a paired client with:

- an Ed25519 key;
- an **owner-assigned name**;
- created and last-used times;
- a revoked flag.

Pairing is always started from AuthPass's UI and confirmed with biometrics.
Nothing that connects can start it.

- **Mode B** pairs by scanning a QR code from AuthPass's pairing screen. A
  deep link is honoured only while that screen is open, so no page or app can
  start pairing by firing a link.
- **Mode A**: you choose "Pair an agent" in AuthPass, and the next MCP bridge
  connection within two minutes is offered for pairing. Arrival order is not
  authentication, so the dialog also shows what AuthPass learns from the
  socket itself: the connecting process's code signature and its parent
  process (for example, Claude Code). A second connection inside the window
  cancels the pairing instead of queueing. The pairing screen shows the
  exact configuration for known clients (the MCP server entry, and the
  sandbox rule the S2 precondition needs), so you start the connection
  you mean to pair.
  - **One identity per pairing, many sessions.** The agent key is kept by
    `authpass-bridge` in its own file, not by the agent's session, so a
    client that starts one bridge per session, or reconnects, is still the
    same paired agent and needs no new pairing. Sessions of one agent
    share its single pending slot; a second session's request meanwhile
    gets `busy`. Separate pending slots would need separate agents, paired
    separately.

The name the client proposes is shown only in the pairing dialog, labelled as
the client's claim. You confirm or replace it (up to 40 characters, plain
text), and every later prompt shows your name, not the client's.

Pairing grants nothing. Policies grant, and revoking an agent stops all of them
at once.

A local agent's key sits on the same machine as the agent. In Mode A the
identity is therefore a handle for scoping, audit and revocation, not proof of
who is asking, unless the agent sandbox keeps other processes away from the
key (see the threat model).

**Fill channels are paired separately**, with their own keys and
owner-assigned names, and never from the same QR code as an agent. Their
signatures are what make an origin verified, and their keys are what a
released value is encrypted to. A policy names the fill channels it may use.

An agent asked to "pair with AuthPass" could generate a channel key in its own
shell. Its "channel" would then sign any origin it liked and decrypt every
code itself. So a fill channel is accepted only if AuthPass can tell it is not
the agent:

- **Mode A**: it is AuthPass's own extension, paired through the browser.
- **Mode B**: it presents a certificate from an issuer pinned in AuthPass: the
  agent platform vouching for its runtime component (P11).

Pairing also records whether the channel attests origins. After that, AuthPass
rejects an unattested request from a channel that does attest, so an agent
cannot downgrade it into the claimed-origin path.

### What an agent may ask for

- **Databases**: a per-database "agent access" opt-in, **off by default** and
  separate from the human AutoFill switch, which defaults on.
- **Entries**:
  - *Per-request approval, Mode A*: any entry in an opted-in database whose
    url matches the origin. The prompt is the gate, and no policy record is
    needed.
  - *Per-request approval, Mode B*: only entries you have put on the Mode B
    list (P2), because you approve on a phone, away from the page. The list
    is a policy record per entry. An entry that matches but is not listed
    gets the same `not_filled`, on the same schedule, as no match at all.
  - *Standing grants* and *direct release*: an explicit per-entry policy,
    described below. A direct-release setting is enough on its own: the
    entry does not also need to be on the Mode B list, and removing it from
    that list does not affect direct release. The revocation screen shows
    both kinds of permission for an entry side by side.
  - **Several matching entries** (common on sites where you have more than one
    account): the prompt shows a picker, in both modes and on the phone. The
    agent has no way to name an account; v1 has no account hint, because a
    hint would be agent-chosen text steering a trusted choice.
  - **At most one standing grant per agent, origin and fill channel.** AuthPass
    refuses to save a second one, so a standing release never has to choose.
- **Matching**: **exact host by default**. Registrable domain (eTLD+1) is an
  explicit per-entry opt-in for every-request approvals (in Mode A a setting
  on the entry, in Mode B on its policy record), never on a standing grant.
  People's own fills match more broadly (autofill-and-save.md, P23). This
  is a **separate exact-origin matcher** in `autofill_shared/`, beside
  `CredentialMatcher`, sharing only its url parsing and public-suffix data,
  because `CredentialMatcher.match()` is deliberately lenient:
  - an entry's origins are its URL field and its additional `KP2A_URL*`
    fields (`autofillUrls`); each is matched by the same exact rules, so a
    url another KeePass client added is fillable like the main one;
  - https only, and no `localhost` or IP literals;
  - the port must match, and an entry without a port matches only 443;
  - hosts are compared raw, because `CredentialMatcher` strips `www.`;
  - the origin matched is always the **frame's** origin, never only the top
    level's.

A policy record:

```json
{
  "agentId": "local-uuid",
  "databaseId": "local-enrolment-uuid",
  "entryUuid": "kdbx-entry-uuid",
  "fields": ["totp"],
  "origins": ["https://accounts.google.com"],
  "match": "exact-host",
  "fillChannels": ["channel-uuid"],
  "approval": "every-request",
  "expiresAt": null,
  "notifyOnUse": true,
  "maxPerHour": 10,
  "responderDevice": "device-uuid",
  "directRelease": false
}
```

A standing grant is this record with `approval: "standing"`, and with exactly
one origin, `match: "exact-host"` and `fields: ["totp"]`. AuthPass refuses to
save anything wider.

**Direct release** (P21) is `directRelease: true`. AuthPass saves it only
with:

- one named agent: enabling it for one agent never enables it for another,
  or for an agent paired later;
- one entry, and exactly one origin with `match: "exact-host"`, picked from
  the entry's urls. The claimed origin must equal it in scheme, host and
  port, with no registrable-domain matching and no `www.` stripping. A url
  added to the entry later does not widen the setting, and the settings
  screen lists the entry's other urls as not covered;
- `fields: ["totp"]` and `approval: "every-request"`, so a code never goes to
  an agent without a prompt.

It is created in AuthPass's UI, off by default. It enables only
`request_totp_code`: it never redirects a fill request into a direct
release, nor a direct request into a fill. The two tools are independent;
which one an agent calls is its platform's choice, and which ones it may
use is yours.

An entry uuid alone does not name an entry: two copies of a KDBX can share
uuids and drift apart, and AuthPass repairs duplicate uuids inside a vault.
So a grant binds to `databaseId`, an id AuthPass assigns locally when you opt
a database in, plus the entry uuid. It stops working, and needs to be made
again, when the uuid is ambiguous across open databases, after a uuid repair,
when the database file is replaced, or when the entry's TOTP settings change.

Policies, agent and channel identities, and revocation state live in app data
on the device that enforces them, never in the KDBX file (P6), and are
**excluded from device backups**. A restored device starts with no agents and
no grants.

### Approval prompt

Shows only what the agent cannot choose:

- on the phone, first of all: **"Did you just ask *agent* to do this?"**,
  the one cue that works when you cannot see the page;
- the origin, with its status: "verified by *channel*", or **"AuthPass could
  not check the site. *agent* says it is on *origin*."**; scheme shown, IDN
  hosts in punycode;
- the entry's title, username and database;
- the fields, and the owner-assigned names of the agent and the fill channel;
- under direct release, instead of a fill channel, the question itself:
  **"Give *agent* a one-time code for *origin*?"**, with the body
  "*agent* will see the code itself and could pass it on. AuthPass cannot
  check which page it is on. Approve only if you just asked it to sign in
  there." The details sit behind a disclosure: the code works for about *30
  seconds* (the entry's period), it can confirm any action on the account,
  not only a login, and the actual time step is reported afterwards, in the
  result and the activity log;
- under a Mode A fill of username and password, the warning of P19:
  "*agent* can read this password once it is filled."

No free text from the agent. A "purpose" is attacker copy inside a trusted
dialog, even when it is labelled as untrusted.

- **The prompt does not steal the keyboard.** It is a floating panel that
  appears without taking focus, ignores keys for its first second, and has
  no key bound to Approve or Deny, so Enter, Space or Esc typed into
  another app decide nothing. Focus goes back to where it was afterwards.
- **The request is in the system prompt too**: the Touch ID or Watch
  reason string names the agent, the site and the account ("Claude: sign in
  to github.com as herbert"), because someone approving on the wrist never
  looks at the window. P18 already requires this for its count; it applies
  to every approval.
- A **Show page** button brings the agent's tab to the front.
- **Deny** is the safe choice and the one a timeout makes.
- **Approve** requires a fresh check of physical presence, with no password
  fallback: Touch ID, or a double-press on your paired, worn and unlocked
  Apple Watch. The Watch is not a biometric; it is a separate macOS policy
  (`deviceOwnerAuthenticationWithBiometricsOrCompanion`), chosen deliberately
  because it, too, excludes the Mac's password. An agent with screen control
  can click a button, but it cannot press a finger on the sensor or a button
  on your wrist. On lockout, after an injury, or on a Mac without either, the
  request goes to your paired phone instead; without one, agent access is
  `unavailable` (P22).
- **Deny and block for 15 minutes** ends a prompt storm. It blocks the
  agent as a whole, for every entry, origin and tool, direct release
  included, since a storm can rotate through sites. It is in a
  secondary menu, not next to Deny. A blocked agent shows as blocked in the
  agent list, with **Unblock** (Mac presence), so a mistaken block is not 15
  minutes of unexplained refusals.
- One pending request per agent; others get `busy`.
- **A missed prompt is not lost.** When a prompt times out unanswered, a
  notification and an activity entry say so ("Claude asked to sign in to
  github.com at 14:02; not answered"). The agent still only gets
  `not_filled`.
- **When no presence check is possible right now** (a MacBook with its lid
  closed, no Watch, no paired phone), the agent gets `unavailable` and you
  get a notification saying why ("Touch ID is not available: open the lid
  or use your Apple Watch"). The switch that turns agent access on explains
  this requirement before you turn it on.
- **An approval is used once (a whole-login approval, below, once per
  field), and checked again right before each release**:
  - against the same request, database, entry, fields, target and fill
    channel; for the later pages of a whole-login approval, against the same
    agent, database, entry, tab and origin;
  - against its deadline, and against revocations made meanwhile.

  Locking the app, a sync or merge that touches the entry, or a revocation
  cancels every pending request.

**Who approves what.** This table is the one policy; other sections refer to
it. "Mac presence" means Touch ID, or a double-press on the paired Watch.
The Mac's login password approves nothing in this table. The one exception
is outside it: a person's own fills in Chrome, on a Mac with neither Touch ID
nor a Watch (P24 in autofill-and-save.md).

| Operation | On the Mac | Without Mac presence | Without either |
|---|---|---|---|
| Mode A fill and its TOTP prompt | Mac presence | the approver phone, for its enrolled databases (P22) | `unavailable` |
| Mode B request, direct release | the phone; the Mac when you are at it | the phone | `unavailable` |
| Settings, grants, direct-release settings, saves, agent-created logins | Mac presence | the phone, for its enrolled databases | not possible |
| Workflow approval (P18, phase 4) | Mac presence | the phone, for its enrolled databases | not possible |
| Pairing the approver phone | Mac presence plus phone biometrics | each database's master password plus phone biometrics | — |
| Pairing the extension | Mac presence | the phone, for its enrolled databases; for human autofill only, each database's master password | human autofill only, with each database's master password |
| Using or creating a passkey | **Touch ID only** (the Watch pending S16) | the browser handles it, not AuthPass; in the agent profile, refused | the same |

The passkey row is the deliberate exception: a passkey's "user verified"
flag is set only after Touch ID at this Mac.

**The final release sequence** is the same for every kind of release (a
Mode A fill, a channel response, a direct release, a workflow code), and
nothing is sent outside it:

1. Every wait finishes first: your approval, the wait for a fresh TOTP time
   step, and, in required cloud-audit mode, the server's acknowledgement.
2. Then, at the moment of sending, everything is checked again against
   current state: the feature switches, the permission or grant, the
   enrollment and pairing, the channel's certificate, the entry and its
   revision, any limit or remaining count, the target, cancellation, the
   deadline, and the time step to be released.
3. The authorization line is stored (and, in required mode, acknowledged)
   for exactly that release, and any count is reserved, before the value
   leaves.
4. If anything changed during a wait, the release is cancelled, or the
   checks run again with a new authorization line; the earlier line is
   recorded as superseded. A release never differs from what its logged
   and acknowledged line describes.

The moment of sending is the commit point: revocation stops everything
before it and nothing after it.

**One approval for username and password (Mode A, P3).** Many sites ask for
the username and the password on separate pages. The Mode A prompt has one
approve button, **Approve login**, whose text names what it covers: "username
and password for this login on *origin*". **A TOTP code always gets its own
prompt** (revised 2026-12-21 after review): no browser check can tell a TOTP
challenge that completes a login from one that confirms a recovery change
after a re-authentication form, because the difference is the site's, on its
server. The agent still calls the tool on each page; the later username or
password call is answered without a prompt, within these limits:

- the same agent, entry and tab, and the same exact origin as the page you
  approved on;
- **the chain is bound to the form AuthPass filled, not to any form.** Chrome
  reports that a navigation came from *a* form submit, but not which form, so
  a form the agent builds with script would also count. Instead:
  - the content script keeps its references to the form it filled, watches
    that form's own `submit`, and checks that its action is still the one
    recorded at fill time. Those references die with the page; what
    carries the approval across the navigation is held by the extension's
    service worker and the app: the tab, the recorded action, the submit
    event's time and the documentId it left from;
  - the next document committed in that tab must be the result of that
    submission, at the approved origin. **Any change to another origin ends
    the approval**, including a redirect through a sign-in service, and so
    does any redirect whose intermediate origins cannot all be established
    (the final commit and a `server_redirect` qualifier do not name them);
  - anything else ends the approval too: a link, an address typed or set by
    script, back or forward, a reload, a new tab, or a `pushState` or
    fragment change (Chrome reports those separately);
- in a single-page app, the next field must appear in the same document right
  after that form's submit, with no route change in between; where AuthPass
  cannot tell that apart from an agent's click, the next page gets its own
  prompt (spike S12);
- each field is filled at most once;
- every page passes every check of a normal fill: browser-reported origin,
  effective `POST` to its own origin, and the elements bound before the fill;
- a page with a `new-password` field is a password change or reset, and ends
  the approval;
- it ends once the password is filled, two minutes after you approved, or on
  any of the cancellations above;
- each page's fill gets its own audit-log line, linked to the one approval.

What the extension controls is where it writes and where the form it filled
is submitted. What the site's server does with the submission afterwards,
for example forwarding it to another origin with a `307` or `308` redirect,
is the site's own behaviour, as it would be for a person.

It is not a standing grant: it comes from a fingerprint for one login and is
gone within two minutes. Mode B releases only TOTP codes, so it has no
whole-login approval.

### Standing authorization

Adopted from the agent-access proposal, with one hard constraint added:
**verified origin only.**

- Exactly one agent, one entry, the TOTP field, one exact-host verified frame
  origin, and the named fill channels. The channels must attest, and must
  submit a TOTP code before telling the agent it filled.
- Whether an agent that can script pages or take screenshots may have a
  standing grant at all is P12. For such an agent, every silent release can
  put a fresh code in front of the model.
- **Not for passwords, ever**: never a silent password release, and never
  silent password plus TOTP.
- **A verified origin says where, not why.** A site may ask for a TOTP code to
  confirm a payment or a security change, on the same origin and with the same
  field markup as a login. A standing grant would answer those too. The first
  release therefore ships without standing grants (see *Phases*).
- Created, changed and deleted only in AuthPass's UI, behind vault unlock and
  biometrics; never through MCP.
- Notifies on every use by default, is rate-limited with a cool-down after
  bursts, and is audit-logged.
- Listed visibly, and surfaced in a periodic "these agents can get codes
  without asking you" review.
- A changed TOTP seed or a new agent or channel key needs a new grant.

How unattended it can be:

1. **Unlocked only** (default): no prompt, but AuthPass must be unlocked.
2. **Device-key** (Mode B only, after spike S4): the entry's seed is copied
   into one device's secure storage, so the phone can answer while locked.
   - Per device, with one designated responder.
   - Excluded from backups and from KDBX sync.
   - Deleted on revocation, entry deletion or a seed change.
   - Wake-up is never guaranteed: failure is `unavailable`, never a weaker
     check.

The third level in the agent-access proposal, exporting the seed to the agent,
is dropped. It is a non-goal.

In Mode A a standing grant also removes the Touch ID prompt, which is the last
line of defence against a forged origin from an unsandboxed shell. Mode A
standing grants therefore wait for spike S2, and AuthPass offers them only
after you have read and accepted the sandbox precondition in their own
dialog. That acceptance is not a check (P10): AuthPass cannot verify a
sandbox; it makes sure the residual was read where it matters most.

### What the agent is told

```text
status:       filled | released | not_filled | unavailable | busy
              (| ready, for a passkey request, once passkeys ship)
filled:       field kinds written, e.g. ["totp"]
valid_until:  for a filled TOTP code: the end of its local time step
code, step_start, step_seconds:
              only from request_totp_code, with status released
              (direct release, P21)
```

The result names no entry, title or username. `released` comes only from the
direct-release tool: the code was handed to the agent to enter itself;
AuthPass filled nothing. The step reported is AuthPass's own; the site may
accept the code a little longer. If passkeys for
agents are adopted (autofill-and-save.md), a `passkey` request answers
`ready`: the tab is marked, nothing is approved yet, and the prompt comes
when the site asks for the passkey.

**`filled` means written and, for a TOTP code, submission attempted.** A page
can cancel its own submit and leave the code visible; Mode A reports whether
the page navigated as a separate field. Neither AuthPass nor the fill
channel knows whether the site accepted it. The agent has to read the
page to find out (a wrong or expired code, a page that did not move on, a
second challenge).

To keep an agent from retrying a site into lockout:

- the same TOTP time step is never released twice for one entry by one
  device (see below for two devices);
- at most three TOTP releases per entry in ten minutes, then a cool-down,
  except inside a workflow approval (P18), whose count replaces this limit.

All limits apply, and the strictest refuses: first the one-per-step rule,
then the per-entry limit (or, inside a workflow approval, its remaining
count), then the policy's own `maxPerHour`. A workflow approval replaces
only the per-entry limit, never the other two.

These limits, and a workflow approval's count, are **per enforcing device**:
policies are not synced (P6), so two devices that each hold a grant for the
same synced entry enforce separately, and between them the same step could
be released twice. On one device, one durable reservation covers every
tool, prompt, grant and workflow. Before phase 4, the Mode B workflow's
session field is specified end to end (who issues it, its scope, how it
ends and is cancelled, and that both sides check it), and creating either a
workflow or a standing grant checks for the other in both directions.

Past either limit, the answer is `not_filled`, like any other refusal.

- **`not_filled`** covers denied, timed out, no matching entry and not
  authorized alike. A no-match request is held back by a randomised delay, and
  **holds the agent's pending slot** for that delay, so `busy` on a second
  request does not reveal that the first one matched. This hides a match from
  the tool result, and from a Mode B agent, which cannot see your phone. A
  Mode A agent sees the page and often the screen, and can tell; there the
  defence is rate limits and the audit log. Nothing on the page depends on a
  match before you approve, and the timing of denials, timeouts and no-match
  answers is tested to look the same.
- **`unavailable`** is reserved for absence that does not depend on the
  entry or origin: locked, feature off, device unreachable, or no way to
  approve (no Touch ID, Watch or paired phone, P22).
- **Mode A only**: `origin_mismatch` (no tab at that origin) and
  `no_fields_found` concern the agent's own browser, not the vault.

Who produces each result, per tool:

| Result | `request_credential_fill` (A) | `request_totp_fill` (B) | `request_totp_code` (B, direct) |
|---|---|---|---|
| `filled` | app, after the extension wrote | the fill channel, after it wrote | — |
| `released` | — | — | the agent's client, after its final checks |
| `not_filled` | app: denied, timed out, no match, not authorized, limit reached, a mixed `totp` request | device, inside the encrypted response; or the channel when a check fails | device, inside the encrypted response; or the client when a check fails |
| `busy` | app | device, inside the encrypted response | device, inside the encrypted response |
| `unavailable` (with a `reason`) | app or bridge: locked, feature off, not paired, no approver available, wrong profile, required audit log unreachable | channel or relay client: no paired device or channel, device unreachable; device: still locked when the request expires | client: no paired device, device unreachable; device: still locked when the request expires, the direct-release switch off, no setting for this agent at all |
| `origin_mismatch`, `no_fields_found`, `unsupported_form` | extension, from the page alone | — | — |

"Device: locked" never means answering at once: the phone is normally
locked when the push arrives, and the three minutes exist to unlock it.
Only a device still locked at the deadline answers `unavailable`. In Mode
B, a wrong origin for a direct-release setting is `not_filled`.

This table is the contract both modes code against, and the one registry
of `unavailable` reasons (`locked`, `disabled`, `not_paired`,
`no_approver`, `wrong_profile`, `log_unreachable`, `unreachable`); a new
reason is added here first. Where a component outside AuthPass produces a
result (a Mode B channel or client), AuthPass cannot enforce it: a
client that does not follow the contract can misreport, and the activity
log's "released for the agent, receipt unknown" is the record that does
not depend on it.

Wrong origin, no entry and denial stay indistinguishable, in result,
timing and pending-slot behaviour; this is tested with two clients for one
agent.

**Creating a login** (Mode A) answers `created` or `not_created` in the same
way; see [autofill-and-save.md](autofill-and-save.md).

### Audit log

Each request records:

- time, agent, fill channel;
- the origin, and whether it was verified or claimed;
- the entry and the fields;
- **what authorized it**: a prompt on the Mac, a prompt on the phone, a
  whole-login approval, a workflow approval with its remaining count, or a
  standing grant, with the id of the approval it belongs to;
- **how the value went**: filled by the extension, sent to a fill channel, or
  **handed to the agent** (direct release), with the TOTP time step it was
  valid for;
- outcome.

Authorization and delivery are **two linked lines**, keyed by the request
id: one written when the release is authorized, one recording the
**strongest delivery evidence observed**: written by the extension, filled
by the channel (its report), fetched from the relay, or nothing. Sending a
response is not evidence that the agent saw it, so a direct release reads
"released for the agent, receipt unknown" unless the relay reports the
fetch, and even that does not prove the code reached a transcript. If the
app stops between the lines, the outcome shows as unknown rather than
guessed. A refusal is one authorization line with its outcome. A release
is never repeated to complete a log.

Never a value. A code released to an agent is the one case where the
agent's transcript, outside your control, may hold what AuthPass released,
so those entries are marked in the log, and the notification on your phone
or Mac says "code released to *agent*". If something goes wrong at the
site, the time step lets you match the log against the site's own sign-in
history.

The log is persisted in app data, because standing grants are reviewed
against it (P5).

**In the app it is called "Activity"**, and it is the place that answers
"why did that not work?", so notifications about agent requests open it.
Each refusal is shown with a plain reason and, where there is one, a single
action: "No login for accounts.example.com; you have one for example.com:
add this address" (Mac presence), or "Your setting allows
https://example.com; the agent asked for https://login.example.com:
change". Without that, exact-host and exact-origin refusals cannot be
explained to a non-expert. The agent is never shown these reasons.

**Notifications only advise; Activity is the record.** Missed prompts,
workflow counters and save offers are announced by notifications, which
the system may delay, group or suppress. Nothing depends on one being
seen: every event they announce is also in Activity, and nothing is
approved or lost because a notification was missed.

The log is itself sensitive: it is a list of the sites and accounts you use.

- It stores the entry's uuid, not its title. Titles are resolved when you view
  the log with the database open.
- It is encrypted at rest, with a key in the platform keychain.
- It is excluded from backups, like the rest of the agent-access state.
- Retention: 90 days by default. A standing grant or workflow approval
  keeps its own creation, last-use and use-count record for as long as it
  exists, so a grant unused for longer than the retention still shows when
  it was last used in the periodic review.
- Each device's log is a hash chain: every line includes the hash of the one
  before, so a line deleted or edited afterwards shows up. The newest hash
  and the line count are also kept in the keychain (and, with the cloud copy,
  in every uploaded line), so cutting off the newest lines or deleting the
  whole file shows up too.
- **Written before the release.** The authorization line is stored durably
  on the device before any value is filled or handed over.

**What the log can and cannot prove.** Each mechanism protects against
something specific, and the log should not be read as more:

| Event | What shows it |
|---|---|
| Accidental corruption of the file | The hash chain |
| The file edited or cut short by something on the device | The chain against the checkpoint in the keychain; with the cloud copy, against the server |
| A stolen AuthPass Cloud login token | Lines it appends fail to decrypt; it cannot delete lines (*Copy on AuthPass Cloud*) |
| A compromised device | Only lines already on the server. A compromised device can write anything from then on, and its local log proves nothing after that point |
| A compromised server, or its administrator | Lines cannot be read, but can be withheld or deleted. The server is trusted for availability and retention, not for integrity beyond what the per-device chain shows |

After the 90-day cleanup, a reader starts at the oldest kept line: the
chain proves the history from there on, and the server's per-device highest
sequence number shows how much came before.

**Copy on AuthPass Cloud** (phase 3, with the relay; P5). An agent that has
escaped its sandbox could delete or edit the log on your Mac. A copy on the
server cannot be erased that way:

- Optional, for users signed in to AuthPass Cloud. Every line belongs to that
  **user account** and to the installation that wrote it. The login token
  authenticates the account; a stable installation id the app creates keys
  the stream, so signing in again does not fork it. An installation id
  proves no authorship by itself; the encryption below does that. There are
  no anonymous uploads.
- Append-only: the API can add lines and list them, never edit or delete
  them. The server rejects a sequence number per device that repeats or
  skips, so a missing line shows, and keeps each device's highest sequence
  number even after the 90-day cleanup. A stolen login token cannot remove
  lines. Two things can, both confirmed through a link emailed to the
  account:
  - deleting the account;
  - **deleting your cloud log** from AuthPass's settings, after fresh
    biometrics. The server keeps a marker that you deleted it and when, so
    the deletion itself shows. The emailed link is what stops a stolen token
    from doing this, since the server cannot check biometrics.
- **Two modes**, chosen in settings:
  - *best effort* (default): the line is stored locally before the release
    (above) and sent to the server as soon as possible; offline, it is
    queued and later marked as late. A device lost before it reconnects
    leaves no server copy of those lines;
  - *required*: the release waits until the server has acknowledged the
    authorization line. Offline, nothing is released.
- **End-to-end encrypted with one log key per AuthPass Cloud account.**
  AuthPass creates it once. **It does not spread on its own**: it is kept,
  with its key id, in the custom data of the databases **you explicitly
  choose**. There is no default, not even the first opted-in database,
  which may be a shared one. Before you save or change the key, the dialog
  shows that it unlocks the whole account's log and lists the databases
  that currently hold it. So:
  - there is one log per account, not one per database, and lines that
    belong to no database (pairing, refusals, no-match answers) use the same
    key;
  - any database that carries the key unlocks the log;
  - reading it takes both locks: being signed in to the account, and having a
    database with the key open. The server never can;
  - the dialog asks "**Which database may unlock your activity log?**" and
    says that anyone with that database file could read your log if they
    also got into your cloud account, recommending a database only you
    use. With exactly one opted-in database it is shown as the single
    option, confirmed once; skipping leaves the cloud copy off and says
    so;
  - in required mode, while the log server is unreachable, the app shows
    "Agent requests paused: activity log server unreachable", and agents
    get `unavailable` with reason `log_unreachable`;
  - **changing the key** protects new lines from anyone who had a copy of a
    database with the old one, such as a former co-owner. Old lines stay
    readable with the old key, since the log is append-only. The cloud login
    controls who can download lines; it cannot protect lines a former key
    holder already copied;
  - **one current write key**: the server stores the account's current key
    version, and an upload must name it. A device holding only an older key
    (for example after reconnecting with an old copy of a database) is
    rejected as a stale writer, keeps its lines queued locally, and asks you
    to open a database with the current key; in required mode it releases
    nothing meanwhile. Older keys stay for reading only. A new key goes only
    into databases you pick in the rotation dialog, never automatically
    back into the databases that held the old one. Protection starts for a
    disconnected device when it next syncs the key version;
  - lines carry the agent's name inside the encryption, so other devices show
    the name in the log view; the policy store itself stays per device (P6).
- **Lifecycle cases**, specified before the cloud copy ships:
  - a second device signed in to the account, but without a database that
    carries the key, writes nothing to the cloud and says so until you open
    one;
  - if the last database carrying the key is lost, you make a new key;
    older lines then stay unreadable;
  - an older copy of a database restoring an older key list never removes
    keys AuthPass knows of;
  - a locked device that refuses a request records the refusal locally and
    uploads it after unlock;
  - a read-only database cannot take the key; AuthPass asks for another;
  - deleting the cloud log starts a new **generation**, separate from the
    key version: lines queued offline from before the deletion are
    discarded on reconnect, not resurrected.
- Encryption is authenticated, with the device and sequence number bound in,
  so a line appended with a stolen token, or an old line replayed under a new
  sequence number, fails to decrypt and shows as tampered. Each line names
  its key id, and old keys are kept, so changing the key does not make
  earlier lines unreadable.
- **Retries are idempotent**: appending identical data at the same account,
  generation, installation and sequence number succeeds again, so a lost
  acknowledgement is not an alarm. Only **different** data at a sequence
  number the device already used is a conflict: the app compares the
  server's line with its own before alerting, then lists the lines it did
  not write, flags them as tampered, notifies you, and appends after them.
  After the cleanup has removed the original line, or after a reinstall
  (a new installation id), there is nothing to compare, and the app
  records that rather than alarming.
- The server still sees when and how often you use agent access.
- The same 90-day retention, enforced by the server's hourly cleanup job.
- Backend fit, checked against authpass-cloud: the existing login tokens,
  hourly cleanup job and account-deletion code are the base. On top: a line
  table (user, device, generation, sequence number, time, ciphertext); a
  per-device stream table that keeps the highest sequence number past the
  cleanup and deletion markers past a log deletion; atomic append (one
  sequence number, one line); append and list endpoints; a log-deletion
  confirmation of its own, separate from account deletion; and a line in the
  account-deletion code. A login token identifies a session, not a device,
  so the stream is keyed by a device id the app creates, not by the token;
  signing in again keeps the device's stream. The tables are designed before
  the effort is estimated.

## Shared threat model

Assets: passwords, TOTP seeds and codes, and the list of sites the owner has
accounts at.

| Threat | Mode | Defence | Residual |
|---|---|---|---|
| Prompt-injected agent asks for a fill on the wrong site | A, B verified | Match on the verified origin; a lookalike matches nothing, so there is no prompt | — |
| A hijacked agent uses the codes of a workflow approval to confirm a payment or security change | A, B verified (phase 4) | Started on purpose, at most 5 releases (3 by default), used up atomically, 15 minutes, bound to the tab in Mode A and to an authenticated session in Mode B, no overlapping approvals, Stop in the app's list of active approvals, same gates as standing grants (P18) | Up to the remaining count of releases, each usable for any action on that account. The sheet says so |
| A code handed to the agent leaks from its transcript, or a prompt-injected agent passes it to a phishing page | B direct | Per agent, entry and exact origin, off by default, approved every time, TOTP only, one code per time step, rate limits, marked in the audit log | The code is usable by whoever holds it until it expires (its time step, at most 60 s, plus the site's tolerance), for any action on the account. For a login the attacker also needs the password, unless the agent got it through the same chat; inside an already signed-in session the code alone may confirm an action. You decide per entry whether that is acceptable (P21) |
| The agent's identity key is stolen from a platform that let the model hold it | B direct | None AuthPass can check: agents carry no certificate | Requests under your trusted agent name, at a time you expect one. The platform requirements are its promise (mode-b-remote-totp.md, *Direct release*) |
| Prompt-injected agent asks for a fill on the wrong site, with a claimed origin | B claimed | Approval every time, prompt says "not verified", no standing grants, and a compliant channel compares the approved origin with the frame and fills nothing on a mismatch (P20) | Only a dishonest or compromised channel fills the wrong page; and under direct release, which fills nothing, the agent may pass the code to a phishing page. This is why claimed origins never get standing grants |
| Agent reads the filled value from the page with script tools | A, B | None in AuthPass | **Open.** Anything the page can read, page script can read, and from there into the transcript. The design keeps values out of AuthPass's own messages and out of wrong sites, not out of a page the agent can script |
| Agent screenshots a filled TOTP code | A, B | TOTP fills submit before the tool returns | A screenshot taken during the fill, or a page that does not navigate on submit, still shows the code (P12) |
| Agent makes its own "fill channel" | A, B | Mode A: only AuthPass's extension, paired through the browser. Mode B: a certificate from a pinned issuer; never in the same QR code as an agent | Mode B trusts the issuers on the pin list (P11) |
| Agent downgrades an attesting channel to "unattested" | B | Attestation capability recorded at pairing; unattested requests from an attesting channel are rejected | — |
| Agent presses the site's "show password" button after a fill | A, B | None without an exclusive handoff | **Open** unless the agent's runtime blocks observation until a clean page is handed back (P19) |
| Agent drives the unlocked AuthPass app itself (computer use) to reveal or copy a password | A | Agents with desktop control must not be granted AuthPass; part of the S2 precondition | An agent with full desktop control bypasses the fill API entirely |
| A login-looking TOTP field that confirms a payment or security change | A, B | No standing grants in the first release; every TOTP code gets its own prompt, also within a whole-login approval (P3). On the Mac you can see the page; on the phone you see only the origin, entry and field | Neither AuthPass nor you can always tell a login from a confirmation; a standing grant cannot either |
| Agent clicks Approve via screen control | A, B | Fresh Touch ID, Watch double-press or phone biometrics, no password fallback | — |
| Enumerating accounts | A, B | No list tool, no entry in results, uniform `not_filled`, delayed no-match that holds the pending slot, no match-dependent page decoration, probes logged | Mode A: weak, since the prompt taking focus is visible to an agent that sees the screen, so rate limits and the audit log carry it. Mode B: timing is reduced, not removed |
| Prompt storm or approval fatigue | A, B | One pending request, Deny by default, deny-and-block, opt-in default off, a prompt that cannot be answered by stray keys, the request named in the Touch ID or Watch prompt | Every TOTP login takes a second prompt (P3), so approving without reading stays a risk; the "Did you just ask?" line and the named request are the defence |
| Agent creates or extends a grant | A, B | No such API | — |
| Agent text in a trusted dialog | A, B | No purpose field; names are owner-assigned | — |
| Same-user shell forges origin or steals keys | A | A sandboxed agent shell is a precondition; standing grants wait for S2 | Without the sandbox, only biometrics stand between a forged prompt and the secret |
| Fill-channel or platform compromise | B | TOTP only, per-channel revocation, audit, rate limits | The platform's runtime is trusted to attest and receives the code. That trust is the price of Mode B |
| Relay compromise | B | End-to-end encryption, authenticated pairing, signed messages, request-bound attestation, replay cache, padded responses | Timing and mailbox metadata |
| Backup restore revives a revoked agent or grant | A, B | Identities, policies and seed copies excluded from backups; a restore starts empty | — |
| Device loss | B | Your AuthPass Cloud account can disable the lost device's relay mailbox from any other client, so no request reaches it and no response leaves it. This relies on an honest relay: a compromised relay can delay or drop the disable (mode-b-remote-totp.md, step 6) | Agents and grants are per device and not synced, so no other client can revoke them as such. A level-2 seed copy stays on the lost phone behind its secure storage and passcode. Rotating the site's TOTP seed is the real remedy |

Mode-specific detail is in each mode's doc.

## Phases

0. **Spikes** (below), gated per feature: human autofill needs S1 (macOS
   sandbox and native messaging), S9 (the popup's identity) and S11's
   numbers for people's logins; agent fills add S2 (the agent sandbox) and
   S12 (chaining); Mode B needs S5, and for fills S3; the phone approver
   S13; passkeys S14–S16. The handoff spike (S10) blocks nothing (P19).
   The approval prompt prototype (S17) runs alongside S1, because every
   agent decision ends in that prompt. The decision index below lists what
   each spike gates.
1. **Human autofill in Chrome** (P16, P23, P24; autofill-and-save.md), the
   first thing that ships:
   - the extension, `authpass-bridge` as native-messaging host, the app's
     socket, and pairing with its database scope;
   - the popup, the shortcut, matching for people, the setup flow;
   - clearing copied passwords from the clipboard, which AuthPass does not
     do today (issue #215);
   - **first, on its own**, TOTP generation has moved from
     `ui/screens/entry_details.dart` into the tested Dart package
     `authpass_totp/`. Android AutoFill TOTP (issue #85) and Steam codes
     (#246) remain separate work.
2. **Agent fills (Mode A), then saving**, on the same extension:
   - the shared core: agent identities and pairing, per-database opt-in,
     policy store and stricter matching, approval prompt, the local
     activity log, and backup exclusion, which is new work. Android's
     `backup_descriptor.xml` excludes only shared preferences today and
     covers cloud backup only; from Android 12 device-to-device transfer
     follows `dataExtractionRules`, which AuthPass does not declare
     (issue #468), so both are needed or a phone migration carries an
     agent's identity across. On iOS and macOS, keys go into the keychain
     with a `ThisDeviceOnly` accessibility class (the question of issue
     #469 for cloud credentials), and files are marked excluded from
     backup;
   - the MCP side of the bridge and per-request fills;
   - then saving back from Chrome and agent-created logins
     (autofill-and-save.md). Until phase 3 brings the phone approver, a
     Mac without Touch ID or a Watch has human autofill and saving (with
     the master password, P15) but no agent access.
3. **Mode B**. Entry deliverable, before any relay code: the relay
   exchange specification (mode-b-remote-totp.md, *Relay endpoints*) with
   its interoperability tests, covering correlation, polling
   authentication, cancellation races and duplicate delivery. Then relay
   mailboxes, agent pairing and direct release first (P21);
   then certified fill-channel pairing, attestation and encrypted release to
   channels. Per-request approval with claimed origins is allowed from the
   start. The relay also brings the phone approver (P22) and the activity
   log's copy on AuthPass Cloud (P5); until then, the log is local only.

**Passkeys** are their own track after saving, outside the first release:
after S14–S16 and their own security review (autofill-and-save.md). They do
not depend on standing grants.

**The first release ends here, with no standing grants.** "The first
release" in these docs means everything before phase 4, shipped as several
versions (human autofill first); the term matters because no standing
grant exists in any of them (see *Standing
authorization*: a login-shaped TOTP field can confirm a payment). The phases
below come after it, each only if a way is found to keep standing grants to
login challenges, or you decide to accept that broader authority.

4. **Standing grants, level 1**: in Mode A only once S2 has shown the agent
   sandbox holds, and subject to P12; in Mode B only for attesting, certified
   channels. The workflow approval (P18) comes with it.
5. **Standing grants, level 2** (device-key), only after S4.

No phase introduces silent release on a claimed origin. No phase returns a
password or seed to the model; a TOTP code reaches it only under direct
release, approved each time.

## Success criteria

- An agent gets a username and password filled on a verified origin after one
  approval per page, and after one approval per login once S12 passes (a
  TOTP code always takes its own, P3); its tool result holds no value and
  names no entry. Prompting on every page is shippable on its own:
  chaining is an improvement, not a release gate.
- A request whose origin does not match the entry fills nothing and shows no
  prompt.
- A claimed-origin request always prompts, and the prompt says "not verified".
- In the first release, no standing grant can be created. Once they ship
  (phase 4), a standing grant answers only for its exact agent, entry, TOTP
  field, verified origin and fill channel. Anything else is not served
  silently, and a grant wider than that cannot be saved.
- Denial, no match and not authorized look the same in every tool result,
  including through `busy`. In Mode B that is all the agent sees. In Mode A
  a match raises a prompt on the screen the agent may be watching, so
  there the claim covers tool results only (*Shared threat model*).
- With no paired fill channel, `request_totp_fill` returns `unavailable`,
  and never turns into a direct release. `request_totp_code` returns
  `unavailable` when direct release is switched off or this agent has no
  setting at all, `not_filled` when its setting is for another origin, and
  otherwise prompts, saying the code will enter the agent's transcript.
  The setting for one agent does nothing for any other.
- A password is never released to an agent, under any setting.
- Every TOTP code gets its own prompt, also within a whole-login approval;
  so does any page reached by a link, an address, back or forward, a route
  change, or a change to another origin.
- A fill channel that finds the frame's origin differs from the approved one
  fills nothing.
- Without Touch ID or the Watch on the Mac and without a paired approver
  phone, every agent request is `unavailable`; the Mac's password approves
  nothing.
- A Mode B channel without a certificate from a pinned issuer cannot be
  paired, and an attesting channel's unattested request is rejected.
- A filled TOTP code has been submitted before the tool result arrives.
- No MCP call creates, changes or extends a grant.
- A fresh install, and a newly opened database, have agent access off.
- Revoking an agent, a fill channel or a grant on a device stops every
  release not yet sent from that device; pairings are per device (P6), so
  an agent paired on the Mac and on the phone is revoked on each, and a
  backup restore does not bring it back. A response already sent (Mode B)
  cannot be recalled; the release commitment point is the
  moment AuthPass sends it (mode-b-remote-totp.md, step 6).
- The audit log shows every request and never a value.

## Open questions

P13–P17, P23, P24, S7–S9 and the passkey spikes S14–S16 are in
[autofill-and-save.md](autofill-and-save.md); they are not part of this
decision.

### Decision index

Every decision and spike across the four docs, with what it gates. Phases
are those in *Phases* above.

| | Topic | Status | Where | Gates |
|---|---|---|---|---|
| P1 | Residuals accepted | decided | design.md | agent fills |
| P2 | Entry scope | decided | design.md | phase 2 |
| P3 | One approval per login, TOTP always separate | decided | design.md | S12 for the one-approval part |
| P4 | Approver: Mac presence | decided | design.md | phase 2 |
| P5 | Activity log, local plus optional cloud copy | decided | design.md | cloud copy in phase 3, or later |
| P6 | Policies per device | decided | design.md | phase 2 |
| P7 | Relay on AuthPass Cloud | decided | design.md | phase 3 |
| P8 | Chrome Web Store, unlisted | decided | design.md | phase 1 |
| P9 | Standing grants level 1 first | decided | design.md | phase 4 |
| P10 | Sandbox stated, not checked | decided | design.md | phase 2 |
| P11 | Certified Mode B channels | decided | design.md | Mode B fills |
| P12 | Script- or screenshot-capable agents | deferred | design.md | phase 4 |
| P13 | Unconfirmed entries | decided | autofill-and-save.md | agent create |
| P14 | Separate agent profile | decided | autofill-and-save.md | phase 2 |
| P15 | Mac presence for every save | decided | autofill-and-save.md | saving |
| P16 | Order: human autofill first | decided | autofill-and-save.md | all phases |
| P17 | Staged edits shown as a diff | decided | autofill-and-save.md | the merge fixes of issue #439 |
| P18 | Workflow approval | decided | design.md | phase 4 |
| P19 | No exclusive handoff required | decided | design.md | phase 2 |
| P20 | Claimed origins, compared in the channel | decided | design.md | Mode B fills |
| P21 | Direct release | decided | design.md | phase 3 |
| P22 | Phone as approver | decided | design.md | phase 3 |
| P23 | Rules for a person's fill | decided | autofill-and-save.md | phase 1 |
| P24 | Presence check for human fills | decided | autofill-and-save.md | phase 1 |
| S1 | macOS sandbox, native messaging, socket | in progress | design.md | phase 1 |
| S2 | Agent sandbox configuration | open | design.md | phase 2; standing grants |
| S3 | Remote origin attestation | open, external | design.md | Mode B fills |
| S4 | Locked-device wake-up | open | design.md | phase 5 |
| S5 | HPKE in Dart | open | design.md | phase 3 |
| S6 | merged into S15 | — | — | — |
| S7 | Automation detection | open | autofill-and-save.md | a supplement only |
| S8 | macOS save flows | answered: macOS has none ([macos.md](../autofill/macos.md)) | autofill-and-save.md | macOS saving |
| S9 | Popup identity | open | autofill-and-save.md | phase 1 |
| S10 | Exclusive handoff | open, external | design.md | nothing (P19) |
| S11 | Login forms in the wild | [first screens measured](../../authpass/_tools/s11/README.md), script behavior open | design.md | phase 1 rules |
| S12 | Username-to-password chaining | open | design.md | one approval per login |
| S13 | Approver phone | open | design.md | P22 |
| S14 | Passkey interception | open | autofill-and-save.md | passkeys |
| S15 | Chrome and system passkey providers | [Chrome reaches AuthPass](../autofill/macos.md#7-chrome-on-macos-s15), telling profiles apart open | autofill-and-save.md | passkeys; the agent environment |
| S16 | Passkey site compatibility | open | autofill-and-save.md | passkeys |
| S17 | Approval prompt prototype | open | design.md | phase 2 |

### Product decisions for the owner

- **P1. Residuals. Decided 2026-12-21: yes**, as settled in detail by P19
  and P21. The terms:
  - It guarantees no value in any AuthPass message or tool result (except a
    TOTP code under direct release, P21), and no fill into the wrong site.
  - That holds given a sandboxed agent shell (Mode A) or a trusted platform
    runtime (Mode B).
  - It does not stop an agent with page-script tools reading a value it had
    filled.
- **P2. Entry scope. Decided 2026-12-21: as proposed.** Mode A per-request
  approval covers any matching entry in an opted-in database: you see the
  page and the entry in the prompt. Mode B needs an explicit per-entry list,
  because you approve on a phone, away from the page.
- **P3. Multi-page logins. Decided 2026-12-20: one approval covers the whole
  login**, with a single **Approve login** button (see *Approval prompt*).
  Two buttons ("these fields" and "whole login") were considered and dropped:
  people learn to press the broader one, the owner cannot see the later pages
  when choosing, and after P19 the narrower one protects little. The approval
  is tied to the login flow, not only to a time window. **Revised 2026-12-21
  after three reviews: it covers username and password only; every TOTP code
  gets its own prompt.** A re-authentication form before a security change
  looks exactly like a login, and the TOTP code after it confirms the change;
  no browser check can tell the two apart. The cost is a second Touch ID
  press on logins with a TOTP code.
- **P4. Approver. Decided 2026-12-21: Touch ID (or the Watch) on the Mac
  only**, with the phone only as the fallback without either (P22; see
  *Who approves what*). At the Mac
  you can see the agent's screen while approving; on the phone you approve
  without seeing the page.
- **P5. Audit log. Decided 2026-12-21: persisted locally as a hash chain, with
  an optional append-only, end-to-end encrypted copy on AuthPass Cloud tied to
  the user's account** (see *Audit log*). Revised the same day after two
  reviews: one log key per account, kept only in the databases you
  explicitly choose (no default, revised again after the third review),
  never spread to every opted-in or shared database on its own; reading
  takes both the cloud login and that key; the key can be changed, with
  one current write key; best-effort and required upload modes; and you can
  delete your own cloud log, confirmed by an emailed link. Mode A (phase 2)
  ships with the local log only; the cloud copy comes with the relay in
  phase 3, and is left out of phase 3 if its lifecycle is not ready then.
  Not in the KDBX file: it would grow
  the file, conflict when two devices write at once, lose lines when an older
  copy is restored, and sit in the file the agent's fills work on.
- **P6. Policy storage. Decided 2026-12-21: app data per device**, never the
  KDBX file. Syncing would copy agent names to every device, and an old copy
  of the database could bring back a revoked grant.
- **P7. Relay. Decided 2026-12-21: AuthPass Cloud first.** The protocol does
  not depend on the relay, so self-hosted relays can follow without a
  redesign.
- **P8. Mode A scope. Decided 2026-12-21: Chrome only in v1, on the Chrome Web
  Store, unlisted at first.** An unpacked extension can be edited by any
  process running as you; the store gives signed, automatic updates. If
  the store accepts human autofill but refuses the agent features (an
  extension driven by an outside tool, and later one that handles
  `navigator.credentials`), the agent role moves to a **second store
  listing** with its own id, installed only in the agent profile, which
  also suits P14. Sideloading stays ruled out either way.
- **P9. Standing level. Decided 2026-12-21: level 1 first**, and level 2 only
  after spike S4 and real demand. The first release has no standing grants at
  all.
- **P10. Sandbox gate. Decided 2026-12-21: as proposed.** Pairing is allowed,
  and the pairing dialog states the sandbox precondition; AuthPass cannot
  check a sandbox, so a confirmation checkbox would be ritual. Standing grants
  are gated on it.
- **P11. Who vouches for a Mode B fill channel? Decided 2026-12-21: as
  proposed.** AuthPass must tell a platform's runtime component apart from a
  key the agent made. It does so by a certificate from issuers pinned in
  AuthPass, with each agent platform admitted one by one. That makes AuthPass
  the gatekeeper of a trust list. Without some such root, a Mode B fill
  cannot be told apart from handing the code to the agent, so **Mode B
  fills** should not ship without it. Direct release (P21) does not need it:
  it hands the code to the agent openly.
- **P12. Script- or screenshot-capable agents.** Claude in Chrome can always
  read the page, and most browser agents take screenshots. Submit-before-return
  narrows what they see, but does not remove it. **Deferred 2026-12-21 to
  phase 4**, when standing grants are built. Nearly every browser agent takes
  screenshots, so "no standing grants for them" would mean no standing grants
  at all, and the proposed override would become the norm. Nothing in the
  first release depends on it.
- **P19. Ship agent fills without an exclusive handoff? Decided 2026-12-20:
  yes, with the residual stated.** No agent platform documents a way for a
  third-party password manager to stop the agent observing the page during and
  after a fill, so a prompt-injected agent can see a password it had filled
  (page script, the site's "show password" button).
  - Mode A per-request fills ship anyway. Nobody has to use them: the feature
    is off by default, each database is opted in separately, and each agent is
    paired deliberately.
  - The switch and the pairing dialog say in plain words that a paired agent
    can see the passwords it has filled and send them elsewhere, and that a
    password, unlike a TOTP code, does not expire.
  - Where a runtime offers the handoff (S10), AuthPass uses it.
  - The latest review recommended waiting for the handoff. The owner accepts
    the risk for agents a user chooses to trust.
- **P20. Claimed origins in Mode B. Decided 2026-12-20: kept; revised
  2026-12-21: the fill channel enforces the origin locally.** A claimed
  origin is the agent's word for which site the browser shows, and your
  approval cannot check it. If you trust an agent with a service, the risk
  that it is on the wrong page is yours to take, but not the risk of a
  wrong-site fill:
  - AuthPass sends the origin you approved with the code, and the channel
    compares it with the browser's own origin for the frame immediately
    before filling, and fills nothing if they differ (mode-b-remote-totp.md,
    contract item 4). A channel that cannot even make that comparison, such
    as one typing through the operating system or a remote screen, is
    refused. No such channel is known to exist; none exists of either kind
    yet (S3).
  - Claimed origins still get per-request approval only, and the prompt says
    "not verified", because AuthPass itself cannot check what the channel
    compared.
  - Never a standing grant on one.
  - The code goes to a certified fill channel. Direct release (P21) is a
    separate feature, not a form of this path.
  - Two reviews recommended dropping the path for fill channels, arguing
    that a channel which types into a page knows its origin, so a certified
    channel that cannot attest may not exist. Kept anyway: if such a platform
    does exist, dropping the path leaves its users only direct release, which
    puts the code into the transcript, while a claimed-origin request to a
    channel keeps it out. If the case never occurs, keeping it costs little.
- **P21. Direct release of TOTP codes. Decided 2026-12-20: allowed, per
  agent and entry. Revised 2026-12-21: a separate feature**, with its own
  switch in AuthPass's settings (off by default), its own permission type
  and its own tool, `request_totp_code`, never an outcome of
  `request_totp_fill`, so you and the agent's platform can always see
  whether a code is filled or handed over. Most agent platforms have no
  certified fill channel, and won't soon, so without this Mode B helps none
  of them. A TOTP code expires after its time step, and with P19 a trusted
  agent can already see a password it had filled. Passwords stay out: they
  do not expire.
  - A leaked code is only half a login **if the platform keeps the password
    outside the model**, in its own credential store. If the agent got the
    password through the chat, both halves sit in the same transcript. And
    an agent already working inside a signed-in session may need nothing
    but the code to confirm a consequential action.
  - The code may confirm any action on the account, not only a login: on your
    phone you cannot tell a login from a payment confirmation.
  - Only entries with a TOTP period of at most 60 seconds.
  - A setting for one named agent, one entry and one exact origin: "Let
    *agent* receive this entry's TOTP codes directly". Off by default, created
    only in AuthPass's UI. It never extends to other or later agents.
  - The claimed origin must match exactly: scheme, host and port, no
    registrable-domain matching.
  - Approval every time; never a standing grant, never with a password.
  - The prompt asks "Send this one-time code to *agent*?" and says the code
    will appear in the agent's transcript, can be used by whoever has it until
    it expires to confirm any action on that account, and that the site is not
    verified.
  - Meant for narrow cases, such as a dedicated account an agent works in,
    not as the default for ordinary entries. The setting dialog says so, and
    recommends keeping the account's password outside the agent's chat.
  - Never a fallback: a fill request that fails or finds no channel is never
    turned into a direct release. When you pair a fill channel for the same
    agent, AuthPass recommends turning the direct-release settings off.
  - Rate limits, one code per time step, a notification, and an audit-log
    entry marked "released for the agent".
  - This reverses one of the changes made to the agent-access proposal: the
    design no longer promises that no TOTP code ever reaches a model.
- **P22. Approval without Touch ID or the Watch on the Mac. Decided
  2026-12-20: the paired phone is the fallback, never the Mac's
  password.** A fingerprint proves you are present; a password only proves
  someone knows it, and an agent may (a file or script it can read, a setup
  given it for admin tasks).
  A delay before a password fallback was considered and dropped: an agent
  that knows the password simply waits it out.
  - When Touch ID is locked out, missing or unusable, a Mode A request goes to
    your paired phone instead, where you approve with the phone's own
    biometrics, **not its passcode**: a phone-driving agent (over USB
    debugging, or a phone automation tool) could type a PIN it read from a
    note, the same attack as the Mac password. On Android this means strong
    (Class 3) biometrics. A phone without them, or locked out, cannot approve.
    This applies to every phone approval, Mode B included.
  - Without Touch ID or the Watch on the Mac and without a paired phone,
    agent access is `unavailable`.
  - Creating a setting or grant in AuthPass's UI follows the same rule, and so
    do saves and agent-created logins (autofill-and-save.md); passkeys do
    not (*Who approves what*).
  - **Pairing the approver phone** is its own step, started on the Mac: a QR
    code plus a short code derived from both keys, compared on both screens,
    confirmed on the phone with its biometrics and on the Mac with Touch ID
    or the Watch or, on a Mac without either, a master password. A click or
    the Mac's login password is not enough: an agent with screen control
    could otherwise pair a phone it controls, such as an emulator, as your
    approver.
  - **Enrollment is per database.** A phone approves only for the databases
    it was enrolled for. On a Mac without Touch ID or the Watch, each
    database's own
    master password enrols the phone for that database alone, so knowing a
    shared database's password gives no authority over a private one.
    Adding a database to an enrolled phone needs that database's
    authorization in the same way.
  - **Replacing, losing and revoking a phone** are defined as carefully as
    pairing: revoking is possible from the Mac at any time without the
    phone; a replacement phone pairs from scratch; a lost phone is revoked,
    and requests waiting for it are cancelled. Nothing re-enrols silently.
  - **What the phone approves is one fixed record** of the whole operation:
    a unique **request id**; the initiating device and the enrollment; the
    kind of operation (a fill, a direct release, a save, a setting, a
    workflow approval, a pairing); the agent; the database and the entry
    with its revision; the account you picked when there were several; the
    recipient (fill channel, extension or agent) and the exact target (tab
    and document, or the channel's document reference); the origin; the
    fields; for a save, setting or pairing, the proposed change itself,
    never a credential value; any limits; the expiry; and your decision.
    The phone signs that record, with the key from that pairing, and the Mac
    enforces exactly it. Each decision is used once: a late or duplicate
    answer, or one for a request the Mac no longer has pending (for example
    after a restart, which drops every pending request), is rejected. If
    anything in the record changes, for example the selected entry, it
    needs a new approval. The later page of a whole-login approval is
    linked to the approved record, with its own checked target.
  - **One biometric check per signature**: the phone's signing key requires
    authentication for each use, enforced by the operating system (Android's
    per-use keys through `BiometricPrompt.CryptoObject`; the keychain's
    `biometryCurrentSet` on iOS), with no fallback to the device passcode.
    **A temporary lockout fails closed**: nothing is approved until the
    phone's biometrics work again, and the pairing stays. When the key is
    **permanently invalidated** (enrolled biometrics changed, a restore to
    another device) or you revoke it, the phone must be paired again, and
    the Mac shows that it was. Spike S13 tests consecutive operations,
    reused authentication contexts, enrollment changes, restore, and
    temporary and persistent lockout.
  - **Timing**: a request routed to the phone waits up to three minutes, as in
    Mode B, instead of the Mac prompt's 90 seconds. A whole-login window
    starts when you approve.
  - **The phone does not need the database.** For a Mode A request the Mac
    holds the vault and the phone only signs the record, so one biometric
    check on the phone is all it takes; the phone's own AuthPass need not
    have the database, or have it unlocked.
  - **What the phone cannot show** is the page itself. A phone approval
    rests on the origin, entry and fields in the record, not on seeing the
    page, which is why Mode A prefers the Mac (P4).
  - **When it arrives**: the phone is reached through the relay, which comes
    with Mode B (phase 3), and only after enrollment, replacement, key
    invalidation and per-signature checks are specified and tested. Until
    then, a Mac without Touch ID or a Watch has no agent access. Spike S13.
- **P18. Workflow approval. Decided 2026-12-21: yes, in phase 4.** The
  agent-access proposal had "approve for 10 minutes". A plain time window has
  the payment-confirmation problem: many sites ask for the TOTP code again to
  confirm a transfer, add a payee, change the account email or turn off
  two-factor login, and AuthPass sees only a TOTP field on the same site. A
  hijacked agent could use the window for any of these. But a task that needs
  several codes should not mean one prompt per code either, which trains
  people to approve without reading. Instead:
  - **Started on purpose**, not a button on every prompt: an "Approve several
    codes…" choice in a secondary menu of the prompt opens a sheet that asks
    only **how many codes**: 3 by default, at most 5 for now (revised the
    same day after review, from up to 10), confirmed with biometrics (Touch ID
    on the Mac, the phone's biometrics in Mode B or under P22). The
    system's biometric prompt itself names the count, the agent and the
    origin, so a number an agent changed on screen while you reached for the
    sensor is what you see when you confirm. The confirm button becomes
    active only after a short delay.
  - The count is the limit that matters. It counts **releases**, not
    confirmed actions: AuthPass cannot tell whether a code was accepted,
    rejected or never submitted. One unit is reserved and used up
    atomically before a code goes to the extension or the channel; a
    delivery whose outcome is unknown, including a crash, uses it up too.
    The count is never topped up after a restart or a failure. At one code
    per 30-second time step, a time limit alone would allow far more codes
    than the task needs. The approval also ends on its own after a fixed 15
    minutes, so unused codes do not stay usable all day.
  - One agent, one entry, one exact origin; verified origins only (Mode A or
    a certified fill channel). In Mode A it is also bound to the tab, and
    ends as soon as that tab leaves the origin. In Mode B it needs an
    authenticated session id from the fill channel, naming one task or
    browser session, which ends when that session ends or is cancelled; a
    channel that cannot provide one gets no workflow approvals. Direct
    release stays approved every time (P21), since each code would enter
    the transcript.
  - **One at a time per agent**: at most one active workflow approval per
    agent, whatever its entry and origin, so the most an agent can hold is
    one count of codes, not one per entry. None is created where a standing
    grant for the same entry and origin already exists.
  - **Stop is always in the app**: a persistent list of active workflow
    approvals, with a prominent Stop on each. A notification with a counter
    ("3 of 5 used") and Stop is shown for each code too, but only as an
    extra: notifications can be denied, silenced or delayed. It also ends
    when the app locks, or on any revocation.
  - The sheet says: "During this time the agent can use these codes for any
    action on this account, including payments, if the account allows them."
    It is a limited number of TOTP releases for any operation the account
    supports, not a promise about what they are used for.
  - One code per time step still applies; the chosen count replaces the
    limit of three per entry per ten minutes for that window.
  - It is a short standing grant in effect, so it comes with phase 4, on the
    same machinery and under the same gates: in Mode A the agent-sandbox
    precondition (S2, P10) applies, and so does P12. If P12 rules out
    standing grants for an agent, it gets no workflow approval either.

### Platform spikes

- **S1. macOS sandbox** (A, and human autofill): the native messaging host
  manifest, and a Chrome-launched helper reaching the app's socket through
  an app group. The [S1 fixture](../../authpass/_tools/s1/README.md)
  reached the sandboxed Runner in two Chrome for Testing profiles with
  each local Xcode export, using separate test containers for the Store
  and Developer ID runs. The Runner rejected other group members and
  verified both sides of the launcher's handoff to Dart AOT. Switching
  signing channels with the same container stalled at startup. Explicit
  permission revocation and installed production builds remain open. Passes
  when, **in the release configuration** (`Release.entitlements`, which has
  no app group and no `network.server` today, unlike `DebugProfile`, so a
  debug run can prove the wrong thing):
  - the sandboxed app writes the host manifest through the folder grant
    (mode-a-trusted-fill.md, *Packaging and code layout*, has the flow), and the
    manifest survives an app reinstall, a new Chrome profile and a revoked
    grant, or the app notices and asks again;
  - Chrome launches the helper from inside the signed app bundle, in both
    the App Store and the direct-download builds; if the store build
    cannot, that is decided as a store exclusion, not discovered later;
  - the helper, with its own entitlements and app-group membership,
    reaches the socket, and the app's peer check (mode-a-trusted-fill.md,
    *Architecture*) accepts it and refuses any other group member.
- **S2. Agent sandbox** (A): can Claude Code's sandbox deny Chrome profile
  reads, connects to the AuthPass socket, running `authpass-bridge` from the
  shell, and relaunching Chrome? Not only for the shell: Claude Code's built-in
  file tools, hooks and other MCP servers run outside its Bash sandbox, and
  desktop control (computer use) must not reach AuthPass itself. Passes
  with **one concrete configuration a user can copy**, verified end to end
  against each of those routes; that exact text is what the pairing screen
  shows for Claude Code. "Sandboxed" as an abstract property is not a pass.
  Per-request fills ship with the same residual when the configuration is
  not used (P10): Touch ID is then the only defence, and the pairing
  dialog is the only place AuthPass can say so.
- **S3. Remote origin attestation** (B): what can a cloud or in-app browser
  runtime sign about its page and document? Can its fill path keep the code
  away from the model and submit before reporting? And will the platform
  vouch for its component with a certificate (P11)? This decides whether
  Mode B can fill on a given platform at all.
- **S4. Locked-device wake-up** (B, level 2): Android push under battery
  optimisation, and iOS background limits.
- **S5. HPKE in Dart** (B): a library that works on every AuthPass platform,
  under one independently reviewed profile (key roles, canonical encoding,
  deadlines, replay handling, restarts) with test vectors that pass on every
  participating device. HPKE leaves replay, length hiding and framing to the
  application. The spike names the candidate Dart implementations and their
  maintenance and review status; if none qualifies and AuthPass implements
  RFC 9180 itself, test vectors are necessary but not enough, and an
  external review of that implementation becomes a gate like P11.
- **S6. Chrome passkeys via macOS**: merged into **S15**
  (autofill-and-save.md), where it is specified; the number is kept so
  older references resolve.
- **S10. Exclusive handoff** (A, P19; not blocking): AuthPass's side of the
  handoff in mode-a-trusted-fill.md, exercised with a test controller and dummy
  credentials, and a check with each agent platform whether its runtime can
  provide the other side. A passing test controller shows AuthPass behaves; it
  does not certify any platform.
- **S11. Login forms in the wild** (people and Mode A). The
  [Chrome probe](../../authpass/_tools/s11/README.md) recognized 12 first
  screens in 20 visits. Five had a username without a password. P23 would
  allow all 12 through the form checks. Mode A would refuse one for an
  omitted method. None of the 12 required a cross-origin or embedded form.
  Eight visits were inconclusive. Script interception, `fetch` and later
  steps remain unmeasured. Whatever is refused, AuthPass tells you why, in
  the audit log and, while you are at the Mac, in a notification ("not filled: this form
  sends the password to another site"), so a refusal is not a puzzling
  `not_filled`.
- **S12. Username-to-password chaining** (A, P3): can the extension prove
  that a page resulted from submitting the exact form it filled, at the same
  origin, and tell a single-page app's next login step from a route the agent
  clicked to? Which of Chrome's navigation reports (`webNavigation`
  transition types and qualifiers, `onHistoryStateUpdated`) are reliable for
  forms submitted by script? This is about navigation only; what a page is
  for cannot be established in the browser, which is why TOTP codes are
  always prompted. Until this passes, every page gets its own prompt, and
  every port repeats it on its own browser. **Decided: that fallback is
  shippable.** A one-page login is one prompt either way; a login split
  across pages (most large identity providers) is one per page, plus the
  TOTP code's own. Chaining is an improvement, not a release gate. Pass
  criteria, all during a delayed approval (the phone's three minutes): a
  username submission that returns to the approved origin through
  redirects via other origins (must end the chain unless every hop is
  known), a cancelled submission, a different submitter button, a
  same-document form change, prerender activation, a back/forward-cache
  restore, an aborted navigation, rapid tab switches, and a service-worker
  restart. Each must end in a refusal or a fresh prompt, never a fill
  under the old approval.
- **S13. Approver phone** (A, P22): pairing a phone as the Mac's approver and
  routing Mode A requests to it, on the relay that Mode B also uses.
- **S17. Approval prompt prototype** (A, alongside S1): the prompt's
  security rests on behaviour Flutter on macOS does not give for free, so
  it is prototyped, not only specified. Flutter renders into one window,
  so a floating panel that appears without taking focus while the app is
  in the background is native AppKit work, not a Flutter route or dialog.
  Passes when:
  - the panel appears over other apps without taking focus, ignores keys
    for its first second and has no key bound to Approve or Deny, and focus
    returns afterwards to the app that had it;
  - the Touch ID and Watch reason string shows agent, site and account in
    full for a 40-character agent name and a long punycode host, or a
    shortening rule is chosen that keeps the site whole;
  - with VoiceOver, the request is read before Approve can be reached, and
    keyboard and switch-control users can operate it once the first second
    has passed. If not, the exclusion is stated.
