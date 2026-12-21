# Agent access, Mode B — remote TOTP release

Status: proposal, 2026-12-20; owner decisions recorded 2026-12-21 in
design.md. **No code yet.**
Shared policy, approval, standing grants and the main threat model are in
[design.md](design.md). This doc covers only what is specific to Mode B.

Derived from the agent-access protocol proposal of 2026-12-19. Three things
changed:

- a TOTP fill goes to a certified fill channel, never to the agent;
- separately, *direct release* is a feature of its own, with its own switch,
  permission and tool: for one agent, one entry and one exact origin you
  allowed, the agent receives the code itself, approved every time. It is
  never a fallback for a fill;
- standing grants require a verified origin.

## When Mode B applies

The agent does not run beside a desktop AuthPass with the Chrome extension.
Examples: a cloud agent, or an agent platform's own in-app browser. Mode A
cannot reach those. Mode B fills where the platform provides a fill channel;
where it does not, direct release (below) is the only help, and only for the
entries you allow it on.

Mode B can fill on a platform only if that platform provides a **remote fill
channel**: a browser-runtime component, outside the model, that can do all of
the following:

1. hold a key pair paired with AuthPass, **vouched for by a certificate from
   an issuer pinned in AuthPass** (design.md, P11). Without that, AuthPass
   cannot tell the platform's component from a key the agent generated in its
   own shell;
2. bind a fill to the document it was prepared on, and refuse if that document
   is gone;
3. decrypt a released code and type it into that document without passing it
   to the model, its logs or its transcript;
4. **compare the origin AuthPass approved with the browser's own origin for
   the target frame, immediately before filling**, and fill nothing if they
   differ (design.md, P20);
5. submit the form, then tell the agent only whether it filled.

Optionally, it can also:

6. sign what page it is on (origin, frame and document), which makes the
   origin **verified**.

Without (1)–(5), **Mode B cannot fill on that platform**: every fill request
is `unavailable`, including claimed-origin ones. A component that cannot even
make the comparison in (4), such as one that types through the operating
system or a remote screen without knowing which page has focus, is refused.
Direct release (below) is a separate feature, not a way around this. Without
(6), every request is a claimed-origin request: approved each time and never
standing, and the channel's own comparison (4) is what keeps the code off a
wrong site. Whether any
agent platform offers this today is spike S3; as of this writing, the first
platform asked does not expose such a component.

**Minimum fill-channel contract.** A channel finds the target the way Mode A's
extension does (mode-a-trusted-fill.md, *One fill, end to end*, steps 3, 4
and 8), so that no platform invents a weaker version:

- the active tab, and the frame holding the field, by the browser's own
  origin, never the page's say-so;
- fields by `autocomplete="one-time-code"`, with a row of single-digit inputs
  treated as one logical field;
- where a form is used, its effective submission, including the submit
  button's `formaction` and `formmethod`, must be an https `POST` to the
  frame's own origin; a `GET` or another origin gets no fill;
- one request per page, so a two-step login is two requests.

## Actors

- **Owner**: approves on their phone (or the desktop app).
- **AuthPass device**: holds the unlocked vault (or a device-key seed copy,
  level 2), evaluates policy, computes the TOTP code and encrypts it.
- **Agent**: asks for a fill and gets a status back, or, under direct
  release, the code.
- **Remote fill channel**: the platform component described above.
- **Relay**: AuthPass Cloud, optional. It routes ciphertext and sends a
  content-free push, and is trusted with no value and no entry, origin or field
  metadata.

## Pairing

Agent and fill channel are paired separately, each from its own QR code. A
single code carrying both would let an agent present a "channel" it made
itself.

1. The client (agent or channel) generates an Ed25519 key pair, its private key
   kept in the platform's secure store, and a one-time 32-byte pairing secret.
