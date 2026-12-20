# Agent access, Mode B — remote TOTP release to a fill channel

Status: proposal, 2026-12-20. **Awaiting owner review; no code yet.**
Shared policy, approval, standing grants and the main threat model are in
[design.md](design.md). This doc covers only what is specific to Mode B.

Derived from the agent-access protocol proposal of 2026-12-19. Two things
changed:

- the value goes to a fill channel, not to the agent;
- standing grants require a verified origin.

## When Mode B applies

The agent does not run beside a desktop AuthPass with the Chrome extension.
Examples: a cloud agent, or an agent platform's own in-app browser. Mode A
cannot reach those, so the only alternative is no help at all.

Mode B exists on a platform only if that platform provides a **remote fill
channel**: a browser-runtime component, outside the model, that can do all of
the following:

1. hold a key pair paired with AuthPass;
2. bind a fill to the document it was prepared on, and refuse if that document
   is gone;
3. decrypt a released code and type it into that document without passing it
   to the model, its logs or its transcript;
4. tell the agent only whether it filled.

Optionally, it can also:

5. sign what page it is on (origin, frame and document), which makes the
   origin **verified**.

Without (1)–(4), release is `unavailable` on that platform. Without (5), every
request is a claimed-origin request: approved each time and never standing.
Whether any agent platform offers this today is spike S3.

## Actors

- **Owner**: approves on their phone (or the desktop app).
- **AuthPass device**: holds the unlocked vault (or a device-key seed copy,
  level 2), evaluates policy, computes the TOTP code and encrypts it.
- **Agent**: asks for a fill and gets a status back.
- **Remote fill channel**: the platform component described above.
- **Relay**: AuthPass Cloud, optional. It routes ciphertext and sends a
  content-free push, and is trusted with no value and no entry, origin or field
  metadata.

## Pairing

Agent and fill channel are paired separately, the same way, though one QR code
may carry both when the platform provides both.

1. The client (agent or channel) generates an Ed25519 key pair, its private key
   kept in the platform's secure store, and a one-time 32-byte pairing secret.
2. It shows a QR code (or deep link) carrying:
   - the protocol version;
   - the proposed name;
   - the public key;
   - the role (`agent` or `fill-channel`);
   - the pairing secret;
   - an expiry.

   The QR code travels through the phone's camera, never through the relay.
3. You scan it in AuthPass, confirm or replace the name, and confirm with
   biometrics.
4. AuthPass replies through the relay with its device public key, **MACed
   with the pairing secret**, and the client accepts only a reply whose MAC
   checks. A relay that swaps keys fails the MAC, so pairing cannot be
   intercepted.
