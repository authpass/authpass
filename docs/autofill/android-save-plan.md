# Android: saving logins, and asking less often

Status: [decided](#decisions) on 2026-12-26, after two reviews. Parts 1,
[2](#built) and [3](android-save-build.md) are built and tested on the Galaxy A54. The
[test app](#what-the-test-app-showed) answered the open questions there. Parts 6
and 7 were added on 2026-12-27 and reviewed once. Nothing of them is built or
tested yet.
It follows the [suggestions plan](android-popup-plan.md) and uses the rules for
writing from [passkeys.md](passkeys.md#android) and
[autofill-and-save.md](../agent-access/autofill-and-save.md).

## Summary

AuthPass on Android fills logins and creates passkeys. It can't save a login
that somebody typed into an app or website, or make one while signing up.

| Part | What the user gets | Android |
| --- | --- | --- |
| 1. Old suggestions | A tap continues with that login, instead of doing nothing | 12+ |
| 2. Always allow | No question for an app or website that was confirmed once | 12+ |
| 3. Save after signing in | "Save to AuthPass?" after typing a login | 12+ |
| 4. Create login | A strong password while signing up | 12+ |
| 5. Credential Manager | Saving and signing in for apps which use the new API | 14+ |
| 6. One-time codes | The code is ready to paste after a login was filled | 12+ |
| 7. Separate screens | Help on the username screen, and saving when the password comes on the next one | 12+ |

The dropdown and the keyboard suggestions share everything, because both are
drawings of the same rows. Parts 3, 5 and 7 share one save window and one way to
write. The [order](#order-and-tests) starts with tests on real phones. It differs
from the numbers: parts 6 and 7 come right after part 3.

Autofill and Credential Manager are both needed. Android never shows its save
dialog for autofill on a screen that uses Credential Manager
([source](https://android.googlesource.com/platform/frameworks/base/+/refs/heads/main/services/autofill/java/com/android/server/autofill/Session.java),
`mScreenHasCredmanField`), and most forms don't use Credential Manager.

## Decisions

1. **The permission for an app stays on the device.** It doesn't sync. It then
   needs no write to the vault after a fill, and nobody can allow an app for
   someone else through a shared vault. A new phone asks again.
2. **Every save opens the AuthPass window, but it asks only if there is something
   to decide.** The user already tapped "Save" in Android's dialog. If a second
   button always followed, some would leave before it and lose the login. A
   question that is rare also gets read, above all "Update password".
   If the tests show that Android often asks on forms that aren't logins, or with
   wrong usernames, every save gets a question after all.
3. **"Offer to save logins" is off in the first release.** It is switched on for
   everyone who made no choice once all of this is true:
   - passwords can be updated
   - the tests show that browsers pass the text, and that Android doesn't ask on
     forms which aren't logins
   - a login that couldn't be saved is always reported
   - one release passed without a lost login

   Store the choice as unset, on or off, so that the default can change without
   overriding anyone. A card in the app mentions the switch once.
4. **An old suggestion continues with the login that was tapped, and always asks
   first.** Opening the search instead would make people look for a login they had
   already chosen.

## 1. Old suggestions

**Cause.** A request is valid for 60 seconds, or less if the reuse time ends
earlier. Then `PopupApplication.invalidate` forgets it. Android keeps showing
the rows as long as the field has the focus, and a service can't replace or
remove them. `PopupSelectionActivity` doesn't know the token any more and
closes. This also happens with an open vault, and the code does the same for
"Unlock AuthPass" and for the dropdown.

**Solution.** Continue with the login that was tapped, but always ask before
filling it. After the request expired, keep its tokens, its field plan and, for
each row with an account, a hash of the vault and the entry. Keep no titles,
usernames or passwords. The hash has to be kept in Kotlin, because the Flutter
engine with the entries may be gone. On a tap:

1. Compare the form that Android passes along with the remembered plan: app,
   website and fields. If they differ, close, as today. This is the form of the
   first request, not a new reading, and the app relays it. The comparison stops
   a forged tap. It doesn't notice a page that changed since.
2. Start a new request, which is valid for 60 seconds again. It doesn't extend
   the time the vault stays available.
3. If the vault isn't available any more, unlock first.
4. Look for the entry in its current version. It must still match the app or
   website, have the needed fields, and belong to a vault that AutoFill may use.
5. Show "Share this login?" with this login, and fill it after the confirmation.
   If it wasn't found, open the private search, or the list after an unlock.

An old "Search" or "Unlock AuthPass" opens the search if the vault is open, and
the unlock otherwise. Somebody can have opened AuthPass by hand in between.

**Limits.** The app with the form holds these rows and could open them by itself.

- An old row never fills without the confirmation, not even with an exact website
  match or [Always allow](#2-always-allow).
- Forget the hashes after ten minutes and when the screen turns off. The rows then
  still lead to the search or the unlock, but don't name a login any more.
- Remember the last four requests that showed rows. Every field that gets the
  focus makes a request, even in a messenger, and must not push out the login.
- Cancelling a fingerprint or the confirmation allows another try. So does a
  fill: after a wrong password Android can show the same rows again. A used row
  is an old row, so it asks.
- Everything is only in memory. An unknown token does nothing. That includes all
  rows from before Android ended the AuthPass process.
- Protect the confirmation after an unlock against windows on top of it, as the
  native one is.

This replaces two rules of the [suggestions plan](android-popup-plan.md): that
only Dart knows which entry a row stands for, and that an old row asks to tap the
field again. The hash uses a random key, which Kotlin makes for each process, so
that it is useless anywhere else.

**How others do it.** Read in their code on 2026-12-26, not tested. For 1Password
only its documentation is public.

| | Vault open | Locked since |
| --- | --- | --- |
| [Dashlane](https://github.com/Dashlane/android-apps/blob/HEAD/dashlane-project/modules/features/inappautofill/src/main/java/com/dashlane/autofill/unlockfill/AutofillAuthActivity.kt) | Loads the login and fills | Unlock, then the tapped login |
| [1Password](https://support.1password.com/android-autofill-security/) | Fills | Unlock first |
| [Bitwarden](https://github.com/bitwarden/android/blob/5065b15ffa/app/src/main/kotlin/com/x8bit/bitwarden/AutofillCallbackViewModel.kt) | Loads the login and fills | Closes, as we do today |
| [Proton Pass](https://github.com/protonpass/android-pass/blob/3d036c26f0/pass/autofill/impl/src/main/kotlin/proton/android/pass/autofill/PendingIntentUtils.kt) | Fills | Seems to fill, as the lock is checked only when the row is made |
| [KeePassDX](https://github.com/Kunzisoft/KeePassDX/blob/e0500775e1/app/src/main/java/com/kunzisoft/keepass/credentialprovider/autofill/AutofillHelper.kt), [Keepass2Android](https://github.com/PhilippC/keepass2android/blob/f08f906fa1/src/keepass2android-app/services/AutofillBase/AutofillServiceBase.cs) | Fills | Usually fills, as Android already has the password |

We found no fixed time limit in the five with public code. This follows Dashlane,
with the confirmation added.

## 2. Always allow

Before this, only an exact HTTPS match in a known browser filled without a
question. These cases always asked "Share this login?":

- every fill in an app, even for a login which is linked to it
- every login chosen in the search, even if it is saved for that website

One checkbox replaced "Remember this app for this login". It is off each time:
**Always allow in *app*** or **Always allow on *website***.

There are two windows which ask. The native one (`PopupSelectionActivity`)
appears with an open vault. The Flutter dialog (`_confirm` in
`android_autofill.dart`) appears after an unlock, and its vault is read-only. That
is the usual case on a phone, so apps have the checkbox in both.

### Apps

A package name doesn't prove who made an app. The link in the vault
(`androidapp://`) therefore stays a suggestion only. The permission is separate:

- It holds the vault, the entry, the package name and the SHA-256 of the app's
  signing certificate. Store the entry as a hash. The settings for the app aren't
  part of Android's backup already.
- It counts as a match by itself, because the link can't be written after an
  unlock. With a vault that can be written, add the link too.
- Check it at every fill with `PackageManager.hasSigningCertificate`, which
  accepts a certificate that the developer replaced properly. Otherwise ask
  again, and say that the app is signed differently than before.
- An app with several signers doesn't get the checkbox.
- It covers the app's own fields only. A website inside an app is still refused.
- Show the package name next to the name of the app, which an app can choose
  freely. Show that name on one line, shortened and without control characters.

### Websites

`BrowserSignatures` has the package names and certificates of five browsers, so
their website can be trusted. The checkbox adds the website to the login, with
`KdbxBloc.addAutofillWebsite` as for Chrome on the desktop. It then fills without
a question on all devices, and the hint has to say that.

- **Not on a lookalike.** If the login already has a website of another domain,
  there is no checkbox. Otherwise one wrong choice on a fake page would give it
  the login for good. Such a website can still be added in the entry.
- Not after an unlock, because the vault is read-only there.
- The list for passkeys must not be used here. It has apps that aren't browsers.

### Search and removing

If the login chosen in the search is already allowed for this app, or saved for
this exact website, fill it without a question.

Settings → AutoFill lists allowed apps, with a remove button. Websites are in the
entry, like today. Neither opens a locked vault: "always" only means without the
question.

### Built

On 27 December 2026.

- `AppPermissions` keeps the permissions and asks Android about the certificate:
  for the suggestions, at the tap, and right before a fill after an unlock. Dart
  gets hashes and decides which login they stand for.
- The hash uses a key of its own, which is stored next to the permissions. The key
  for old suggestions is new for each process and can't recognize a login later.
- A permission has the time when it was given, for [part 6](#6-one-time-codes).
  Filling a code needs one that is at least five minutes old, and asks otherwise.
  It also asks if there is no time, as in the first test builds. If the clock was set
  back, it asks until it is five minutes after that time again. Allowing the
  login again starts over. The question about a code can't allow a login, because
  that would share its password too.
- If the developer replaced the certificate properly, the permission gets the new
  one the next time that app asks, and keeps its time. The old certificate doesn't
  count any more. Until then it does.
- Kotlin checks itself whether a login is saved for exactly this website. Dart sends
  the addresses of the login for that, and not only its own answer. After an unlock
  Dart shows the question, so there it also decides alone whether to ask.
- An entry without an id, which a damaged file can have, can't be always allowed.
  Several of them would share the permission.
- An app which Android hides from us has no checkbox, like one with several signers.
- A website is compared by its registrable domain, over all addresses of the login,
  also protected ones. An address that AuthPass can't read counts as another domain.
  A website which the vault wouldn't take, such as an IP address, has no checkbox.
- An old suggestion asks even if it only led to the search or the unlock, for every
  login in that window. An allowed login then shows that the suggestion isn't new,
  and no checkbox.
- An app with another certificate shows the warning for every login, until one is
  allowed again. That forgets the permissions with the old certificate.
- The settings list each app once. Removing it asks again for all of its logins.
  Permissions for a deleted login or vault stay in the list until then, because
  they are only hashes.

**Tested** with Kotlin and Dart tests: `AlwaysAllowTest` opens the real windows,
with other certificates, properly replaced ones and several signers. Robolectric
can't check a certificate itself, so a small replacement does it there.

**Tested on the Galaxy A54** with Android 17, synthetic vaults and a small login app:

| Case | Result |
| --- | --- |
| First fill in the app | Shows its name and package, asks, and offers the checkbox |
| Again, from the search or directly from the suggestion | Fills without a question |
| Again after an unlock, also with AuthPass stopped before | The same |
| Another login in the same app | Asks |
| A suggestion older than a minute | Asks after the unlock, and says that it isn't new |
| The app signed with another key | Asks for every login, with the warning. Allowing it again works |
| Removed in the settings, with the vault closed | Asks again |
| Firefox, login without a website | The checkbox adds the website to the vault file. The next fill doesn't ask |
| Firefox, login of another domain | No checkbox |
| Firefox, after an unlock | No checkbox |
| Chrome, set to use another service, with an open vault | The same as in Firefox |
| The app updated with a properly replaced certificate | Still fills without a question |
| Largest text and a long app name, upright and in landscape | Everything can be reached by scrolling |
| The phone turned while the window asks | Back to the search, nothing is shared |

**Large vaults.** The first version hashed every login once something was allowed in
the app. With 5000 logins that took 1.5 seconds on the phone, so there was only
"Unlock AuthPass". A Mac needed 12 ms for 2000 logins and didn't show the problem.
Each permission now starts with two characters of the random id of its entry, and
only logins which start the same are hashed. The same vault takes 41 to 118 ms, as
without a permission. Measured with an optimized build, five requests each.

**Untested**

- Adding a website to a cloud vault.
- How the native window looks with large text. It blocks screenshots, so only the
  order of its elements and the scrolling were checked.

## 3. Save after signing in

[How it gets built](android-save-build.md): the pull requests, and what a review of
them changed.

### What the user sees

1. They type a login and submit it. Android asks "Save to AuthPass?".
2. After "Save", the AuthPass window opens. With one open vault and nothing to
   decide, it saves at once and shows "Saved to *vault*" with **Undo** and
   **Edit**, then closes.
3. It asks only in these cases, and afterwards continues by itself:
   - no vault is open: unlock one
   - several vaults can take the login: pick one
   - the username is missing: type it, or save without
   - there is a login for this website or app with the same username: **Update
     password** or cancel
4. "Saved" appears only after the entry was stored. Whatever goes wrong before
   that is reported, see [below](#never-lose-a-login-silently).

There is no "Save as a new login" for the same website and username. Both
entries would have the same label, and AuthPass then shows neither in the
suggestions or the search. The old password stays in the history. If the stored
password is the same, the window says "This login is already saved". That confirms
the password to whoever holds the unlocked phone, who could also look it up.

### When Android asks

The answer to a fill request must include a `SaveInfo`
([docs](https://developer.android.com/reference/android/service/autofill/SaveInfo)).
It goes with every answer: suggestions, "Unlock", and no match. Android decides
whether to ask. It doesn't ask if the fields still have what AuthPass filled.

- Required: the password. Optional: the username.
- `FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE` for apps, which can change the form without
  closing the screen. Without it Android never asks in those. It didn't ask after
  a failed login either way. Browsers report a submitted form themselves.
- A website that loads a new page after a wrong password looks like a successful
  login. Android asks then, too. The window can't know, so **Undo** has to be easy.
- A locked vault gets the same `SaveInfo`, so nobody can tell from it whether a
  login exists. The user may be asked about a login that is already saved.
- Username and password on separate screens are [part 7](#7-separate-screens).
- With the switch off there is no `SaveInfo`, and everything stays as it is.

"Never for this app" or website comes later, with a list to undo it.

### Recognizing forms

`popupPlan` refuses sign-up forms on purpose, because filling an old password
there is wrong. Add a separate `savePlan` for:

- a login, by the same rules as filling
- a sign-up, with one or two fields for a new password

It must refuse codes, cards and forms with unclear passwords. Two different new
passwords aren't saved. Forms to change a password come later: they rarely have
a username, so the wrong login could be overwritten.

The rule in `popupPlan` to never read what is in a field stays. Only
`onSaveRequest` reads values, and only of the fields in the `savePlan`, whose ids
travel in the client state. The request contains all changed fields of the form.
Never pass it to Flutter.

- In a browser, use only fields inside a web page. Firefox shows its own "Save
  password?" with two login fields, and Android asked a second time for those.
- Never save a password that is only bullets. That is all Edge hands over.

### Never lose a login silently

After "Save", Android hands over and forgets. It gets no result and can't ask
again. The website may have accepted a password that is stored nowhere else.

- `onSaveRequest` keeps the values in memory under a random token and answers
  right away with `SaveCallback.onSuccess(IntentSender)`, which opens the window
  on top of the app. The intent has only the token. It must not wait for Flutter
  or a file: Android disconnects the service at once, and Samsung then freezes the
  process. In the test, the window didn't open after a delay of one second.
- The **application** owns the values and the write, not the window. If the app
  can write by itself, it saves even if the window never appears.
- The values stay as long as the window is open or a save runs. That includes
  typing the master password, switching apps and the screen turning off. The
  window locks as usual, but comes back to the same question.
- Without a window they are dropped after two minutes. "Discard" drops them at
  once. So does a finished save, after "Undo" is no longer offered.
- If the window didn't appear, the values were dropped or the save failed, tell
  the user that the login was **not** saved. A failed save keeps the window open,
  to try again, pick another vault or copy the password.
- A second save waits for the first one. It isn't refused.
- If Android ends AuthPass in between, the login is lost, because it must not be
  stored unencrypted. The window says so if it is opened again.

## 4. Create login

A field for a new password shows one row, **Create login**, in the dropdown or in
the keyboard. The window has the website or app, a username, a generated password
and the vault. "Save and fill" does what it says, in that order: a crash must not
lose a password that the website accepted.

- The form exists for Chrome on the desktop (`NewLogin` in
  `lib/browser/chooser.dart`), with 20 letters and digits. Share it, and test
  Chrome again. Chrome gets [the same features](../agent-access/autofill-and-save.md#order-for-people)
  later, and uses the code for updating passwords from here.
- Fill the username, the new password and its confirmation. Never fill a field
  for the current password.
- Return a random token in the client state, and remember in memory which entry it
  stands for. The app relays the client state, so an entry id there could be
  swapped. If the user then corrects the username or password in the form,
  Android asks to save, and the window must update this entry instead of making a
  second one. The website or app must still be the same.
- If there is already a login for this website and username, show it, and offer
  to update it only after a clear choice.
- Password rules of a website come later. Letters and digits are accepted
  almost everywhere, but some sites want a symbol.

**Two accounts that look the same.** A row shows the title and only the first
letter of the username. `_matches` and `_search` in `android_popup.dart` leave out
all rows with the same text. A saved login gets the website as title, so two
Gmail accounts with the same first letter would both vanish. Tell such rows apart
before anything is saved, for example with a second letter or a number.

## 5. Credential Manager

`PasskeyService` already is a provider for Android 14 and later. Passwords need
`android.credentials.TYPE_PASSWORD_CREDENTIAL` in `passkey_provider.xml`. This
one entry covers saving and signing in. An empty answer to signing in would be
allowed, but AuthPass would then save logins it never offers, so build both.

**Saving**

- Answer `BeginCreatePasswordCredentialRequest` with one "AuthPass" row, whether
  the vault is open or not, as for passkeys.
- The first request has no password. After the user chose AuthPass, the window
  gets username, password and calling app, and is the same as in part 3.
- Answer with `CreatePasswordResponse` only after the vault was saved.

**Signing in**

- Show up to two matching logins only if "Show matching accounts" is on.
  Otherwise show "Search AuthPass" or "Unlock AuthPass".
- The same rules for matching, reuse and "Share this login?" as for autofill,
  including part 2. A site can ask for passwords and passkeys in one request.
  Today AuthPass answers only the passkey part.

**Who is asking.** Android names the app and its certificate. The first request
may come without them, so check that before building the matching rows. A website
counts only from the five browsers in `BrowserSignatures`. If any other app names
a website, refuse.

**What to expect.** This is for apps that call the new API. In Chrome's code for
Credential Manager, creating covers only passkeys, so saving in Chrome goes
through part 3. Reading passwords through it exists. Test which sites use it.

## 6. One-time codes

After AuthPass filled a login that has a one-time code, it copies the current code.
The user pastes it on the next screen. Bitwarden has
[the same setting](https://bitwarden.com/help/app-settings/).

- **When.** Only after the password was handed to Android, never after "Cancel" or
  a refused fill. On [separate screens](#7-separate-screens) this is the password
  screen.
- **Where.** Only if the destination was already known before this fill: the exact
  website in one of the five browsers, or an app that is
  [always allowed](#2-always-allow). It doesn't matter whether the login came from a
  suggestion, the search or an unlock. If AuthPass had to ask "Share this login?",
  it copies nothing, even if the user then allows it for good. The app in front can
  read the clipboard without a paste. One wrong answer on a fake app would
  otherwise give it the password and the code.
- **Not later in the same sign-in either.** On separate screens the username screen
  decides: if it asked, the password screen copies nothing. A permission for an app
  counts only once it is five minutes old, so store when it was given. Otherwise a
  fake app could say "wrong password" and get the code with the second fill.
- **Which code.** The one `KdbxTotp.preferredField` selects, made with `Totp.at` at
  the moment of the tap. If less than five seconds are left, copy the next one,
  because the next screen takes longer to load. Test this with real websites: a
  server may refuse a code which is a few seconds early.
- **If it doesn't work.** An invalid or unsupported code never blocks the login.
  Say that no code was copied, without details.
- **Copy it as a secret,** with `ClipDescription.EXTRA_IS_SENSITIVE`, so that
  Android 13 and later hide it in their preview
  ([docs](https://developer.android.com/develop/ui/views/touch-and-input/copy-paste)).
  Use `SecretClipboard` from
  [pull request 696](https://github.com/authpass/authpass/pull/696) for it.
- **Tell the user.** Android 13 and later show their own message. On Android 12,
  show "One-time code copied", never the code.
- **Don't clear it.** AuthPass can't read the clipboard in the background, so it
  could delete something that was copied since. The code expires by itself.

It replaces what was in the clipboard, and the keyboard may keep or sync it. The
Galaxy A54 said "copied to your connected devices" for passwords marked as a secret
too. So there is a switch under Settings → AutoFill, **Copy one-time code after
filling**. Store it as unset, on or off, like the switch for saving.

Not decided yet: whether it starts on. Proposal: on, but only with the two limits
above. It is then of use without any setup, and never copies a code in a sign-in
that needed the question. A fake app that stays allowed for longer still gets codes.
Without the limits it should start off.

Later: a row in the field for the code itself. That needs no clipboard, but the
form must be recognized safely, and the row must stand for the login that was just
used.

## 7. Separate screens

Many logins ask for the username first and for the password on the next screen or
page. Today AuthPass offers nothing on the first one, because `popupPlan` needs a
password field. The second one works, but the user has to choose the login again.

### Filling

- **Username screen.** Add a plan for a form without a password field. It needs
  exactly one field that is marked as a username, by the hint in an app or by
  `autocomplete="username"` on a website. A field that is only marked as an email
  address isn't enough: newsletters and contact forms have those too. Forms for
  signing up, codes and cards stay refused.
- It shows the same rows and fills only the username. The password must not leave
  the vault at this step.
- **Password screen.** The first row continues with the login that was just used.
  Tapping it is still necessary. If "Show matching accounts" is off, which is the
  default, it says **Continue with the same login**, without a title or username.
- **Finding it again.** Remember that login only after its username was filled, never
  after "Cancel". Keep it in memory only, as a hash like for
  [old suggestions](#1-old-suggestions). `findLogin` can't be used as it is: it
  looks only at logins which match the app or website, and one from the search
  usually doesn't. Skip that rule here, but not the others: the vault must still be
  included in AutoFill, and the login must still have a username and a password.
- **How long.** Only for the same app with the same certificate, or for exactly the
  same website, with scheme and host as Android reports them. `a.github.io` and
  `b.github.io` are two websites. Forget it after the password was filled, after
  five minutes, and when the screen turns off. After that, or on another website,
  it is a new request with a new question.
- **Ask once.** If the first screen asked "Share this login?", say there that it
  covers the username and the password. The second screen then doesn't ask again.
- **If the vault is locked by then,** the row is "Unlock AuthPass". After the unlock,
  AuthPass continues with that login and doesn't ask again either. Today the window
  always asks after an unlock, so this has to be passed along.
- **An old row still asks.** If the row on the password screen is older than 60
  seconds, the rules of [part 1](#1-old-suggestions) apply, also after an unlock.

### Saving

On the username screen, AuthPass can't know how the password will come: in a new
activity, in the same one, or on the next page of a browser. So every username
screen gets both:

- a `SaveInfo` with `FLAG_DELAY_SAVE`
  ([docs](https://developer.android.com/reference/android/service/autofill/SaveInfo#FLAG_DELAY_SAVE)).
  Android then doesn't ask yet, and passes this screen along with later requests of
  the same task. Without the flag it forgets the screen once a page was submitted.
- the id of the username field in the client state, for a password which appears in
  the same form ([docs](https://developer.android.com/guide/topics/text/autofill-services)).
  The password screen adds it to its own `SaveInfo`.

Rules:

- A username alone never leads to a question.
- Combine two screens only if the app and the website are the same, compared for
  each screen, and if the username screen is at most five minutes old. Otherwise the
  username counts as missing, and the window asks for it, as in
  [part 3](#what-the-user-sees).
- **The time limit is necessary.** Android keeps such a screen until its activity is
  gone. In a browser that can take days, and a password could be saved with a
  username from long ago. The request has no time in it. So keep the time, the app
  and the website in memory for each request id, and treat an unknown id as too old.
  The five minutes end with the request to save.
- If there are several usernames, use the last one before the password.
- Each answer replaces the client state. Parts 3, 4 and 7 all use it, so every
  answer must contain all of it. The docs don't say whether it reaches another
  activity. Don't rely on it there.
- The rule to read values only in `onSaveRequest` stays.

To test before building it, because it is only read in the docs and in the source of
Android 14:

- whether Chrome and Firefox end the request between the two pages
- an app that closes its username screen, because Android may then forget it
- how much time the old screens cost in a task with many of them

## Writing to the vault

Much of this exists since passkeys and the Chrome extension:

| Need | State |
| --- | --- |
| Receive a save request | **New** in the `autofill_service` plugin, with a release. Its delegate only has `onFillRequest` |
| New entry, taken back if saving fails | `addSavedEntry` |
| Load the current file before deciding | `refreshForSavedEntry` |
| Only one engine writes at a time | `VaultWriter`, for both |
| Open a closed vault, save and close it | `VaultUnlockActivity`, from Android 12. `PasskeyUnlockActivity` is based on it |
| Several vaults, slow storage | The passkey window, with the same limit |
| Change the password of an entry | **New** |

Use `addSavedEntry`, not `createAutofillLogin`: it also works right after a
closed vault was opened.

**What is stored**

- A website is saved with scheme and host, because Android doesn't report the
  port. An app gets `androidapp://` and its package name. The title is the host
  or the app's name, or the package name if Android doesn't tell the name.
- Saving never adds a website or app to an existing entry. Only the checkbox
  from part 2 does.
- Text from the form is shown on one line, without control characters.

**Updating a password**

- It is offered only for an entry with that exact website or app link and the same
  username, and always shows which entry it is.
- Edge and Samsung Internet can't save or update. Edge runs in the compatibility
  mode, which hides the password. Samsung Internet doesn't ask AuthPass at all.
  So there is no `SaveInfo` in the compatibility mode.
- The old password goes to the entry's history. Save without merging, like
  `_addAutofillUrl` does for a link. On a conflict, load the vault and ask again.
  A failed update puts back the old password, time and history.

**Refused, with a message that says why**

- excluded and read-only vaults, and vaults with unsaved edits
- cloud vaults without a connection
- AuthPass is locked with an unsaved edit, so nobody else may write

**Undo** removes the new entry with a second save. If that fails, say so and show
the entry. After an update, it puts the old password back from the history. The
website may have refused the new one after AuthPass saved it.

Never log or report values, titles, websites or app names. Analytics get only
that a save worked or failed.

A fingerprint is not needed for an open vault. The user has just typed this
password, and an update shows only the entry for the same website and username.
This differs from the desktop, where an agent could trigger a save.

## Order and tests

| Step | Size | Done when |
| --- | --- | --- |
| 1. Test app for the questions below | S | They are answered for the listed browsers and apps |
| 2. Old suggestions | M | After 60 seconds, a tap shows the same login and fills it after a confirmation, with the vault open and locked. A changed login fills its new password, a deleted one leads to the search. After ten minutes or with the screen off in between, a tap leads to the search or the unlock |
| 3. Always allow in apps | M | A second fill asks nothing, also after an unlock. An old suggestion still asks. An app with another certificate asks again |
| 4. Always allow on websites | S | The website is added. A login of another domain has no checkbox |
| 5. Save and update logins | XL | Both work with an open and a closed vault, and with a real cloud file, on Android 17. A failed update changes nothing. Android 12 is [untested on a device](android-save-build.md#tests-on-phones) |
| 6. One-time codes (part 6) | S | After a fill, the code can be pasted and is accepted, with an open and a closed vault. The preview hides it. A cancelled fill, a login without a code and a fill that needed the question leave the clipboard alone |
| 7. Separate screens (part 7) | L | The username is offered on the first screen and the password on the second, with one question at most, also if the vault was locked in between and with "Show matching accounts" off. An old row still asks. A typed login is saved with the right username, never with one from more than five minutes ago. A newsletter field gets no offer. Checked in an app with two activities, one that closes the first, an app with one, and Chrome and Firefox |
| 8. Create login (part 4) | M | A sign-up fills all fields after the entry was stored. Correcting the username makes no second entry |
| 9. Credential Manager (part 5) | L | Saving and signing in from a test app and one real app |

Saving and updating are built one after the other, but released together. Step 7
starts with the test app, because the ways to connect two screens are only read
about so far. Later: a row in the field for a one-time code, forms to change a
password, "Never for this app", and password rules.

### What the test app showed

A small autofill service, an app with several ways to end a login, an app with a
web view and a local website, on 27 December 2026 on the Galaxy A54 with Android
17. Emulators with Android 12, 13 and 14 were skipped, so these versions are
untested.

| Where | Typed login | Text in the request |
| --- | --- | --- |
| App that opens a new screen, closes, or calls `commit()` | Asks | Complete |
| App that hides or removes the fields | Asks only with `FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE` | Complete |
| App that shows "wrong password" | Doesn't ask | |
| Web view | Asks, also after a wrong password | Complete |
| Chrome 159 and Brave 1.101, set to use another service | Asks, also after a wrong password and on a page that doesn't reload | Complete |
| Firefox 162 | The same, together with Firefox's own question | Complete |
| Edge 159 | The same | Username only. The password is bullets |
| Samsung Internet 31 | No request at all | |

- **After a fill.** Android doesn't ask if the text is unchanged. It asks after a
  correction, with the new text. Tested with a plain row, not yet with one that
  AuthPass confirms first.
- **Other forms.** Without a password field there is no `SaveInfo`, and Android
  doesn't ask.
- **Our window** opened within 0.1 seconds, also when the app had closed its login
  screen or itself.
- **Time.** An immediate answer opened the window. With a delay of 1, 2.5, 3.5, 4
  or 6.5 seconds it never opened. Samsung had frozen the process, and Android gives
  up after five seconds.
- **Who is asking.** AuthPass can't read the name or certificate of an ordinary
  app, not even with its window open. With a `<queries>` entry for apps in the
  launcher it can, already when it fills. Browsers were visible before. So
  [Always allow](#2-always-allow) and saving in apps need this entry.

Steps 3 and 4 are built. See [what is untested](#built).
Step 5 is built, too, and off until somebody turns it on. Its
[pull requests](android-save-build.md) say what is tested. A vault on a WebDAV
server is, storages with a sign-in of their own aren't. What TalkBack says still has to be
checked.

Of step 2, two cases are covered only by unit tests: a tap after ten minutes, and
one after the screen was off.

Later steps are tested with synthetic logins, with the dropdown and with the
keyboard, and once with a release build.