2. It shows a QR code carrying:
   - the protocol version;
   - the proposed name;
   - the public key;
   - the role (`agent` or `fill-channel`);
   - the pairing secret;
   - an expiry.

   A fill channel adds its certificate chain and whether it attests origins.

   The QR code travels through the phone's camera, never through the relay. A
   deep link with the same content is honoured only while AuthPass's pairing
   screen is open.
3. You scan it in AuthPass's pairing screen, confirm or replace the name, and
   confirm with biometrics. A fill channel whose certificate does not chain to
   a pinned issuer is refused here.
4. AuthPass replies through the relay with its device keys: an Ed25519
   signing key and an X25519 key that requests are encrypted to. The reply is
   **MACed with the pairing secret over the whole transcript**: both sides'
   public keys, role, version and mailbox id. The MAC algorithm and the
   transcript's canonical encoding are named in the relay specification
   (*Mode B phases*) before anything is built, with the same precision as
   the response-authenticity rule in step 5 of the request flow. The
   client accepts only a reply whose MAC checks, so a relay that swaps
   keys is caught.
5. The secret is discarded once used or expired. AuthPass records, for a
   channel, whether it attests.

**The pairing secret is only secret while the QR code is.** If an agent or
channel shows its code in a browser tab or chat the model can screenshot, the
model sees the secret too. It could then forge AuthPass's pairing reply to
the channel, and later its "release" responses. Two rules:

- **The surface**: pairing codes are shown only on surfaces outside the
  model's view: the platform's settings UI, not the agent's browser or chat.
  This is part of the S3 contract.
- **A second check**: both sides also show a short code derived from the whole
  transcript, which you compare before confirming. The pairing holds even if
  the QR code leaked.

**Channel keys and certificates:**

- Each channel key belongs to **one runtime instance or one user**, never one
  key for a whole platform. One compromise must not reach every AuthPass user
  who paired that platform.
- Certificates are short-lived (proposed: at most 30 days), renewed on the
  same key, and checked against the issuer's revocation list on each pairing
  and renewal.
- A platform that rotates the instance key re-pairs; a renewed certificate on
  the same key does not.
- A certificate may carry the runtime component's code version. AuthPass logs
  it and may refuse versions the issuer has withdrawn.

## Request flow

1. **The agent asks its fill channel to prepare a TOTP fill.** The channel
   picks the target document itself, generates the `requestId` and the
   `nonce` (never the agent), and signs:

   ```json
   {
     "requestId": "uuid",
     "nonce": "base64url-32-bytes",
     "agentId": "paired-agent-id",
     "field": "totp",
     "attested": true,
     "origin": "https://accounts.google.com",
     "frameOrigin": "https://accounts.google.com",
     "documentRef": "runtime-specific opaque id",
     "fillKey": "base64url-x25519-ephemeral-public-key",
     "issuedAt": "...",
     "expiresAt": "... (at most 3 min after issuedAt)"
   }
   ```

   Three minutes have to cover the push, unlocking the phone, biometrics and
   waiting for the next TOTP step. The binding that matters at fill time is
   `documentRef`, not the clock.

   A channel that cannot attest pages sends `attested: false` and no `origin`.
   It still names `documentRef`; without one, Mode B cannot fill on that
   platform.

2. **The agent sends the request**, signed with its own key:
   - `version`;
   - `requestId`, which must equal the attestation's;
   - `agentId`;
   - `field: "totp"`;
   - the claimed `origin`, only when the attestation is unattested;
   - the channel's signed attestation, unchanged.

   It contains no key of the agent's: the agent never receives anything it
   could decrypt. It contains no `purpose` either (see design.md).

   The signed request is encrypted to the AuthPass device and wrapped in an
   outer envelope `{mailboxId, expiresAt, ciphertext}`, padded to a fixed
   size.

3. **The relay routes it.** It reads only the outer envelope, checks expiry
   and size, rate-limits, and sends a push reading only "AuthPass approval
   requested".

