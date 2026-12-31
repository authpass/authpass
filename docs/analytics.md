# AuthPass usage statistics

Native releases with a Matomo endpoint use site 2 on stats.codeux.dev. In
**Settings → Security and privacy**, **Share usage statistics** is on by
default. Existing opt-outs are preserved. Turning it off closes the sender
immediately and deletes the local visitor ID. Turning it back on requires a
successful settings write and creates a new ID. Previous reports remain.
A failed settings write leaves the sender off
for this session and shows a retry button. The profile stores its opt-out
in a separate `analytics-disabled` file. Each sender checks this marker and
the current visitor ID before transmission so a stale AutoFill engine cannot
resume sending under an old ID.

Matomo's `_id` is 16 lowercase hex digits from eight random bytes. The app
stores it in `analytics/current/id` under the profile, separately from
vaults and account data. Android backup and device transfer rules exclude
the directory. Apple builds mark it as excluded from backup. The app never
sends a Matomo account user ID (`uid`).

Web, F-Droid, development, Test Driver, Firebase Test Lab and the iOS
simulator do not report. Apple credential providers send no analytics
over the network.
The public website uses its own site 6. A click through to the web vault
is the last thing the website measures. Do not join website and app users.

## Visit dimensions

The native app expects these visit IDs. Adding a dimension does not populate
historical visits.

| ID | Name | Value |
| --- | --- | --- |
| 1 | platform | Operating system |
| 2 | buildnumber | Numeric package build |
| 3 | App version | Three-part version |
| 4 | Distribution | Known store or package marker, otherwise the Flutter build variant |
| 5 | Release track | stable, beta, development or unknown |
| 6 | Architecture | CPU family reported by the Dart runtime, or unknown |
| 7 | Linux distribution | Known `ID` from os-release, other or unknown. Linux only |
| 8 | Linux desktop | Known name from `XDG_CURRENT_DESKTOP`, other or unknown. Linux only |
| 9 | OS version | Major or major.minor when available, unknown on Linux |
| 10 | Device manufacturer | Apple or a known Android maker, other or unknown |
| 11 | Device family | Recognized label such as Galaxy A54 or iPhone XR, other or unknown |
| 12 | Device type | phone, tablet, desktop or unknown |

