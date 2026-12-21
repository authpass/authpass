# Android autofill usability on the Galaxy A54

## What makes a login hard to finish?

Start with the unmodified app and its pinned plugin. Follow a person from
setup through their first login and a repeat login. Record where they
hesitate, get stuck, see the wrong suggestion or have to leave the app.
Rank the biggest problems by how often they occur, how much work recovery
takes and whether they risk sending a credential to the wrong field.

Use synthetic accounts and a disposable test vault. Keep the phone's
existing accounts, vaults, apps and settings intact. Record the Android,
One UI, keyboard, browser and AuthPass versions. Distinguish observations
on the A54 from code findings and desktop results.

## Walkthrough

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

## Leads to check after the baseline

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