4. **AuthPass evaluates.** It checks:
   - the agent's and the channel's signatures;
   - that `attestation.requestId` and `attestation.agentId` equal the
     request's, and that `field` matches;
   - that the attestation is unexpired, at most 3 min long, and its nonce is
     not in the replay cache;
   - that neither the agent nor the channel is revoked, that the channel's
     certificate is still valid and its issuer still pinned (not only at
     pairing and renewal), and that the policy allows this channel;
   - that a channel recorded as attesting did attest. An unattested request
     from it is `not_filled`, so it cannot be downgraded into the
     claimed-origin path.

   It then matches against the attested **`frameOrigin`**, the frame the code
   will go into, as Mode A does. Without an attestation it matches the claimed
   origin, marked as claimed (kept by decision, design.md P20). Only entries
   on your Mode B list count (design.md, P2); a listed-but-unmatched and an
   unlisted entry look the same from outside.
   Then comes the prompt (design.md), with a picker when several entries
   match, or a standing grant, for a verified frame origin only.

5. **AuthPass answers every request**, approved or not, with a fixed-size
   response encrypted to `fillKey` (HPKE, RFC 9180). The HPKE `info` binds
   `requestId`, `nonce`, the channel id and the agent id. This hides the
   outcome from the relay by size and by whether an answer came. Timing, such
   as a quick denial against a slow approval, still leaks it.
   - Plaintext:
     - approved: `{requestId, documentRef, expectedOrigin, outcome:
       "release", value, validUntil}`, where `expectedOrigin` is the origin
       you approved, which the channel compares before filling;
     - otherwise: `{requestId, outcome: "not_filled" | "busy" |
       "unavailable"}`, the device-only states travelling inside the
       padded response, as for direct release (design.md, *What the agent
       is told*);
   - Authenticity: either HPKE's authenticated mode with the device key, or the
     device signs the **ciphertext** together with `requestId` and
     `documentRef`. **Never a signature over the plaintext** outside the
     encryption: a six-digit code would fall to a brute force of a million
     guesses against it.
   - If the current time step has under ~5 s left, AuthPass waits for the next
     one.
   - The relay deletes the ciphertext on delivery or expiry.

6. **The fill channel**, in this order, which is normative. Every check comes
   before the first character is written, and a late delivery never produces
   a fill:
   - verifies the response;
   - checks that `requestId` is one it issued and has not used;
   - checks the request's deadline, the code's `validUntil` and whether the
     request was cancelled;
   - checks that `documentRef` is still the loaded document;
   - compares `expectedOrigin` with the browser's own origin for the target
     frame;
   - if the response is a refusal, or any check fails, fills nothing and
     reports `not_filled` (a refusal carries none of the fields above, so it
     skips the checks that need them);
   - otherwise fills the field and submits the form;
   - on every path, discards the code and its ephemeral key, and marks the
     request used;
   - only then reports to the agent.

   **When revocation stops working.** AuthPass checks revocation right before
   it sends a response. Once a response has left, revoking the agent, channel
   or grant cannot recall it; only the deadline, the code's validity and
   single use limit it. A compromised relay can delay or drop a lost-device
   mailbox disable, so that remedy relies on the relay being honest.

7. **The agent gets** `{status: "filled", filled: ["totp"], valid_until}`, or
   `not_filled`, `unavailable` or `busy`, as in design.md.

The model-facing tool:

```text
request_totp_fill(origin) -> { status, filled, valid_until }
```

There is no value, no entry reference and no listing, and this tool never
returns a code.

## Direct release

A **separate feature** (design.md, P21, revised 2026-12-21): its own switch in
AuthPass's settings, off by default; its own permission, for one named agent,
one entry and one exact origin; and its own tool, so the agent, its platform
and you can always tell a fill from a hand-over:

```text
request_totp_code(origin) -> { status: "released", code, step_start,
                               step_seconds } | not_filled | unavailable | busy
```

It is an owner-chosen delivery, not a fallback: AuthPass never turns a fill
request into a direct release, also not when a fill channel fails or is
unavailable. Whether a platform has a fill channel does not decide it either;
you do, per entry. When you pair a fill channel for the same agent, AuthPass
lists your direct-release settings and recommends turning them off.

