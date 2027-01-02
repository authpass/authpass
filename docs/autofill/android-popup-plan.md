# Android autofill from an open AuthPass vault

Proposal for the [Galaxy A54 findings](android-usability.md). The first
milestone is a repeat login while the main AuthPass app still has the
vault open. The phase 1 experiment is separate from the product.

## Integration status

The normal Android build now keeps the installed
`design.codeux.autofill_service.FlutterMyAutofillService` component. On API
31 and later the application supplies a handler before the plugin parses
the form. An unsupported request ends there, including when locked.
The host identifies itself to Dart as the launcher or the private picker.
API 26–30 and builds with `--dart-define=AUTOFILL_POPUP=false` use the
legacy flow. The development engine probe remains separate.

Open **Preferences** or **Set up autofill** in the login list. Android
provider selection and Chrome forwarding have separate status indicators.
Both refresh when returning from settings. If Chrome reports nothing,
the instructions and a manual recheck remain available.

**Show matching accounts** starts off. Search remains available during
reuse. Enabling previews allows up to two titles and masked usernames in
Android's dropdown. Turning them off invalidates active selections.
Android may still display an old label until it refreshes the form.

**Suggestions in the keyboard** starts off too. With it on, the same rows
appear as chips above the keys, if the keyboard asked for them. Tapping one
goes through the same checks as the dropdown. Android draws the chips, so the
keyboard can't read them. If there is not enough room, accounts are left out,
never Search. Each row keeps its dropdown version, which Android uses if the
keyboard supports no chips. Some keyboards ask for chips and don't show them.
That is what the switch is for. While it is off, Android still asks the
keyboard, because the service configuration is fixed, but AuthPass adds no
chips and Android shows the dropdown.

Checked with a debug build and synthetic logins on the Galaxy A54 with
Android 17 and Samsung Keyboard, on 26 December 2026:

| Case | Result |
| --- | --- |
| Switch off | The dropdown as before, 76 ms after the request |
| Open vault, previews off | One chip, **Search AuthPass**. Search, confirm and fill worked |
| Previews on, two matches in an app | Both accounts, and Search after scrolling the strip. Cancelling the second kept the chips and the empty form. Choosing the first then filled both fields |
| Chrome 159 over HTTPS, exact match | One tap filled only the login form. The new password field got no chips |
| AuthPass not running | **Unlock AuthPass** after about a second, then fill |
| Dark mode | Readable, with the logo in its own colors |