5. The secret is discarded once used or expired.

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
     "expiresAt": "... (at most 60 s after issuedAt)"
   }
   ```

   A channel that cannot attest pages sends `attested: false` and no `origin`.
   It still names `documentRef`; without one, the platform has no Mode B.

2. **The agent sends the request**, signed with its own key:
   - `version`;
   - `requestId`, which must equal the attestation's;
   - `agentId`;
   - `field: "totp"`;
   - the claimed `origin`;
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
   - that the attestation is unexpired, at most 60 s long, and its nonce is not
     in the replay cache;
   - that neither the agent nor the channel is revoked, and that the policy
     allows this channel.

   It then matches against the attested origin. Without an attestation it
   matches the claimed origin, marked as claimed. A claimed origin that
   differs from the attested one is `not_filled`. Then comes the prompt
   (design.md), or a standing grant, for a verified origin only.

5. **AuthPass answers every request**, approved or not, with a fixed-size
   response encrypted to `fillKey` (HPKE, RFC 9180). The relay therefore
   cannot tell an approval from a denial by size, nor by whether an answer
   came.
   - Plaintext:
     - approved: `{requestId, documentRef, outcome: "release", value,
       validUntil}`;
     - otherwise: `{requestId, outcome: "not_filled"}`.
   - Authenticity: either HPKE's authenticated mode with the device key, or the
     device signs the **ciphertext** together with `requestId` and
     `documentRef`. **Never a signature over the plaintext** outside the
     encryption: a six-digit code would fall to a brute force of a million
     guesses against it.
   - If the current time step has under ~5 s left, AuthPass waits for the next
     one.
   - The relay deletes the ciphertext on delivery or expiry.

6. **The fill channel**:
   - verifies the response;
   - checks that `requestId` is one it issued and has not used;
   - checks that `documentRef` is still the loaded document, and fails closed
     otherwise;
   - fills the field;
   - discards the code and its ephemeral key.

7. **The agent gets** `{status: "filled", filled: ["totp"], valid_until}`, or
   `not_filled`, `unavailable` or `busy`, as in design.md.

The model-facing tool:

```text
request_totp_fill(origin) -> { status, filled, valid_until }
```

There is no value, no entry reference and no listing.

## Relay endpoints

```text
POST /agent-access/v1/mailboxes/{mailboxId}/requests
GET  /agent-access/v1/requests/{requestId}          (fill channel polls for its response)
POST /agent-access/v1/requests/{requestId}/response
POST /agent-access/v1/requests/{requestId}/cancel
POST /agent-access/v1/revocations                    (another AuthPass client revokes an agent or channel)
```

The security protocol does not depend on the transport. The relay could be
HTTPS polling, a WebSocket or a self-hosted relay (P7).

## Mode B threats

The shared table in design.md applies. In addition:

- **Real-time phishing on a claimed origin.** The agent sits on a fake login
  page and claims `accounts.google.com`. The prompt says "not verified", but if
  you approve anyway, the channel fills the fake page, which forwards the code
  to Google within its 30 seconds. The design limits this to approved requests
  for TOTP only, which is why a claimed origin never gets a standing grant.
- **The platform is in the trusted base.** Its runtime attests the page and
  receives the code. A compromised or dishonest platform can lie about the
  origin, or hand the code to the model, and AuthPass cannot detect either.
  The limits are TOTP only, per-channel revocation, rate limits and the audit
  log.
- **Attestation reuse.** An attestation names its request, agent and field,
  expires within 60 s, and its nonce is single-use. Another agent cannot use
  it, and neither can a later request.
- **Relay attacks.**
  - Key swapping at pairing fails the MAC.
  - Replay is rejected by the request id, the nonce and the replay cache.
  - Dropping or delaying ends as `unavailable`.
  - Fixed-size responses to every request hide the outcome from the relay;
    timing remains.
- **Wake-up failure.** A phone that is offline, killed or throttled answers
  nothing, and the request expires as `unavailable`. There is no fallback to a
  weaker check, and the agent must not retry in a tight loop.
- **Several devices.** Each grant names one responder device, so two phones
  never both release a code or split the audit log.

## Mode B phases

Phase 4 in design.md:

- relay mailboxes, push and revocation;
- authenticated pairing of agents and fill channels;
- signed requests, attestation checks, and fixed-size HPKE responses to
  `fillKey`;
- per-request approval for claimed and verified origins;
- level-1 standing grants for verified origins.

Level 2 (device-key) is phase 5, after spike S4.

Each of these needs test vectors: canonical encoding, the pairing MAC, the
signed request, the attestation, and the encrypted response.

## Changes from the 2026-12-19 proposal

| Then | Now |
|---|---|
| `authpass_request_field(...) -> { value }` | `request_totp_fill(origin) -> { status, filled, valid_until }` |
| Response encrypted to the agent's ephemeral key; the agent "consumes and discards" | Encrypted to the fill channel's key; the agent never holds a decryptable copy |
| Pairing reply unauthenticated | MACed with a secret that only travelled through the QR code |
| Standing grant on a matching claimed origin | Standing grants for verified origins only |
| Agent-supplied `purpose` shown, marked untrusted | No agent text in the prompt; names are owner-assigned |
| `entryRef` named by the agent | Entries found by matching the origin within policy; no references handed to the agent |
| Level 3: export the seed to the agent | Dropped; a non-goal |
| Approve for 10 minutes | Folded into standing grants, which are created only in AuthPass's UI |