**What the agent's platform must provide.** Direct release needs no fill
channel, but it is not "just a tool call":

- the agent identity's Ed25519 private key held outside the model and its
  shell, exposed only as a signing operation for this protocol;
- the same protection for each request's decryption key (below);
- pairing on a surface the model cannot see or screenshot, such as the
  platform's settings, never in chat or in the agent's browser. The agent
  identity is what receives codes, so the *Pairing* rules for keeping the QR
  secret out of the model's view, and the short comparison code, apply to it
  exactly as to a channel;
- a relay client, the model-facing tool, and handling for expiry, denial and
  cool-downs.

**Request flow.** A protocol variant of its own, complete here, with its own
interoperability tests before it ships:

1. The agent creates `requestId` and a random `nonce`, and a fresh X25519 key
   pair for this request only. It signs `{version, requestId, nonce, agentId,
   ephemeralKey, field: "totp", claimedOrigin, issuedAt, expiresAt}` with its
   Ed25519 identity. `expiresAt` is at most 3 minutes after `issuedAt`. One
   request per agent may be pending; a second gets `busy`.
2. The signed request goes to the relay in the same padded outer envelope.
3. AuthPass checks, in order: the signature; that the agent is not revoked;
   **freshness** (`issuedAt` not in the future beyond a small clock
   allowance, `expiresAt` not passed, the window at most 3 minutes); its
   replay cache (`requestId` and `nonce`); that direct release is switched
   on; and the setting: this agent, this entry, and a claimed origin equal to
   the setting's origin in scheme, host and port.
4. The prompt (design.md, *Approval prompt*), every time. It states how long
   the entry's codes are valid in general ("each code is valid for about 30
   seconds"), not an exact time, because approval can take up to three
   minutes.
5. AuthPass answers through the final release sequence (design.md,
   *Approval prompt*): all waits first, then every check again at the
   moment of sending, including the switch, the setting, the entry's
   revision and the time step. It then answers every request, approved or
   not, with the fixed-size HPKE response, encrypted to
   the **request's ephemeral key**, with `info` binding `requestId`, `nonce`
   and `agentId`. No static decryption key is kept, so one leaked key exposes
   at most one request.
   - Plaintext: `{requestId, outcome: "release", value, stepStart,
     stepSeconds}`, or `{requestId, outcome: "not_filled" | "busy" |
     "unavailable"}`. States only the device knows (another request
     pending, the switch off) travel inside this padded, authenticated
     response, so the relay learns nothing from them (design.md, *What the
     agent is told*). There is no
     `documentRef` and no nonce in it: the nonce is bound through `info`, so a
     response for another request fails to decrypt.
   - Authenticity: HPKE's authenticated mode with the device key, or the
     device's signature over the ciphertext together with `requestId` and
     `agentId`. Never over the plaintext.
6. **The agent polls** `GET /requests/{requestId}`, authenticated with its
   identity key. It may cancel with a signed `POST .../cancel`; a
   cancellation that reaches AuthPass before step 5 means nothing is
   released, and one that arrives later cannot recall the response. The
   relay deletes the response on delivery or expiry, and delivers it at most
   once.
7. The agent's client checks the response's authenticity as in step 5,
   decrypts with the request's ephemeral key (which checks `requestId`,
   `nonce` and `agentId` through `info`), and checks that the plaintext's
   `requestId` matches. **It discloses a code to the model only if** the
   request is still live, unused and not cancelled locally, and the code's
   step has not ended by its own clock; otherwise it reports `not_filled`.
   **Clock skew**: the client's clock and the `issuedAt` it set must agree
   with the response's `step_start` within the same small bound the device
   applies to `issuedAt` (step 3). If they do not, the client trusts
   neither clock and reports `not_filled`. A fast client clock only wastes
   a valid code; a slow one would otherwise disclose a code whose step has
   ended but that a site may still accept, into the transcript P21 tries
   to keep codes out of.
   On every path, release or refusal, it discards the ephemeral key and any
   value, and it never fetches a replacement on its own. It reports the
   step the code was generated for (`step_start`, `step_seconds`).

