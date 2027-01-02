# Agent access — reuse for autofill, saving and creating logins

Status: proposal, 2026-12-20; P13–P17, P23 and P24 decided 2026-12-21;
the passkey section, revised after review the same day, needs its own
security review before implementation. **No code yet.**
**Not part of the agent-access decision.** Approving design.md and Modes A
and B does not approve anything here. This doc shows where the same pieces
lead, and carries its own decisions (P13–P17, P23, P24) and spikes (S7–S9,
S14–S16).

The pieces built for agent access serve more than agents:

- the Chrome extension, with native messaging and pairing (Mode A);
- the socket to the running app;
- the approval prompt, the matcher and the audit log.

This doc covers four uses:

- human autofill in Chrome;
- saving logins back into AuthPass from Chrome and macOS;
- letting an agent **create** a login without AuthPass returning its
  password;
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
| Matching | Base domain by default; warnings on untrusted iframes and http | People: exact host first, then the registrable domain in its own section, https only, a confirmation for a form posting elsewhere (P23). Agents: exact host, and no fill into a form posting elsewhere |
| Pairing | Key exchange, association named in the app | Key exchange plus a code derived from both keys, confirmed with Touch ID or the Watch |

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
| Approval prompt with Mac presence | for saves, and for agent fills | yes | for saves | same design, native UI | yes |
| `CredentialMatcher`, the shared TOTP utility | yes | no: updates compare the full origin against one stored url | yes | yes (already) | yes, to show existing entries in the prompt |
| Password generator | yes, for a new login | — | for generate-password requests | for generate-password requests | yes, once moved and extended (below) |

iOS gets the shared logic but none of the transport: its extension cannot talk
to the app ([research](../autofill/research.md)). iOS saving stays as
[decision 8 of the autofill plan](../autofill/plan.md) designs it: a staging
mini-kdbx that the app merges on its next open. P17 is a change to how that
merge treats edits.

## Agent tabs

One state underlies everything below. **The Chrome profile is what decides**
(P14): agents work in a separate profile, set up as the agent profile when
the extension is paired there, and **every tab in it is an agent tab**. In a
human profile, a tab also becomes an agent tab, as a supplementary safety
net, if any of these holds:

- an agent's fill or create request has targeted it, for the rest of the tab's
  life;
- a known agent integration declares it;
- the extension detects automation in it (spike S7; a supplement, never the
  only signal).

In an agent tab:

- there is no human fill UI;
- there are no save offers;
- every fill goes through the agent path (design.md), with a prompt and Mac
  presence, and only in the agent profile (below); an agent tab in a human
  profile gets no fills at all.

**The agent profile looks different**: the extension's icon carries a
distinct badge there, and its popup explains what the profile is for.
Setting it up is short: a new Chrome profile, the AuthPass extension and the
agent's own extension installed in it, paired with the agent role; sign-ins
in it persist like any profile's.

Agent fills work only in a profile paired with the agent role. A request
that targets a tab in a human-role profile is refused with `unavailable`
(reason `wrong_profile`), and that tab becomes an agent tab for the rest of
its life; the popup there says so (*The popup*).

A tab detected as automated with no paired agent and no opted-in database gets
no fills at all.

## Human autofill in Chrome

