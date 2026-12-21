# Android autofill usability on the Galaxy A54

## Baseline results, 21 December 2026

See the [Android popup implementation plan](android-popup-plan.md) for
the proposed repeat login flow and its device acceptance tests.

**The biggest recurring cost is starting over.** With biometric storage
off, every offer led back to file selection, even with the vault open in
AuthPass. A manual account choice also leaves no hint for next time in
the current code. Prioritize the repeat login experience.

**Consent blocks testing that experience end to end.** All five account
taps across four requests failed before consent. No login finished.

### Device and method

- Samsung Galaxy A54 (SM-A546B), Android 17 (API 37), One UI 9.0
  (`ro.build.version.oneui=90000`), German UI, Samsung Keyboard 5.9.40.75,
  Chrome 152.0.7977.82. Initially Samsung Pass was preferred in Android
  and Chrome used Google.
- AuthPass 1.9.13+167 at `0857b7a8`, `playstoredev` debug with
  `lib/env/development.dart`, Flutter 3.50.3, locked dependencies and
  `autofill_service` at `24bf2c5`. Installed separately as
  `design.codeux.authpass.dev.debug`. Autofill debugging stayed off.
  No product edits, plugin experiment or desktop data in the measurements.
- Opened a disposable private KDBX directly at the unlock screen. One entry
  had URL `androidapp://app.a54fixture.one`, two had
  `androidapp://app.a54fixture.pair`, and one had `http://localhost`.
  No entry matched `app.a54fixture.none`. Used manual unlock throughout,
  deselecting biometric storage each time.
- Native fixtures used single-line Android EditTexts with explicit
  `username` (email input) and `password` (text password) hints. The
  split form put each on a separate activity. The extra-field form added
  `emailAddress` before the pair and numeric `smsOTPCode` after it.
  Chrome used local HTTP pages with `autocomplete=username` and
  `autocomplete=current-password`, together and on separate pages.
  Nothing was submitted. Checks used synthetic field state and focus.
- Counts below describe this walkthrough on one phone. They do not estimate
  prevalence across users. Each row gives the shortest observed path,
  expected outcome, failure and recovery cost.

### Repeat login priority

The goal for a return visit is to tap AuthPass, unlock if required and
see the right account without browsing files or repeating a search.
Keep a way to switch vaults and accounts.