**Specified separately before it ships.** The relay exchange that direct
release uses (the paired AuthPass recipient, the encrypted request with an
explicit operation type, an opaque return route the relay can associate
with the authorised poller, authenticated cancellation, and the terminal
states) is defined in its own specification with its own interoperability
tests. Direct release does not wait for a fill-channel prototype (S3): the
tests run with no channel installed, and cover cancellation, disconnects and
duplicate delivery.

Rules:

- The origin is always a claimed one: nothing outside the agent vouches for
  the page.
- The code is the current one; if fewer than ~5 s remain, AuthPass waits for
  the next time step. The same time step is never released twice.
- Only entries with a TOTP period of at most 60 seconds can be released to an
  agent, checked when the setting is saved and again at release. The step
  AuthPass reports is when the code was generated, not how long it works: a
  site may accept neighbouring steps (RFC 6238), and its clock may differ
  from AuthPass's in either direction.
- The agent enters the code itself. AuthPass fills and submits nothing, so
  `released` says nothing about the site.
- The audit log marks the request "released for the agent", with delivery
  as "receipt unknown" unless the relay reports the response was fetched,
  and the notification says the same (design.md, *Audit log*).
- At most one direct-release setting per agent and origin; AuthPass refuses
  to save a second one for another entry.
- With direct release switched off, or no setting at all for the agent,
  `request_totp_code` answers `unavailable`. An agent with a setting for
  another origin gets `not_filled` on the usual schedule, so the answer does
  not reveal which origins it may use.
- **What AuthPass cannot check.** Agents carry no certificate. Whether the
  platform really keeps the identity key outside the model, and pairs on a
  screen the model cannot see, is the platform's promise, not something
  AuthPass can verify. A model holding the key could have it stolen by prompt
  injection, and its thief could send requests under the name you trust. The
  direct-release setting dialog says so.

## Relay endpoints

**Provisional as a whole**, not only in its wire details: how a response is
correlated with its request, polling authentication, cancellation and
duplicate delivery are open until the relay specification exists.

```text
POST /agent-access/v1/mailboxes/{mailboxId}/requests
GET  /agent-access/v1/requests/{requestId}          (fill channel, or the agent under direct release, polls for its response)
POST /agent-access/v1/requests/{requestId}/response
POST /agent-access/v1/requests/{requestId}/cancel   (signed by the requesting agent)
POST /agent-access/v1/mailboxes/{mailboxId}/disable (authenticated by the owner's AuthPass Cloud account)
```

Disabling a mailbox is how another client cuts off a lost device (design.md,
*Device loss*). It relies on an honest relay: a compromised relay can delay
or ignore the disable.

Still to specify, before any implementation:

- how a response is correlated with its request: the outer envelope carries
  no `requestId`, so the relay needs a routing id that reveals nothing, and
  the pairing reply needs a defined return route;
- authenticated polling, cancellation, duplicate delivery, and the terminal
  states of a request;
- the fixed-size answer is promised only for well-formed requests that reach
  an available device. Padding hides size, not timing.

The security protocol does not depend on the transport. The relay could be
HTTPS polling, a WebSocket or a self-hosted relay (P7).

## Mode B threats

The shared table in design.md applies. In addition:

- **Real-time phishing on a claimed origin.** The agent sits on a fake login
  page and claims `accounts.google.com`. The prompt says "not verified". If
  you approve anyway, the channel compares the approved origin with the
  frame's real origin and fills nothing (contract item 4). What remains is a
  channel that lies about that comparison, which is the platform's trust
  (next point), and direct release, which fills nothing and hands the code to
  the agent, who could pass it to the fake page. That is why a claimed origin
  never gets a standing grant.