Site 2 has all twelve visit dimensions configured. For a separate instance
with only eight slots, an administrator can [expand Matomo's database schema](https://matomo.org/faq/how-to/faq_21121/)
once with `./console customdimensions:add-custom-dimension --scope=visit --count=4`.
Configure the four active visit dimensions in order and verify the IDs.

The device labels in `authpass/lib/bloc/analytics_device.dart` exclude names
chosen by users, serial numbers, hardware identifiers and raw build strings.
Android estimates phone or tablet from the shortest display side (600 dp
or more counts as a tablet). Foldables can change class.

Dimensions 7 and 8 show which Linux systems to test. The lists in
`authpass/lib/utils/linux_system.dart` are fixed. A name outside of them is
reported as other, because a rare system could point to one person. Versions
of the distribution or desktop are never sent. A Flatpak reads the file of the
computer. The Snap isn't allowed to, so it always reports an unknown
distribution. The `system-observe` plug would allow it, but also much more.

The release scripts source `authpass/_tools/analytics-flags.sh`. Branches
outside the short allowlist and local builds without a ref use unknown.
The track describes the build branch, or `beta` for a tag like `v1.2.3-beta.4`.
An artifact can be promoted later.
A sandbox iOS receipt is labelled ios-sandbox and can include TestFlight.
The Mac ZIP and store package reuse one archive. Linux archives and Debian
packages also share a build. Recognized Snap and Flatpak environments have
their own labels. Download mirrors and actual store approvals cannot be
deduced from these values.

## Reading the reports

Use Events → app → launch for first recorded launches, upgrades, downgrades
and repeat starts. The comparison uses the profile's previous build number.
A reset profile can look new. Android AutoFill picker requests can start
a separate Flutter engine and count as launches. For builds with persistent
IDs, use unique visitors over the whole reporting period to estimate active
installations. One person can have several installations. Clearing app data
or opting out and back in starts a new ID. Copying an entire desktop profile
can copy the ID. Earlier builds used a fresh ID on every start, so separate
those builds when comparing visitor counts.

* Onboarding records a choice. Vault creation and opening record success.
  An unlock attempt, a Quick Unlock attempt and a file open are different
  operations. One Quick Unlock can open multiple files.
* Category `onboarding` follows the first vault of a profile, step by step.
  The action is the step and the event name is what happened, see below.
* Category `cloud`, action `vaults` is what somebody finds in AuthPass Cloud
  when they want to open a vault from there: `none`, `one`, `several` or
  `failed`. Signing in comes before it and isn't counted here.
* AutoFill setup requests and provider state changes are separate.
  Android match and selection events describe the picker. On iOS the
  mirror result describes preparation of the extension's local copy.
  Neither confirms a successful login or a fill by the extension.
* Timings are ranges. Error events contain the reporting source only.
  At startup the sender holds up to 24 allowlisted events in memory until
  the preference check finishes. It discards these on opt-out or failure.
  Offline requests can be lost. There is no retry queue.

## Steps of the first vault

Filter category `onboarding`. The start screen says that steps are counted
and has a button to turn it off. For a first-vault funnel use the following
events in order, within the same reporting installation.

| Action | Page |
| --- | --- |
| welcome | The launcher showed onboarding with no vault history, once per start. `new` means no previous build recorded, `returning` means there was one. Opening the tour from an existing profile and starting a picker are excluded. |
| onboardingNew, onboardingExisting | Chose to create or open a vault. People can go back and try both. These events also occur on later tours. |
| firstVault | First success after welcome. `created` is a completed write, `opened` is opening an existing vault. Opening the vault just created adds no second success. |
| words | Five suggested words |
| typeWords | Typing them once |
| ownPassword | Choosing an own password instead |
| quickUnlock | Offer to unlock with biometrics. For an own password it is a switch, so it has no `seen` |
| newVaultPlace | Where to keep the new vault: `cloud`, `other`, or `later` for only on this device. Skipped if a cloud was chosen before, without any storage, and in the AutoFill popup |
| firstLogin | Suggestion to save a first login |
| autofill | Suggestion to turn on AutoFill |
| loginForm | The short form for the first login. `other` is the form with all fields |
| autofillSetup | How to turn on AutoFill. `done` is when somebody went to do it, `autofill` tells whether it is on |
| tryFilling | Trying it on a website. `done` is when the website was opened |
| secondPlace | Suggestion to keep the vault in the cloud, too |
| placeChoice | The page which offers AuthPass Cloud for that |
| cloudEmail | Entering the email address for AuthPass Cloud |
| cloudLink | Typing the code from the email, or opening its link. `failed` is a code which didn't sign in |
| placeExists | AuthPass Cloud already has a vault. `done` opens that one, `cloud` keeps both |
| placeSaved | Has no `seen`. The vault was saved in the second place |
| paper | Suggestion to have the master password on paper |
| practise | Typing the master password from memory, 1, 3, 7 and 14 days later and then monthly. `seen` is once for each time it asks, so again after locking. `later` is also Back. `other` is who forgot it and wants a new one, `doneWithHelp` is right after a wrong attempt |
| after7days, after28days | How far somebody got by then, see below |
| stopped | The app ended before the vault was there. The event name is the step |

| Event name | Meaning |
| --- | --- |
| seen | The page was shown, again after going back |
| done | Went on, or created the vault |
| doneWithHelp | Typed the words after looking at them again |
| changed | Asked for other words |
| own | Chose an own password instead |
| later | Did not want it now |
| back | Went back |
| cloud, other | Chose AuthPass Cloud or something else, or saved the vault there |
| copy | Only saved a copy |
| printed | Printed the sheet. `done` is when the password is on it |
| failed | Sending the email, the code from it, saving or printing didn't work, or the password typed from memory was wrong |
| never | Does not want to practise any more |

Start with distinct installations with `welcome → new` in the same build
range. Separate platforms, exclude development and `playstoredev`, and keep
unknown release tracks separate from beta. Compare each group with the
subset reaching the next step within a fixed window, for example seven days.
Allow the whole window to pass. For the create path, include both `typeWords`
done or doneWithHelp and the alternative `ownPassword` done. For existing
vaults, compare storage choice, unlock and first open. Report switches
between paths separately. A same-visit comparison misses later returns.

The last step in `stopped` is only visible when the app launches again.
An absent event may also mean an opt-out or missed request. A setup prompt
marked `later` is an explicit deferral. It does not imply the user left.

The suggestions after creating the vault have `seen` once, `later` if somebody
put them off, and `done` however it was done. A week and four weeks after
creating the vault, its first use sends `opened` and the name of every step
which is done by then. Compare those with `opened`, not with the vaults
created: the rest did not come back. There, `practise` is who typed the master
password at least once when it was time, on that page or to unlock.

For AuthPass Cloud, the way is `newVaultPlace` cloud, or later
`placeChoice` cloud, then `cloudEmail` done,
`cloudLink` done and `placeSaved` cloud. On `cloudEmail`, `done` means that the
email was sent. On `cloudLink`, it means that somebody signed in, and `changed` that
somebody went back for another address. The address is never part of an event.

The profile keeps the name of the last step until the
next start. It is only written while statistics are shared, and discarded
if they are off by then. The words, the strength of a
password and the name of the vault are never part of an event.

## Storage integrations

Filter category `storage`. Compare `choose` on the Open vault page with
`open` after a successful unlock. Recent files and Quick Unlock can open
without a choice. `create` records where the first write went and `saveAs`
records a successful change of destination. A vault can start locally
and later move to a cloud service. Count distinct installations by backend
for adoption, allowing for more than one backend per installation.

Names are limited to `authPassCloud`, `googleDrive`, `oneDrive`, `dropbox`,
`webDav`, `url`, `localOrPicker` and `other`. The system picker may expose
synced files. No URI, folder, server, filename or account is inspected for
classification. An offline copy counts under its configured provider.

## AutoFill adoption and handoffs

For each platform and build, compare installations observed with
`autofill → provider → enabled` to those with any provider observation.
An installation can report both enabled and disabled during the same period.
Count it once in the denominator. The state is sampled on Android, iOS and macOS
when the app checks the provider. A setup request only means the user asked
to turn it on. To measure use, count installations with at least one
`autofill → handoff → submitted` event during the period.

| Action in `autofill` | What it measures |
| --- | --- |
| chromePaired | A restored or changed desktop pairing. Pairing can remain after an extension was removed. |
| passkeyProvider | Android or Windows provider enabled or disabled. Windows waiting for activation counts as disabled. |
| offerSave | Android save prompt switch. Undecided is effectively off. |
| inlineSuggestions, previews | Android settings observed when the settings page refreshes. |
| chromeFill, chromeCode | A desktop login or code request from the paired browser. Status checks are excluded. |
| chromeSave | The desktop app saved a new browser login or the save failed. |
| chromePasskeyCreate, chromePasskeySign | Browser passkey requests on Windows and Linux. A hand-back to the browser is unavailable. |
| passwordFill | Apple password submission. |
| codeFill | Apple submission of a one-time code (TOTP). On Android a code only counts as a `handoff`. |
| passkeyCreate, passkeySign | Native passkey registration or assertion on Apple, Android and Windows. |

Use the platform dimension to split operating systems. `submitted` means
the app produced a response for the caller. Windows can also report
`savedOnly` when a registration was saved but the caller stopped waiting.
Available outcomes vary. Android passkey counts begin at the native
request to create or sign, after the chooser. Apple pickers can offer
passwords and passkeys together, so failed selections need not have a type.
On Apple, submitted passwords, codes and passkey assertions also contribute
to the existing `handoff` total. Never add the breakdown to the total.
Registration is separate. A mirror update only prepares a local copy.

In Matomo Events, filter category `autofill` and action `handoff`. Group by
event name and segment by platform and build. **Sum event values** (`e_v`).
One event can represent several attempts. Use separate trends per
platform because Android starts counting at selection and iOS at picker open.

| Event name | Android | iOS |
| --- | --- | --- |
| submitted | Plugin returned a dataset to Android | Provider returned a credential or passkey assertion |
| cancelled | Sharing declined or dialog dismissed | Picker cancelled or biometric prompt declined |
| unavailable | Selection went stale or plugin returned false | Missing or changing mirror, or biometrics unavailable |
| noMatch | See the separate match event | No matching entries |
| failed | Exception during selection | Lookup or credential read failed |

For a handoff rate among actionable attempts, divide submitted by the sum of
submitted, unavailable and failed. Show cancellations and empty results
separately. Do not add Android's existing selected event to submissions.
Neither system tells AuthPass whether the destination accepted a password.
Abandoned requests and process exits can go unobserved.

The app creates a private Android cache or a shared Apple App Group cache
when reporting is enabled. Android counts each selection attempt once.
iOS counts the first terminal picker outcome. Each outcome is capped at
255. The counters exclude services, entries, error details, timestamps
and request IDs. The app drains counts on launch or resume and discards
older builds. Opt-out removes the cache. Contention, cache eviction,
picker shutdown and interrupted writes can lose observations. Report
dates reflect collection time.

### Chrome extension version

Site 2 has **Chrome extension version** configured as custom dimension
**13** in the **Action** scope, with no extraction rule. Use the same ID
and scope on other instances. Visit dimensions 1–12 describe the app.

Filter category `autofill` by `chromeFill`, `chromeCode`, `chromeSave`,
`chromePasskeyCreate` or `chromePasskeySign`. Break down the outcomes by
dimension 13. For example, count `chromeFill` events named `submitted`
for a version to see how often AuthPass returned credentials. A website
may still reject them. Count `chromeSave` with `saved` separately.

The version comes from the signed request. Store versions through 0.8.0
omit it. Manual installs can already supply it. A missing version on a
new app is `unknown`, including a request too large for the optional field.
Older app builds have no dimension. Pairing state and status checks cannot
identify the version used for an action. No visit-wide value is carried
over to other events.

## Saved logins

In Matomo Events, filter category `autofill` and action `save`. Android sends
it when a login which somebody typed elsewhere was written to a vault, or a
new password was. Nothing says which of the two it was.

| Event name | Meaning |
| --- | --- |
| saved | The vault was saved |
| failed | It wasn't saved. Also if AuthPass refused, for example because of an unsaved edit. Another try counts again |

Questions, dismissing them and Undo aren't counted. Neither is a login which
got lost before AuthPass could write it, for example because Android stopped the
process. If AuthPass was closed, the window which unlocks the vault sends the event,
and it can end before the request arrives.

## Verification

From `authpass/`, run
`flutter test test/analytics_test.dart test/autofill/android_autofill_test.dart`.
The integration CI jobs also run the Swift and Java counter tests on their
hosts. Flutter tests use
a mock HTTP client. Keep all test traffic away from production. When adding
a metric, verify the final request body with synthetic sensitive strings
and add a negative test for disabled analytics. Regenerate localization
and the built_value serializer when changing preferences.