A request lasts 60 seconds, even with an open vault, but Android keeps showing
its rows. A tap on an old one continues with that login after a question, see the
[save plan](android-save-plan.md#1-old-suggestions). Checked on 27 December 2026
on the same phone, with rows older than a minute:

| Case | Result |
| --- | --- |
| Account chip, reuse time ended | Unlock, then the question for the tapped login, then both fields filled |
| **Unlock AuthPass** chip | Unlock, then the list with both accounts |
| Account chip, vault still open | The small question for the tapped login, without unlocking |
| Cancel, then tap the other old chip | The question for the other login, then both fields filled |
| Account in the dropdown, vault still open | The question, then both fields filled, with the username changed in the meantime |

The reuse time was also 60 seconds by default then, so an old row usually led to
the unlock first. Other keyboards and browsers and a release
build are untested.

The database's **AutoFill** switch excludes it from direct matches,
private search and automatic reopening in the picker. The legacy picker
also checks exclusions, including before handing credentials to Android.
Both pickers can read existing Quick Unlock credentials for eligible
databases. Only the main app can enroll or remove them.

Reading the shared Quick Unlock record can trigger biometric authentication.
After a successful read or write, the main app caches the enrolled local
file UUIDs in a dedicated directory in Android's private cache. The picker
skips the read if no recent files are eligible or every enrolled ID
corresponds to a known exclusion. Unknown IDs and missing or unreadable
cache data fall back to the normal biometric flow, so an upgrade or eviction
can cause extra prompts until the main app refreshes the cache. The
cache contains no credentials, names or paths. The picker still checks
each file's eligibility after authentication.

The exclusion belongs to the local file record. Selecting the same
Android document URI again keeps the record's UUID even if the cached
path changed. Opening a separate copy or removing the recent record can
give the database a new identity.

### Quick Unlock with mixed eligibility on the Galaxy A54

Only South had Quick Unlock enabled. With South excluded from autofill,
the minified development build went directly to the other vault's password
screen. A manual unlock and confirmation filled both expected fields.
With South included again and reuse set to **Ask every time**, the picker
requested a fingerprint, showed South's matching login and filled both
fields after confirmation. Excluding South again and stopping the app
process reproduced the direct password prompt on a fresh form.

### Integrated build on the Galaxy A54

The isolated development package first showed the legacy “Autofill with
AuthPass” action. An in-place upgrade to a minified release-mode build
kept the provider and the recent synthetic vault. Both APKs used the
same local test signing key and package ID. The upgrade used the regular
development entry point without a popup flag or production secrets.

| Check | Result |
| --- | --- |
| Live vault with default settings | Search AuthPass was the only row. Selecting Work and confirming filled both expected fields. |
| Enable account previews | Two masked accounts and Search appeared. Selecting Personal and confirming filled both expected fields. |
| Exclude the only open vault | Only Unlock AuthPass appeared. The excluded database was absent from the recent list in the unlock picker. |
| Include the vault again and switch previews off | Search alone returned on a new form. |
| Android selected, Chrome forwarding off | Preferences distinguished both states and the Chrome link opened its autofill settings. Chrome stayed off. |
| Restore Samsung Pass | Preferences refreshed to off. Android's provider chooser opened and backing out left the switch off. The backup warning and setup action were visible together. |

The offline fixture compared field values locally. The popup took 17 ms
for each successful fill request and 14 ms for the final search-only
request. These observations are not a latency distribution. The Play and
F-Droid merged release manifests kept one plugin service with the binding
permission. The rollback build compiled and its Play release manifest
omitted the popup application and activities. API 30 and 31 device checks
remain open.

### Integrated HTTPS and vault size on the A54

The Galaxy A54 (API 37, Chrome 159.0.8154.109) showed a dropdown on
**120 of 120 warm requests**. The slowest group had a 68 ms p95 against
the 200 ms service target. The first Chrome attempt outside those runs
returned the generic Unlock action at 421 ms, beyond the 300 ms budget.
The next fresh login offered both accounts. That run lacked stage timings.

| Client | Entries | Visible | Service median | p95 | Max |
| --- | ---: | ---: | ---: | ---: | ---: |
| Native login | 8 | 30/30 | 9.5 ms | 37 ms | 52 ms |
| Native login | 2,000 | 30/30 | 14 ms | 32 ms | 50 ms |
| Chrome HTTPS | 8 | 30/30 | 15 ms | 41 ms | 50 ms |
| Chrome HTTPS | 2,000 | 30/30 | 36.5 ms | 68 ms | 70 ms |

These are elapsed times from service entry through response preparation,
with nearest-rank p95. The native form separately measured focus to
Android's shown callback. The medians were 42 and 45 ms respectively,
with p95 of 95 ms for both sizes. Chrome visibility was checked by
window presence. Browser rendering latency was not measured. No new
launcher or picker attachment, file choice or repeat unlock was observed
during the four measured runs.

To reproduce, use the minified development build at `613ac048` with the
normal provider. Enable previews and five-minute reuse. Open only one
synthetic vault at a time. Both vaults had the same eight entries,
including two package matches and two exact HTTPS matches. The larger
vault had 1,992 unrelated logins before those entries. Restart AuthPass
between sizes. Warm up each client, then recreate the native login
activity or reload the [Mozilla test page](https://mozilla.github.io/form-fill-examples/password_manager/login_and_pw_change_forms.html)
and focus the two-field login's username 30 times. Count visible windows
and service outcomes separately. These runs used one unlocked session
per vault and a fixed device and test order.

The [explicit autocomplete form](https://mozilla.github.io/form-fill-examples/autocomplete-all.html)
and the placeholder-based login both offered the two expected accounts
and Search. The HTTP and different-host controls did not appear. Chrome
showed the chosen username and a populated, masked password. Registration
stayed empty. Focusing new-password produced no offer. Selecting a
different account for the password-only form left the first login intact.
No forms were submitted. The native fixture verified both values locally.
Private Search found the last of the 1,992 unrelated entries and cancelling
left both fields empty.

After force-stopping and reopening the test app to switch vaults,
Preferences once showed Android autofill as off while Android still had
AuthPass selected. A fresh native form offered matches and filled both
fields. Preferences showed the correct state on return without changing
providers. Recheck this first status query separately from matching.

### First request after Android freezes AuthPass

On the same A54, the explicit autocomplete page once showed **Unlock
AuthPass** even though the vault was still open. Opening the same page
again without bringing AuthPass to the foreground returned both accounts
and Search in 11 ms. The first Chrome request after enabling forwarding
took 19 ms, and the first after restarting AuthPass and manually reopening
the vault took 11 ms. Neither of those steps alone reproduced the issue.

To reproduce, use the minified development build at `37a409ea` with
previews, five-minute reuse and the eight-entry vault. Open the test page
without focusing a field. Keep the screen unlocked and wait until
`adb shell dumpsys activity processes <test-package>` reports
`isFrozen=true` for the test process. Substitute `design.codeux.authpass.dev`
for a standard `playstoredevRelease` build. The isolated A54 build used
`design.codeux.authpass.dev.debug` instead. Focus the username before
reuse expires. For the native control, wait on the home screen and then
launch the login fixture. Let Android freeze the process naturally for
each trial. Record the service outcome and check the visible rows.

| First request after freeze | Form ready | Call started | Callback | Service outcome |
| --- | ---: | ---: | ---: | --- |
| Chrome, explicit autocomplete | 117 ms | 118 ms | 284 ms | Accounts at 290 ms |
| Chrome, compact login | 15 ms | 17 ms | 84 ms | Accounts at 87 ms |
| Chrome, explicit autocomplete again | 66 ms | 67 ms | 367 ms | Unlock at 352 ms |
| Native login | 4 ms | 5 ms | 108 ms | Accounts at 111 ms |

Temporary timers measured cumulative elapsed time from service entry.
Form preparation includes browser verification. The service outcome
records response preparation, before Android draws the rows. On the
failed trial, browser trust took 4 ms. The service dispatched the lookup
with 233 ms left in its 300 ms budget. The callback arrived after the
fallback and was ignored. The compact and native warm retries took
17 and 21 ms respectively.

These four observations suggest a slowdown after a freeze across both
clients. They cannot establish the cause of the earlier 421 ms result
or estimate how often users will hit it.

### Separating Dart matching from dispatch

The same eight-entry vault and a fresh Chrome tab on the explicit form
reproduced the fallback. Android received the reply at 296 ms, leaving
4 ms for the remaining checks and row construction. The service returned
Unlock at 342 ms. Its scheduled timeout had not run when the reply came
in. The elapsed-time checks also enforce the deadline on the reply path.

| Chrome request | Into Dart | Dart handler (matching) | Back to Android | Service outcome |
| --- | ---: | ---: | ---: | --- |
| Before freeze | 12 ms | 1 ms (1 ms) | <1 ms | Accounts at 33 ms |
| After freeze | 3 ms | 25 ms (21 ms) | 2 ms | Accounts at 70 ms |
| After freeze | 22 ms | 63 ms (56 ms) | 15 ms | Accounts at 123 ms |
| After freeze | 62 ms | 174 ms (121 ms) | 32 ms | Unlock at 342 ms |
| After freeze, revised limit | 125 ms | 125 ms (115 ms) | 5 ms | Accounts at 377 ms |

Temporary test probes compared Android wall time with Dart timestamps
at handler entry and just before return, to about 1 ms precision. The
two transit intervals include channel encoding, decoding and scheduling.
A stopwatch inside the handler measured matching. All are elapsed times,
so a thread paused during matching also contributes to that column.
Service time additionally includes form inspection, validation and
response construction. No credentials or form contents were recorded.

### Lookup deadline after inactivity

The first eligible request in the process and the first after at least
30 seconds between eligible request starts get 500 ms total if the
current menu is valid beyond that deadline. When eligibility ends sooner
or at the same instant, retain the earlier 300 ms fallback so expiry
doesn't cancel the request during the extra wait. Repeated requests
also retain 300 ms. The gap is a proxy for possible suspension.
It allows a slow first response without adding a delay to fast replies.
The application retains one monotonic timestamp across service bindings.
Session validity, cancellation, screen lock and the one-second keyguard
retry remain independent of this limit.

The longer limit is 1.5 seconds since 2027-01-02. Reuse now lasts until
AuthPass locks by default, so the first request often finds a frozen process.
On the A54, a debug build which Android had frozen and compacted for 18 seconds
missed the 500 ms: Unlock came at 779 ms although the vault was open. The
measurements below are from before.

With the revised limit, a natural post-freeze Chrome reply at 354 ms
showed both accounts and Search. A separate native fixture delayed
delivery of its reply by 360 ms. The first request offered accounts at
455 ms. The immediate retry timed out at 300 ms and discarded the 371 ms
reply. After another gap a 570 ms artificial delay produced Unlock at
504 ms, and the 575 ms reply was ignored. The delays applied only to
the native fixtures. All test probes and delays were removed afterwards.

On the clean minified build, the native form offered accounts in 13 ms.
After Android froze the process, the explicit Chrome form showed both
accounts and Search with a service time of 354 ms. A subsequent compact
login took 14 ms. Selecting the first account filled its expected username
and a masked password, leaving registration and the separate password-only
form empty. Nothing was submitted.

## Phase 1 device evidence

**The paused engine answered real autofill requests. One Chrome request
missed the deadline.** Proceed with the live channel prototype, keep a
bounded fallback and investigate first-request latency before rollout.
The all-requests success criterion remains open.

On the A54 described in the [baseline](android-usability.md), a local
`playstoredev` debug build substituted a no-fill service. It checked the
client package, sent a sequence number to the launcher's existing Dart
isolate and finished with an empty response. Success required the same
engine registration, the echoed number, Flutter reporting `paused` and
the current bloc still reporting an open vault. The four-entry test vault
remained open throughout the two steady runs. No extra launcher or picker
engine attached during those runs.

| Steady background run | Paused replies | Median | p95 | Max |
| --- | ---: | ---: | ---: | ---: |
| Native login, fresh activity within the fixture task | 30/30 | 6.0 ms | 22.5 ms | 48.9 ms |
| Chrome, fresh local login page per focus | 30/30 | 8.6 ms | 17.2 ms | 26.5 ms |

These are elapsed times from service callback entry through the reply
check. They include no ranking, rendering, credential retrieval or fill.
The first Chrome request after switching providers timed out, recorded
at 358 ms against a 300 ms budget. Three additional Chrome requests after
roughly 25, 30 and 65 seconds idle succeeded in 27, 37 and 19 ms.
Overall Chrome returned **33/34** eligible replies. Neither client had a
cancellation or missing owner in the measured runs. No cause was isolated
for the timeout. The experiment intentionally kept pinging beyond the
proposed reuse window to measure liveness.

In a separate native control, restarting the entire fixture task between
trials gave 30/30 replies in a lifecycle state other than `paused`. These
are excluded from the steady runs. Test quick app switches explicitly.
Opening the fixture before unlock and again after closing the vault
returned `closed`. After force-stopping the isolated app, Android recreated
the service without a Flutter owner and the request returned `absent`.
Relaunching and unlocking restored replies. The first was transitional
and the next was paused. Screen-off revoked the registration's open flag.
The phone remained locked, so the first request after unlocking the
device was not tested. Restoring the original provider settings and
removing the test packages required no device unlock.

## Live popup trial on the Galaxy A54

**The A54 showed the popup on 30/30 native login forms. Selecting a
match in Chrome filled an exact HTTPS login without opening AuthPass.**
The initial test used Android API 37, a four-entry synthetic vault and
three isolated native clients. From `authpass/` build the API 31+ trial with

```sh
flutter build apk --debug --flavor playstoredev -t lib/env/development.dart --dart-define=AUTOFILL_POPUP=true
```

The [development service](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/PopupService.kt)
replaces the plugin service only in this build. Select **AuthPass Popup Dev**
on a test device. Open a synthetic vault in the launcher with one or two
entries linked to the client by `androidapp://<package>`. Within 60 seconds
of leaving AuthPass, focus a login form with explicit username and password
hints. The [Dart session](../../authpass/lib/autofill/android_popup.dart)
queries the live bloc and returns up to two labels. Selecting a native
row opens a protected Android dialog. Only **Share once** requests values.
No picker engine attached and no file selection or second unlock occurred
on the successful paths.

| A54 check | Observed result |
| --- | --- |
| Before unlock or no linked entry | No rows or filled values |
| Two linked entries | Two labels with masked usernames. The second row filled Beta's username and password |
| Contact, login, password and OTP | Starting on password and switching to login let Alpha fill only login and password. Contact and OTP stayed empty. Starting on contact did not reliably surface rows on later focus |
| One match | Cancel left both fields empty. Retrying the row and approving filled both. A password-only form received just the password |
| Reuse expired during confirmation | The dialog closed without a fill. Android still showed the row. Tapping it released nothing |

### Rechecking first focus

Two preliminary runs alternated taps on username and password on a
fresh form, starting with username. Each checked for the system window
one second after the tap. Both appeared to miss the first username offer.

| Run | Service offered rows | Window present | Service times in request order (ms) |
| --- | --- | --- | --- |
| Same task | 6/6 | 5/6 | 37, 14, 30, 31, 20, 22 |
| Via Home | 6/6 | 5/6 | 31, 7, 6, 6, 5, 5 |

The test dismissed an existing popup. A native fixture logged focus,
keyboard visibility and `AutofillManager.AutofillCallback` events. On a
fresh launch the username field took focus automatically and Android
reported the popup shown. Both rows were visible before input. Tapping
the focused field produced a hidden event and removed the window.
No service delay or retry was added.

To reproduce, start with a fresh launcher, unlock the seven-entry test
vault once and go Home. Recreate a native activity with two text fields
hinted `username` and `password` and two saved matches. Check the autofill
window after 550 ms. Tap username once only if the popup is absent, then
check again after 600 ms. After 15 launches touch blank space to switch
to touch mode. Repeat 15 times. Require a fresh shown event and a visible
window per activity. Record event times only, never view contents.

| Updated debug build | Shown and visible | Median | p95 | Max |
| --- | --- | ---: | ---: | ---: |
| Username focus to Android's shown event | 15/15 automatic + 15/15 tapped | 55.5 ms | 176 ms | 350 ms |
| Service lookup and response preparation | 30/30 offers | 11.5 ms | 28 ms | 116 ms |

This measures 30 forms in one unlocked session, including one cold first
lookup. It cannot establish reliability across 30 separate unlocks.
A previous 401 ms service timeout remains unexplained.

### Chrome over HTTPS

Use Chrome's other-provider setting and synthetic entries only. The vault
contained two entries for `https://mozilla.github.io`, plus HTTP and
different-host controls. Only the two exact matches appeared. No forms
were submitted. The displayed username and populated, masked password
were checked on screen. Chrome kept the actual password hidden.

| Mozilla test form | Observed on A54 |
| --- | --- |
| [Login with both autocomplete tokens](https://mozilla.github.io/form-fill-examples/autocomplete-all.html) | Focusing username showed both rows. Choosing the second filled both login fields. The adjacent registration form stayed empty. |
| [Login with a username placeholder](https://mozilla.github.io/form-fill-examples/password_manager/login_and_pw_change_forms.html) | Originally only password got an offer and filled. With the new rule, username showed both rows and choosing the first filled both fields. |
| Password-only login on that page | Choosing the second account filled just that form's password. The first login retained its original selection. |
| Registration on that page | Focusing new-password returned no offer. |

All three successful selections on the updated build returned directly
to Chrome. Service times were 34, 30 and 26 ms respectively. There was no
confirmation dialog, picker engine, file selection or additional unlock
within a session. This was a functional check on two pages. A larger
browser latency run is still pending.

The [field plan](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/PopupPlan.kt)
only infers an unmarked username on a verified HTTPS document with two
eligible HTML inputs and an explicit current password or an accepted
[unmarked one](#login-forms-without-autocomplete). It requires a username
prediction, or a name, id, label or placeholder that is exactly `username`,
without a conflicting prediction. Explicit competing hints take precedence,
but `on` and `off` are not hints.
The same scope and field IDs must pass again on selection.

### One-time codes (TOTP)

A form can have a plan for a login and another one for a code (`codePlan`). The
focused field decides which one gets the rows, and no answer contains both. The
website and the browser are checked in the same way as for a login. The
[rule for code fields](rules.md#code-fields) says which fields count.

- Any entry with a token that AuthPass can fill is offered, even without a password.
- The code is made after the tap, and after the question if there is one.
- The question never offers to allow a login or to add a website to it.
- Flutter and React Native mark every field for a code as `smsOTPCode`. So the
  rows also appear at a field for a text message, where they don't help.

Checked on 2026-12-31 with debug builds (787a9edeb, for Chrome f9614fb92), a test app
and synthetic logins on the Galaxy A54 with Android 17. In Chrome, AutoFill with
another service was on:

| Check | Observed result |
| --- | --- |
| App with a field `2faAppOTPCode`, open vault | The login saved for the app and Search. After the question, the field had the right code. |
| Same field, AuthPass closed | Unlock, then only the matching login. After the question, the right code. |
| Search | Listed the logins with a code and left out the one without. |
| Field with the id `cvv_security_code`, six boxes, field masked as a PIN | No offer (`unsupported`). |
| Chrome 159, page with only a code field | The login saved for exactly this website and Search. The login filled the right code without a question. |
| Chrome, login of another website through Search | After the question, which showed both websites, the right code. |
| Chrome, code field in a form of its own next to a login form | The code at the code field, username and password at the login. |
| Chrome, field with the name `cvv2_verification_code` | No offer (`unsupported`). |
| Firefox 162.0.2, page with only a code field | No request. With few exceptions, Firefox only reports forms with a password field, see [its source](https://github.com/mozilla-firefox/firefox/blob/main/mobile/shared/actors/GeckoViewAutoFillChild.sys.mjs). |
| Firefox, code field in a form of its own next to a login form | A request at the login, none at the code. |
| Samsung Internet 31 | No request, as for logins. |

Not checked: Brave and Edge, and a login that was set to "Always allow".

### Login forms without autocomplete

Many login pages, such as this
[test login](https://the-internet.herokuapp.com/login), do not say what their
password field is for. The browsers report that differently:

| Browser | Password field without `autocomplete` |
| --- | --- |
| Chrome, Brave, Edge ([source](https://github.com/chromium/chromium/blob/main/components/android_autofill/browser/java/src/org/chromium/components/autofill/FormData.java)) | No autofill hint. AuthPass sees the type `password`, the name, id, label and placeholder, and what the browser thinks the field is. |
| Firefox ([source](https://github.com/mozilla-firefox/firefox/blob/main/mobile/android/geckoview/src/main/java/org/mozilla/geckoview/Autofill.java)) | Always the hint `password`. Firefox also picks the username field itself. |

So the field plan already accepted these forms in Firefox, but it rejected them
in Chromium browsers. It now accepts an unmarked password there too, if all of
this is true:

- It is a verified browser with one HTTPS site, as for any other login.
- The request has one form, one password field and at most one other field. Hidden
  and disabled fields count. Checkboxes and buttons do not.
- The password has no `autocomplete`, or only `on` or `off`. The browser has no
  guess, or guesses an existing password.
- The other field is a text, email or phone field. Its `autocomplete` is empty or
  says username, email or phone. The browser does not take it for a one-time code
  or part of a credit card.
- No name, id or placeholder contains an English word for registration, for a new,
  repeated or changed password, or for a code. The name of the form counts too,
  except for "new", because Ruby on Rails calls its login form `new_user`.
- No label describes a new or repeated password or a one-time code. Other words in
  a label do not count. Without a real label, Chromium takes the text around the
  field, and in a login that includes links such as "Register", "Reset password" or
  "Sign in with a code".

A password field without a hint in a native app still gets no offer.

**What this cannot detect:** a registration or reset form with a single password
field, no `autocomplete`, no guess from the browser and no telling name looks the
same as a login. It gets an offer, as it already does in Firefox. Nothing is filled
until the user picks an entry. A direct match only goes to the site it is saved
for, and any other entry still needs **Share once**.

If the other field is not recognized as the username, only the password is filled,
and the offer only appears on the password field.

Checked on the A54 (API 37) on 2026-12-24 in Brave 1.101 with **Autofill using
another service** on. This was a `playstoredev` debug build with one synthetic
entry. No form was submitted.

| Form | Result |
| --- | --- |
| [Test login](https://the-internet.herokuapp.com/login) | Offered on both fields. Search and **Share once** filled the username and password. |
| [Login without a form element](https://practicetestautomation.com/practice-test-login/) | Offered on the username. |
| [Login with an email field](https://automationexercise.com/login) | Offered on the password only. |
| [ParaBank](https://parabank.parasoft.com/parabank/register.htm), login box | Offered. The first version of the rule rejected it because its label contains the link "Register". |
| ParaBank, registration with two unmarked passwords | No offer |
| [Mozilla's forms](https://mozilla.github.io/form-fill-examples/password_manager/login_and_pw_change_forms.html): registration, password change and five passwords | No offer on any field tried |
| Mozilla's login with `current-password` | Offered, as before |

The fill in Brave was done with the first version of the rule. After the change for
labels, all of these forms were checked again for an offer.

The final version was checked in Chrome 159 in the same way. All forms in the table
gave the same results, except that the login with an email field was a
[different one](https://qa-practice.netlify.app/auth_ecommerce), because a consent
dialog covered the first. The test login was filled with username and password.
A [login with a field named `userName`](https://demo.guru99.com/test/newtours/) also
got an offer.

Only unit tests cover a label that mentions a code, `autocomplete="off"`, one-time
codes and a registration form with a single unmarked password. Edge was not tried.

### Firefox on the Galaxy A54

Play build 2468 returned `unsupported` on Firefox 162.0.2 (API 37).
Restart Firefox **after** selecting the provider or updating its
configuration. A running browser initially worked and masked the failure.
With Android reporting `mCompatMode: true`, an isolated minified build
received 14 forms on Mozilla's combined page and no eligible login fields.
Even the standalone login had no eligible fields. Temporary counters
confirmed the browser signature passed. No field contents were logged.

[GeckoView](https://github.com/mozilla-firefox/firefox/blob/main/mobile/android/geckoview/src/main/java/org/mozilla/geckoview/Autofill.java)
uses the focused form when available and otherwise supplies the full tree.
The [API 31+ popup configuration](../../authpass/android/app/src/autofillPopup/res/xml-v31/service_configuration.xml)
omits stable Firefox from the plugin's compatibility list. After restarting
Firefox, Android reported `mCompatMode: false`, and the same login request
contained a single form and one HTTPS origin. Field and origin checks
are unchanged. API 30 and popup-disabled builds use the plugin resource.

Use two synthetic accounts for `https://mozilla.github.io`, previews on
and five-minute reuse. Do not submit the forms.

| A54 check | Result |
| --- | --- |
| [Combined forms](https://mozilla.github.io/form-fill-examples/password_manager/login_and_pw_change_forms.html), focus the login username | The clean minified development build offered Unlock in 7 ms. Unlocking the test vault and selecting WebAlpha filled the login pair. |
| Restart Firefox within reuse and focus the login password | Both accounts and Search appeared in 80 ms. Selecting WebBeta filled the expected username and a masked password. Adjacent forms stayed empty. |
| [Unrelated login](https://the-internet.herokuapp.com/login) during reuse | Only Search appeared (37 ms). |
| [Explicit autocomplete](https://mozilla.github.io/form-fill-examples/autocomplete-all.html) and registration control | On the diagnostic build, focusing current password offered both accounts and Search. Selecting WebAlpha filled the pair. The combined page's new-password field received no offer. |

### Other browsers with release build 2602

Checked on the A54 on 2026-12-24, on the
[explicit autocomplete](https://mozilla.github.io/form-fill-examples/autocomplete-all.html)
login form. Every fill ended with **Share once**, because the test database had no
entry for that site. Brave got there through Search, Firefox through Unlock.
Chrome was not tested again with this build, see [above](#chrome-over-https).

| Browser | Result |
| --- | --- |
| Firefox 162.0.2 | Unlocking and choosing an entry filled username and password. |
| Brave 1.101 with **Autofill using another service** | Filled username and password. The registration form stayed empty. |
| Brave 1.101 with its default setting | No offer. |
| Edge 159 | `unsupported`. Edge has the same setting, but it was off again after both attempts to switch it on and restart. |
| Samsung Internet 31 | Android recorded no autofill request for AuthPass, even after a restart. The browser has no setting for another service. |

In Brave, a [login form without autocomplete tokens](https://the-internet.herokuapp.com/login)
got no offer (`unsupported`), although Firefox offered Search there in an earlier
check. Build 2602 rejected a password field without a password hint. Version 1.9.14
accepted any password field. The field plan now accepts
[such logins](#login-forms-without-autocomplete) too.

### Search AuthPass in the open vault

The Search branch extends the [popup trial](https://github.com/authpass/authpass/pull/525).
Use the same debug flag. A supported login with a live session now gets
**Search AuthPass** after any direct matches, even when there are none.
Only that action opens the [protected search window](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/PopupSearch.kt).
Search leaves the receiving app and, for browsers, the HTTPS origin visible.

The existing launcher isolate searches eligible open files like the list of
the app, with the same setting for where to look. A blank query lists nothing.
Results show whole titles and usernames, see
[names-in-suggestions](rules.md#names-in-suggestions). The window shows at most
ten choices and up to three sanitized destinations per entry. Results which look
the same get a number. It asks for a narrower query if there are more. The
system dropdown never receives the query or manual result labels.

Every manual choice needs **Share once**, even in Chrome. The confirmation
shows the selected entry's saved destination separately from the recipient.
Only the selected fields are resolved. Query changes retire old choices.
Cancel drops private results and preserves a live menu for retry. Session
expiry dismisses the window. [Search alone](https://github.com/authpass/authpass/pull/526)
never writes a new account association.

| A54 check with synthetic data | Result |
| --- | --- |
| No linked login | Only Search appeared. Searching for Solo and approving filled the expected username and password in the native client. |
| Two linked logins | Search appeared below both previews. A nonexistent query showed an empty state. Cancel left the form empty. |
| Chrome on the Mozilla HTTPS demo | Search appeared below both exact matches. Choosing Solo, saved for a different site, showed both origins before approval. Chrome displayed the expected username and a masked password. The form was never submitted. |
| Session expired with two results visible | The window closed and both fields remained empty. |

No second Flutter engine attached during these tests. On the first build,
focusing the search box triggered an autofill request that dismissed its
own window. The service now ignores AuthPass requests before invalidating
the current menu. Keep this check when integrating the plugin.

The Search branch alone has no locked fallback. A user-facing preview
switch remains open. Samsung Pass and Chrome's original Google autofill mode
were restored. The temporary packages were removed and existing installations
preserved.

### Remember a manual choice in a native app

**Always allow** replaced this on 27 December 2026, see the
[save plan](android-save-plan.md#2-always-allow). The link is still written as
described here, but the app can also fill without a question.

[PR #528](https://github.com/authpass/authpass/pull/528) adds **Remember this app for this login** to
the confirmation after Search. The box starts unchecked. Selecting it
changes **Share once** to **Share and remember**. Future suggestions still
require confirmation. A package name alone cannot prove who signed the app.

The launcher derives the link from the native request. It never accepts a
destination from search text or a result row. Web requests, existing matches
and sources that report no write support get no checkbox. A dirty vault,
pending form, active save or pending reconciliation also suppresses it.

Android sets the fill result first. A separate one-use request rechecks the
live entry and saves `androidapp://<package>` in the first free `KP2A_URL`
or numbered alias. The edit syncs with the encrypted vault. To forget the
app, remove that extra field and save. No website, original URL or existing
alias changes. Each login can have its own link. Preview limits and ordering
still apply. Android reports no sign-in outcome.

On a save error AuthPass removes the pending alias from the live entry if
it is unchanged and warns the user to check the vault. A remote provider
can lose its response after writing. The trial never retries or resolves
a storage conflict in the background.

| A54 check with a synthetic vault | Result |
| --- | --- |
| Remember Solo in an app with no matches | Both fields filled. After process restart and unlock, Solo appeared above Search. Selecting it required confirmation and filled both fields. |
| Check Remember for Alpha, then cancel | Both fields stayed empty. The next popup still offered only Solo and Search. |
| Share Alpha once | Both fields filled. The next popup still offered only Solo and Search. |
| Remember Alpha too | Both fields filled. A new request offered Alpha, Solo and Search. |
| Remove write access from the test file and remember Beta | The local source still advertised write support. Android denied the write. Both fields filled and Beta stayed out of the next popup. The transient warning was not independently verified. |
| Restore access, reopen and remember Beta | Alpha and Solo survived reopening. The next popup showed Alpha, Beta and Solo after both fields filled. |

With three matches, Samsung originally displayed three rows of a four-row
scrollable list. **Search AuthPass** fell below the fold.

#### Compact dropdown and private search on the A54

The dropdown now shows at most two suggestions with the AuthPass key
and a separate search action. Search uses the same row layout with
icons for apps and websites. The offline Trail fixture had three linked
accounts and a fourth login saved for a website. In a disposable build
that allowed screenshots of the selection dialog, the A54 showed both
accounts and **Search AuthPass** above the keyboard without scrolling.

- Choosing Work from the second row and confirming filled both fields
  with the expected values. Searching for the third linked account,
  Hiking, and confirming also filled the expected pair.
- Searching for Trail showed Personal, Work and the club website.
  Checking **Remember** changed the action to **Share and remember**.
  Cancelling left both fields empty.
- After stopping the background process, Android offered only **Unlock
  AuthPass**. No label, package or account count appeared in the row.

Larger font sizes, landscape and other Android skins remain unverified.

### Locked vault fallback

[PR #530](https://github.com/authpass/authpass/pull/530) extends #528 under
the same development flag. On API 31+
the [service](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/PopupService.kt)
first checks the form. A supported request without a usable launcher session,
including one that misses the [lookup deadline](#lookup-deadline-after-inactivity), gets **Unlock AuthPass**.
The label is built from the English ARB so the service can display it before
Flutter starts. Unsupported forms, a locked device or profile, and cancelled
requests get no offer. A late reply cannot replace the generic row.

Tapping the row rechecks the token, requester, web scope and field IDs.
Only then does the [private picker](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/PopupUnlockActivity.kt)
start a Flutter engine. It receives no form tree. Quick Unlock runs first.
If it opens no eligible vault and exactly one recent vault is eligible, AuthPass
opens its password screen. Back reaches the chooser. Otherwise the user
can select a file. The generic row expires in 60 seconds. Tapping gives
the picker two minutes to finish. Screen off or a new request revokes it.

The Flutter picker uses the same Material library as the app for consent.
It checks the selected entry is still live in an eligible vault, then sends
only the requested values to Android. The same ephemeral dataset builder
is used for warm and cold fills. The picker closes after sharing and its
vault does not become a reusable launcher session. **Remember** remains
available only in the live launcher's native Search window.

| Galaxy A54 with synthetic data | Result |
| --- | --- |
| No recent files | One generic row. The picker started only after a tap. Back left the form empty. |
| Process stopped, one recent vault | Tapping opened its password screen. Unlock showed the two linked entries. Cancelling Beta and choosing Alpha filled both expected fields. |
| Warm launcher and then expired launcher | Direct Beta filled both fields. After 60 seconds a new password-only request offered unlock and returned only Beta’s password. |
| No app link | Manual selection of Solo showed both the requesting package and saved HTTPS origin. Share once filled both fields. |
| Chrome, Mozilla HTTPS demo | Unlock showed the two site matches. WebBeta filled its username and a masked password. Adjacent forms stayed unchanged. Nothing was submitted. |
| Username-only native form | No offer. |

These runs used manual passwords. See the reuse tests below for biometric
Quick Unlock and screen locking. Multiple recent vaults and a forced lookup
timeout still need device coverage. The sole-vault rule, disabled vaults,
deletion during consent and password-only release have automated coverage.

### Reuse after a successful fallback

[PR #532](https://github.com/authpass/authpass/pull/532) keeps the picker's
Dart isolate available for 60 seconds from the first fill result.
The picker window closes normally. Its
[Flutter fragment](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/PopupUnlockActivity.kt)
removes the original result handler and transfers the engine to
[PopupApplication](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/PopupApplication.kt)
only if that result is still current when the fragment detaches. Back,
cancellation, an intervening request or a foreground launcher prevents
transfer. A subsequent request gets new field IDs and a fresh match lookup.
Neither tapping nor filling extends the deadline.

The detached session can suggest, search and fill. It cannot save app
links. The launcher can hold an older copy of the same vault, and the
picker no longer has a window for storage prompts. Returning to the
launcher, screen off or a change to the open files retires the session.
The app never puts this engine in the global Flutter engine cache.

| Galaxy A54 with synthetic data | Result |
| --- | --- |
| Process stopped, unlock once and fill Alpha | A fresh form offered Alpha, Beta and Search in 31 ms. Selecting Beta required native confirmation and filled both fields. No additional Flutter engine attached. |
| Second fill about 20 seconds later, then idle | The first request after the original minute offered Unlock AuthPass. Engine destruction logged about 70 seconds after the first result, just before that request. |
| Switch from a linked app to an unlinked app | Search appeared in 43 ms. Choosing Solo showed the new requester and saved website. Share once filled both fields. No Remember control appeared. |
| Start the main app during reuse | The picker engine was released and the main app required its own unlock. |
| Unlock and back out before choosing an account | A fresh form stayed empty and offered only Unlock AuthPass. |
| Cold start with biometric Quick Unlock enabled | Unlock AuthPass prompted for a fingerprint. The two linked accounts appeared directly, without a file chooser or master password. Sharing Alpha filled both expected fields. |
| Reuse after biometric unlock | A new form offered Alpha, Beta and Search in 51 ms without another prompt or engine. |
| Lock the screen at the second form’s Beta confirmation | The keyguard appeared and the picker was released 24 seconds after the first result. On returning, both fields were empty and only Unlock AuthPass appeared. Tapping it required a new fingerprint. |
| Lock again after biometric retry, with both accounts visible before selection | The picker closed. After device unlock the original form was empty, with the keyboard open and no offer. A fresh form showed only Unlock AuthPass in 22 ms. |

These are individual measurements. Authorization checks use elapsed time
on each request and immediately before release. Background scheduling can
delay the cleanup callback. Do not promise destruction at the exact
deadline.

### Returning to the same form after screen lock

On the Galaxy A54, open the synthetic two-field form, tap Unlock AuthPass,
authenticate with a fingerprint and turn off the screen with both linked
accounts visible. Unlock the phone directly from the dark screen. Leave
the form untouched and check for the generic offer.

Before the fix, the service answered empty in 11 ms on a reproduction.
Android had resumed the field while the screen was interactive and the
device was unlocked, but [the keyguard was still showing](https://developer.android.com/reference/android/app/KeyguardManager#isKeyguardLocked()).
It was still showing 200 ms into the diagnostic checks. Moving focus to
the password and back did not trigger a new request. Two manual-password
runs recovered normally, so the failure depended on timing.

The [service](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/PopupService.kt)
now keeps the original request pending during that transition. It checks
again every 32 ms for up to one second from the start of the request.
The first trial using the 300 ms lookup limit still missed the offer.
Vault lookups have a separate, shorter deadline. Only a fresh generic
offer is eligible after waiting. Screen off, a locked device or profile,
cancellation, expiry or a superseding request prevents that offer.

On the revised build the keyguard wait ran and the service returned
Unlock AuthPass in 265 ms on the original form. The fields stayed empty
until a new fingerprint and selection filled Alpha. A subsequent form
offered matches in 48 ms and filled Beta after confirmation.
Locking again at a subsequent native confirmation released the picker.
After device unlock the same form showed only Unlock AuthPass with both
fields empty. The service took 13 ms and did not need to wait that time.

AOSP provides a plausible explanation for the timing. [KeyguardController](https://android.googlesource.com/platform/frameworks/base/+/master/services/core/java/com/android/server/wm/KeyguardController.java#289)
resumes activities during dismissal and [AutofillClientController](https://android.googlesource.com/platform/frameworks/base/+/refs/heads/main/core/java/android/view/autofill/AutofillClientController.java#176)
can report the focused field on resume. An [empty response](https://android.googlesource.com/platform/frameworks/base/+/master/services/autofill/java/com/android/server/autofill/Session.java#6272)
can end the session or leave fields to augmented autofill.
[AutofillManager](https://android.googlesource.com/platform/frameworks/base/+/refs/heads/main/core/java/android/view/autofill/AutofillManager.java#1813)
can then ignore automatic re-entry. The exact Samsung path is unverified.
Before rollout, repeat the dark-screen fingerprint checks at both account
selection and confirmation on an S24 Ultra, recording Android and One UI
versions. Verify the offer returns without refocusing and requires a fresh unlock.

## What the user sees on Android 12 and later

| State when the login field gets focus | Android popup | After a tap |
| --- | --- | --- |
| Open vault, previews off (default) | Search AuthPass | Search privately and confirm the selection |
| Previews on, exact saved HTTPS destination in a verified browser | Up to two matching accounts and Search AuthPass | Recheck and fill without opening the Flutter UI |
| Previews on, explicit native app link | Up to two matching accounts and Search AuthPass | Confirm the recipient in a small native dialog, then fill |
| Open vault, no exact match or uncertain destination | Search AuthPass | Search open vaults, review the destination and confirm once |
| Locked, expired, engine gone or lookup timed out | Unlock or open AuthPass | User-initiated fallback. No names or account count before unlock |
| Unrelated field or unsafe field assignment | No offer | No credential leaves AuthPass |

Use the system dropdown first. A row shows a short, distinguishable label
and masked username above the matched package or website. The dropdown
and private search share the same two-line layout. Only private search
can display other saved destinations. Reserve the third row for search
and check the full match set for duplicates, including hidden accounts.
Avoid protected titles, full emails, notes and file
paths. If two rows would look identical, offer the private picker instead.
Keep an option to hide account previews. Android can retain a presentation
after a lock, so never promise to retract a label already displayed.

## Reuse the vault through the existing engine

The [service manifest](../../deps/autofill_service/android/src/main/AndroidManifest.xml)
and [app manifest](../../authpass/android/app/src/main/AndroidManifest.xml)
declare no separate process. Android normally puts these components in
[one process](https://developer.android.com/guide/components/processes-and-threads).
The legacy service
returns a single authentication action. Tapping it launches
[`AutofillActivity`](../../authpass/android/app/src/main/kotlin/design/codeux/authpass/AutofillActivity.kt),
which extends `MainActivity` and creates a separate Flutter app with its own
[`Deps`](../../authpass/lib/bloc/deps.dart) and `KdbxBloc`.

Keep the vault in its owning Dart isolate. Send two short requests through
its existing binary messenger. The service never attaches a Flutter view,
borrows the launcher activity, starts an engine, reopens a KDBX file or
copies an index to disk.

```mermaid
sequenceDiagram
  participant OS as Android Autofill
  participant S as Existing Kotlin service
  participant D as Main Dart isolate and KdbxBloc
  participant A as Private native activity
  OS->>S: FillRequest
  S->>S: Identify requester, document and login fields
  S->>D: listMatches(requestId, target, roles)
  D-->>S: Short-lived handles and safe labels
  S-->>OS: Authenticated rows with no field values
  OS->>A: User selects one row
  A->>A: Validate request and confirm if required
  A->>D: resolve(requestId, handle, generation)
  D-->>A: Only the selected values for approved roles
  A-->>OS: Ephemeral Dataset for the original field IDs
```

### Engine ownership and lifetime

1. In [MainActivity.java](../../authpass/android/app/src/main/java/design/codeux/authpass/MainActivity.java)
   register a channel named `app.authpass/autofill_session/v1` in
   `configureFlutterEngine`. Require the actual launcher class. The existing
   autofill subclass calls `super` and must never register as the owner.
   Never authorize by route or incoming extras. Pair registration with
   [cleanUpFlutterEngine](https://api.flutter.dev/javadoc/io/flutter/embedding/android/FlutterFragmentActivity.html)
   and engine teardown. Clear only the matching registration. If two
   launchers compete, decline reuse until ownership is unambiguous.
2. Use an application-scoped Kotlin registry holding the live channel,
   registration generation and expiring request records. Keep no Activity
   reference. Android [unbinds the service after a response](https://developer.android.com/reference/android/service/autofill/AutofillService),
   so the service instance cannot own outstanding rows. Detach handlers
   and invalidate handles on teardown. Never extend the engine's lifetime
   to keep autofill available.
3. In [main.dart](../../authpass/lib/main.dart) install a Dart
   `AndroidAutofillSession` with the existing `Deps.kdbxBloc` once the
   launcher channel is available. Register the handler before announcing
   readiness. Dispose it with the app. Keep all calls independent of
   widgets, navigation and frames. Flutter [stops frame callbacks when
   paused](https://api.flutter.dev/flutter/dart-ui/AppLifecycleState.html).
   Measure channel responsiveness in that state before building the UI.
4. On Android invoke the [MethodChannel](https://api.flutter.dev/javadoc/io/flutter/plugin/common/MethodChannel.html)
   on the main thread asynchronously. Apply the
   [lookup deadline](#lookup-deadline-after-inactivity) from service entry.
   Race the callback, timeout, detach and `CancellationSignal`
   through one completion guard. On cancellation drop pending work. On
   timeout return one generic action, ignore late replies and expire any
   handles. Never wait synchronously for Dart or trigger an unlock on focus.

### Service integration and matching

- Keep the registered `FlutterMyAutofillService` component and its binding
  permission so an upgrade preserves Android's provider selection. Starting
  from pinned plugin `24bf2c5`, add an optional Kotlin delegate interface
  in the plugin. An AuthPass `Application` implements the provider interface
  and owns the registry. Discover it via `application` in `onFillRequest`,
  including cold starts. Other plugin clients retain the default behavior.
  Update the submodule pin separately. No dependency on the earlier field
  experiment.
- Extract requester, signer and web-scope inspection from `AutofillActivity`
  into a shared Kotlin component. Produce one immutable plan per request
  with requester, verified claims, form scope and allowed role-to-ID pairs.
  Use the same plan for offers, confirmation and writes. Initially support
  unambiguous login pairs and password-only forms. Exclude unrelated email,
  OTP, registration and ambiguous forms. Remove the plugin's unconditional
  focused-node username assignment and raw structure/value logging from
  every path used here, including fallback.
- Extract the policy in [android_autofill.dart](../../authpass/lib/autofill/android_autofill.dart)
  from the Flutter dialog. Share ranking and the independent release check
  between the picker and session. Only offer native matches for explicit
  `androidapp://` links without web claims. Keep native confirmation.
  Browser rows require a verified signer, one HTTPS host covering every
  target and an exact saved destination under the existing policy.
  Related domains, HTTP, unknown schemes and conflicting claims never
  qualify for direct release. A form embedded from another address of the
  same website is the only exception to the one host. It counts by its own
  address, see [embedded-forms](rules.md#embedded-forms). Android's host information cannot establish
  a non-default requesting port. Preserve this limitation in tests.
- Read [KdbxBloc.openedFiles](../../authpass/lib/bloc/kdbx_bloc.dart#L399)
  at call time. Respect vault exclusions. The current per-vault switch
  is available on iOS and in the new Android launcher. Keep previews opt-in.
  With previews off, offer only Search for a live session. Rank across
  eligible vaults together. Skip recycled, merge-removed, ambiguous duplicate
  and incomplete entries. Start with a measured in-memory scan. If needed,
  maintain a disposable Dart index of destinations and IDs only, invalidated
  by file replacement and entry changes. No disk, network or key derivation
  on the suggestion path.

### Selection and release

| Channel operation | Contract |
| --- | --- |
| `listMatches` | Receive only normalized target metadata, roles and request ID. Return unavailable, no match or bounded rows with an opaque handle, label and consent requirement. No password reads. |
| `search` | Only after Search is tapped. A native sheet queries the same session for matching titles and usernames. Keep the destination visible and require confirmation for manual choices. |
| `resolve` | Accept only a live handle scoped to this request and authorized selection. Recheck the live vault, entry, target, consent and allowed roles before reading the selected fields. Return unavailable on any discrepancy. |
| `cancel` and `invalidate` | Drop request state or revoke a session generation. Never log channel payloads, query strings or identifiers. |

The [save plan](android-save-plan.md#1-old-suggestions) changes what happens with
expired rows and who remembers the entry.

Keep Android field IDs and request scope in Kotlin. Keep file UUID, live
file instance identity, entry UUID and revision in Dart. Handles must not
retain entry or vault objects. Bound the outstanding request count and
start with a 60-second lifetime measured against elapsed time. An expired
row returns no data and asks the user to refocus. Bind each attempt to
one row. Reject replay and concurrent redemption. Allow a retry after Cancel
only while the original request is valid.

Build a separate [authenticated Dataset](https://developer.android.com/reference/android/service/autofill/Dataset.Builder)
with null values for each account and Search. Each row has an explicit
intent for a new non-exported `AutofillSelectionActivity` using a dialog
theme and no Flutter embedding. Assign distinct [PendingIntent identities](https://developer.android.com/reference/android/app/PendingIntent)
using an opaque random data URI. Extras alone cannot distinguish rows.
Android requires mutable authentication intents to supply its arguments.
Keep the component, action and token fixed. Treat supplied extras as
untrusted, compare the supplied structure to the original request and
reject missing or conflicting scope. Never obtain a vault ID, destination
or approval from an intent. Keep the existing immutable fallback isolated.

Protect the selection and search windows before drawing any content.
Honor the app's secure-window preference, defaulting to protected until
known. Dismiss and clear results on lock, expiry or revocation, including
while the sheet is already visible. Test screenshots and Recents.
All windows do this with `Window.protectScreen`. Dart tells `PopupApplication`
the setting whenever AuthPass starts or the setting changes.

For exact HTTPS the native activity can return immediately after the final
check. For native apps show the requester, saved destination and **Share
once**. Recheck after the dialog. Cancel, Back, process death, stale state
or a superseded request must return no values. Return a single populated
`Dataset` via `EXTRA_AUTHENTICATION_RESULT`. On API 31+ set
[`EXTRA_AUTHENTICATION_RESULT_EPHEMERAL_DATASET`](https://developer.android.com/reference/android/view/autofill/AutofillManager#EXTRA_AUTHENTICATION_RESULT_EPHEMERAL_DATASET)
so Android discards the filled dataset after use. Limit the first rollout
to API 31+ because older dropdowns can cache the populated replacement.

### Lock and fallback rules

An open file alone is insufficient. Require a live owner, an unlocked
device and recent authentication in AuthPass. Require preview consent
for an account list in the popup.
By default, reuse lasts until AuthPass locks.
Field focus never extends that deadline. Revoke on screen off, device
lock, explicit vault lock or close, opt-out, engine detach and process
death. Require a fresh authenticated session after revocation. Check
elapsed time and device state again immediately before returning values.

#### Configurable Android preview

The two settings in Preferences are local to the Android development
build with the popup flag. The [policy](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/LockPolicy.kt)
uses elapsed time and separate deadlines for inactivity, reuse, a single
menu and password entry.

| Android setting | Default | When the clock starts |
| --- | --- | --- |
| Lock AuthPass after inactivity ([#14](https://github.com/authpass/authpass/issues/14)) | 5 minutes | Last deliberate interaction in the main app, including time away |
| Reuse for autofill | Until AuthPass locks (1 minute until 2.0.1) | When AuthPass goes into the background or the fallback returns its first fill |

Choose 1, 5, 15 or 30 minutes, **Immediately on leaving AuthPass** or
**Never**. Never disables the inactivity timer only. Manual lock, screen
off and the separate autofill deadline still apply. Autofill can ask
every time, or reuse for 30 seconds, 1 minute, 5 minutes or until AuthPass
locks. With **Never**, that is until the screen turns off.
Only a setting that somebody changed is stored. Immediate
locking disables reuse even if Android requests rows before onStop.
The earlier deadline wins.
With 15 seconds left before the app locks, a one-minute preference gives
the launcher at most 15 seconds of reuse. A cold picker has its own
authentication time and can never unlock the main app. Focus, searches
and further fills extend neither deadline. Keep the menu lifetime and
the time to enter a password independent of these preferences.

The [launcher](../../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/LauncherLock.kt)
covers the old frame while Flutter locks. Clean vaults normally close,
preserving Quick Unlock. During a key-file selection under Immediate
locking, or if any file is dirty, has an active editor hold or is being
saved, [the app](../../authpass/lib/ui/widgets/android_vault_lock.dart)
keeps the session in memory behind a lock and requires the master
credentials of each open vault before resuming. This does not save
drafts to disk or protect them against process death.

Galaxy A54 checks used a disposable vault. Both settings survived an app
update and restart. Under Never, a 30-second limit closed Search and a
new form asked for unlock. Ask every time offered only Unlock AuthPass.
Immediate locking overrode five-minute reuse during a fast switch and
after a fallback fill. A one-minute app timeout closed Search during a
five-minute reuse window and returned the app to file selection. Android
could still display old labels on the existing form. A wrong password
kept a draft hidden. Correct credentials restored its unfinished title.
With Never selected, the screen-off test logged a vault close while the
phone stayed locked. The post-unlock screen was not checked in that run.

#### Multiple vaults and overlapping saves on the A54

The Android preview ran with two app-private KDBX files, different
passwords and Immediate locking. A disposable test entry point paused
local reads and writes at the file source. The app handled locking and
authentication. Samsung Pass stayed selected throughout these checks.

- Leave via Home with two clean vaults. Both closed. With an unsaved
  edit in just one, both stayed hidden. The first password alone and an
  incorrect second password gave no access. Both correct passwords
  restored the edit.
- Pause both writes before storage, leave AuthPass, then release them
  in the background. Both completed and independent reads of the two
  encrypted files matched the edits. Both passwords were still required.
- Queue a newer edit and a second save to the same vault while its first
  write is blocked. Lock, release the write and read both files. The two
  writes ran in order, the newer edit persisted and the other vault was
  unchanged.
- Fail one write before it reaches storage. Its prior revision stayed
  readable, the other file updated and the failed edit stayed dirty.
  After authentication a retry brought both disk copies up to date.
- Leave again after verifying the first vault and typing part of the
  second password. Initially the second prompt retained the input and
  the first approval. After the fix the first prompt returned empty.
- Hold the initial read of the second vault, lock the first, return to the
  chooser and release the read. Initially one vault reopened in memory.
  After the fix the read returned no result and the open count stayed zero.

Automatic lock tracks saves through destination registration. Pending
unlocks from before lock cannot publish a new vault. Immediate locking
allows a trip to the system key-file picker during draft authentication,
clearing typed password text first. Screen off resets authentication.

#### Key files, typing and WebDAV on the A54

- Lock two open synthetic vaults with one unsaved change. The first
  required a password and a key file. The second needed only a key
  file. Omitting the file failed in each case. Cancelling Android's
  file picker during the second prompt allowed a retry. Selecting the
  file and continuing with an empty password restored the draft.
  Revalidate the form after picking a file so the previous rejection
  disappears even when the password stays empty.
- Set a one-minute timeout and edit an entry title with the on-screen
  keyboard. Initially the app locked while letters were still arriving.
  Software keyboards can bypass Android's activity input callback.
  Flutter now reports a user edit with no field name or value for entry
  fields, group names, search and password input. On retest the editor
  stayed open for 19 key taps over 79 seconds. It was still visible
  after 55 idle seconds and locked by 63. Unlock restored all 19 letters.
- Use the app's WebDAV provider against a disposable loopback HTTP
  server on the phone. Change a local entry and add a different entry
  remotely. Reject the stale conditional PUT with HTTP 412 and hold
  the refresh GET across Immediate lock. The merge saved both changes
  while the app remained locked. The dialog appeared after authentication.
- Reject the merged PUT once more. The server retained its revision
  and the in-memory vault stayed dirty with both edits. On retry after
  unlock the server accepted the write, but displaying the merge dialog
  initially triggered a Flutter assertion. Isolating the unlock navigator
  from the main HeroController fixed it. On retest the dialog opened
  and dismissed normally. Decrypting the server copy confirmed both edits.

#### Outages and competing edits on the A54

The test entry point used the real save method with a loopback WebDAV
server, synthetic data and Immediate locking. It stopped the listener or
closed individual connections without changing the phone's network
settings. Each trial compared the live vault with an independently
decrypted copy of the server bytes. The local edit was still behind
authentication when returning via Home. No hosted account was used.

| Interruption | Before retry | After unlocking and retrying |
| --- | --- | --- |
| Server unavailable before save | Connection refused, server unchanged, local edit dirty | One successful write, both copies agreed |
| PUT interrupted before commit | Server unchanged, local edit dirty | One successful write, both copies agreed |
| Reply lost after commit | Server already held the edit, local copy still dirty | Conditional PUT got 412, refresh and second write succeeded. One entry, no duplicate history, but a conflict dialog reported zero changes |
| Refresh GET interrupted after a 412 | Server retained the competing revision, local copy retained the unsaved title | The newer remote title became current, local title survived in history |

**Editor retry.** With the server stopped, tapping Save in the entry
editor showed an error saving, followed by an unexpected error for the
same failed connection. The editor catches the client exception, displays
it and rethrows. The global error handler can then show it again. The
vault stayed dirty behind the lock. After reconnecting and unlocking,
Save sent one accepted PUT and cleared the dirty flag. Show the failure
once and keep the retry action accessible.

For the same entry UUID, separate saves of a changed title kept the
newer revision current in both edit orders. An equal-time trial kept
the local version current. All three kept the alternative in history.
The equal-time result describes this fixture only.

**Recovery gap.** The merge chooses a whole entry. A local title edit
followed by a remote username edit left the new username and the original
title current. The local title was recoverable from the encrypted history.
The success dialog reported one change without identifying the displaced
edit. Consider showing which entry changed and offering a comparison or
restore action. A zero-change retry after a lost reply needs different
feedback.

A separate check paused creation of a second cloud vault across lock.
The server received a readable new file. After the second review fix,
the open count stayed at zero when the upload completed.

#### Ordinary password prompts on the A54

The second review found two problems with **Immediately on leaving
AuthPass**. Retests used synthetic vaults in the isolated preview.

1. Before opening the first vault, type part of a password, press Home
   and reopen AuthPass. Previously the masked field stayed populated.
   The same prompt now returns empty. With a key file selected and a
   partial password entered, turning the screen off and unlocking the
   phone by fingerprint also cleared both. A widget test covered
   resetting password visibility.
2. With a clean vault open, start unlocking another and tap **Use key
   file**. Previously Android's picker closed the first vault and lost
   the second prompt. Now the first vault stays in memory behind the
   lock. Cancelling the picker required the first password. A wrong
   password kept the second prompt hidden. The correct one restored
   it for retry. Selecting a file required authentication again and
   restored the second prompt with that file selected.
3. Turn the screen off while Android's picker is open. Unlock the
   phone by fingerprint and select the key file from that interrupted
   request. After the first vault was verified, the second prompt
   showed an empty password and no key file. With biometric storage
   unchecked, a fresh selection and both passwords opened both vaults.
   Both entries were visible. Home then closed both clean vaults.

Choose the key file before typing the password. Immediate locking
clears typed input on the trip to Android's picker. Only the pending
file selection can survive that departure.

#### Cancelling Quick Unlock on the A54

The second-vault test exposed a misleading opening error. AuthPass had
already opened the vault when Android asked to save credentials. The
shared vault-opening code now adds the vault to future Quick Unlock
writes only after storage succeeds. The existing read path is unchanged.

- **Cancel setup.** Open a synthetic local vault with its password and
  biometric storage checked. Cancel the Android prompt. Both test entries
  appeared with a cancellation notice. Saving the vault left
  Quick Unlock off. Home with immediate locking closed the vault and
  returning showed the file chooser.
- **Cancel an unlock.** Reopen with the password and approve setup by
  fingerprint. Leave via Home, return and choose **Unlock Files**.
  Cancelling the fingerprint prompt returned to the file chooser.
  The open count stayed at zero. After a process restart, approving
  the fingerprint prompt reopened the same vault with both entries.

The notice now says “Quick Unlock setup was cancelled.” A regression
test confirms cancelling a repeat setup can leave an earlier enrollment
intact. This wording change followed the device run.

#### Further lock review

- On the A54, choose immediate locking and **Create New File** before
  opening a vault. Type a synthetic password, reveal it, press Home
  and reopen AuthPass. The password was visible before the fix. The
  protected build returned to the same form with an empty password.
  A widget test also verifies the strength result and reveal state reset.
- A widget test reproduced a private group message on the authentication
  screen. That screen now uses a separate ScaffoldMessenger. The test
  checks the previous message, its Undo action and a later message
  remain hidden. Closing clean vaults clears pending messages and banners.

#### Local files and attachments under Immediate lock

The Android document picker can take AuthPass into the background. Keep
the originating screen covered and wait for every open vault to be
verified before using the result. A further lock, including screen off,
discards it. The attachment must still target the original entry.

- On the A54, open a clean synthetic North vault, then choose another
  local file. Cancelling Android's picker required North's password and
  returned to the file chooser. Selecting a second KDBX required North's
  password first, then showed the selected file's prompt. Both opened.
- With both vaults open, attach a 22-byte synthetic document to North.
  The entry had no attachment before authentication or after verifying
  only North. Verifying the second vault returned to the original entry
  with the attachment visible and one dirty vault. This checked the
  in-memory edit. The test did not save it to disk.
- A widget test holds the result through a wrong password and rejects
  a pending result on screen off.

#### Quick Unlock after an external password change

On the A54, enroll North by fingerprint, close it via Home and change
its password on disk with the test harness. Cancel the saved unlock,
open North manually with its new password and cancel biometric setup.
Enroll South by fingerprint while North is open. Home closed both.
Approving **Unlock Files** by fingerprint reopened only South.

Stored file IDs let AuthPass offer Quick Unlock after locking. Only
successful biometric opens and approved enrollments authorize future
writes. Cancelling replacement leaves the old record alone. The next
successful rewrite replaces the whole set, so a vault without current
approval drops out and needs fresh enrollment. Regression tests also
cover a stale password rejected on read, a successful biometric reopen
and cancellation when updating a password in AuthPass.

#### Selection validity and fallback

Advance the generation synchronously when closing or locking files,
before awaiting storage work. Invalidate affected rows on edit, reload,
merge or deletion. Observe `openedFilesChanged` and `dirtyObjectsChanged`
for cleanup, and independently re-read current state on redemption. Reject
an in-flight result if its generation changed. Never reuse a previous
account's result on a fresh form.

The initial no-second-engine guarantee covers live-vault matches and
search. With no usable session, retain the current private Flutter picker
only after an explicit tap. That fallback can create another engine.
Before rollout on API 31+, put this picker behind a generic authenticated
dataset as well. The pinned plugin currently returns a populated
`FillResponse` with a username-based ID. Replace that result with one
ephemeral dataset and an opaque ID. Require fresh authorization after
lock for both flows. Test clearing and refocusing after each. Document
the legacy caching limitation on older devices.
Separately test Quick Unlock, sole-vault preselection and returning a
fresh [FillResponse after unlock](https://developer.android.com/reference/android/service/autofill/FillResponse.Builder).
Keep the existing picker until a session can survive the unlock activity
finishing. A cold process has no Dart vault to reuse.

## Delivery order and acceptance

1. **Prove the bridge on the A54.** Behind a development flag, substitute
   a test-only Android autofill service. Skip the plugin's request logger
   and parser entirely. Ping the launcher isolate without form data and
   return no dataset. Verify the reply came from the same
   registration that reported the open vault. Background
   AuthPass, focus the synthetic native form and Chrome, then repeat after
   screen lock, process death and engine recreation. Count requests,
   cancellations, timeouts, missing owners and successful same-owner
   paused replies per client. Record engine attachments. Require all
   uncancelled warm requests to succeed. Separate negative controls and
   measure ping latency independently of eventual popup latency. If the paused
   engine cannot meet the budget, keep the generic action and investigate
   delivery before proceeding. Never silently prewarm.
2. **Make the existing flow reliable.** Fix the Material test-host mismatch,
   reproduce consent with the real app host, and test the shared field plan
   and release policy before returning credentials. Ensure legacy fallback
   still works with the new feature off.
3. **Show rows without secrets.** Add the plugin delegate with Dart queries,
   dropdown and per-row native activity. Test with synthetic labels and a
   fake resolver. Cover two simultaneous requests, reversed replies,
   cross-row substitution, cancellation, timeout, detach and rotation.
4. **Enable selected fills and search.** Exercise actual synthetic values
   on the A54. Test one, several and zero matches, two vaults, edited and
   recycled entries, lock between display and tap, and a lock during
   consent. After a successful fill, clear the fields, lock AuthPass and
   tap any remaining row. Assert zero filled fields and zero secret reads
   from the locked vault. Verify all unrelated fields remain unchanged.
   Test a signed browser on controlled HTTPS separately from localhost HTTP.
5. **Measure and roll out.** Compare 30 warm requests per client with the
   baseline using a small vault and a 2,000-entry fixture. Proposed target
   is p95 below 200 ms from request to response, zero new Flutter engines,
   zero file chooser visits and zero repeat vault unlocks while eligible.
   Verify focus, keyboard, Back and another fill after clearing fields.
   Check API 30 fallback, API 31 and the A54 on API 37 in a release-like
   build. Keep a feature flag for rollback. Add remembered account
   preferences and username-only forms separately.
