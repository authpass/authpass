# Android: how saving logins gets built

Status: done. Everything up to number 9 was merged by 2026-12-28. AuthPass only offers
to save logins after somebody turns on "Offer to save logins" in its settings. What still
has to be tried is under [Tests on phones](#tests-on-phones). It covers part 3 of
[android-save-plan.md](android-save-plan.md), which is step 5 in its order table.
That plan has the decisions and wins if the two differ, except for
[Edit](#7-undo-and-edit). This page says how the work is split into pull requests,
which code each one touches, and how it is tested.

## Pull requests

Each one was merged before the next one that needed it. Users saw nothing new until
number 9, apart from number 8.

| | Pull request | Needs | Size | On GitHub |
| --- | --- | --- | --- | --- |
| 0 | [Save requests in the plugin](#0-the-plugin) (`autofill_service`) | | S | [autofill_service#6](https://github.com/authpass/autofill_service/pull/6), merged |
| 1 | [Writing to the vault](#1-writing-to-the-vault), only Dart | | M | [#712](https://github.com/authpass/authpass/pull/712), merged |
| 2 | [Share the passkey code](#2-share-the-passkey-code) | | M | [#714](https://github.com/authpass/authpass/pull/714), merged |
| 3 | [Recognize forms](#3-recognize-forms-and-ask) and ask to save | 0 | M | [#717](https://github.com/authpass/authpass/pull/717), merged |
| 4 | [Save a new login](#4-save-a-new-login) with an open vault | 1, 2, 3 | L | [#720](https://github.com/authpass/authpass/pull/720), merged |
| 5 | [Closed and several vaults](#5-closed-and-several-vaults) | 4 | L | [#728](https://github.com/authpass/authpass/pull/728), merged |
| 6 | [Update a password](#6-update-a-password) | 5 | M | [#733](https://github.com/authpass/authpass/pull/733), merged, and [#756](https://github.com/authpass/authpass/pull/756) |
| 7 | [Undo and Edit](#7-undo-and-edit) | 6 | M | [#737](https://github.com/authpass/authpass/pull/737), merged |
| 8 | [Rows that look the same](#8-rows-that-look-the-same) | | S | [#738](https://github.com/authpass/authpass/pull/738) and [#748](https://github.com/authpass/authpass/pull/748), merged |
| 9 | [Turn it on](#9-turn-it-on) | all | S | [#739](https://github.com/authpass/authpass/pull/739), merged |

The list for all platforms is [issue #716](https://github.com/authpass/authpass/issues/716).

Numbers 0, 1, 2 and 8 don't depend on each other.

The switch is stored with the other AutoFill settings that Kotlin reads without
Flutter (`vault_timeouts`, like `inline`).

## The parts and who owns what

```
Android ── onSaveRequest ──> PopupService ──> PendingSaves (application)
                                                 │  token, values, state
                              SaveActivity <─────┤  native, on top of the app
                                   │ no open vault
                              SaveUnlockActivity ┘  Flutter, opens the vault
                                   │
                          LoginWriter (Dart) ──> KdbxBloc
```

- **`PendingSaves`** belongs to `PopupApplication`. Each save has a random token,
  the target (app or website), username, password and a state: `asking`, `saving`,
  `saved`, `failed`. Windows only draw that state.
- **`SaveActivity`** is a native window like `PopupSelectionActivity`: protected
  against screenshots, unless the settings allow them, and against windows on top
  of it. Its intent has only the token, and it puts nothing into its saved state.
  It stays below the unlock window, so a lock leads back to it.
- **`SaveUnlockActivity`** opens a vault in its own engine, like
  `PasskeyUnlockActivity`. The write happens there while the window is attached,
  because cloud storage may have to ask the user something.
- **`LoginWriter`** is the Dart side. It gets one username, one password and the
  target, never the form.

### Calls from Kotlin to Dart

Over `app.authpass/popup/v1`, like the passkey calls. Every answer is a fixed
outcome with the texts for the window, never exception text. Kotlin asks who may
write before **every** call, as `mayWrite` does for passkeys.

| Call | Answer |
| --- | --- |
| `loginVaults` | The vaults that can take a login (id, name), or why there is none |
| `loginCheck` (target, username, password) | `new`, `same`, `refused`, or `known` with the entry's title, username, vault and a handle |
| `loginSave` (vault, target, username, password) | `saved` with a handle, `same`, `known`, or a problem |
| `loginUpdate` (handle, password) | `saved`, `known` (ask again), or a problem |
| `loginUndo` (handle) | `undone`, or a problem |

- A handle is random, kept in memory by `LoginWriter`, and stands for a vault, an
  entry id and a hash of the entry's fields. It dies with the save. An unknown one
  answers like `loginCheck`, so that the window asks again.
- `loginCheck` looks through **all** open vaults that AutoFill may use, before
  anybody picks one. Otherwise a login could be saved a second time in another vault.
- `loginSave` loads the current file and **checks again itself**, like
  `OpenPasskeys.create`. An earlier attempt can have reached the storage although it
  looked like a failure. A second entry would hide both from the suggestions. It
  doesn't merge either. If the file changes before the write, it starts over once.
- `refused`: Android doesn't say for sure which app or website it is. Number 3 never
  asks then, so this is only a second check. The window offers no "Try again".
- "Try again" always starts with `loginCheck`.

Problems: `excluded`, `readOnly`, `unsavedEdits`, `unreachable`, `busy`, `failed`.
Each has its own text.

## 0. The plugin

`AutofillDelegate` gets `onSaveRequest(request, callback)` with a default that
answers like today (`onFailure`). The service passes a save request on before it
reads or logs anything. The example app stays as it is.

AuthPass uses the plugin from the submodule, so number 3 needs only a pushed commit.
A release on pub.dev is separate and needs Herbert's OK.

## 1. Writing to the vault

In `kdbx_bloc.dart`:

- **`updateSavedPassword(entry, password)`** changes the password and saves without
  merging. If that fails, it puts back the password, the modification time and the
  history, and leaves nothing unsaved. `_addAutofillUrl` already does this for a
  link, so both share the code that takes a change back. The password is always
  stored as a protected value.
- On a conflict it loads the current file and answers `changed`. It never tries
  again by itself, because the entry may be another one now.
- `savedEntryProblem` and `prepareSavedEntry` say why a vault can't take a login (the
  problems above). `canAddSavedEntry` and `refreshForSavedEntry` still answer yes or
  no for passkeys.

`LoginWriter` in `lib/autofill/login_writer.dart` has the rules:

- Same login: the exact website or exact app link, and the same username. An address
  without a scheme counts as this website too, because many people type only the host.
  Nothing is filled here, and replacing a password always asks. Such an entry still
  isn't suggested after an update, because suggestions need the full address. Compare
  usernames without spaces around them and with case. An empty username equals an
  empty one.
- Title: the host, the app's name, or the package name. It has to follow the rules
  of `_label` in `android_popup.dart` (at most 48 characters, no `/`, `\` or `@`).
  Otherwise the login would never appear as a suggestion. The password is stored
  exactly as it was typed.
- Leave out the recycle bin, entries removed by a merge, and excluded vaults.
- If several entries match, offer each of them. Never guess.

Tests: save and update; failure before and after storage accepted the write; an
attempt that was stored but reported as failed, then tried again; conflict; offline;
unsaved edits; excluded; two matches; a saved login is offered for the same form.

## 2. Share the passkey code

No change in behavior. Passkey tests pass unchanged.

- `PasskeyWriter`, `passkeyWriter`, `beginPasskeySave`, `endPasskeySave` and
  `passkeySaveLost` become a `VaultWriter` for both. As today, a passkey is refused
  while something else is being written. It doesn't wait.
- The core of `PasskeyUnlockActivity` that has nothing to do with passkeys moves to
  a base class: engine, protected window, "unlocked" channel, `vaultVersion`, and
  ignoring Back while saving. It must work from Android 12. `OnBackInvokedDispatcher`
  exists only since 13, so Android 12 uses the `blocksBack` hook of `MainActivity`.
- `PasskeySession.track` stays with passkeys. It closes a window after two minutes
  and when the screen turns off, which would end a save.
- `PasskeyUnlockScreen` and `AndroidPopupSession.isPasskey` become general enough for
  a second kind of session.

**Left for the numbers that need it.** Number 2 was built for one save per window.
Undo, "Try again" and the lock need more:

- `VaultUnlockActivity` never ends a save: `saving` stays set, Back stays blocked on
  Android 13 and later, and `version` is the old one, so `onlyWriter()` says no from
  then on. It needs an `endSaving()`.
- A session name that Dart doesn't know in `UnlockRequest` opens the whole app in that
  window. Add a test for the names when the save window gets its own.
- `ignoreBack()` does nothing on Android 12. A plain activity such as `SaveActivity`
  has to override `onBackPressed` itself.

## 3. Recognize forms and ask

**`savePlan`** next to `popupPlan`. Both use one walk over the form, so that they
can't disagree about fields. `popupPlan` gives exactly the same answers as before.

- A login: the same fields as `popupPlan`.
- A sign-up: one or two fields for a new password, and at most one username.
- Refused: codes, cards, a current and a new password together, more than two
  passwords, websites that aren't https or not in one of the five browsers, and
  websites inside an app.
- In a browser only fields inside the web page. Firefox's own dialog has two login
  fields.

**`SaveInfo`** goes with every answer: rows, "Unlock AuthPass", no match, too slow,
and a form that is only a sign-up. Android uses only that of the last answer. Not in
the compatibility mode (`FLAG_COMPATIBILITY_MODE_REQUEST`), and not with the switch
off. Then the answer is the same as today.

- Required: the password. Optional: the username and the second password.
- `FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE` only for apps.
- A sign-up gets no answer today, which ends Android's session. With a `SaveInfo` the
  session stays, and every field can make a new request. Test that on a long form.

**Client state.** One class writes and reads the whole bundle, because each answer
replaces the last one. It has a version, the ids of username and passwords, and empty
places for a token (part 4) and the id of an earlier username field (part 7). An
unknown version counts as empty.

**`onSaveRequest`.** The client state comes back through the app, so it proves
nothing. Make the `savePlan` again from the form in the request, and use only ids that
are in both. App and website come from that form too. Read only those fields. If the
password is empty or only bullets, or if two new passwords differ, the window says
that nothing was saved, and why.

Number 3 ends with a stub: it drops the values. The switch has no screen yet, so
nobody can reach this in a release.

Tests: each kind of form, every answer with and without the switch, the compatibility
mode, a changed client state, bullets.

**As built.** `PopupForm` is the walk, and `SavePlan.kt` has the rest.

- **An earlier form isn't lost.** If AuthPass gives no answer to a later form of the
  same screen, Android forgets the earlier one, or passes on both. So an answer to a
  form that can't be saved repeats the earlier `SaveInfo`, and `onSaveRequest` looks
  for the form that the client state belongs to. An example is a password that somebody
  makes visible, and then goes to the next field.
- **An app that clears its form when it is sent.** Since Android 15 only the required
  field keeps its text then. An empty second password therefore doesn't count as
  different, and the username is missing, so the window of number 4 asks for it.
- Saving is stricter than filling in one point: a password field that is named like a
  code or a card, such as "cvv", is no login. "pin" is one.
- A sign-up is also refused if the page has a hidden field for the current password, or
  if its form is called something like "change", "reset" or "forgot". An app doesn't
  tell such names, so there only the hints count.
- If a page has several forms, the username must be in the same one as the password.
- A field that is only marked as an email address isn't a username, as for filling. A
  login by email then has no username, and the window of number 4 has to ask for it.
  That may be often. Look at it on the phone before number 9: the text of that field
  could be the suggestion.
- **`onSaveRequest` must never throw,** not in number 4 either. That ends the process
  and loses the login. Store the [marker](#never-lose-one-silently) before anything
  that can fail.
- Not tried on a phone yet: a sign-up that now gets an answer, what Android shows as
  the question, and whether it stays quiet after a fill that AuthPass confirmed first.

## 4. Save a new login

`onSaveRequest` puts the values into `PendingSaves`, stores the
[marker](#never-lose-one-silently) and answers at once with
`SaveCallback.onSuccess(IntentSender)`. The intent is immutable and can be used once.

1. If AuthPass has the vault open, start with `loginCheck` at once, and save if there
   is nothing to decide. This doesn't wait for the window.
2. Username missing: a field to type it, and "Save without". Say there that AuthPass
   then can't suggest the login on a form with a username.
3. Afterwards "Saved to *vault*". It closes by itself after the time from
   `AccessibilityManager.getRecommendedTimeoutMillis`, at least five seconds.
4. A failure stays open with the reason and "Try again", "Another vault" (if there is
   one), "Copy password" (`SecretClipboard`) and "Discard".

An apparent match in the launcher can be stale. Before saying the login is already
saved, reload the vaults and check again. Allow a minute for `loginCheck` in both
windows, including the storage timeout of 50 seconds.

**Recovery after lock.** The site may already have accepted the password. Keep the
login in memory while its window is open. After a failure, the session that checked
the login can still copy it while unlocked. Otherwise each tap on "Copy password"
asks Android for a strong biometric or the device credential. Only the same pending
save in the same foreground window may use that result, once. Locking, leaving the
window or starting another attempt cancels the check. Cancelling either prompt
keeps the login. If Android cannot verify the user, leave the window open and
unlock a vault to retry the save or set up a screen lock to copy.

One function decides whether a save asks a question. Decision 2 of the plan wants to
be able to ask every time after all.

**Several saves.** While something is being written, the others wait, and then start
again with `loginCheck`. A question never holds up others. Otherwise one save that
waits for a master password would block the next one. Every `SaveActivity`
shows its own save.

**The window never sits in the task of the app with the form** (`FLAG_ACTIVITY_NEW_TASK`).
There, a tap on the icon of a browser would close it, as the phone showed. Each window
has a task of its own (`FLAG_ACTIVITY_MULTIPLE_TASK`). In a common one, the first
window would take the others along when it closes.

| What happens | Result |
| --- | --- |
| Turning the phone | The same question again |
| Home, another app, screen off | The values stay. The window is among the recent apps. It can come back by itself, see below |
| Back, "Cancel" or "Discard" | Ask before discarding a locked or failed login with a password. Other questions close immediately |
| The app or Android closes the window during a question | Lost. Drop the values and report it |
| The window is closed while checking or saving | It goes on as long as there is nothing to ask. The result is reported |
| The window opens again for a finished save | It closes without a message |

The window has an empty `taskAffinity`, so that it never joins the task of AuthPass
itself.

It must be among the recent apps, so no `excludeFromRecents`. Android removes a hidden
task once somebody goes home and opens another app, such as AuthPass to unlock the
vault. The window ends with `finishAndRemoveTask`.

**When it comes back by itself.** AuthPass has to be in front with an unlocked vault.
`PopupApplication` looks when a vault is opened, when the lock goes away, and when Dart
asks for lost logins. It brings back one window each time.

| The window shows | It comes back |
| --- | --- |
| The vault is closed | Every time, and tries again. Its text says so |
| Another failure | Once, if nobody has seen it. Whoever read the reason may be in AuthPass to change that |
| A question, or "Saved" | Once |

If Android removed the window or never opened it, AuthPass opens it again, as long as
the login is still in memory. If AuthPass is open twice, no vault counts as open, and
the window stays among the recent apps.

### Never lose one silently

**A toast isn't enough.** Android 13 and later drop toasts from the background if an
app may not show notifications, and AuthPass doesn't ask for that. So a loss counts as
reported only when a **window of AuthPass** has shown it: the app, the search, an
unlock window or the next save window. A toast can come in addition.

- **Marker.** Before answering Android, store one marker for each save: a random id
  and the time, nothing else. Use `commit()`, not `apply()`, because Samsung freezes
  the process right after the answer.
- Remove it once the login was saved, the user discarded it, or a window has shown the
  loss.
- A marker that no save in memory belongs to is a lost login. That covers the case
  that Android ended the process.
- The message: "An earlier login from *time* wasn't saved". No names.
- No window after two minutes: drop the values. The marker stays and gets reported. Not
  while the login is written or waits for its turn, because it can still be saved.
- A login that was saved without a window is reported the same way, as saved. Otherwise
  nobody would know.
- An unknown token (the process was ended, the window is restored) shows the loss.

**Texts** go into `app_en.arb`. The windows get them from Dart with each answer, in
the language of the user, like the search. Only the few that are needed without
Flutter ("not saved", "Unlock AuthPass") come through `build.gradle`, which knows only
English.

Tests (Robolectric, with Flutter replaced as in `PopupWindow.kt`): the way to
"Saved", every problem, each row of the table above, a window that never appears, two
saves at once, a passkey in between, a marker without a save.

**As built.** `PendingSaves.kt` has the values, the markers and the steps.
`SaveActivity.kt` only draws. `android_saves.dart` answers from the open vault with
`LoginWriter`, and `lost_logins.dart` reports losses in the app.

- The names of the texts are the same in `android_saves.dart`, `build.gradle` and
  `SaveActivity.kt`. A Dart test compares the first two.
- `loginCheck` also returns the vaults, so there is no `loginVaults`. `loginTexts` gets
  only the texts, for a form without a usable password.
- Number 4 alone can't open a vault. [Number 5](#5-closed-and-several-vaults) adds that.
- Losses are reported in the app and in the next save window, also on top of a vault
  that this window unlocked. The search and the unlock window for passkeys don't report
  them. Whoever fills a login there wants to go on, and the marker stays until one of
  the others has shown it.
- If the login turns out to be saved already, that counts as saved, also for the marker.
- A window that Android removed can come back for two minutes. After that the login
  counts as lost, unless it is being written.
- A vault is only taken without asking if it is the only one. If the chosen one can't
  take the login any more, or another one is only busy or has unsaved edits, the list
  appears, even with one vault.
- A missing username is asked for even if a login without one is saved for the site,
  because it can be another account.
- "Already saved" needs a vault that isn't being written and has no unsaved edits. The
  entry could still go away if that fails, or somebody only typed it.
- Once AuthPass tried to write to a vault, only the user can choose another one.

**Tested on the Galaxy A54** with Android 17 on 2026-12-27, with a debug build, made-up
logins and a vault on the phone:

- an app that opens a new screen, one that hides its fields, one that closes all its
  windows, and a sign-up; Chrome with a [test login](https://the-internet.herokuapp.com/login)
- saved, already saved, another password, two different passwords, no username
- Home and other apps during a question, then back through the recent apps, with a
  half-typed username; turning the phone
- a locked vault: Home, the icon of Chrome, AuthPass, unlock. The window came back and
  went on
- AuthPass ended during a question: reported in the app. A login lost with its window:
  reported in the next save window and in the app

Android's own dialog can be tapped while it still slides in. Such a tap can hit beside it,
and then Android drops the login without telling AuthPass.

On 2026-12-28 also with "Don't keep activities": Android destroyed the windows after
Home, and unlocking in AuthPass brought the save window back. Two saves at once had a
task each, and closing one left the other alone.

**Not tested on a phone:** the other browsers, and whether TalkBack reads
"Saved to *vault*" by itself.

Two reviews on 2026-12-27 found, among other things, a window that Android removed, the
wrong vault after "Try again", saves that didn't wait, and a missing username that was
never asked for. A third one found that the window came back too early, and not at all
after the lock of a vault with unsaved edits. Copilot then found that an unsaved entry
counted as saved, that a second try could take another vault, and that windows could
share a task. A last review found the same for an entry that was only typed into a
read-only vault.

## 5. Closed and several vaults

- `SaveActivity` starts `SaveUnlockActivity` if no vault is open in the app. A vault
  that is only kept for filling is read-only, so it has to be unlocked again, as for
  passkeys.
- More than one possible vault: a list with their names. There is no default.
- **Lock.** Only the app itself has an idle lock today (`LauncherLock`). The unlock
  window gets a small one of its own with the time from the settings, and closes when
  the screen turns off, but never in the middle of a write. Then `SaveActivity`
  appears again with the same question and an "Unlock" button.
- AuthPass is locked with an unsaved edit: nobody else may write. Say so, and keep the
  values until the window is closed.
- A cloud vault opens from its cache first. Load the current file before deciding.
- **AuthPass opened the vault during the save.** It may then hold an old copy, and its
  next save could remove the login. Passkeys refuse in this case (`undisturbed`).
  Here, check again through the app, and save again if the login isn't there. Say
  "Saved" only after that.

Tests: Android 12 and 14 in Robolectric, the lock in the middle of a question and of a
write, several vaults, none that can be written, AuthPass opened during the save.

**As built.** `SaveUnlockActivity.kt` is the window, `IdleLock` its lock. `SavePanel.kt`
draws the questions for both windows. `RequestUnlockScreen` has a second kind, `login`.

- `SaveActivity` opens the unlock window by itself, but only once after the user did
  something. Whoever leaves it finds "Unlock your vault to save this login." with
  "Unlock" and "Copy password".
- The questions and "Saved" are on top of the unlock window, because its vault is open
  only as long as the window.
- "Open AuthPass and unlock your vault" is left for the cases where nobody else may
  write: AuthPass holds a locked vault with unsaved edits, or is open twice.
- When it locks, a question disappears, because it can name the vaults. A reason for a
  failure and "Saved" stay. A half-typed username stays too.
- Before `loginCheck` answers, it loads the current version of every open vault. An old
  copy never decides: if the login is only found there, it says that it couldn't load
  the vault.
- "Another vault" shows the list if several are open. Otherwise the user can open one
  more, and then has to choose.
- AuthPass opened a vault during the write: "Saved" appears after AuthPass has checked.
  If only other vaults are open there, nothing can overwrite the login, so it counts as
  saved. If AuthPass can't answer, the login is reported as not saved. That is careful,
  because it can be saved after all.
- If AuthPass opens a vault earlier, the unlock window closes as soon as somebody
  unlocked a vault there or answers, and the login is saved through AuthPass.
- Android ends the unlock window during a write: after ten seconds the login counts as
  not saved, with "Try again".

Limits:

- The texts before the first vault is open are English, as they come from `build.gradle`.
- If a storage needs a new sign-in, the window only says that it couldn't load the
  vault. The user has to open AuthPass for that.
- Every save unlocks its own vault. Two saves ask twice for the master password.
- With several vaults open in the window, one that can't be loaded doesn't stop a save to
  another. If the login is only in its newer version, it's saved a second time.
- If the copy of a vault that can't be loaded has the account, the login can't be saved
  elsewhere either. The password can be copied.
- With "lock at once", choosing a file in another app for a second vault closes the
  window and its vaults. AuthPass itself locks then too.
- AuthPass only reports a vault once it has opened it. If somebody unlocks AuthPass and
  leaves it within that moment, while the window writes, AuthPass can hold an older copy
  without anyone noticing. For a vault in a cloud its next save finds the conflict, for a
  file on the phone it doesn't.

**Tested** in Robolectric for Android 12 and 14 with the real windows, but without
Flutter, and in Dart with a made-up storage. Each rule was removed once, and a test
failed.

**Tested on the Galaxy A54** with Android 17 on 2026-12-28, with a debug build and two
vaults on the phone. AuthPass wasn't running before each save:

- a wrong and the right master password, Back out of the unlock window, "Unlock"
- saved, already saved, another password, no username, turning the phone
- the lock after a minute: typing extended it, and the half-typed username was kept
- a question left with Home, then unlocking in AuthPass: the same question again, and the
  login saved through AuthPass
- a vault file that can't be written: the failure, the unchanged file, "Another vault"
- no login twice in the end

This showed that the unlock window opened a second time after "Another vault" and Back.
Fixed, and tried again.

A review on the same day found that "Another vault" could report a login as saved after
a write that AuthPass had disturbed. It isn't offered any more then, and the window looks
into the vault that was written.

If somebody turns on Quick Unlock while unlocking in AuthPass, Android's fingerprint
question appears on top of the save window that comes back. Nothing gets lost, but it is
one question too many at once.

**Not tested on a phone:** turning the screen off, a key file, and AuthPass opened in the
middle of a write.

## 6. Update a password

- `same`: "This login is already saved", and nothing is written.
- `update`: shows title, username, website or app, and vault, with **Update password**
  and **Cancel**. Always a question.
- `changed`: load again, check again, ask again.

Tests: with an open and a closed vault, a failed save changes nothing (compare the
file's content), a conflict asks again.

**As built:**

- Several entries for one account are listed, each with its own "Update password". A
  protected title or username isn't shown. Two entries with the same title in one vault
  can't be told apart here.
- If none of the entries can be changed, for example in a read-only vault, the window
  says why instead of asking. If only some can be changed, only those are listed.
- After a failed update there is no "Another vault", because the account would then
  exist twice. "Try again" looks for the entry and asks again.
- If somebody deleted the entry meanwhile, the login is saved as a new one in the same
  vault, without another question.
- The question shows contents of the vault, so it goes away once AuthPass or the unlock
  window locks, and is asked again after unlocking. That also holds if AuthPass keeps
  the vault open behind its lock because of unsaved edits.
- If AuthPass opened the vault during an update from the unlock window, it loads the
  current version before it says whether the password is there.
- If another save is writing at the moment of the answer, the window waits and asks
  again. That save can have changed the entry.
- If it asks again after somebody agreed, a line says that the password isn't replaced yet
  because something has changed. The line names no entry, as only the vault may have
  changed. After a failure or a lock it isn't there, because these say why themselves.
- Dart remembers which entry a question was about, by the random id of the save. Kotlin
  only gets a random handle for it, with title, username and vault.

**Limit:** if AuthPass has several vaults open and somebody closes only the one with the
entry, the question stays until it is answered. Nothing can be written then.

**Tested:** Kotlin tests on Android 12 and 14 (Robolectric) and Dart tests. Each new rule
was removed once, and a test failed.

**Tested on the Galaxy A54 with Android 17** (2026-12-28): updating with an open vault, a
closed one and an ended process; two entries for one account; a username typed into the
window that already exists; a folder that can't be written, where the file stayed as it
was; closing the vault during the question, which hides the entry. A cloud
vault and a change on another device [came later](#tests-on-phones).

## 7. Undo and Edit

Both appear with "Saved", which stays while somebody touches it. Until then Dart
remembers the entry and the old password, and the unlock window keeps its vault open.
That window remains the only writer.

- **Undo of a new login** removes the entry with a second save, only if nobody changed
  it since. If that fails, the entry has to be back in memory.
- **Undo of an update** is a second normal change back to the old password. The new
  one then stays in the history, in case the website did accept it. The old password
  is also kept in memory, because a vault can be set to keep no history.
- A failed Undo says so and shows the entry: title, username, website or app, vault.
- **Edit** opens the entry form in AuthPass, if the vault is open there. In the unlock
  window there is **no Edit** in the first version, although the plan shows it always.
  That window is only made for choosing a login. The form would need saving, conflicts
  and a lock with unsaved edits there. Decided on 2026-12-27.

Tests: Undo of both with an open and a closed vault, without history, after somebody
else changed the entry, and with a failed save.

**As built:**

- Undo of a new login deletes the entry for good, not into the recycle bin, and other
  devices delete it too. If the save fails, `KdbxFile.restore` brings it back and drops
  the record of the deletion, so that a later save can't delete it after all.
- "Nobody changed it" compares all fields. For a new login its history has to be empty
  and its time of change the same, because everything in it gets deleted.
- Undo loads the current version first. If somebody deleted the new login already, or
  the old password is back, there is nothing left to do, and the window says "Undone".
- If somebody else changed the entry, it stays as it is, and there is no "Try again".
- After any other failure "Try again" is safe. Storage can have done it although it
  reported an error, so Dart looks first.
- If AuthPass opened the vault during an Undo in the unlock window, the window says that
  it couldn't undo it, because AuthPass can have a copy with the login.
- With Undo the window closes after 8 seconds instead of 5, or later if Android's
  setting for that says so. Every touch starts that again.
- If the vault closes or AuthPass locks, Undo and Edit go away, and so do the title and
  username of a failed Undo. Dart forgets the entry and the old password with the window
  or the vault.
- If AuthPass has several vaults open and closes only the one with the entry, Undo and
  Edit stay. Undo then says that it couldn't undo it, without the entry and "Try again".
- If Android closes the window during an Undo, it goes on. A failure is reported as "An
  earlier login was saved".
- Edit leaves AuthPass as it is if somebody is in the middle of another entry there. The
  form waits behind other pages, for example an import.

**Limits:** after an undone update the history has one more version. If the process ends
during an Undo, nobody hears how it ended.

**Tested:** Kotlin tests on Android 12 and 14 (Robolectric) and Dart tests, for Edit in
the layouts of phone, tablet and computer. Each rule was removed once, and a test failed.

**Tested on the Galaxy A54 with Android 17** (2026-12-28), with an open vault, a closed
one and an ended process. Afterwards the vault file had every replaced password in the
history, and no login that was undone:

- Undo of a new login and of an update, and "Try again" after a failed one
- Edit, also with an untouched form of another entry open
- a login while an edit isn't saved: refused with the reason, then saved with "Try again"

**Seen there, and left as it is:**

- A window that somebody leaves before it closes comes back once with AuthPass, also with
  "Undone" or "already saved", which they have read.
- Edit opens the form above an untouched one, so Back leads to that.

**With a release build** (2026-12-28, vaults in the Downloads folder): saving, updating and
Undo with an open vault; Undo after only the vault with the login was closed; Edit while
"Create a vault" is open.

## 8. Rows that look the same

`_label` in `android_popup.dart` shows the title and the first letter of the username.
Rows with the same text are all left out. A saved login has the website as its title,
so this gets more common.

Add a second letter if that makes them different, and otherwise a number. This changes
the suggestions of people who never turn saving on, so it is a pull request of its
own. The plan lists it under part 4, but wants it before anything is saved.

**As built:**

- Until now one such pair left the menu without any suggestion, only with the search.
- Rows with the same text get a second letter if that tells at least two of them apart:
  "Shop · an•••" and "Shop · al•••". Those that still look the same get a number, for
  example "Shop · a••• (1)". Other rows stay as they were.
- A row never shows more than half of a username, and no second letter that nobody can
  see. A title that already looks like a number was added keeps its text for itself.
- The numbers count all fitting logins, also those which only the search shows. There,
  rows with different addresses need nothing, because each shows its address.
- The search shows ten results and asks to refine it only if there are more. Its numbers
  count only the results, so a login can have another number there than in the menu.
- In the keyboard the letters or the number have a text of their own, and a long title
  before them loses its middle: "A very long…a username (1)". Android gives the title all
  the space it wants, so they didn't show at all. If two different titles would look the
  same because of that, all rows keep the full ones.

**Limits:** the numbers follow the order in the vault, and say nothing about which login
is which. The same login in two vaults now shows up twice. After a tap on a suggestion
from before a lock, the window shows the row without the letter or number.

**Tested:** Dart tests, and a Kotlin test for the keyboard. Each rule was removed once,
and a test failed. On the Galaxy A54 with Android 17 (2026-12-28) with seven logins of one
app: letters and numbers in the menu and the search, and "an••• (2)" filled the login it
stands for. In Samsung's keyboard with a release build: two logins with the same long title
and no username, which show their number. Two long titles that would look the same
keep their full text there, with the username. **Not tested on a phone:** other keyboards.

## 9. Turn it on

- "Offer to save logins" under Settings → AutoFill, only from Android 12. Stored as
  unset, on or off. Unset means off for now.
- A card that mentions it once. `SetupCard` appears only for vaults created here, so
  this needs the older notices in the list.
- Analytics: one event with `saved` or `failed`.
- Release notes. Google Play allows 500 characters and 498 are used, so another line
  gets shorter. Herbert decided to drop "Fix dark mode".
- The plan says what is built, tested and untested.

**As built.**

- `offerSave` answers null as long as nobody chose. As with the other switches, Android
  refuses a change while AuthPass is locked, and the page says so.
- The card is a `Notice` in the list. It appears if AuthPass fills logins, nobody chose,
  and there is no suggestion for a new vault. To dismiss it is no choice, so a later
  version can still turn saving on for these people. A choice in the settings removes it.
- The event is `autofill`, `save`, described in [analytics](../analytics.md). It counts
  what the Dart side has written or couldn't write. Lost logins are only reported to the
  user.
- The receiver for adb is gone, because the switch does the same.

**Tested:** a Kotlin test for the switch, on Android 12 and 14 (Robolectric), and Dart
tests for the page, the card and the event. The rules of the card and the event were
removed once, and a test failed.

**Tested on the Galaxy A54 with Android 17** (2026-12-28): never chosen, on and off. The
card waits for the suggestions for a new vault, and its button works at once. Without a
choice and turned off, Android asks nothing. The log has no login, password or app of a
save. **Not tested:** whether the event arrives, because debug builds send none.

## Tests on phones

**With a release build on the Galaxy A54 with Android 17** (2026-12-28), besides what the
parts above say:

- Quick Unlock with a fingerprint from an ended process, and the master password after
  "Cancel".
- With TalkBack on, saving and Undo work and all buttons have a name. It speaks after the
  window opens, but nobody has checked yet what it says.
- With Android's setting for more time, the window stays longer.
- In one of 13 saves Android never opened the window. The login was in the vault, and
  the next window said that an earlier login was saved. It didn't happen again, and the
  log shows no reason.

**With a vault on a WebDAV server**, the same day and phone, with a release build of `main`
at `f06ac5ae`. The server was Apache on the computer, connected by USB:

- A new login, an update and Undo with an open vault, and a new login with a closed one.
  AuthPass loads the current file first and only replaces the version it has read.
- Another device adds a login in between: both are in the vault.
- Another device changes the same password during the question: AuthPass doesn't replace it
  but asks again. After the second tap, the other password is in the history. The question
  looked the same as before, as if the first tap did nothing. Now a line says that
  something has changed. Tried the same way later that day: it is there after the first tap
  and after turning the phone, and not after a failure and "Try again".
- No connection, with an open and a closed vault: "AuthPass couldn’t load the current
  version of this vault", and the server's file stays as it is. "Try again" saves it once
  the connection is back.

**Still to be tried:** what TalkBack says, a key file, turning the screen off, and the
storages with a sign-in of their own, such as Google Drive and AuthPass Cloud.

What was planned:

After number 7 and before number 9, with synthetic logins, with the dropdown and with
the keyboard:

- Galaxy A54 with Android 17: an app that opens a new screen, one that hides its
  fields, one that closes all its windows after the login, Chrome, Brave, Firefox;
  Edge and Samsung Internet don't offer it.
- Open vault, closed vault, two vaults, a real cloud file, a cloud file without a
  connection.
- Update, a failed update, Undo of both.
- Screen off, Home and back, and turning the phone during a question.
- Home during an upload. Samsung freezes AuthPass then, so the upload stands still
  until somebody comes back. Check what is reported.
- Stop the process during a question: the next window says that a login wasn't saved.
- A long sign-up form: no delays while going through its fields.
- The switch off: Android never asks.
- Once with a release build.

**Untested: Android 12 on a device.** Herbert decided on 2026-12-27 to skip these
tests, on a phone and on an emulator. Android 12 stays supported. Robolectric tests
for it stay part of the numbers above. They can't show:

- how the save window opens there. How Android starts it was only read in the current
  source, not in that of 12 to 14
- how Back behaves in the save and unlock windows, which use another way than on
  Android 13 and later

## Review

A Fable agent compared this page with the code and with Android's source on
2026-12-27. It changed the following: losses are reported in a window and not by
toast, `loginSave` checks again itself, only writing waits, the end of a window is
defined, the unlock window needs a lock of its own, the limits for titles, where the
texts come from, and Undo and Edit as a pull request of their own.