**The first feature that ships** (P16): the extension the autofill plan set
aside as "a separate project", filling logins for people. It answers issue
#41 (a browser plugin), including its request to pick an entry by hand
when the url does not match. It needs spikes S1
(macOS sandbox and native messaging), S9 (the popup's identity) and S11's
numbers for people's own logins, not S2, which concerns agents.

### What a person's fill checks (P23)

A person who picks an account in the popup is the judgement the agent path
lacks ("no human is judging the page", mode-a-trusted-fill.md step 4), and
AuthPass does not submit a person's fill: the person does. So human fills
keep the binding rules and relax the rules that exist only because nobody
is looking:

| Rule | Agent fills | Human fills |
|---|---|---|
| Origin | browser-reported, never the page's | same |
| Binding | documentId and the exact elements, invalidated when the page leaves | same |
| https | required | required; an http page gets the reason and the copy buttons |
| Form without `method`, or submitted by script | refused | **filled**: the person submits, and sees where |
| Form with an explicit `method="get"` | refused | a confirmation in the popup: "This form would put your password into the address" |
| Form posting to another origin | refused | a confirmation in the popup naming the target ("This form sends your password to auth.example.net"), remembered for that entry and target on this device |
| Frames | not in v1 | only a page embedded in pages of the same site (*Embedded sign-in forms*, below) |
| Matching | exact host | exact host first, then other logins on the same registrable domain (below) |

### Embedded sign-in forms

Some sites show their sign-in form in a frame from another of their own hosts.
App Store Connect embeds one from `idmsa.apple.com`. The rule for a person's
fill:

- The frame and every page above it, up to the top one, are https and have the
  same registrable domain by the public suffix list. Two customers of a shared
  host, such as `a.github.io` and `b.github.io`, are different sites.
- Everything else is refused: another site anywhere in the chain, http,
  `about:` and `srcdoc` documents, and a sandboxed frame with an opaque origin.
- The origin that is matched, approved, shown and saved is the frame's own.
  AuthPass also shows the top page if its origin differs.
- All of these origins come from Chrome (`webNavigation` and the message
  sender), never from the page. The extension signs them. AuthPass decides,
  because it has the public suffix list. The extension only skips frames that
  can't qualify.
- The request is bound to the document of the frame and of every page above
  it. It ends when one of them navigates, and Chrome reports the chain again
  before anything is filled.
- The toolbar looks at the top page first, then at the frames. It fills only if
  exactly one of the frames it can read has a form. A frame with
  `display: none` or a tiny one doesn't count. A frame that the page above hides
  in another way or moves out of view still does, because the document in the
  frame can't tell.

**Access.** A click in the toolbar gives the extension access to the origin of
the top page only, checked in Chrome 159. A frame from another host needs the
permission for that host. Without it, the extension opens its page and names
the hosts that the page embeds, if there are at most three. It leaves out those
that the page shows only in hidden, tiny or sandboxed frames. It can't know which
one has the form. It also doesn't know shared hosts, so on such a host it can ask
for access to another customer's page, which AuthPass then refuses to fill. The
person can let Chrome allow the hosts. They then also get the button in
login fields, and can be removed again in the extension's options. With access
to all websites, nothing more is needed.

**Older versions.** The origins above a frame are one more key, `above`, in the
signed request. AuthPass 1.10.0 refuses a request with a key it doesn't know, so
it never fills a frame without this check. Newer versions add `frames: true` to
the status reply. Without it, the extension asks for an update of the app. A
request from a top page has no such key and works as before.

**Clickjacking.** The page above can hide the frame, cover it or place it under
the pointer. It belongs to the same site, a click there only opens the chooser
in AuthPass, and the extension never submits. The page above can't read what is
filled into a frame of another origin. So a weak page on a site can at most
raise a request that names the frame's real origin, as it already can by
opening that page in a tab. A frame of the same origin gives nothing away that
the page above couldn't ask for itself.

**A hostile frame.** Somebody else can run a host of the site, such as a help
desk at `help.example.com`. Its frame in `www.example.com` can show a sign-in
form while the address bar shows the trusted page. AuthPass offers the logins of
`www.example.com` there only as those of another host. Before it fills one, it
names the frame's host as the one that gets the login.

A form with a user name that is already filled in gets only the password. The
extension never changes that name, and ends the request if it changes. It does
**not** tell AuthPass the name. That would send page content to the app for the
first time, for little: the person sees the user names in the chooser, and a
wrong choice puts a password of this site into the form of this site.

Chrome hides a login that it filled in itself until somebody uses the page,
checked in Chrome 159. Until then, both fields look empty, and a click in the
toolbar replaces the whole login, as it did before. A hidden password beside a
name that the site filled in counts as filled, because it may belong to that
name.

### Matching for people

KeePass databases are full of bare hosts and old `http://` urls, so exact
host alone would look like lost logins:

- for matching, the scheme of the entry's url is ignored, `www.` and the
  bare host count as the same host, and a non-default port must match;
- the popup lists exact-host matches first, then a separate section
  "**Other logins on example.com**" (registrable domain, with the
  public-suffix list's private section respected, so two sites on one
  hosting domain stay apart);
- choosing one from the second section asks "**Fill once**" or "**Always on
  this address**". *Always* adds the page's origin to the entry as an
  additional `KP2A_URL` field, the convention other KeePass clients read
  (issue #386 asks for a view of those), with Mac presence (P15). You
  started it, so it is not the page-initiated url widening that saving
  forbids. Android AutoFill follows the same rule since PR #509: an exact
  saved https host from a verified browser fills directly, anything else
  needs a one-time consent showing the requester, the site and the saved
  destination. The popup's wording follows that screen's;
- when nothing matches, "**Find in AuthPass**" opens the app's search. The
  app offers "Fill in Chrome", showing the page's origin next to the entry's
  url, for one fill. The search stays in the app, so no list of your
  accounts reaches the extension. It builds on the autofill mode of the
  password list that Android uses (reworked in PR #509), and PR #429 is the
  same idea for iOS;
- **field references** (`{REF:U@I:…}`, issue #220) are resolved by the app
  before a value is filled or copied, or the entry is refused with "This
  entry refers to another entry", never filled with the literal reference.

### The popup

The app lists accounts only to the extension's real toolbar popup, in a
profile paired with the human role. Chrome identifies the popup's document
(`runtime.getContexts` and the sender's `documentId`); an extension page
opened as an ordinary tab gets nothing (S9). Where a browser cannot identify
the popup that way (Firefox before 153, Safari), the account list stays in
the app until a trusted alternative is proven.

Each account row has:

- **Fill** (Enter on the preselected row);
- **Copy username**, **Copy password**, **Copy code**: the app writes the
  clipboard itself, so the value never passes through the extension and no
  page rule is bypassed. This is the way out whenever a fill is refused.
  **AuthPass does not clear the clipboard today** (issue #215; none of its
  copy actions clear anything), so clearing a copied password after a short
  time, and marking it as sensitive so clipboard history and Universal
  Clipboard skip it, is part of phase 1, shared with the app's own copy
  buttons (PR #483 adds `clipboard_utils.dart` for Android);
- **Fill code**, when the page has a one-time-code field, so a 2FA login does
  not mean copying the code from the app.

**Filling codes is built** for extension 0.7.0 and the AuthPass release after
1.10.0, in the app's chooser instead of a popup:

- The person chooses among the entries with a usable code. The checks are the
  ones for a password: the site, a confirmation of both addresses for an
  entry saved elsewhere, and presence as often as the person chose.
- This plan first offered a code only for an entry that was filled in the same
  tab. That rule is dropped. People also type their password, let Chrome fill
  it, or keep codes in a separate entry or database, and the rule would refuse
  all of them. It would also make the extension remember logins per tab. It
  added little, because the person picks the entry and AuthPass checks the
  site for every code.
- Only one field that the page itself marks as `one-time-code`, alone in its
  form. Not yet: a box for each digit, fields without the marker and Steam
  codes (issue #246).
- The app creates the code after the approval. If fewer than five seconds are
  left, it waits for the next one and says so.

Every refusal is one plain sentence in the popup naming the reason ("This
page is not https", "No login field found on this page"). The popup has a
state, with one action, for each common situation:

| State | Popup shows |
|---|---|
| App not running | "Open AuthPass" |
| Locked | "Unlock": quick unlock in the app, then focus returns to Chrome and the popup reopens (Chrome closes a popup when it loses focus) |
| Nothing matches | "No login for *host*", plus "Find in AuthPass" |
| Database not enabled for this profile | "*database* is not enabled for this Chrome profile", plus "Change in AuthPass" |
| App missing or too old | "AuthPass app not found" or "Update AuthPass", with a link |
| Agent profile | "This profile is set up for AI agents. Autofill for you is off here." |
| Agent tab in a human profile | "An agent used this tab. Open a new tab to fill." |

### Shortcut and field icon

- The keyboard shortcut opens the popup with the best match preselected, so
  the shortcut and Enter fill.
- The field icon on login fields opens the real toolbar popup when clicked
  (`chrome.action.openPopup()` from a trusted click, to be verified in S9).
  The choice still happens in browser UI, so the argument against an
  injected menu (below) is unchanged. It is rate-limited, and shown on every
  login field, matched or not, so the page cannot learn from it whether you
  have an account there. **If Chrome does not allow that, there is no field
  icon**: an icon that fills nothing is worse than none.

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

### Setup

One flow, started in the app, written down with S1 because S1 decides its
hardest step:

1. Install the extension from its store link.
2. Allow AuthPass to install the native-messaging host: a folder dialog
   opened already at the right folder, with one sentence explaining the
   click (the sandboxed app needs your grant to write there).
3. Pair: the code shown in both places, confirmed with Mac presence. The
   same step asks how often to check for Touch ID or the Watch before a
   fill (P24) and states the risk of *Never*.
4. Choose the databases this profile may fill from.
5. The profile's role is asked only when agent access is switched on;
   otherwise it is human.
6. **Pin the icon**: Chrome hides new extension icons under the puzzle
   menu, and an unpinned AuthPass has no visible popup or save badge. This
   step stays until `chrome.action.getUserSettings()` reports the icon on
   the toolbar, and it shows the shortcut actually bound
   (`chrome.commands.getAll`; Chrome drops a suggested shortcut that
   conflicts), with a link to `chrome://extensions/shortcuts`.

Every further Chrome profile, and Edge or Brave, is another pairing; the
wizard says so.

### Human fills and other processes (P24)

Without a check per fill, once the extension is paired, a process running
as you that reads the profile's pairing key and gets Chrome to talk to the
native host could ask for every password in the paired databases, with
agent access off. A coding agent with a shell on the same Mac is that kind
of process, **whether or not it is paired with AuthPass**, which is why the
defence does not depend on agent pairing. This is true of
extension-plus-native-host designs in general. Defences:

- the native host checks that its parent process is Chrome, signed by
  Google. That stops starting the host directly, not a relaunched Chrome
  with a changed profile;
- **a presence check before filling, by default on the first fill after
  15 minutes without one**, on every Mac with Touch ID or a paired Watch.
  The app keeps the time of the last check; a fill after the window first
  asks for Touch ID or the Watch. It is a setting under the browser
  extension, "**Ask for Touch ID, Apple Watch or your Mac password before
  filling in Chrome**":
  - *After 15 minutes without a fill* (default);
  - *Before every fill*;
  - *Never*, which shows the risk: "Any program running as you could then
    read passwords from the databases this browser may fill from."

  Loosening the setting needs Mac presence, so a program that can click in
  AuthPass cannot switch it off; tightening needs nothing. On a Mac
  without Touch ID or a Watch the check asks for the Mac's login password
  instead, with the same choices and default. That is weaker, because a
  program that knows the password can type it, but better than no check.
  It applies to a person's fills only and never approves anything for an
  agent. Setup shows the choice once, at the pairing step;
- the residual is stated in the pairing dialog, for people as plainly as
  for agents, and in the threat table below.

**Revised 2027-01-02, for the Mac only:** AuthPass now locks by itself after
15 minutes without input, on sleep and when the screen locks. Opening a vault
there also opens it for the browser, and the check before filling is a choice
which is off for new pairings. It asked a second time right after somebody had
opened the vault, which is hard over remote desktop, where Touch ID doesn't
work. The risk above exists while a vault is open. See
[auto-lock.md](../../authpass/docs/auto-lock.md).

## Saving back from Chrome

1. The content script notices a login being submitted, or a password change:
   a `new-password` field, or a changed `current-password`.
   - In an agent tab it notices nothing.
2. It sends the frame origin, the username and the password to the app,
   encrypted over the paired channel.
   - The form-action origin is used only to refuse a form that posts to another
     origin; it is never stored.
3. **The offer appears in the extension**, as a badge and in the popup, and
   as a notification from the app ("Save login for example.com?"), because a
   badge alone is easy to miss and invisible when the icon is not pinned.
   None of these opens an AuthPass window, which any page could otherwise
   raise; the notification leads to the save prompt only when you click it.
   Notifications are rate-limited per site. Offers are kept per tab, a page
   cannot block another tab's offer, and the app keeps a pending offer for
   ten minutes after its tab closes.
4. When you open the offer, AuthPass shows the save prompt:
   - **New login**: an entry for this exact origin, in a database and group you
     pick.
   - **Changed password**: only for an entry with the **exact origin** (scheme,
     host and port), shown as a diff. Password-change forms rarely carry a
     username, so the candidates are the entries at that origin with the same
     username, or whose stored password equals the submitted
     `current-password`, or the entry last filled in that tab; you pick.
     The password comparison happens in the app, and the prompt does not
     say why an entry is a candidate, so it never tells anyone watching
     that a stored password equals what the page sent. The old password
     goes to the entry's history: `kdbx.dart` records a revision before
     every change to an entry (`KdbxEntry.onBeforeModify`); whether the
     pinned release, 2.7.0, already does is to be confirmed.
   - **A save never adds a url to an existing entry.** Matching for updates
     compares the full origin against one stored url. It never uses the
     matcher, which ignores scheme and port, strips `www.` and can match the
     registrable domain. So `user.example.com`, or a second service on another
     port of the same host, cannot propose a change to the `login.example.com`
     entry. Several candidates are resolved by you in the prompt.
5. **Mac presence for every save** (Touch ID or the Watch), new or changed.
   "A click is enough" would let an agent that slipped past the agent-tab
   rule plant an entry with a password it knows. Without either, the save
   goes to your paired phone (design.md, P22); and in a human-role profile
   with agent access switched off, the database's master password may
   confirm it instead (P15), so a Mac without presence hardware can save
   before the phone approver exists. Never the Mac's login password.
6. The app writes through `KdbxBloc` as a normal save. The extension never
   writes the database, which keeps the autofill plan's rule that only the main
   app writes the main kdbx.

There is never a silent save, no standing grant covers writes, and offers are
rate-limited per site.

### Order for people

Decided 2026-12-26. The list above describes the last of three steps. Each one
is useful by itself and is released separately. None of them works in an agent
tab, and P15 applies to all of them.

**P15 is built with step 1.** `MacPresence.always` asks for Touch ID, the Watch,
Windows Hello or the Linux password before every save, also within 15 minutes of
the last check and if the person chose *Never*. This includes "New login" from a
login form and remembering a website. One check covers the save and the fill that
belongs to it. If access is locked, unlocking it is a check of its own. The
master password as a way out for a computer without any of these isn't built.

**Step 1. New login on sign-up forms.** Built 2026-12-28 for extension 0.8.0.
"New login" in the chooser of the app generates a password, saves the entry and
fills it in. The extension used to skip every form with a `new-password` field,
so many sign-ups didn't get it.

- The extension accepts a form with one `new-password` field, or two for the
  confirmation, and at most one field for the username. It refuses it if there is
  also a `current-password` or `one-time-code` field, even a hidden one. It
  doesn't guess: every password field needs the marker and has to be visible.
- It fills the username, the password and its confirmation, or nothing. The
  request names the field's `minlength` and `maxlength`, so AuthPass never saves a
  shorter or longer password.
- For these forms the chooser has only "New login". It never fills a saved
  password there. `Demo.allows` accepts nothing but the login that was just
  created.
- If the page has a username already, the extension sends it. AuthPass shows it
  as page-chosen text (below), saves it exactly like that, and it can't be changed
  there. This includes a username that a step before left in a hidden field. The
  extension refuses the form if hidden usernames differ from each other or from
  the one on display. Otherwise the person types it in AuthPass. This also happens
  if the form has no field for it.
- If there is a login for this website and username, AuthPass shows it and
  doesn't create another one. The same now applies to "New login" from a login
  form. It is checked again after loading a newer version of the vault. "This
  website" is the same host and port, with or without `www`. Updating the login
  comes with step 2.
- If the website goes away while AuthPass saves, the Chrome settings in AuthPass
  say that the login is saved but wasn't filled in. The window doesn't come to the
  front for that. The message stays until somebody had AuthPass in front with it.

The request is a step of its own, `new-login`, with a description of the form as
`options`. See `NewLoginForm` in `authpass/lib/browser/new_login.dart`.

What it doesn't do:

- A login or code form comes first, as before, also if it is in another frame than
  the sign-up form. If Chrome doesn't let the extension look into that frame, the
  sign-up form is used. Two forms with a new password are refused.
- A form to set a new password after a reset looks the same as a sign-up. If the
  login exists, AuthPass shows it and stops, until step 2 can update it. That
  needs the username, which the person may have to type.
- It looks for an existing login only in the vaults that Chrome may use. The
  username has to be the same including upper and lower case, as on Android.
- AuthPass doesn't learn whether the page took the login. If the form changed at
  the last moment, only the badge of the extension shows that nothing was filled.
  The login is saved by then, and asking again names it.
- A website can refuse the username or password after the login was saved. Asking
  again then names the saved login, whose password can be copied from AuthPass.

**Step 2. Save on click.** Extension 0.9.0. The person types a login and clicks
the AuthPass button or uses the shortcut before submitting. A compatible app
returns a single-use key in its sealed status reply. The extension encrypts the
login before the signed request leaves the browser. Older apps get no password.

- AuthPass opens with "Save this login", and a way to choose a saved login
  instead. If the page has a login that Chrome filled in, choosing comes first,
  as today.
- A new login is saved after the presence check. With the same username at this
  exact origin, the only choices are **Update password** and cancel. A second
  entry would only be hard to tell from the first one.
- On marked change forms, match the exact username or, when absent, the old
  password. Never infer the account from the last fill. If no entry matches,
  the change form cannot create a new entry. Android leaves these forms for later.
- No new permission is needed. The click gives access to the page, though not to
  a sign-in frame from another host (*Embedded sign-in forms*).

**Step 3. Offer after signing in.** The list above, as a switch that is off by
default. It needs access to the websites beforehand. The extension already has
an optional permission for that, for the button in login fields. Someone who
allowed websites for the button hasn't agreed to this, so it needs its own
switch. Turning it on asks for access to all websites, or uses the hosts that
are allowed already.

**For all steps.** An older app refuses a request with a step or key it doesn't
know. So the status reply has to say what the app can do, as with `frames`.
Otherwise the extension asks for an update of the app. Step 1 has
`newLogin: true`. The extension asks for the status before each such request, so
an older app never gets the username from the page.

**For steps 2 and 3**

- The extension sends a typed password to the app for the first time. It reads it
  only for a request, or when the form is submitted, and keeps no copy.
  [PRIVACY.md](../../browser_extensions/autofill/chrome/store/PRIVACY.md) and the
  answers in the Chrome Web Store have to say so before the release.
- The browser and [Android](../autofill/android-save-plan.md#writing-to-the-vault)
  share `LoginWriter` and `KdbxBloc`. A password update preserves the old
  password in history where enabled, avoids merging and rolls back on failure.
- An update is saved before the website accepted the new password. So it needs an
  undo, which puts the old one back from the history.
- If a login couldn't be saved, say so and keep it on screen, to try again or to
  copy the password.

### Remembering a website

A remembered website is stored in the entry and then counts as a match on
every device. The checkbox follows the same rule as on
[Android](../autofill/android-save-plan.md#websites).

- **Remember this website for this login** is offered only if the login has no
  website yet, or one on the same registrable domain. A website in a protected
  field counts too, although it isn't shown.
- Adding it is a save, so P15 applies. AuthPass asks once, before the fill.
- For another domain the primary action stays **Fill once**. Choosing it never
  saves an address.
- **Link this website…** opens a separate review for a top-level login on
  desktop. It shows a readable saved origin and the requesting HTTPS origin,
  warns about fake sign-in pages and explains the effect on other devices.
  Even a username-only fill links the entire login. Both websites share
  future password updates in the vault. Other clients may suggest passwords
  and codes for related hosts or different ports under their usual rules.
  **Link and fill** asks for fresh device authentication even if ordinary
  fills skip it. Embedded forms and requests for codes never offer this action.
- After sending the fill, AuthPass adds the origin to the first free
  `KP2A_URL` field, exactly as if the person had edited the entry. It keeps
  the original URL and every other field. A failed save leaves the extra
  address out. A change to the vault needs another review.
- AutoFill settings offers **Undo link** for the last successful link in this
  unlocked browser session, even if a later link failed. It asks for
  authentication again and removes only the field just added. Later, the
  person can remove that field by editing the entry.

`HumanAutofillMatcher.canRemember` has the checkbox rule, and
`KdbxBloc.addAutofillWebsite` checks it again before saving.
Names of apps don't count as a website. Any other text does, because a single
word can be the name of a computer at home.

The checkbox is not there for a login of the page around an
[embedded form](#embedded-sign-in-forms). It would end the question that names
the host of the form.

### Text the page chose

The username in a save prompt, and in a create prompt, comes from the page,
which means from the agent or the site. It is shown:

- on a single line, with a length cap;
- with control and bidi characters stripped;
- labelled "as entered on the page".

It is never used to label anything else in the dialog.

"New login" saves this name, so it must be the one that the page has. A name with
such characters or with more than 100 characters is refused instead of being
changed.

## Saving back on macOS

The macOS credential provider extension ([macos.md](../autofill/macos.md)) can
connect to the app through a second socket built from the same code:

- **Filling**: the extension opens the mirrored vault itself. The connection is
  for Macs without Touch ID, where you approve in the app. It may also hold the
  short unlocked time after Touch ID.
- **Saving**: macOS has no system save or generate-password requests (this
  answers spike S8). Only new passkeys are saved this way. The app writes them,
  and the extension starts the app if it is closed.
- **Who may connect**: the app checks the connecting process's code signature
  (team id and bundle id of the appex) before treating it as the macOS
  extension. Mode A's precondition already keeps the agent's shell off the
  socket; this check keeps any other local process off the extension's role.

A prototype showed that Flutter runs in a real macOS extension
([results](../autofill/macos.md#prototype-results)), so the extension does its
own matching and prompts. If a later version breaks that, it delegates both to
the app over this socket too.

## Creating a login for an agent

This was the original use case: an agent signing up for sites on your behalf.
AuthPass generates the password, fills it into the sign-up form and saves the
entry. AuthPass never returns the password to the agent; an agent that can
read the page can still read it there, as with any fill (design.md, P19).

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

   Mac presence (Touch ID or the Watch), or the phone (design.md, *Who
   approves what*).
4. AuthPass generates the password and **saves the entry before filling**, so
   a crash cannot lose a password the site may have accepted. The entry is
   tagged "unconfirmed". The agent's name goes into the local audit log, not
   into the KDBX file, which may sync to other devices (P6, P13). Until you
   confirm it, an unconfirmed entry is left out of ordinary matching, standing
   grants and save offers, so a registration the site rejected does not
   steer later fills. Unconfirmed entries are listed in the app under
   "**Awaiting confirmation**", with a badge. When an agent then asks to
   sign in there, the prompt offers the unconfirmed entry, labelled as
   such, with "**Confirm and fill**" under the same presence check (P13);
   the popup does the same for you. Confirming says the entry belongs, not
   that its password works: a login that then fails leaves a confirmed
   entry with a wrong password, so the entry keeps **Mark unconfirmed**
   in its menu, and the app shows the confirmation's date next to it.
5. The extension fills the password fields, with the same documentId and
   form-action checks as a login fill. The agent gets `{status: created,
   filled: ["new_password"]}` and submits the form itself.

Rules:

- **It creates only.** It never changes an existing entry, never adds a url to
  one, and never fills a `current-password` field.
- The tool result contains neither the password nor the entry's uuid. The
  page is the agent's, though: see the last point.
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
  the iOS extension or the create tool can share it. Two open bugs in it,
  issues #476 and #478 (fixes in PRs #477 and #479), are merged before
  the move, not carried along.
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

Part of this exists since. `AppData.passwordRecipe` has the settings, and each
chosen set appears at least once. `PasswordRecipe.generateForWebsite` leaves out
umlauts, uses only the symbols `!@#$%*?-_.` and respects the `maxlength`. "New
login" in the chooser uses it. Moving it and `passwordrules` are still left.

## Passkeys in Chrome

Chrome on macOS passes passkey requests to system providers, including AuthPass
([macos.md](../autofill/macos.md#7-chrome-on-macos-s15); tested in spike S15. Whether
anything tells Chrome profiles apart is still open). Where that is not available,
browser-extension
password managers step in front of the page's WebAuthn call instead;
KeePassXC-Browser does this with KeePassXC. AuthPass's extension can do the
same, and nearly everything it needs is already in this plan.
[passkeys.md](../autofill/passkeys.md) sets the order across platforms,
including the Windows system provider and Linux. Its
[section on Chrome](../autofill/passkeys.md#chrome-extension) is newer and wins
where the two differ: parent domains, the first passkey, and when Chrome takes
over.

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

Whether step 1 still works reliably in current Chrome is the first thing to
prove (spike S14): other managers report interception failing in recent
Chrome versions, and one installs a guard that rejects a later replacement.
Chrome's `webAuthenticationProxy` extension API is **not** an alternative. It
is meant for remote-desktop tools, its requests carry no tab, frame or
caller origin (so the origin binding below would be impossible), only one
extension can attach, and while one is attached Chrome's own passkey
handling is suspended, so step 4 could not work.

**Phase.** Passkeys are their own phase, after saving (P16): using them needs
the Touch ID prompt and the authenticator core, and creating them is a write.
Spikes S14 and S15 run first. If Chrome on macOS already reaches AuthPass
through the system's passkey providers (S15), people get passkeys in Chrome
from the macOS AutoFill extension with no interception at all, and the
extension path is needed only for agents and for Windows and Linux.

**Origin and matching.** A passkey is bound to a site, and here the binding
is AuthPass's job, not the browser's.

- The app builds the signed client data (`clientDataJSON`) from the origin
  Chrome reports for the sending document (`MessageSender.origin`, as in
  Mode A), never from anything the page sends: fields in the order WebAuthn
  fixes (type, challenge, origin, crossOrigin), `crossOrigin: false` and no
  `topOrigin`, since only top-level documents are served.
- The relying-party id must be that origin's host or a registrable suffix of
  it. This is checked by **its own component, written to WebAuthn's rules, not
  by the password `CredentialMatcher`**, which is deliberately lenient
  (bare hosts, `www.` stripping, registrable-domain matching) and would merge
  callers WebAuthn keeps apart. It may share the public-suffix data, with a
  defined update policy, and is tested on canonical domains, private and
  public suffixes, IDNs, an omitted relying-party id, subdomains and
  non-default ports. The relying-party id is a domain; the calling origin is
  the full serialized origin, and the two are never compared as if they were
  the same thing. Anything else, including sites that rely on Related Origin
  Requests (`/.well-known/webauthn`), is passed on to the browser rather than
  refused, so those sites keep working.
- Credentials are looked up by the stored relying party
  (`KPEX_PASSKEY_RELYING_PARTY`) equal to the requested id, and by credential
  id, never by the entry's url or by credential id alone. Discoverable
  credentials are also indexed by **relying-party id and user handle**, the
  pair WebAuthn treats as one account (*Creating a passkey*).
- WebAuthn lets `docs.example.com` ask for the `example.com` passkey. Whether
  the site accepts that is the site's decision, but which accounts exist
  would be visible before it decides, which matters where a parent domain
  hosts user-controlled subdomains. So a parent-domain passkey is offered to
  a different subdomain only under an explicit eligibility rule (in v1: the
  exact host the passkey was created on, or one you allowed in the entry);
  the prompt shows the full origin and the relying party as two distinct
  lines; and account selection stays private, on the human path too. On the
  agent path the entry must also match the exact host, as Mode A fills do.
- A phishing page gets nothing it could replay at the real site. Top-level
  documents only in v1, like fills; passkey calls inside frames are passed on
  to the browser.

**Acting as the browser's WebAuthn client.** Replacing Chrome's
implementation means taking over the checks Chrome makes, not only the
signature. Before implementation, a conformance checklist against WebAuthn
Level 3 (§§5.1.3, 5.1.4, 5.9) covers at least: a secure context; an active,
focused and visible document, rechecked when the answer is ready, not only
when the call arrives (Chrome's lifecycle report is a snapshot); Permissions
Policy (a document that disables `publickey-credentials-get` or `-create`
gets the browser's answer, never AuthPass's); the mediation modes supported;
the `AbortSignal`, the timeout and cancellation, so an outstanding request
never outlives its document; the caller's origin and the relying-party id
(above); and which extensions are supported. **Any case on the list that
AuthPass does not support is passed to the browser before an AuthPass
operation begins**, except in the agent profile, where it is refused instead
(below).

**One owner per ceremony.** `document_start` and the main world do not give
AuthPass exclusive ownership of `navigator.credentials`: another extension
may replace it too, and the function AuthPass saved as "the browser's" may
be another manager's. So: one ceremony at a time has one owner, chosen
before any prompt; cancellation and timeout end it exactly once; when
AuthPass cannot tell whether it or another integration owns the call, it
refuses rather than guess; and once a credential has been created or a
signature returned, the call never falls back to another provider.

**Only after you act, and on a surface the page cannot draw.** No AuthPass
window opens because a page called WebAuthn:

- the extension acts only on a call made with a user gesture (transient user
  activation, read in the content script, not from the page). That is a
  rate limit, not proof of intent: activation in an embedded frame also
  activates the top-level page, which can then call WebAuthn for something
  unrelated;
- the human chooser ("Use AuthPass" or "another passkey") is **not drawn in
  the page**, where a page could imitate or cover it. It is the extension's
  own browser UI (its toolbar popup or a side panel) or AuthPass's window,
  and only choosing AuthPass there brings up the AuthPass prompt. It **opens
  by itself** on the site's call (from the gesture), so pressing the site's
  passkey button visibly does something. The chooser also routes step 4;
- you can set it aside: "Always use the browser on this site", and a global
  setting "Offer AuthPass passkeys: always / only on sites I enabled /
  never". Interception stays off until the vault holds a first passkey,
  which tells a site one bit about you: whether this browser has AuthPass
  passkeys at all;
- nothing that depends on which credentials AuthPass holds (the chooser's
  contents, an error, a change of focus, a timing difference) happens before
  that deliberate choice;
- every refusal is `NotAllowedError` on the same schedule, and prompts are
  rate-limited per origin.

What a page can still observe is the residual a browser's own dialog has: once
you consent, a site can learn whether this browser holds a passkey for one of
its accounts (through `allowCredentials`). S16 tests `allowCredentials` and
`excludeCredentials` absent, empty, with unknown ids, with excluded ids, with
several matches, cancelled, and with no authenticator available.

Human and agent ceremonies are separate: the chooser above is the human
path; the agent path (*Passkeys for agents*) has no chooser and goes straight
to the approval prompt for a marked tab.

**Using a passkey (people).** The prompt names the site and the account;
Touch ID is the passkey's user verification, so AuthPass sets the "user
verified" flag only after it. The phone fallback of P22 does **not** apply
to passkeys: a remote approval on a phone that cannot see the page is not
user verification at this browser, so without Touch ID the call goes to the
browser. Whether the Watch counts is part of S16; until then, Touch ID only.
Several passkeys for one site get a picker. The
browser's autofill-style passkey offer (`mediation: "conditional"`) is left
out of v1, as the KeePass-family apps did: such calls go to the browser.

**Creating a passkey** is a write, so it follows *Saving back from Chrome*:
Touch ID for every save, never in an agent tab, never adding a url to an
existing entry.

- It **never writes into an entry that already holds a passkey**: the
  `KPEX_PASSKEY_*` fields hold one, and a page that leaves out
  `excludeCredentials` could otherwise replace your key and lock you out.
  Decided since: a new passkey always gets its own new entry
  ([passkeys.md](../autofill/passkeys.md#shared-core)).
- **One discoverable credential per relying-party id and user handle**, as
  WebAuthn models an authenticator. A username can change and the user
  handle is opaque, so the check is on the handle. When that pair already
  exists, AuthPass does not create a second, active credential beside it in a
  new entry, and does not replace it automatically: v1 refuses
  (`NotAllowedError`) and says why in the prompt. A deliberate replacement
  workflow, keeping the old key recoverable but inactive, is later work with
  its own review.
- **Order of the registration rules**: first eligibility (relying-party id,
  origin, the parent-domain rule), and nothing about matches is shown
  before it passes; then consent in the prompt; then, if the site listed a
  credential AuthPass holds in `excludeCredentials`, `InvalidStateError`,
  which takes priority over the duplicate-handle refusal above; only then
  the duplicate-handle check. Cancelling at any point is `NotAllowedError`.
- **Where a passkey was created** is stored as its own verified field when
  AuthPass creates it, and owner allowances for other hosts separately;
  neither is the entry's ordinary url, which anyone can edit. An imported
  passkey has no verified creation host, so it is offered to a different
  subdomain only after you pick it yourself in the prompt.
- The account name and display name come from the page, so the rules of
  *Text the page chose* apply.
- When the site lists a credential AuthPass holds as already registered
  (`excludeCredentials`), AuthPass answers `InvalidStateError` only after you
  confirm in the prompt, as WebAuthn requires, and `NotAllowedError`
  otherwise; an immediate answer would let a site test which accounts are in
  the vault.

**Passkeys for agents.** This is where passkeys help most. With a password,
the residual that remains (design.md, P19) is that an agent can read what was
filled and send it elsewhere, and a password does not expire. A passkey gives
the page no secret to read: the agent's browser receives a signature over one
challenge from that site. What the agent ends up with is the logged-in
session, as with any login method.

- **The agent announces itself; you approve when the site asks** (decided
  2026-12-21, after review). The agent first calls the fill tool with
  `passkey` as the field. That approves nothing: it only marks the tab as
  this agent's for passkeys at that origin. The tool answers `ready`,
  meaning no approval yet (design.md, *What the agent is told*).
- **The mark is narrow.** It belongs to one authenticated agent session, the
  current document (not just the tab), the tab, the origin, and a single
  pending operation. A second agent asking for a mark on the same tab is
  refused while one exists. The mark ends on any navigation (a new document,
  even at the same origin), on cancellation, when the agent disconnects or
  its task ends, after two minutes, or after one signature.
- The agent then presses the site's own "sign in with a passkey" button.
  When the site's `navigator.credentials.get` arrives from that document at
  the marked origin, the normal Mode A prompt appears at that moment, naming
  the agent, with Touch ID. The entry must match the exact host. Each call
  gets its own prompt; nothing is approved ahead of time, so there is no
  window for a later call to use. A second call while one is pending is
  refused.
- **In the agent's profile, nothing falls back to Chrome.** P14 keeps human
  AuthPass UI out of that profile, but Chrome's own handling, or a system
  provider behind it (S15), could still reach the same vault with a prompt
  that does not name the agent. So there, every call AuthPass does not serve
  (an unmarked tab, a conditional call, a frame, a relying-party id it
  cannot validate, an unsupported option) is refused with `NotAllowedError`,
  not passed on. AuthPass passkeys are offered in the agent profile only
  once S15 shows that no fallback route exposes AuthPass credentials or
  account names outside the agent policy; otherwise they stay off there.
- **Refusing intercepted calls is not enough.** A page that kept the
  browser's original function, or a frame the extension never runs in,
  reaches the operating system's provider directly. So the agent
  environment itself is gated: if the macOS AutoFill extension exposes the
  vault to Chrome (S15) and the system cannot tell the agent's profile
  apart, the agent runs in a genuinely separate environment (another macOS
  user, or a machine without the provider enabled), or the provider is off
  there. This is a deployment prerequisite for agents as soon as the vault
  is exposed natively, even before agent passkeys ship.
- **Before consent, the agent path shows nothing that depends on a match.**
  The agent ceremony has no chooser, so the prompt appears whether or not a
  credential matches, with the same timing (it says "no passkey" after Touch
  ID when there is none), or agent passkeys stay off for that site. The
  prompt coming to the front is the same residual as for fills.
- The audit log records each passkey call as the shared schema does: an
  authorization line for the prompt, and a delivery line when the signature
  was returned to the page (or a refusal as one line), linked to the
  mark.
- Creating a passkey for an agent is not offered: it would need the create
  flow's rules first, and a passkey the agent registers is one it can use
  again only through AuthPass anyway.

Two residuals, stated in the prompt and next to P19:

- **A passkey also confirms actions.** Sites ask for the passkey again before
  sensitive steps (GitHub's "sudo mode", payment or security changes), and
  AuthPass cannot tell that call from a login. Because the prompt appears
  when the site asks, it arrives at the moment of that step, but it cannot
  say which step it is. The prompt says so: "Let *agent* use your passkey on
  *origin* once, for whatever the site asks it to confirm: a sign-in, or a
  payment or security change."
- **The challenge comes from the page.** An agent that can script the page can
  call the replaced function itself with a challenge an attacker fetched,
  and hand the signature out. That gives the attacker **one assertion, for
  whatever operation the site or the page chose**: a sign-in, or a step-up
  whose effect lasts, such as a recovery change or a new access key. It is
  not a reusable secret, but it is not limited to one login either. No
  client can prevent it; it is inherent to WebAuthn. Passkeys remain better
  than passwords here, but "the agent gets nothing" would overstate it.
  Specialised transaction-confirmation ceremonies are left to the browser.

**What is hard:**

- Page script sees the replaced functions and can call them. That is the
  page's own passkey call, still origin-checked, gesture-gated and prompted. A
  page that keeps the original functions simply uses the browser's own
  passkeys.
- Other password-manager extensions replace the same functions, and at least
  one guards against being replaced: the loser may fail with
  `NotAllowedError` rather than just not being used (S14, and *One owner per
  ceremony* above).
- Passing as a real passkey provider takes more than signing: returning an
  object that behaves as a `PublicKeyCredential` (`toJSON`,
  `getTransports`), an AAGUID, and correct backup flags: **backup
  eligibility** is fixed for a credential's lifetime (AuthPass passkeys sync
  with the database, so set), while **backup state** can change and is
  reported per credential, set only from evidence that the database
  actually syncs; backup eligibility is kept as it was when a passkey is
  imported. `isUserVerifyingPlatformAuthenticatorAvailable` answers from
  the provider's own capability and readiness alone (the app paired and
  reachable, Touch ID available), **never from an account lookup**, which
  would tell the site whether you have a passkey there. When AuthPass
  cannot serve one, the browser's own answer stands, including a positive
  one, even though some sites then hide their passkey buttons.
  Spike S16.
- Site compatibility has a long tail: one KeePass-family app spent about a
  year on site-specific fixes. Spike S16.
- Interception needs a content script on every site in the human profiles, a
  larger Chrome Web Store review surface than fills on request (P8).
- If S15 finds that Chrome reaches the system's passkey providers, the
  system's sheet is a second route to AuthPass passkeys in the agent's Chrome
  profile, with a prompt that does not name the agent. The system does not
  say which Chrome profile asks, so unless S15 finds a way to tell them
  apart, AuthPass passkeys stay off in the agent profile (*Passkeys for
  agents*).
- The passkey design as a whole gets its own security review, against the
  conformance checklist, before implementation. It does not block password
  fills or saving.

## Writes: what is new in the threat model

Filling only ever reads the vault. Saving and creating write to it, and one
kind of write undermines the origin binding itself.

| Threat | Defence |
|---|---|
| **Widening an entry's urls.** Add `evil.example` to your bank entry, then request a fill there, which now matches | Saves and creates never add a url to an existing entry; updates match on exact origin and username only |
| An agent saving an entry with a password it knows | No save offers in agent tabs; Mac presence for every save; the master-password alternative only in a human-role profile with agent access off |
| **Create on a reset or change-password form** replaces an existing account's password | Refused when `current-password` is present; when an entry for this origin and username exists, the prompt offers only Deny; the prompt says it may replace a password |
| **Probing for accounts through create** (the agent picks the username) | The prompt appears whether or not an entry exists, and every refusal is the same `not_created` on the same schedule |
| Overwriting a password | Mac presence; exact origin, a candidate you pick; old value to history |
| Page-chosen text in a trusted dialog | Single line, capped, control and bidi characters stripped, labelled as page-supplied |
| A local process injecting saves | Saves come only over the paired, encrypted extension channel or from the code-signed macOS extension, and are prompted |
| A page faking submissions to spam prompts | Offers live in the extension, per tab and rate-limited; no AuthPass window is raised |
| An agent creating entries in bulk | Every create is prompted with Mac presence, rate-limited and audit-logged |
| An agent-made password the site rejected | The entry is tagged unconfirmed; you can see and delete it (P13) |
| A human-fill path used by an agent | No injected menu; agent tabs get the agent path; OS-level control remains (P14, S7, S9) |
| A process running as you takes the human extension's pairing key and asks for passwords | The native host checks that Chrome, signed by Google, started it; on Windows and Linux, a presence check on the first fill after 15 minutes without one (P24). On the Mac, AuthPass locks by itself and the check is a choice. **Residual**: a relaunched Chrome with a changed profile, while a vault is open or between presence checks; stated in the settings |
| A person's looser fill rules used against them (P23) | A cross-origin or `GET` form needs a confirmation in the popup naming the target; the binding rules are the agent path's. **Residual**: a person who confirms a lookalike target; the popup names it in full |
| A staged edit from the iOS or macOS extension merging silently | P17: staged edits to existing entries are shown as a diff at merge |
| A page asking for a passkey that belongs to another site | The relying-party id is checked, by a component of its own written to WebAuthn's rules (not the password matcher), against the origin Chrome reports, credentials are looked up by stored relying party, and the client data is built from that origin, never from the page |
| A subdomain asking for its parent's passkey | Allowed by WebAuthn, so it is offered only under an explicit eligibility rule, account selection stays private, the prompt shows the full origin and the relying party separately, and the agent path also needs an exact-host entry |
| A page raising AuthPass prompts, or probing for accounts | A user gesture is required, as a rate limit; the chooser is extension or app UI the page cannot draw or cover, and nothing credential-dependent happens before you choose there; uniform `NotAllowedError`; rate-limited per origin |
| A page or another extension where Chrome would refuse (Permissions Policy, inactive document, cancelled call) | A conformance checklist; anything unsupported goes to the browser before AuthPass starts (refused in the agent profile); one owner per ceremony, no fallback after a result |
| A page replacing an existing passkey through create | Never writes into an entry that already holds a passkey; one credential per relying-party id and user handle, so no second one beside it; `excludeCredentials` answered only after you confirm |
| An agent using a passkey without approval | Every passkey call in a marked agent tab gets its own prompt with Touch ID; nothing is approved ahead of time; the mark is bound to one agent session, document and pending call; in the agent profile, calls AuthPass does not serve are refused, never passed to the browser, and AuthPass passkeys stay off there unless S15 shows no fallback exposes them |
| An agent using a passkey prompt to confirm a payment or security change | **Residual**: AuthPass cannot tell a step-up call from a login. The prompt says the signature confirms whatever the site asks |
| An agent passing an attacker's challenge to the replaced function and handing out the signature | **Residual**, inherent to WebAuthn: one assertion for whatever operation the page chose, possibly a lasting step-up change, but not a reusable secret |

## Not covered yet

What users of other password-manager extensions will expect, and this doc does
not yet design:

- a "never offer to save here" list;
- HTTP basic-auth prompts;
- filling logins in frames from another site.

Settled since: TOTP fill for people, choosing among several accounts, the
locked and not-running states, and matching for people (*Human autofill in
Chrome*, P23); which databases human fills use is the extension's pairing
scope (mode-a-trusted-fill.md, *Pairing the extension*).

## Open questions

### Product decisions

- **P23. Rules for a person's fill. Decided after the final review: looser
  than the agent path.** A person who picks an account is the judgement the
  agent path lacks, and AuthPass does not submit a person's fill. So forms
  without a method, or submitted by script, are filled; an explicit `GET`
  form or one posting to another origin gets a confirmation in the popup;
  and matching shows the registrable domain in its own section after exact
  host matches (*Human autofill in Chrome*). Origin, binding and https stay
  as strict as for agents.
- **P24. A presence check for human fills. Decided after the final review,
  revised after the second Muse review: on by default wherever Touch ID or
  a Watch exists**, on the first fill after 15 minutes without a check,
  with a setting (after 15 minutes, every fill, never; loosening needs Mac
  presence), together with the native host checking that Chrome started
  it. The first version turned it on only while an agent was paired, but
  the risk is any process with a shell, paired or not. Without it, any
  process running as you that reads the pairing key could ask for every
  password silently. Revised 2026-12-23: a Mac with neither Touch ID nor a
  Watch asks for the login password instead of staying at *Never*, so
  Chrome can be paired there at all. Where either is set up, the password
  is never offered. Revised 2027-01-02: on the Mac, the browser follows the
  lock of AuthPass, which locks by itself. The check is off for new pairings
  unless somebody turns the automatic lock off.

- **P13. Unconfirmed entries. Decided 2026-12-21: the tag clears only by
  hand.** Saved before the fill and tagged unconfirmed. A submitted fill does
  not show that the login worked, so it cannot clear the tag. Revised after
  the final review: "by hand" includes **Confirm and fill** in a fill
  prompt, so an agent's natural next step after signing up (logging in) is
  one prompt, not a silent `not_filled`.
- **P14. Human fills while an agent is connected. Decided 2026-12-21: a
  separate Chrome profile for the agent.** Detection can never be
  complete: a tab a person used can be automated before the agent's first
  request, with no debugger attached, and a disconnected MCP server does not
  mean automation stopped. Agent fills work only in the profile paired for
  agents, which has no human fill UI, and human fills only in the others. The
  alternative, one profile for both with a biometric prompt for every password
  fill while an agent is paired, was not chosen.
- **P15. Save prompts. Decided 2026-12-21: Mac presence (Touch ID or the
  Watch) for every save**, new or changed. A click for new entries would let
  an agent plant an entry whose password it knows. Revised after the final
  review: on a Mac without either, in a human-role profile with agent access
  switched off, the database's master password may confirm a save, the
  same exception as for pairing the extension; otherwise such a Mac could
  not save at all until the phone approver arrives with the relay.
- **P16. Order. Decided 2026-12-21: human autofill first, then agent fills
  (Mode A), then saving.** Human autofill exercises the same extension,
  pairing and socket at lower risk and is useful on its own; agent fills then
  add only the MCP bridge and the prompt; saving brings the write risks and
  comes after both. Mode B follows, then passkeys (design.md, *Phases*,
  has the whole order). **Open since 2026-12-26:** whether the steps for people
  (*Order for people*) still wait for agent fills. They don't depend on them.
- **P17. Staged edits at merge. Decided 2026-12-21: shown as a diff.**
  **It depends on the kdbx merge being safe first.** Decision 8 applies
  staged edits "via the existing kdbx merge", and issue #439 records
  reviews that found silent data loss on several merge paths (kdbx.dart
  issues #22–#27, among them an unsaved local edit overwritten without
  history). Saving back from Chrome writes through `KdbxBloc` and does not
  merge, but the staging path does, so those fixes gate it. Plan
  decision 8 changes accordingly: staged edits from the iOS and macOS
  extensions to existing entries, including a passkey added to one, are
  shown as a diff at merge; new entries, with or without a passkey, still
  import silently. The diff offers **Apply** (the old value goes to
  history), **Keep as a separate entry**, **Discard** (with a confirmation,
  since the staged password may be the one the site now has) and
  **Later** (it stays staged). Several are handled in one list, values
  masked until revealed. A staged passkey is also checked by credential id
  and by relying-party id plus user handle across the staged and the open data,
  before it is offered and again at merge: a sync may have brought the same
  account in under another uuid. Conflicts are held for you to resolve,
  never imported as a second active credential. Who writes the identity
  store, what is offered while the app is not running, and removing a
  rejected staged passkey from it are specified with the plan's passkey
  phase, and prototyped (app terminated, sync conflict, stale
  suggestion).

### Platform spikes

- **S7. Automation detection in Chrome**: does `chrome.debugger.getTargets()`
  (its `attached` flag), or anything else, reliably show that a tab is driven
  by CDP or an agent extension? It cannot see OS-level control, and the flag
  reports a debugger, not an agent or the absence of a person, so it is a hint
  and never a security decision. And is the `debugger` permission's install
  warning acceptable? Also: does an open DevTools window set the flag? If
  so, a developer's own tab must not turn into an agent tab, or the popup
  must say why it did.
- **S8. macOS save flows**: answered. The system save and generate-password
  requests in plan decision 8 do not exist on macOS
  ([macos.md](../autofill/macos.md)).
- **S9. Popup reachability**: can a CDP client open the extension's popup page
  as a tab, and can the popup tell when it was not opened as the action popup?
  `runtime.getContexts` (Chrome 116) reports a `POPUP` context with its
  document, so the service worker can check who is asking. A real popup can
  still be clicked through desktop control, so this does not replace
  authorization.
- **S14. Passkey interception**: answered on 2026-12-27, it works in Chrome 159.
  The results are in
  [passkeys.md](../autofill/passkeys.md#chrome-extension). The question was: does a
  `world: "MAIN"`, `document_start` replacement of `navigator.credentials`
  still win in current Chrome, alone and beside other password managers'
  extensions? KeePassXC-Browser injects with a script tag instead; another
  manager's extension guards against later replacement, and Bitwarden's
  tracker reports interception failing in recent Chrome versions (issues
  20743, 20973). Can the content script read the gesture (transient user
  activation) reliably? Chrome's `webAuthenticationProxy` is ruled out
  (*Passkeys in Chrome*). With another manager installed: who owns a
  ceremony, how are cancellation and timeout seen, and can AuthPass tell
  when it is not the owner?
- **S15. Chrome on macOS and system passkey providers** (formerly also S6
  in design.md; the test is in mode-a-trusted-fill.md): does current
  Chrome on macOS pass passkey requests to third-party credential providers
  through the system? If so, the macOS AutoFill extension covers passkeys in
  Chrome, and the browser extension's passkey support can wait. It also
  decides whether AuthPass passkeys can be on in the agent profile at all:
  only if no fallback route exposes them there. Tested with the
  interception absent, the extension stopped, and conditional and framed
  calls.
- **S16. Passkey site compatibility**: a test list of real sites, covering
  sign-in and registration, discoverable credentials and a registration that
  replaces one, sites that call WebAuthn from a frame or rely on Related
  Origin Requests, conditional mediation, supported extensions, what makes a
  site accept the result as a platform passkey (`PublicKeyCredential`
  behaviour, backup flags, AAGUID, and how sites react when
  `isUserVerifyingPlatformAuthenticatorAvailable` reports the truth), and
  `allowCredentials` and `excludeCredentials` absent, empty, unknown,
  excluded, with several matches, cancelled and with no authenticator
  available. Also whether the Apple Watch may count as user verification.