- **The platform is in the trusted base.** Its runtime attests the page and
  receives the code. A compromised or dishonest platform can lie about the
  origin, or hand the code to the model, and AuthPass cannot detect either.
  The limits are TOTP only, per-channel revocation, rate limits and the audit
  log.
- **A self-made channel.** An agent that generates a "channel" key in its own
  shell could attest any origin and decrypt every code itself. Channels must
  present a certificate from a pinned issuer and are never paired from an
  agent's QR code. Mode B is only as strong as that pin list.
- **Attestation downgrade.** Whether a channel attests is recorded at pairing,
  and its unattested requests are rejected.
- **Attestation reuse.** An attestation names its request, agent and field,
  expires within 3 minutes, and its nonce is single-use. Another agent cannot
  use it, and neither can a later request.
- **Relay attacks.**
  - Key swapping at pairing fails the MAC.
  - Replay is rejected by the request id, the nonce and the replay cache.
  - Dropping or delaying ends as `unavailable`.
  - Fixed-size responses to every request hide the outcome by size; timing
    still shows it.
- **Wake-up failure.** A phone that is offline, killed or throttled answers
  nothing, and the request expires as `unavailable`. There is no fallback to a
  weaker check, and the agent must not retry in a tight loop.
- **Several devices.** Each grant names one responder device, so two phones
  never both release a code or split the audit log.

## Mode B phases

Phase 3 in design.md, in the first release:

- **first, before any relay code**: the relay exchange specification and
  its interoperability tests. It covers response correlation, polling
  authentication, cancellation racing a release that is waiting in step 6,
  a response fetched twice, a client polling with a stolen identity key,
  terminal states, and the pairing MAC. Direct release depends on it
  exactly as fills do;
- relay mailboxes, push and mailbox disabling;
- authenticated pairing of agents;
- direct release, a separate feature that needs no fill channel and so can
  come first, with its own interoperability tests;
- then pairing of certified fill channels, signed requests, attestation
  checks, and fixed-size HPKE responses to `fillKey`;
- per-request approval for claimed and verified origins.

After the first release: level-1 standing grants for verified origins
(phase 4), and level 2 (device-key, phase 5) after spike S4.

Each of these needs test vectors: canonical encoding, the pairing MAC, the
signed request, the attestation, and the encrypted response.

**The wire details here are provisional** until one platform has a prototype
channel (S3): field names, the MAC and padding, and the HPKE parameters. The
invariants are not provisional:

- nothing decryptable reaches the agent, except a code under direct release
  for an entry that allows it;
- channels are certified and paired apart from agents;
- attestations are bound to the request, agent, field and frame;
- pairing is authenticated;
- every request gets an answer the relay cannot read the outcome from.

## Changes from the 2026-12-19 proposal

| Then | Now |
|---|---|
| `authpass_request_field(...) -> { value }` | `request_totp_fill(origin) -> { status, filled, valid_until }`; direct release has its own tool, `request_totp_code` |
| Response encrypted to the agent's ephemeral key; the agent "consumes and discards" | Encrypted to the fill channel's key, so the agent never holds a decryptable copy. The original shape survives only as direct release: one agent, one entry, one exact origin, approved every time |
| Pairing reply unauthenticated | MACed over the whole transcript with a secret that only travelled through the QR code |
| Any key could be the response target | Released to a fill channel certified by a pinned issuer, paired separately from any agent, which compares the approved origin before filling; or, as the separate direct-release feature (P21), to the agent itself |
| Standing grant on a matching claimed origin | Standing grants for verified origins only |
| Agent-supplied `purpose` shown, marked untrusted | No agent text in the prompt; names are owner-assigned |
| `entryRef` named by the agent | Entries found by matching the origin within policy; no references handed to the agent |
| Level 3: export the seed to the agent | Dropped; a non-goal |
| Approve for 10 minutes | Not in the first release. Returns in phase 4 as a workflow approval: a count of codes, not a time window (design.md, P18) |
