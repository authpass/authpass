# macOS AutoFill extension: investigation and plan

Status: design accepted and tried in a throwaway prototype on 2026-12-24
([results](#prototype-results)). Phases 1 and 2 are written, and
every build contains the extension. Signing in with passkeys and creating them are
written too, but not released. This expands phase 5 of
[plan.md](plan.md): passwords first, passkeys afterwards
([passkeys.md](passkeys.md)).

Statements are marked **confirmed** (source, code or test linked), or
**inferred** (our conclusion, not tested).

## Recommendation

Build the macOS extension like the iOS one:

- A native Swift extension with its own small UI.
- The existing Dart module (`autofill_module/`) runs headless inside it.
- It opens the mirrored vault with the cached key, after Touch ID.

After one Touch ID, AuthPass does not ask again for a short time, as on Android
([Unlocking](#unlocking)). Safari may still ask on its own, depending on a macOS
setting.

Filling works whether AuthPass is running or closed. Later, add a
connection to the app for the two things the extension should not do itself:
creating passkeys, and serving Macs without Touch ID.

This depends on Flutter running inside a real macOS extension. **The prototype
showed that it does.** If a later Flutter or macOS version breaks it, use the
fallback in [Architecture](#1-architecture).

## 1. Architecture

### Can Flutter run in a macOS extension?

`research.md` said no, `plan.md` assumed yes. The "no" was too strong.

- **Confirmed:** [flutter#124755](https://github.com/flutter/flutter/issues/124755)
  is still open, priority P3, with no linked fix. Its last comment is from
  October 2023.
- **Confirmed:** the issue is about *finding* the compiled Dart code. The engine
  looks for `App.framework` in the containing app, which a macOS extension may
  not read. A Flutter engineer
  [suggested](https://github.com/flutter/flutter/issues/124755#issuecomment-1736418829)
  giving the extension its own `App.framework`.
- **Confirmed:** our iOS extension already passes its framework explicitly
  (`AutofillEngine.swift`), so it does not depend on that lookup.
- **Confirmed by a local test** (Flutter 3.50.3, macOS 27.0.1, Apple Silicon,
  synthetic vault with 2000 entries): the unmodified module, started from a
  bundle shaped like an `.appex`, opened the vault and returned the right
  matches. Without the explicit framework the same program failed with the
  error from the issue.
- **Confirmed:** `FlutterMacOS.framework` is marked safe for app extensions,
  supports macOS 12 or later, and contains Intel and Apple Silicon code.

| Measured in that test (one Mac, release build) | |
|---|---|
| Engine ready | 95–340 ms |
| Vault open | 250–500 ms after start |
| First match result | 0.8–1.1 s after start |
| Memory with the vault open | about 145 MB |

This first test ran directly from a shell. The prototype later confirmed it in a
real extension, with the sandbox and the hardened runtime
([results](#prototype-results)). App Store review is still untested.

The memory would not fit on iOS. macOS has no such limit according to
[research.md](research.md), and it did not stop the prototype at 188 MB.

### Options compared

| | A. Swift + our Dart module | B. Swift asks the running app | C. Swift with its own kdbx reader | D. Swift + small Dart program |
|---|---|---|---|---|
| AuthPass closed | works | app must be started | works | works |
| New code | Mac UI, target, build | Mac UI, protocol, unlock flow in the app | kdbx, crypto, matcher and passkey signing in Swift | process handling, plus A |
| Shared with iOS | almost everything except UI | identity list only | nothing | matcher and vault code |
| Copy of the encrypted vault | yes, as on iOS | no | yes | yes |
| Without Touch ID | needs the app | works | needs another way to unlock | needs the app |
| Main unknown | Flutter hosted in an extension | starting the app reliably | size and long-term upkeep | starting a program from an extension |

- **A** is recommended.
- **B** is the fallback, and also the later addition. On its own it is weaker
  for AuthPass than for others: closing the last AuthPass window quits the app
  (`AppDelegate.swift`), so "not running" is the normal case.
- **C** is not worth it. It duplicates security-critical code we already have.
- **D** is the second fallback. The Chrome bridge already ships a Dart program
  without Flutter. A test version opened the same vault in about 150 ms and
  used 81 MB, but Dart's standalone runtime is Apple Silicon only in our SDK.

## 2. AuthPass closed or locked

**Can the extension start AuthPass?** In practice yes. Several apps call
`NSWorkspace` from the sandboxed extension. **Confirmed** in the source of
[Bitwarden](https://github.com/bitwarden/clients/blob/ea437a3f39b3677fc1cf3f5fec6b974b867cb09e/apps/desktop/macos/autofill-extension/CredentialProviderViewController.swift#L70-L101)
and [Proton Pass](https://github.com/ProtonMail/WebClients/blob/41a62206188089871fcd13eeaadcf7033d923619/applications/pass-desktop).
We found no Apple document that says this is supported for this extension type.
A background helper is possible too, but we found only one small project doing
it, and option A does not need one.

**What others do** (confirmed in source unless noted)

| App | How it works | App closed | App locked |
|---|---|---|---|
| [KeePassium](https://github.com/keepassium/KeePassium/blob/2711bc303063adcc70648ab0d6e3127c61adfcb7/KeePassium%20AutoFill/AutoFillCoordinator%2BquickMode.swift#L57-L105) | Extension opens the database itself | Works the same (inferred) | Unlock in the extension |
| [Strongbox](https://github.com/strongbox-password-safe/Strongbox/blob/c70fc7b021d9dfa2b18a6d7e13406e717dd5251a/macbox/Strongbox%20AutoFill/CredentialProviderViewController.m#L434-L459) | Opens the database itself, asks the app first when it runs | Works. Creating a passkey needs the app: "Strongbox must be running…" | Unlock in the extension |
| Bitwarden | Asks the app over a socket. Passkeys only | Starts the app and waits about 10 s | The app shows its lock screen |
| Proton Pass | Asks the app over XPC | "Please open Proton Pass" with a button | "Please unlock Proton Pass" |
| KeePassXC | No extension released. An [open pull request](https://github.com/keepassxreboot/keepassxc/pull/13051) asks the app | "Unable to contact KeePassXC" | Request is cancelled |

**What AuthPass users would see**

| Situation | Passwords (phase 2) | Passkeys (phase 4) |
|---|---|---|
| Database open in AuthPass | Choose, Touch ID, filled. For a short time after that, AuthPass does not ask again, but Safari may ([when](#prototype-results)) | Touch ID every time. Creating saves through the app |
| AuthPass quit or locked | The same. The app does not start | Sign-in is the same. Creating offers to open AuthPass and waits until it is unlocked |
| Database closed in AuthPass | "Open AuthPass to use AutoFill" and an **Open AuthPass** button | The same |
| Mac without Touch ID | A message that this needs Touch ID, until phase 3 | The same |
| Old database format (kdbx 3) | Not offered, as on iOS | Not offered |

This follows the existing code for iOS. Closing a database deletes its mirrored
copy and key, and so does closing everything and forgetting quick unlock.
Locking deliberately keeps them (**confirmed**, `closeAllFiles` in
`kdbx_bloc.dart`). Quitting keeps them too (inferred: the Mac app has no code
that removes them on exit).

### Unlocking

**Decision: work as on Android.** One Touch ID unlocks password filling for a
short time.

What Android does today (**confirmed**, `LockPolicy.kt`, `LauncherLock.kt`):

- AuthPass locks after 5 minutes without input (choices: immediately to never).
- After leaving AuthPass or filling, AutoFill works for 60 seconds without
  another unlock (choices: ask every time, 30 seconds, 1 minute, 5 minutes).
  Locking ends that time early.

On macOS:

- Use the same choices and the same default of 60 seconds. Unlike on Android the
  time starts at Touch ID, and further fills do not extend it.
- End it when the screen locks, the Mac sleeps, the user locks AuthPass or the
  database is closed.
- The extension cannot see that the user locked AuthPass, because locking leaves
  the mirrored vault and keys in place. The app therefore writes a lock marker
  to the app group. The extension checks the marker and the list of databases
  before every fill.
- Passkeys ask for Touch ID each time. Otherwise AuthPass could not honestly
  tell the site that the user was verified for this request.
- iOS asks for every fill today. It could get the same setting later.

What others do:

| App | Behavior |
|---|---|
| [Strongbox](https://strongbox.reamaze.com/kb/autofill/convenience-auto-unlock-timeout-for-autofill) | Optional time after an unlock in which AutoFill does not ask again, for example 3 minutes. Without it, every fill asks |
| [1Password](https://support.1password.com/macos-autofill/) | Its app stays unlocked. The prompt at each fill comes from macOS and can be turned off |

**Apple's own prompt.** macOS has a setting, **Use Touch ID for autofilling
passwords**. AuthPass cannot change it. In the prototype, with the setting on,
every suggestion needed at least one touch, and two if the user touched the
sensor while AuthPass was locked. With it off, the short time worked fully
([details](#prototype-results)). AuthPass has to explain this next to its own
setting.

**Where the unlocked state lives.** In the memory of the extension. In the
prototype macOS kept the extension running between fills. If macOS ends it, the
next fill asks for Touch ID again. Never write an unlocked key to disk to work
around this.

## 3. Reusing the Chrome bridge

**Yes, for phase 3 only.** Passwords do not need it.

| Part | Reuse |
|---|---|
| Check of the calling process (`Peer.m`, `PeerIdentity.swift`) | Yes, with the extension's bundle id and its place in `Contents/PlugIns`. Both sides check each other |
| Message framing, socket lock and cleanup | Yes. The 1024-byte limit has to grow for passkeys |
| Socket | Add a second one. Today's accepts only the Chrome helper and serves one request at a time |
| Pairing, signed requests, site permissions | No. They exist because a browser profile has no identity of its own |

**Is "Apple Silicon and macOS 15" a real limit?** It is a choice for Chrome and
does not apply to the extension.

- *macOS 15:* the process check uses
  `SecCodeCheckValidityWithProcessRequirement`, and `Presence.swift` uses
  `LAEnvironment`. Both start at macOS 15 (**confirmed** in the SDK). macOS 14
  would need an older API for the check. Requiring macOS 15 for the connection
  alone is acceptable. Creating passkeys and Macs without Touch ID then need
  macOS 15.
- *Apple Silicon:* the build script targets it, and the bundled Dart runtime
  has no Intel code. The extension uses neither.

**Sandbox and app group**

- The extension and the app can share a socket in an app group folder.
  [Apple documents this](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.application-groups).
- Use `group.design.codeux.authpass`, the same name as on iOS, not the Chrome
  group. The Chrome helper then cannot reach the mirrored vaults.
- It must be a `group.` name. Names that start with the team id
  [do not work for sharing keychain items](https://developer.apple.com/documentation/xcode/accessing-app-group-containers),
  and the cached key is a keychain item.
- With a `group.` name, both provisioning profiles must list the group. If not,
  macOS 15 and later
  [refuse the extension without a prompt](https://developer.apple.com/documentation/macos-release-notes/macos-15-release-notes)
  in the Developer ID build.
- Socket paths are limited to 104 bytes. `autofill.sock` in this group leaves
  room for account names of up to 28 characters. Handle longer ones cleanly.

## 4. What can be shared with iOS

| Part | Shared? | Work for macOS |
|---|---|---|
| `autofill_shared/` | Yes | None |
| `autofill_module/` (Dart) | Yes | None. It needs a macOS build script |
| Vault mirror, `autofill_mirror.dart` | Yes | Remove the iOS-only check. Its reason, no macOS extension, goes away |
| Cached keys, `biometric_storage` | Yes | None expected. It already uses the right keychain on macOS and accepts a group |
| Identity list, `autofill_identities.dart` | Yes | Remove the iOS-only check |
| `AutofillIdentityChannel.swift` | Mostly | Different Flutter import and version checks |
| `AutofillVaultStore.swift` | Mostly | Different Flutter import, and message texts |
| `AutofillEngine.swift` | Partly | On macOS the Dart framework lives inside the extension |
| `CredentialProviderViewController.swift` | Request handling only | The base class is AppKit |
| List and settings screens | No, they are UIKit | Write them in SwiftUI. iOS could adopt them later |
| `add_autofill_target.rb`, `build_ios_framework.sh` | Approach only | The renaming of the engine is not needed: app and extension can use the same `FlutterMacOS.framework` (inferred) |

## 5. Project, signing and release changes

### Minimum macOS version

Keep the app at 13.0 and set **only the extension to 14.0**.

- The passkey-ready API starts at macOS 14 (**confirmed** in the SDK).
- Different minimums are normal: Bitwarden's extension requires 14.2 and its
  App Store app 12 (**confirmed**). On macOS 13 the app should hide the setting.
- Raising the whole app gains nothing and drops macOS 13 users. In
  [Homebrew's statistics](https://formulae.brew.sh/api/analytics/os-version/30d.json)
  for December 2026, macOS 13 has about 1.4% and macOS 14 about 1.9%. Homebrew
  users are mostly developers, so our own numbers may differ.

### In the repository

- **Target:** `AuthPassAutofill` in `macos/Runner.xcodeproj`, created by a
  script as on iOS. Bundle id `design.codeux.authpass.autofill`.
- **Extension entitlements:** sandbox, AutoFill credential provider, app group.
- **App entitlements:** add AutoFill credential provider and the app group to
  both files. [Apple requires](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.authentication-services.autofill-credential-provider)
  the AutoFill entitlement on both. Leave `keychain-access-groups` unchanged so
  existing quick unlock items stay readable.
- **`_tools/s1/build.sh`:** it copies `Release.entitlements` and then *adds* an
  app group list. Once the file already has one, that step must append instead.
- **Profiles:** add the extension to `ExportOptions.plist` and
  `ExportOptionsDeveloperId.plist`. `notarize-macos.sh` installs one profile
  today and needs two.
- **`check_release.py`:** also check the extension's signature, sandbox, group
  and entitlement in both builds.
- **CI:** build the Dart module before the archive, and add
  `--profile macos_appstore_autofill` in `ios.yaml` (which also builds macOS).
  The Developer ID export stays on a laptop.
- **Development builds:** Debug and Release share the bundle id
  `design.codeux.authpass`. Give development builds their own id and group
  first, or testing will touch the installed app's data.

### Only the maintainer can do this

**All done 2026-12-24**, in the Apple developer portal, team `64ZPC769JY`:

1. App ID `design.codeux.authpass`: enable **AutoFill Credential Provider** and
   **App Groups**, then select `group.design.codeux.authpass`.
2. Register App ID `design.codeux.authpass.autofill` with the same two
   capabilities and the same group.
3. For development: `design.codeux.authpass.debug` and
   `design.codeux.authpass.debug.autofill`, both with the two capabilities and
   a separate group, `group.design.codeux.authpass.debug`.
4. Create four profiles: Mac App Store and Developer ID, each for the app and
   the extension. Changing an App ID invalidates its existing profiles.
5. Store them in `secrets/release.yaml`.

Apple's [capability table](https://developer.apple.com/help/account/reference/supported-capabilities-macos/)
lists AutoFill Credential Provider for Developer ID as well as the App Store
(**confirmed**).

## 6. Keeping passkeys possible

**What the system provides** (**confirmed** in the SDK, macOS 14 unless noted)

- The `ProvidesPasskeys` capability, sign-in requests and registration requests.
- The client data hash and whether user verification is wanted. No origin: the
  system has checked the site.
- From macOS 15: the list of credentials to exclude, extension inputs such as
  PRF, and silent registration.
- Not on macOS at all: the system's save-password and generate-password
  requests. They exist on iOS and visionOS only. This answers spike S8.

**Do this in the password version**

- Use only the request-based API (macOS 14), never the older
  password-identity calls.
- Route by request type, and refuse unknown types with an error.
- Send identities to the system as a mixed list. `AutofillIdentityChannel`
  currently builds passwords only.
- Keep the Touch ID check as its own component that reports whether the user was
  verified *for this request*.
- Keep the record id as file plus entry.

**Avoid**

- *Password-only Swift code in the extension.* It would lead to a second
  signing implementation.
- *Letting the extension write the vault.* On macOS the app should create
  passkeys: the extension connects to it, or starts it. macOS then does not
  need the staging file planned for iOS (decision 8 in [plan.md](plan.md)).
- *Using the short unlocked time for passkeys.* It would break the verification
  rule.
- *Filling without Touch ID for as long as the vault is open.* An AI agent that
  controls Safari could fill passwords unnoticed. The short time after Touch ID
  leaves a smaller version of this risk, so agents still need a separate macOS
  account or AutoFill turned off.

With option A, sign-in runs the shared Dart core inside the extension on both
iOS and macOS. Only creating passkeys differs.

## 7. Chrome on macOS (S15)

**Passkeys: yes, by design, on macOS 14 or later.**

- **Confirmed:** Chrome uses Apple's system API for both sign-in and creation
  ([source](https://github.com/chromium/chromium/blob/aeab66a5ae52180fed801f26fb2fd15d7b092373/device/fido/mac/icloud_keychain_sys.mm#L312)).
- **Confirmed:** Apple says the API Chrome uses to list passkeys includes those
  [managed by third-party credential managers](https://developer.apple.com/documentation/authenticationservices/asauthorizationwebbrowserpublickeycredentialmanager/platformcredentials(forrelyingparty:)).
- **Confirmed:** Chromium developers
  [name 1Password and Bitwarden](https://github.com/chromium/chromium/commit/459dacf9f8d30d7f28b3ca5ac364c3d733179244)
  as providers that appear this way, and since early 2025 Chrome
  [shows the provider's name](https://github.com/chromium/chromium/commit/dffa0e82f452c5cd07beddbbd6521732d0297932).
- **Confirmed:** when creating a passkey, Chrome's button says "Apple Passwords"
  (formerly "iCloud Keychain"). Users have to pick that to reach another
  provider, so AuthPass needs to explain it.

So the macOS extension should cover passkeys in Chrome, and step 7 in
[passkeys.md](passkeys.md) is probably unnecessary. The agent rules in
[autofill-and-save.md](../agent-access/autofill-and-save.md) then apply: an
agent's Chrome profile can reach AuthPass passkeys through the system.

**Passwords: no evidence that Chrome uses system providers.** Its password
fields give macOS no
[input context](https://github.com/chromium/chromium/blob/aeab66a5ae52180fed801f26fb2fd15d7b092373/content/app_shim_remote_cocoa/render_widget_host_view_cocoa.mm#L3211-L3254)
(**confirmed**). The Chrome extension stays necessary for passwords.

**Open: a hands-on test, about 15 minutes.** Please run it in a separate macOS
test account, with a new, empty vault in a manager that already supports this.
Use 1Password, Bitwarden or Strongbox. Do not sign in to iCloud.

1. Install current Chrome and the password manager. Do not install its browser
   extension.
2. Turn the manager on in **System Settings → General → AutoFill & Passwords**,
   and turn **Passwords** off there.
3. In Chrome, open `https://webauthn.io`, enter a made-up name and choose
   **Register**. If Chrome offers several places, choose **Apple Passwords**.
   *Note whether the manager is offered and whether it saves the passkey.*
4. Choose **Authenticate**. If Chrome asks for access to passkeys, allow it.
   *Note whether the passkey is listed with the manager's name, and whether
   choosing it goes straight to the manager.*
5. Repeat step 4 in a second Chrome profile. *Note whether anything in the
   prompt tells the profiles apart.*
6. Quit the password manager and repeat step 4.
7. If step 3 offered nothing, sign in to iCloud with a test Apple Account and
   repeat it. This shows whether Chrome depends on iCloud.

Passes if steps 3 and 4 work. Step 5 decides the rule for agents.

## Phases

Sizes are relative. The estimate of 4–6 weeks in [plan.md](plan.md) is not
revised here.

| # | Phase | Size | Done when |
|---|---|---|---|
| 0 | Prototype (below) | S | **Done 2026-12-24.** Only Intel is untested, which does not hold up phase 1 |
| 1 | Foundations: development ids, profiles, target script, build, release checks | M | Both release builds contain the signed extension, and notarization and an App Store upload accept it |
| 2 | Passwords | M–L | Safari and a native app fill from an open vault and with AuthPass quit. It also fills while AuthPass is locked. The short unlocked time works, and the setting explains when Safari still asks. The [unlock requirements](#requirements-for-the-unlock-code-for-phase-2) are met and tested. Closed database, cancel, outdated key and missing Touch ID show the right message. Tested on macOS 14, 15, 26 and 27, and on Intel |
| 3 | Connection to the app | M | The app and extension accept only each other. The extension starts AuthPass when needed. Macs without Touch ID can fill after approval in the app |
| 4 | Passkeys | L | Sign-in works on macOS 14 and later, creation on macOS 15 and later, in Safari, Chrome and a native app. Sign-in works with AuthPass quit |

Phase 4 needs the shared passkey core from [passkeys.md](passkeys.md). Phases 2,
3 and 4 each need a security review.

### Phases 1 and 2 as built

- **Switch:** `AUTHPASS_MAC_AUTOFILL` in `macos/Runner/Configs/Autofill.xcconfig`.
  On in every build since 1.10.0. macOS offers an extension as soon as the app
  contains one, so `AUTHPASS_MAC_AUTOFILL=NO _tools/build-macos.sh` is the way to
  release without it.
- **Project:** `macos/add_autofill_target.rb` creates the target. Run it again
  after adding a Swift file.
- **Unlock code:** `macos/AuthPassAutofill/AutofillUnlock.swift`, without Touch
  ID, keychain or Flutter. `_tools/test-macos-autofill.sh` tests it, with one test
  or more for each [requirement](#requirements-for-the-unlock-code-for-phase-2).
- **Texts:** `macAutofillWindow…` in `lib/l10n/app_en.arb`, translated on Crowdin
  like all others. `_tools/mac_autofill_texts.py` puts them into the extension in
  every build. A text without a translation, or whose translation lost a
  placeholder, is shown in English. The warning before filling another site stays
  English until its translation is reviewed, see `REVIEWED` in that script.
- **Settings:** **Preferences → AutoFill** (`lib/browser/page.dart`, the Mac
  part in `mac.dart`), a page shared with the Chrome extension. It lists each
  open database with its switch, which covers both, and says where it is used.
  Chrome keeps its own approval for each database. The page also opens where
  Chrome can't be connected.
- **Files the app writes to the app group:** `autofill_manifest.json` and the
  vault copies as on iOS, `autofill_lock` (changed by every lock) and
  `autofill_settings.json` (the short time).

The security review searched the memory of the real Dart code after the unlocked
time. It found no password and no key, because every Touch ID gets an engine of
its own, which is shut down. One user name was left.

What remains, on purpose or for later:

- Turning AutoFill off in System Settings while AuthPass is closed leaves the
  encrypted copies until AuthPass runs again. Replacing AuthPass with a build
  without the extension leaves them for good.
- Another program that can write to the app group folder could choose a longer
  time, up to 5 minutes, before the user touches the sensor. It cannot fill
  without Touch ID or change what is filled.
- A database opened in the first moment after AuthPass started, before macOS told
  us whether AutoFill is on, gets its copy with the next save or the next time it
  is opened.
- Calls into the Dart code have no time limit. If one never answered, the sheet
  could still be closed, but its engine would stay until macOS ends the extension.
- macOS 26.2 can name an app by its id instead of a website. AuthPass then lists
  all entries and asks before it fills one.

Tested by hand on 2026-12-24, mostly in Safari on github.com, with macOS 27, a
development build and a made-up vault:

- Filled from an open vault, with AuthPass locked, and with AuthPass quit.
- No second Touch ID from us 40 seconds after the first. We asked again after
  106 seconds, and right after AuthPass was locked. Safari asked on its own in
  between, because of its Touch ID setting.
- Cancelling Touch ID fills nothing, and the sheet offers to unlock.
- After the vault was closed, its copy was gone and the sheet asked to open
  AuthPass.
- The list, its search, the message for an entry without a password, and the
  warning before filling an entry of another site. Return does nothing in that
  warning, so it cannot be confirmed by accident.
- A small native app with a user name and a password field. macOS offered us only
  in the password field, and both were filled.
- Locking the screen with the list open removed the list.
- Quick unlock of the app still opens a vault with Touch ID after a restart.

This found one bug: the sheet had a size of 0 x 0. It could not be seen, and it
blocked Safari's window until Esc was pressed. macOS sizes the sheet by its
constraints, not by its frame.

Not tested by hand: sleep, changed fingerprints, Macs without Touch ID, macOS 14,
15 and 26, Intel, and signed release builds.

### Phase 4, signing in with passkeys, as built

- **Finding and signing:** `matchPasskeys` and `signPasskey` in
  `autofill_module/lib/main.dart`, with the code of `authpass_passkey` that
  Android uses. The private key never leaves Dart. The iOS extension can call the
  same two.
- **Touch ID:** every sheet that can answer with a passkey starts with it, also
  within the short time. `AutofillRequest.sign` refuses unless it confirmed this
  very request. It then starts a new short time for passwords.
- **Suggestions:** the app gives macOS the site, user name, credential id and user
  handle of each passkey. Apple requires these. They are not secret, but they
  leave the encrypted vault, like the user names of passwords already do. iOS does
  not get them until its extension can sign in.
- **A clicked suggestion** can only be answered with that passkey. If it is gone,
  the sheet says so and offers no list.
- **The list** shows the passkeys of the site first, then its passwords. An entry
  with both has two rows.
- **Creating** is described [below](#creating-passkeys-as-built).
- **While Touch ID is asked for,** the window shows the AuthPass logo, the site and,
  for a clicked suggestion, the user name. The Touch ID prompt names neither. The
  window cannot be hidden: macOS only lets the extension ask while it is open.
- **Turned on, but not prepared:** macOS does not tell the app when the user turns
  AutoFill on. The app looks when it starts and when the user returns to it, copies
  the open databases and then leaves the file `autofill_switched_on` in the app
  group. Without that file and without a database the window says "Almost ready"
  and asks to open AuthPass.

The last two also apply to passwords.

**Tested by hand** on 2026-12-24 with a development build, macOS 27.0.1, Safari
and a local test page:

- Safari listed both passkeys of the vault. After Touch ID the page confirmed the
  signature, user, challenge, site and user verification.
- When the page allowed only one passkey, Safari offered only that one.
- With the vault opened before AuthPass was turned on in System Settings, Safari
  found no passkey until the user returned to AuthPass. The window now says
  "Almost ready" in that case.
- The window behind Touch ID shows the logo, the site and the user name.
- Signing in also works with AuthPass closed.

Still needed before a release:

- The same test in other apps and with a signed release.
- The icon. System Settings and Safari showed an empty one for the development
  build, although the app and the extension both contain it.

**Security review** of signing in, 2026-12-24, on commit `53f81cc2`: nothing critical
or high. Three findings are fixed:

- A damaged RSA passkey could stop new suggestions and break the list of its site.
- A passkey chosen from the list now only signs with the credential id of that row.
- One Touch ID can sign with a passkey for one minute, even if passwords stay
  unlocked longer.

### Creating passkeys, as built

Needs macOS 15. Before that, the window says so.

1. A website asks for a passkey and the user chooses AuthPass in the system's
   window. The extension shows the site and the account.
2. The extension asks the app which open databases can store a passkey. With one,
   it goes straight to Touch ID. With several, the user chooses first.
3. After Touch ID it sends the request to the app. The app creates the key, saves it
   in a new entry and only then answers. The private key never leaves the app.

If AuthPass is closed or locked, the window offers to open it, stays open and
continues once a database is unlocked. It then waits for a click before Touch ID,
because the user may still be in AuthPass.

- **Which databases:** open, writable, without unsaved changes, with AutoFill on and
  with a copy for the extension. Without a copy this Mac could not sign in with the
  new passkey.
- **One passkey per account.** If the site lists one we have, macOS gets the matching
  error, after Touch ID. If the site does not mention it, the window says that there
  is one already.
- **Lost answer:** if the window closes while the app saves, the passkey stays in the
  database. Trying again within ten minutes returns the same one. Android does the
  same, with the same code (`lib/autofill/open_passkeys.dart`).

**The connection** is a Unix socket in the app group folder, `app.sock`. Code:
`macos/Shared/`, `PasskeyListener.swift` in the app, `AppConnection.swift` in the
extension and `lib/autofill/mac_passkeys.dart`.

- **What proves who is there** is a random key in the keychain of our app group. Only
  programs signed by us, with a provisioning profile for the group, can read it. The
  app creates it and it never leaves this Mac. The app must know that Touch ID was
  asked for. The extension must know that the key it hands to the site is ours.
- Each side adds a random number to every connection. Both numbers and the key make
  two new keys, one for the question and one for the answer. Both messages are
  encrypted and authenticated with them (HKDF-SHA256, ChaCha20-Poly1305), so nobody
  can read, change or repeat them. Code: `macos/Shared/SecureConversation.swift`.
- **The check of the calling process is only a first filter**: our team, the exact id,
  a release channel (or a development signature in a debug build) and the place inside
  the app. It asks the kernel who used the other end last. A program can connect,
  write and then replace itself with our real one, so it passes. The review below
  found this.
- The socket and folder of the Chrome bridge are separate, so the Chrome helper cannot
  reach this one.
- Another program of the user can still delete or replace the socket. Then creating
  does not work until the user returns to AuthPass, which opens it again. The window
  offers that. If something else answers on the socket, it says after half a minute
  that something is wrong. A program that holds the lock file `app.sock.lock` keeps
  AuthPass from listening for as long as it runs. Neither gets it an answer or a
  passkey.
- The app can do two things over it: list the names of databases that can store a
  passkey, and create one. It never sends an entry.
- `_tools/check_mac_peers.sh` checks with a signed development build that the two
  accept each other, and that the app refuses the same program from another place and
  the real extension without the key. It also checks that a program without our
  profile does not get the key.

**Tested by hand** on 2026-12-24 with a development build, macOS 27.0.1, Safari and a
local test page:

- A new passkey passed the page's checks, was in the database afterwards and could
  sign in. Creating was tested again with the encrypted connection.
- A passkey the page already knew was refused after Touch ID, without a second entry.
- With AuthPass closed, the window asked to unlock the database and continued by
  itself.

**Security review** of creating, 2026-12-24, on commit `8091d023`. One high finding:
the check of the calling process could be passed by a stranger, in both directions.
The key described above fixes it. Three low findings are fixed too: a socket somebody
else removed, connections that never ended, and account names with hidden characters.

A second review, on commit `c674a619`, confirmed that the high finding is closed. It
found that a passkey was saved but not handed to the site if saving took longer than
five seconds. That and four low findings are fixed. A code review of the whole pull
request, on commit `52a4d2aa`, found nothing serious. Its five small findings are fixed.

Still needed before a release: a signed release, and a native app.

## First prototype

A throwaway build under the development ids, with a synthetic vault: a small
host app and an extension containing `autofill_module`.

It has to answer:

1. Does the Dart module start when macOS launches the extension, sandboxed and
   with the hardened runtime?
2. Can the extension use the app's copy of `FlutterMacOS.framework`?
3. Can it read the mirrored file and, after one Touch ID prompt, the cached key?
4. Does Safari fill the chosen password with the host app closed?
5. How long do the first and later fills take, and how much memory is used?
   Repeat with 5000 entries.
6. Can the extension start its host app, and does Safari's sheet survive that?
7. Does it also work on an Intel Mac?
8. Does the extension stay alive between fills, so a second fill within 60
   seconds needs no Touch ID?
9. Does macOS show its own Touch ID prompt in addition to ours?
10. Does the extension see a lock marker written by the app, and stop filling
    without Touch ID at once?

**What the maintainer has to do:** allow Xcode to
sign with the development certificate, and turn the extension on in System
Settings. Preferably in a separate macOS account.

**Decision rule:** if 1 or 3 fails and cannot be fixed within a few days, switch
to option B. In that case question 6 becomes the critical one.

### Prototype results

**Continue with option A.** Questions 1 and 3 both passed. Only question 7
(Intel) is still open.

Tested on 2026-12-24 on one MacBook Pro (M3 Pro), macOS 27.0.1, Flutter 3.50.3,
in Safari on a local test page. Release build, sandboxed, hardened runtime,
development signing.

The prototype is not merged, because its unlock code is not safe to reuse. To
repeat a test, use
[commit f4b51e2b](https://github.com/authpass/authpass/tree/f4b51e2b8ba9088f5c5bbac59dc51363f466a134/authpass/_tools/autofill_macos),
which has a README.

| # | Result |
|---|---|
| 1 | **Yes.** macOS started the extension and the Dart module answered 140 ms after the request |
| 2 | **Yes.** The extension contains only the Dart code and uses the app's `FlutterMacOS.framework` |
| 3 | **Yes.** It read the vault and, after one Touch ID, the cached key. Without Touch ID the key was refused (checked in the host app) |
| 4 | **Yes.** Also with neither the host app nor the extension running |
| 5 | Measured, see below |
| 6 | **Yes.** macOS reported the host app open after 0.4 s, and its own code ran after 0.8 s. The sheet stayed, and an entry chosen there was filled |
| 7 | **Waiting** for a run on an Intel Mac. The build contains Intel code |
| 8 | **Yes.** One process served all fills for almost ten minutes, with gaps of more than three minutes. It was still running after 30 minutes, when we stopped it for the cold start test. A second fill within 60 seconds needed no Touch ID from us. Not tested: quitting Safari, low memory, or a second app |
| 9 | **Yes, in one case:** two touches when the user touches the sensor instead of clicking the suggestion, and we are locked. See below |
| 10 | **Yes.** After a lock with 20 seconds left, the next fill, 8 seconds later, asked for Touch ID |

**Times and memory**

| | 2000 entries | 5000 entries |
|---|---|---|
| First fill in a new process, without the wait for Touch ID | about 1.1 s, of which 0.65 s is starting the process | about 0.9 s, of which 0.4 s is starting the process |
| Later fill, after Touch ID was accepted | 0.35–0.37 s | 0.43–0.47 s |
| Fill while still unlocked | 7 ms for a suggestion, 5 and 39 ms from the list | 5 to 12 ms for a suggestion |
| List shown, after Touch ID was accepted | 0.6 s | not measured |
| List shown while still unlocked | 0.16 s | not measured |

These times end when the extension hands the password to macOS, not when the
field is filled. Each first fill was measured once. Without starting the process
they took 0.47 s and 0.56 s, so the larger vault is not faster. The extension's
view went away about 5.5 seconds after the last hand-over. The page could be used
before that.

Memory grew by about 40 MB each time the 2000-entry vault was opened again: 72,
111, then 154 MB, and then 75 MB. With 5000 entries it was 110 and then 188 MB.
macOS did not end the process. Closing the vault after 60 seconds did not lower
the number, so **decrypted content may stay in memory after the unlocked time**.
The security review of phase 2 has to cover that. Peaks were not measured.

**Safari's own prompt (question 9).** macOS has a setting **Use Touch ID for
autofilling passwords** in System Settings, **Touch ID & Password**. It was on on
this Mac; whether that is the default was not checked. While it is on, Safari
also waits for Touch ID as soon as a suggestion is showing, so the user can touch
the sensor instead of clicking.

Number of touches for one fill:

| | Setting on, touch the sensor | Setting on, click | Setting off, click |
|---|---|---|---|
| Suggestion, we were locked | **2**: Safari, then we | 1: we | 1: we |
| Suggestion, we were unlocked | 1: Safari | 1: Safari, after our fill | **0** |
| Entry from our list, we were locked | – | 1: we | not tested |
| Entry from our list, we were unlocked | – | 0 | not tested |

The touch column and the last column were tried once each. Inferred: for a clicked
suggestion Safari asks only if the extension filled without showing its sheet.

What this means for the design:

- With the setting on, the short unlocked time avoids the second touch, but every
  suggestion we tried still needed one. With the setting off, and in the list, it
  saves the touch completely. AuthPass has to explain this next to its own setting.
- The two touches cannot be avoided by reusing Safari's Touch ID. Apple allows
  that only for a recent Touch ID at the lock screen
  (`touchIDAuthenticationAllowableReuseDuration` in `LAContext.h`, **confirmed**).
  Whether that would release our key was not tested.
- **To decide in phase 2:** an unlocked extension could always show its sheet for a
  moment and fill from there. Safari would then probably not ask at all (not
  tested). We advise against it, because it gets around a protection the user has
  turned on.

**Not tested:** other apps than Safari, Developer ID and App Store builds, and
other macOS versions. Safari showed only one of our two suggestions for the test
page; the list showed both. The reason is not known.

### What worked, for phase 1

- **Frameworks:** `App.framework` (our Dart code) is inside the extension and is
  passed with `FlutterDartProject(precompiledDartBundle:)`. `FlutterMacOS.framework`
  is only in the app. The extension finds it through the runpath
  `@executable_path/../../../../Frameworks`.
- **Dart build:** `flutter assemble` in `autofill_module` with the target
  `release_macos_bundle_flutter_assets`, `-dTargetPlatform=darwin`,
  `-dBuildMode=release` and `-dDarwinArchs="arm64 x86_64"`.
- **Extension:** extension point
  `com.apple.authentication-services-credential-provider-ui`, capability
  `ProvidesPasswords`, `APPLICATION_EXTENSION_API_ONLY`, minimum macOS 14.
- **Entitlements:** sandbox, AutoFill credential provider and app group, on both
  the app and the extension. The app group also worked as the keychain access
  group, without a `keychain-access-groups` entitlement.
- **Requests:** a clicked suggestion first arrives without UI. If we are locked, we
  answer `userInteractionRequired`, and macOS asks again with the sheet.
- **Unlocked state** was kept once per process, not in the view controller, and
  survived from one request to the next.

### Requirements for the unlock code, for phase 2

The prototype got these wrong or left them out. The reviews found most of them by
reading the code. Each one needs a test.

- Cancel also stops a waiting Touch ID and cannot unlock anything afterwards.
- Every error ends the request with a fitting message. That includes Touch ID
  being locked out or not set up.
- A request without UI can never show a prompt, even if the time runs out at that
  moment.
- An old timer cannot close a newly opened vault, and two requests at once do not
  disturb each other.
- Locking AuthPass, closing the database, sleep and screen lock end the unlocked
  time and drop the open vault at once.
- The lock marker and the list of databases are read before Touch ID and checked
  again before filling.
- Changing the Mac's clock does not extend the time.
- Before filling a suggestion, the entry still has to match the site.
- An unexpected answer from the Dart code never fills an empty user name or
  password.
- No site addresses, user names or secrets in the system log.
- The Touch ID prompt has no **Use Password…** button, since a password cannot
  unlock the key: set `localizedFallbackTitle` to an empty string.

## Risks

| Risk | What we do |
|---|---|
| Flutter in the extension breaks in a later version | It works today (prototype). Keep the Swift side independent of Flutter behind `AutofillEngine`. Fall back to B or D |
| Flutter does not officially support this | Test the extension with every Flutter update |
| App Store review objects to a framework inside the extension. iOS forbids it; we found no such rule for macOS | Upload a build in phase 1, before the UI work |
| First fill is slow | About 1 s plus Touch ID in the prototype, on a fast Mac. Measure on older Macs in phase 2 |
| Decrypted content stays in memory after the unlocked time | Check in the security review of phase 2. Ending the extension process would clear it |
| Many Macs have no Touch ID | Clear message in phase 2, approval in the app in phase 3 |
| Encrypted copies of vaults remain on disk after AuthPass quits | Same design as iOS. Say so in the setting, and remove them when the database is closed or the setting is switched off |
| Same ids for development and release builds | Separate ids before the first test |
| An AI agent on the same Mac can reach the system provider | Touch ID for every passkey, and for passwords outside the short unlocked time. Rules in autofill-and-save.md |

## Decisions

Made by the maintainer on 2026-12-24.

| Question | Decision |
|---|---|
| Run the prototype for option A before anything else? | Yes |
| Should AutoFill keep working while AuthPass is locked or quit? | Yes. Touch ID unlocks passwords for a short time, as on Android. Closing the database turns it off |
| Mac without Touch ID: allow the Mac's password instead? | Later. Approve in the app (phase 3), in line with decision P22 for agents |
| Apple Watch as an alternative to Touch ID? | Later. The cached keys are bound to Touch ID |
| Is every database included by default, as on iOS? | Yes, after the user turns AutoFill on for this Mac. Each database has a switch to exclude it, as on iOS |
| Who saves a new passkey on macOS? | The app. A website or app asks for a passkey as usual, the extension shows the prompt, and AuthPass saves it, starting first if needed |
| Extension from macOS 14, app stays at 13? | Yes |

## Other documents that still need updates

- [apple-signing.md](../apple-signing.md): still describes blackbox. Credentials
  are in `secrets/release.yaml` now.