1. **Get to the vault.** With one eligible vault, go directly to its
   unlock step. With several, offer a preferred vault and a switcher.
   The [file chooser](../../authpass/lib/ui/screens/select_file_screen.dart#L265)
   already attempts Quick Unlock. Test that path with an enrolled test
   vault before changing unlock behavior. The A54 baseline deliberately
   used manual unlock and cannot establish how often biometric users
   see the chooser. Check a still-open session separately from an
   explicit lock, timeout or process restart.
2. **Find the account again.** The [picker](../../authpass/lib/ui/screens/password_list.dart#L460)
   sends the selection and tracks an event. It saves no association.
   [Native matching](../../authpass/lib/autofill/android_autofill.dart#L104)
   already reads `androidapp://<package>` from the primary URL or a
   [`KP2A_URL*` field](../../autofill_shared/lib/credential_matcher.dart#L305).
   Offer **Remember this app for this entry** alongside consent for a
   known native requester without a web claim. With explicit approval,
   add an unused extra URL field to the writable vault, preserving the
   website and existing aliases. Explain that this edit syncs with the
   vault. Keep **Share once** available without saving. A remembered
   match still requires consent.
3. **Handle several accounts.** An app link finds all linked entries.
   To show the previous choice first, use a separate, removable preference
   scoped to the requester, vault and entry ID. Resolve it after unlock,
   recheck the match and keep other accounts selectable. Never associate
   a site with Chrome's package. A website preference should only reorder
   existing matches for a verified destination. Adding an HTTPS alias can
   change whether the [confirmation check](../../authpass/lib/autofill/android_autofill.dart#L157)
   runs.

The plugin finishes the activity when it returns a dataset. It provides
no proof that sign-in succeeded. Remember an explicit choice, never infer
success from a tap. Verify persistence across two requests, cancellation,
a read-only vault, failed save, a deleted entry and a change of account.
The persistence gap is a code finding. The consent error prevented a
successful second-login comparison on the phone.

### Ranked A54 findings

The table ranks observed failures by immediate impact and recovery cost.
File selection is the top recurring usability issue once consent works.

| Rank | Starting state and steps | Expected and observed | Frequency and recovery |
| --- | --- | --- | --- |
| 1. Consent blocks completion | With AuthPass enabled, tap the offer, open the recent vault, unlock and tap an account. | Expected a destination warning with Cancel and Share once. Got an unexpected error, `No MaterialLocalizations found`, with error-report actions. No consent or fill. | **5/5 selections**. One native match twice, second of two matches via search, manual search with no match, and Chrome HTTP. Dismissing and reselecting failed again. Back out and enter manually. No in-flow workaround found. |
| 2. Android setup can look complete while Chrome is off | Open a local vault, close the backup warning, enable AuthPass, then focus a Chrome login. | Expected a clear next step for the browser. The backup warning initially hid enablement. After Android setup the switch was on, but Chrome guidance was initially absent. Chrome offered no AuthPass on either field with Google selected. | One setup. Opening Chrome and revisiting AuthPass settings exposed the browser link. Changing Chrome's provider and restarting recovered the offer. Requires leaving the login. |
| 3. Offer on unrelated fields | On the extra-field form, tap Login, then Contact or Code. Also try Code first on a fresh activity. | Expected the login offer only on relevant fields. The same “Autofill with AuthPass” appeared on Contact and Code. **No wrong-field write was observed.** | Contact 1/1, Code 2/2 including fresh focus. Dismiss or focus Login. Potential disclosure makes the result path a priority to verify once consent works. |
| 4. Every request starts with file selection | Leave the sole recent vault open in the main app, invoke the offer, back out and retry. Compare with explicitly closing the vault first. | Expected the picker to retain the file choice or explain the unlock. All five offer launches opened the file chooser. The main app still showed the open vault when revisited. The closed-vault path looked the same. | 5/5 chooser visits, 4/4 continued visits needed manual unlock, one cancelled at chooser. No quick retry in this configuration. Repeated work even before selecting an account. |
| 5. Username step gives no help | Focus the sole username on the native or Chrome split login, hide the keyboard and tap again, then advance. | Expected username help. Neither first step offered AuthPass, even on retap. Both password steps did. | 2/2 first screens missed, 2/2 second screens offered. Enter the username manually and continue. Password-only completion remains unverified. |
| 6. No match looks like a recommendation | Use the unmatched package or Chrome HTTP, unlock and inspect the list. | Expected an explicit no-match message and destination. The generic selection prompt appeared above all four entries with neither. Searching also removed the target on a matched request. | 2/2 unfiltered lists. Search narrowed the native list correctly, but users must already know which account to choose. |

### Setup, cancellation and retry details

- From the vault list it took four taps to enable the service. Close the
  local-backup banner, tap **Aktivieren!**, select **AuthPass Autofill Debug**
  in Samsung's preferred-service picker and confirm **OK**. Android showed
  Samsung Pass as the previous choice. AuthPass returned to the list with
  the banner gone. Settings showed **Autofill aktivieren** on.
- Chrome's status query initially could not resolve the provider. After
  opening Chrome it returned 0. The English **Enable AutoFill in Chrome**
  row in German AuthPass settings opened the correct screen. From that row
  it took three taps including selecting the other service and restarting.
  The query returned 1 and the combined form offered AuthPass on Login.
  The offer itself was in English on both native and web forms.
- The shortest failed native attempt cost six actions plus typing. Tap
  Login, the offer, the recent file and the preselected biometric checkbox
  to turn it off, submit the password with Enter and tap the account.
  This crossed from the form to AuthPass and back on cancellation. Search
  was focused for matches. Typing filtered two matches to one. With no
  match, search took an extra tap. The first matched attempt took three
  Back presses from the error to the form. Back at the file chooser took
  one. In both cases Login remained focused, empty and offered a retry.
- All three native forms were empty on return from the error, including
  Contact and Code. Chrome took two Back presses from the error. Both
  fields stayed empty and Login retained focus. Retapping Login opened the
  keyboard without the offer. Switching to Secret restored it. Back then
  dismissed the offer while the keyboard stayed up. This retry difference
  was seen once.

### Separate test and source evidence

The existing widget test **native app ranks only its explicit package and
asks before sharing** passed. A scratch copy using the app's
`package:flutter/material.dart` import instead of
`package:material_ui/material_ui.dart` for the test host failed with the
same localization error. The stack led through
[`AndroidAutofillRequest._confirm`](../../authpass/lib/autofill/android_autofill.dart#L184)
to `material_ui`'s `showDialog`. The [real app](../../authpass/lib/main.dart#L448)
and [test host](../../authpass/test/autofill/android_autofill_test.dart#L127)
use different Material libraries. This explains why the test missed the
failure. Release behavior has not been measured.

Other source clues explain what to check next.

- [Password list](../../authpass/lib/ui/screens/password_list.dart#L1208)
  chooses the first available banner, backup first. It only filters for
  nonempty matches. [Preferences](../../authpass/lib/ui/screens/preferences.dart#L102)
  shows browsers reported disabled. The pinned plugin's
  `BrowserAutofill.queryStatus` omits unavailable results. The cause of
  the initially unavailable Chrome provider is unknown.
- The manifest gives each request its own activity and Flutter engine.
  That separation protects request identity. The walkthrough does not
  establish that reusing an unlocked session would be safe.
- In the pinned plugin, `FlutterMyAutofillService.onFillRequest` normally
  returns nothing without a recognized password. Otherwise it authenticates
  IDs collected across the structure. `AutofillServicePlugin.resultWithDatasets`
  initially assigns the username to focused nodes and then assigns values
  to heuristic matches. These are reasons to test field destinations.
  They do not establish which values Android would accept on this phone.

### First fixes to discuss

1. Align the dialog and test host with the app's Material library. Keep
   explicit consent. Recheck Cancel, Share once, Back and retry on device.
2. Before widening offers, verify exact field changes after consent on
   the extra-field form. Restrict offer and result targets together.
   Include a trusted HTTPS fixture and a release-like build in that pass.
3. Test Quick Unlock and the repeat login flow above. Start with a sole
   vault and an explicit, reversible native app link. Measure chooser
   visits, unlock prompts and searches on the second request.
4. Make Android and Chrome readiness visible together, including unknown
   browser status and a way to recheck. Keep setup accessible alongside
   backup advice. Show the requester and distinguish matches from manual
   search.
5. Evaluate username-only help on explicit focused fields after verifying
   target selection and retries.

**Remaining gaps.** Successful consent, consent cancellation, final value
placement, post-fill focus and keyboard, repeat successful login, biometric
unlock, trusted HTTPS, release builds and third-party production forms were
untested. No real account or vault was opened. Both local tabs were closed.
Chrome was restored to Google (state 0), Samsung Pass and the credential
provider settings matched their starting values, the port forward was
removed and the four temporary packages including the private vault were
uninstalled. The three original AuthPass installs remained.

## Original discovery brief

### What makes a login hard to finish?

Start with the unmodified app and its pinned plugin. Follow a person from
setup through their first login and a repeat login. Record where they
hesitate, get stuck, see the wrong suggestion or have to leave the app.
Rank the biggest problems by how often they occur, how much work recovery
takes and whether they risk sending a credential to the wrong field.

Use synthetic accounts and a disposable test vault. Keep the phone's
existing accounts, vaults, apps and settings intact. Record the Android,
One UI, keyboard, browser and AuthPass versions. Distinguish observations
on the A54 from code findings and desktop results.

### Walkthrough

1. Start from the user's current setup. Can someone tell which provider is
   active, enable AuthPass and tell whether the browser will use it?
2. Try a native app and Chrome. Compare a combined login with one that asks
   for a username first. Check when the offer appears, what it says and
   whether it stays available after dismissal or refocusing.
3. Try a locked and an unlocked test vault. Compare one matching account,
   several accounts and no match. Count taps, app switches, repeated unlocks
   and failed attempts. Check search, consent, cancellation and Back.
4. On return, inspect which synthetic fields changed, whether the keyboard
   and focus are useful, and whether the password step still offers help.
   Include a nearby unrelated email field and a one-time-code field.

For each reproducible issue, record the starting state, shortest steps,
expected and observed behavior, frequency, workaround and user impact.
Keep setup failures separate from field recognition, account selection
and returning the result. List untested cases explicitly.

### Leads to check after the baseline

- In the desktop Chrome S11 sample, five of twelve recognizable first
  screens had only an explicit username. Four of seven password screens
  lacked an explicit username token. Eight of twenty visits were
  inconclusive. The sample tells us which cases to try. It cannot tell
  us what an Android browser forwards in its autofill structure.
- In `deps/autofill_service` at `24bf2c5`, the service normally suppresses
  offers without a password. It also tests Android text variations as bit
  flags. Web email and ordinary web text share a bit with the password
  variation. Check the [Android input type definitions](https://developer.android.com/reference/android/text/InputType)
  when reproducing this. Avoid raw view dumps, which can include field values.
- A local plugin experiment at `73c8be9` compared the masked variations
  and restricted username-only offers to a focused, explicitly identified
  field. Its tests used mocked structures. It has no device validation
  and is outside the baseline. Determine the priority from the walkthrough.
