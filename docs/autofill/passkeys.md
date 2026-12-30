# Passkeys in AuthPass: plan

Status: 2026-12-24. Creating passkeys and signing in on Android are built and
work in Chrome, Firefox, Brave, Edge and Samsung Internet on a Samsung phone.
Both are also built for the Mac and work in Safari and Chrome, see
[macos.md](macos.md#creating-passkeys-as-built). Everything else is a proposal. This is the separate passkey plan that [plan.md](plan.md) asks for.
Background is in [research.md](research.md). The rules for Chrome on the desktop stay in
[autofill-and-save.md](../agent-access/autofill-and-save.md) (*Passkeys in
Chrome*). This document covers the order of work, Android, macOS, iOS, Windows
and Linux.

## Summary

All platforms can share one passkey core and one storage format. They differ in
how a request reaches AuthPass.

| Platform | Route | Can we build it now? |
|---|---|---|
| Android 14+ | System API, `CredentialProviderService` | Yes. Covers apps and browsers that use Credential Manager |
| macOS 14+, creating from 15 | System AutoFill extension | Yes. Signing in and creating are written, not released |
| Chrome on macOS | The system AutoFill extension above | Works, see [the test](macos.md#7-chrome-on-macos-s15). Needs nothing from the Chrome extension |
| Chrome on Windows | AuthPass extension | Yes, see [Chrome extension](#chrome-extension). Another password manager can be in the way |
| Windows 11 | System API, passkey plugin | The Store build and signed standalone installer support creating and using passkeys. The portable ZIP lacks package identity |
| Chrome on Linux | AuthPass extension | Yes, with the same code as on Windows. Not for Snap and Flatpak |
| Linux system-wide | `credentialsd` and the desktop portal | No. There is no released interface for password managers |
| iOS 17+ | System AutoFill extension | Yes. Signing in and creating are written, not released |

Order:

1. Shared core
2. Android sign-in, then creating passkeys on Android
3. macOS system provider, for Safari, native apps and Chrome
4. iOS passkeys, in the AutoFill extension that already fills passwords
5. Chrome extension on Windows, then on Linux. Not needed on macOS, where
   Chrome reaches the system provider
6. Windows: system provider in the Store build
7. Linux: adopt the system interface once it exists

A system provider comes before the extension on each platform because the
system checks the site for us and the provider also serves other browsers and
apps. The extension has to replace functions inside web pages and repeat the
browser's security checks.

## Shared core

A pure Dart package beside `authpass_totp/`, for example `authpass_passkey/`.
Like that package it must not depend on Flutter.

**Storage.** Use the `KPEX_PASSKEY_*` fields KeePassXC defined
([source](https://github.com/keepassxreboot/keepassxc/blob/develop/src/core/EntryAttributes.cpp)):

| Field | Content | Protected |
|---|---|---|
| `KPEX_PASSKEY_CREDENTIAL_ID` | base64url without padding. 32 random bytes for new ones | yes |
| `KPEX_PASSKEY_PRIVATE_KEY_PEM` | PKCS#8 PEM | yes |
| `KPEX_PASSKEY_USER_HANDLE` | base64url without padding | yes |
| `KPEX_PASSKEY_RELYING_PARTY` | `rpId` | no |
| `KPEX_PASSKEY_USERNAME` | account name | no |
| `KPEX_PASSKEY_FLAG_BE`, `KPEX_PASSKEY_FLAG_BS` | `1` or `0`. Also accept `true`. Missing means `1` | no |

- Two older names win over the current ones when present, as in KeePassXC:
  `KPEX_PASSKEY_GENERATED_USER_ID` holds the **credential id** despite its
  name, and `KPXC_PASSKEY_USERNAME` holds the account name.
- The kdbx format does not change.
- **A new passkey always gets its own new entry.** When two devices edit the
  same entry, a merge keeps one whole version and moves the other to the
  history. A passkey added to an existing entry could vanish that way and lock
  the user out. Adding one to an existing login needs a merge that keeps these
  fields first.
- Never overwrite an existing passkey.

**Two layers.** The platforms ask for different things:

- *Inner layer:* takes the site id (`rpId`) and the hash of the client data,
  and returns the authenticator data and signature, or the attestation. All
  platforms use it.
- *Outer layer:* WebAuthn JSON for Android and Chrome, CTAP2 CBOR for Windows.

Android browsers and Windows supply the client data hash. For native Android
apps and the Chrome extension, AuthPass builds the client data itself.

**Algorithms.** Create ES256 keys. Sign with ES256, RS256 and Ed25519, because
[KeePassXC creates all three](https://github.com/keepassxreboot/keepassxc/blob/develop/src/browser/BrowserPasskeys.cpp).
If one is left out of the first release, show that passkey as unsupported.

**Flags**

- *User verified* is set only after a biometric check, a device credential or
  the vault password was given for this request. An open vault is not enough.
  This tightens the note in [research.md](research.md).
- *Backup* flags stored in an entry are kept as they are. Sites can reject a
  passkey whose backup eligibility changes.
- The signature counter stays 0, so signing in never writes to the vault.

**Matching.** Look up passkeys by exact `rpId` and credential id. Never use the
password `CredentialMatcher`, which is deliberately lenient.

**Creating.** These rules apply on every platform:

- Use ES256 if the site accepts it. Otherwise fail with `NotSupportedError`, or
  do not offer AuthPass where the system allows that.
- If the site lists a passkey we already hold (`excludeCredentials`), ask the
  user first and only then answer `InvalidStateError`. An immediate refusal
  would tell the site which accounts exist.
- Keep one passkey per `rpId` and user handle. If there is one already, explain
  it to the user and refuse.
- Any other refusal is `NotAllowedError`, whatever the reason.
- If several databases are open, the user picks one. If none is open, unlock
  first. Excluded and read-only databases are not offered.
- Store the verified origin or app that created the passkey in its own field.
  The rules are in
  [autofill-and-save.md](../agent-access/autofill-and-save.md) (*Passkeys in
  Chrome*).
- Report success only after the vault is saved where it lives. For a cloud file
  that means after the upload. If saving fails, creation fails and the new
  entry is removed. AuthPass keeps unsent changes only in memory today, so
  creating while offline needs an encrypted store for pending changes first.

**Logs.** Private keys, user handles, challenges and signatures never appear in
logs, errors or analytics.

**In the app.** Entry details show that an entry has a passkey, with its site
and account name. The private key is hidden from the normal custom field list.
This is built, as one read-only row. No passkey field appears in the list, and
no custom field can be given one of their names. A passkey that cannot be read
gets a message instead of its site and account name. Tapping the row explains
what a passkey is and how it is tied to its site. The user can remove a passkey
after a confirmation. It takes effect when the entry is saved. The entry's
history can still hold the passkey, within the database's history limits.

## Android

Android 14 (API 34) or later. Older versions keep AutoFill only.

**What to add**

- A service extending `androidx.credentials.provider.CredentialProviderService`,
  with the `BIND_CREDENTIAL_PROVIDER_SERVICE` permission and a
  `credential-provider` XML file
  ([guide](https://developer.android.com/identity/sign-in/credential-provider)).
- The capability `androidx.credentials.TYPE_PUBLIC_KEY_CREDENTIAL`. Leave out
  the password capability until AuthPass answers those requests.
- Only the core `androidx.credentials:credentials` artifact. The provider does
  not need its Play services companion, which matters for F-Droid.
- The existing AutoFill service stays as it is.

**Sign-in**

1. Android asks for entries matching the site.
2. If the vault is locked, return an `AuthenticationAction`. It opens the
   unlock screen, then returns the matching entries.
3. If it is open, return one `PublicKeyCredentialEntry` per match, and an
   `Action` that opens AuthPass. The `Action` puts AuthPass under "Manage
   sign-ins".
4. The chosen entry opens an activity that checks the caller, verifies the
   user, signs and returns the result.

Reuse the popup picker's unlock screen, vault exclusions and lock rules
([android-popup-plan.md](android-popup-plan.md)). A database excluded from
AutoFill is also excluded here.

**Checking the caller**

- *Browsers:* `callingAppInfo.getOrigin()` with the release signers from
  [Google's list](https://www.gstatic.com/gpm-passkeys-privileged-apps/apps.json).
  `_tools/update-passkey-apps.sh` writes them to `passkey_apps.json`. The list
  has apps that are not browsers, such as Google Play services, which asks for
  Chrome. Passwords therefore keep the short list in `BrowserSignatures`. Callers
  that are not listed are refused. If `getOrigin()` throws, stop. Never treat that
  caller as a native app.
  A listed app is believed for every website, so AuthPass relies on Play services
  to check who asked it. Nothing updates the list by itself. Run the script before
  a release, or an app that Google has removed stays trusted.
  The browser has already checked `rpId` against the page. Do not repeat that
  check, because sites may legitimately use a related domain. Sign the hash the
  browser supplies and return a placeholder for the client data.
- *Native apps:* fetch `https://<rpId>/.well-known/assetlinks.json` and check
  the package name, signature (including older certificates after a key change)
  and `get_login_creds` relation. On failure, including no network, refuse with
  a clear message. The origin is `android:apk-key-hash:` followed by the hash of
  the signing certificate.
- The network check tells the site's server that a sign-in is happening. Do not
  route it through an AuthPass server.

**Creating a passkey**

- The popup picker is read-only today, so this adds a new way to write.
- Only one Flutter engine may write the vault. If the main app has it open, the
  main app saves. Otherwise the picker opens, saves and closes it.
- The rules under [Shared core](#shared-core) apply, including saving before
  reporting success.

**Settings.** A switch next to the one for AutoFill shows whether Android asks
AuthPass for passkeys. Android stores the two apart. Whoever chose AuthPass as
the preferred service before it had passkeys only has AutoFill, and the page of
Android has no switch for the preferred service. Choosing AuthPass again turns on
both (tested on 2026-12-28 on the A54, Android 17). Android opens that list only
for an app which isn't the current AutoFill service, so `AndroidPasskeySwitch`
explains it, turns AutoFill off and then asks for AuthPass. A notice in the list
of entries suggests it if a vault has passkeys.

**Prototype results** (2026-12-24, Android 16 emulator, Chrome 128, a separate
test app on the branch `claude/passkey-android-probe`)

- Android lists the app as a provider. Creating a passkey and signing in work in
  Chrome, with the passkey in a KDBX file and `authpass_passkey/` signing in a
  Flutter engine without a view. The test page checks each signature itself.
- From a stopped app, the matching entry was found in 0.7 seconds. The test
  vault is tiny and has a cheap key, so a real vault will take longer.
- A locked vault shows "Unlock", then the matching entry. Unlocking and signing
  in ask for the PIN separately, twice in a row. Decide whether one check can
  count for both.
- One of 22 sign-ins failed because Android cancelled the PIN prompt at once.
  The likely cause is asking in `onCreate`, before the activity is in front. The
  failure could not be repeated, so this is unproven. Ask from
  `onTopResumedActivityChanged`, and offer a retry when the system cancels.
- Not tested: a Samsung phone, fingerprint, native apps, other browsers, and
  the step after unlocking up to the finished sign-in.

**Sign-in as built** (2026-12-24)

- One check covers both steps. Quick Unlock or a master password entered for a
  request also confirms it, for that request, caller and site only, for 60
  seconds. A key file alone does not count, and neither does a vault that was
  already open. The password reuse setting does not change these 60 seconds.
- With an open vault but no match, "Unlock" is still offered while another
  vault included in AutoFill is closed.
- Screen off closes the unlock window. It also closes after two minutes, or
  when another passkey request opens its own window.
- The site name is shown before the caller is verified. AuthPass ignores
  requests whose `rpId` contains anything but lowercase letters, digits, dots,
  hyphens and underscores.
- `include` statements in `assetlinks.json` are not followed. Apps of sites that
  use them are refused.
- The `Action` that opens AuthPass is not there yet.
- Tested in AuthPass on the Android 16 emulator with Chrome 128. The page
  verified all five completed sign-ins: open vault, locked vault with one
  password entry, one allowed passkey, rotating during the check, and a vault
  that locked while the list was showing. Cancelling and choosing again works.
  An unknown passkey shows a message, and screen off closes that window.
- Tested again after the second review: open and locked vault, choosing at once
  after unlocking, a second vault without a match, and a new request while an
  older window is open.
- Tested on a Samsung Galaxy A54 with Android 17 and Chrome 159, with Samsung
  Pass as the preferred service. Samsung's selector lists AuthPass next to
  Samsung Pass. The page verified all four sign-ins: master password, one allowed
  passkey, open vault with a fingerprint, and Quick Unlock. Each asked the user
  only once.
- Tested with the minified release build from Google Play (2602) on that phone,
  in Chrome and Samsung Internet 31, with a closed vault and the master password.
  The page verified the sign-in in both.
- Build 2602 also signed in with a new passkey in Firefox 162, Brave 1.101 and Edge
  159. The page verified all three.
- Not tested: a native app.

**Creation as built** (2026-12-24)

- Android's sheet shows one "AuthPass" row, whatever the state of the vault.
  Database names and existing accounts show only after the user was checked.
- A site that does not accept ES256 does not get AuthPass offered, so that
  another password manager can answer. Automatic creation without a request of
  the user is refused.
- If the app has a vault open, the app saves, after a fingerprint or PIN.
  Otherwise the unlock window opens the vault, saves and closes. Entering the
  password or Quick Unlock there is the check. Only one passkey is saved at a
  time. If neither can write safely, a message says to open AuthPass.
- AuthPass loads the current file before it decides or saves. A vault with
  unsaved edits, or a cloud vault without a connection, is refused.
- The entry goes to the root group, with the site as title and URL, the account
  name and the origin in `AUTHPASS_PASSKEY_ORIGIN`.
- Android can end the browser's dialog to free memory while the user types the
  password. The answer is then lost although the passkey was saved. If the same
  site or app asks again for the same account within ten minutes, it gets that
  passkey. Later it is refused as a duplicate, and the user has to delete the
  entry first.
- Tested on the Android 16 emulator with Chrome 128. The page verified each new
  passkey and a sign-in with one of them. Covered: closed and open vault, a lost
  answer, an account the site already lists (`InvalidStateError`), a duplicate in
  another open vault, choosing between two vaults, a file that changed on disk,
  cancelling, and a missing file followed by a retry.
- Loading the current file may take 50 seconds. Once saving has started, AuthPass
  waits for the result, says so after 20 seconds, and gives up only after five
  minutes. Closing the window earlier stops its engine in the middle of saving,
  and a late write could overwrite a retry. A save that took 75 seconds worked on
  the emulator.
- Tested on a Samsung Galaxy A54 with Android 17 and Chrome 159. The page
  verified two new passkeys for different accounts and a sign-in, with a closed
  vault and the master password. It verified a third passkey and a sign-in with an
  open vault and one fingerprint each. When creating, Google Play services asks
  for the passkey, not Chrome. AuthPass refused that until it used Google's list.
- On that phone, an account the site already lists is refused as intended, but
  the page gets `NotReadableError`. AuthPass sends `InvalidStateError`, so it is
  probably lost on the way through Play services.
- The release build 2602 also created a passkey in Chrome and one in Samsung
  Internet 31, with a closed vault and the master password. The page verified
  both. Samsung Internet opened Android's own dialog without a Google one first.
- Build 2602 also created a passkey and signed in with it in Firefox 162, Brave
  1.101 and Edge 159, and the page verified each one. Brave needed **Autofill
  using another service** first, see below.
- With an open vault, build 2602 offered the right account in Chrome. The
  fingerprint check after that was cancelled, so this is not a full sign-in.
- Not tested: a real cloud file, a native app, and a finished sign-in of the
  release build with an open vault.

**Limits to explain to users**

- With its default settings, Chrome 159 shows Google Password Manager first when
  creating a passkey, even if AuthPass is the preferred service. AuthPass is
  behind "More options". On the A54 with Samsung Pass as the preferred service,
  the user then has to choose another way to save, AuthPass, to use it once, and
  "Create". Samsung Internet starts with Samsung Pass, without "More options".
- With AuthPass as the preferred service, creating takes "More options" and "Create"
  in Chrome. **Autofill using another service** in Chrome's settings then skips
  Google's dialog, so only "Create" is left. Firefox, Edge and Samsung Internet
  need only "Create" without changing a browser setting (A54, build 2602). Chrome's
  setting was not tested with Samsung Pass as the preferred service.
- **Use AuthPass for Android autofill** opens the setting for the preferred
  service, which covers both passwords and passkeys. An app cannot make itself
  the preferred service.
- Passkeys in Chrome also work without **Autofill using another service** and
  without AuthPass as the preferred service. Being turned on under *Additional
  services* is enough (tested on Android 16).
- Scanning the QR code of a browser on a computer works, too. Google Play services
  ask like a browser, and a locked AuthPass is offered as "Unlock AuthPass" (A54,
  Android 17, Chrome on a Mac, 2026-12-28).
- Brave 1.101 does need **Autofill using another service**. With its default
  settings, Google's dialog offers only security keys and other devices when
  creating a passkey, and there is no way to AuthPass.
- Chrome 128 asks other password managers only while Google has switched on
  `WebAuthenticationAndroidCredMan` remotely. This changed between two starts of
  Chrome, and it then said "No passkeys available" without asking AuthPass. The
  later tests forced it on. The current Chrome source no longer has this switch.
- Bitwarden users [report](https://github.com/bitwarden/android/issues/5499)
  that Samsung phones sometimes lose the selected provider.

## macOS

macOS 14 or later can ask a password manager's AutoFill extension for passkeys.
Safari and native apps use this. [macos.md](macos.md) has the design, and
[what is built](macos.md#phase-4-signing-in-with-passkeys-as-built).

**Chrome uses it too**, tested on 28 December 2026
([details](macos.md#7-chrome-on-macos-s15)). The Chrome extension does not need
passkeys on macOS.

**Design**

- Add the `ProvidesPasskeys` capability and handle sign-in and registration
  requests. macOS checks the site and supplies the client data hash.
- Signing in runs the shared Dart core inside the extension, as on iOS. It works
  with AuthPass closed. A prototype showed that Flutter runs in a real macOS
  extension ([results](macos.md#prototype-results)). It did not test passkeys.
- Touch ID verifies the user for every passkey. The short unlocked time for
  passwords does not apply.
- *Creating a passkey:* a website or app asks for one, macOS offers AuthPass and
  the extension shows the prompt. The AuthPass app then saves it, because it is
  the only writer of the vault. If AuthPass is closed, the extension offers to
  open it.
- The [connection](macos.md#creating-passkeys-as-built) between the extension and
  the app requires macOS 15, so macOS 14 can sign in with passkeys but not create
  them.

## iOS

iOS 17 or later. The AutoFill extension already fills passwords, so this adds
passkeys to it after macOS.

- The request handling and system screens can be shared with macOS.
- Signing in works the same way, with the shared Dart core inside the extension.
- Creating differs, because the iOS extension cannot reach or start the app. It
  never writes the vault. It stages a new passkey, and the app
  merges it the next time it opens (decision 8 in [plan.md](plan.md)). Until
  then the extension must be able to sign in with the staged passkey.
- Tell the user when a new passkey is still waiting to be merged, because it is
  not in the vault or its backups yet.

### Signing in, as built

On 27 December 2026.

- The extension declares `ProvidesPasskeys` and uses the same `matchPasskeys` and
  `signPasskey` as macOS. The app publishes passkeys as suggestions, as on macOS.
- Every request asks for Face ID or Touch ID first, and the prompt names the site.
  One check may answer for a passkey for 60 seconds. After that, choosing one asks
  again, because the answer tells the site that the user was verified.
- A tapped suggestion can only be answered with that passkey, never with a list.
- The list shows the passkeys of the site first, then its passwords.
- iOS also offers AuthPass for new passkeys, because one capability covers both.

### Creating, as built

On 27 December 2026.

- iOS offers AuthPass, and its screen names the site and the account. A tap
  on a vault creates the passkey there. No vault is chosen in advance. Then Face ID or
  Touch ID, for every new passkey. The screen says beforehand that the passkey
  only works on this device until AuthPass was opened.
- `createPasskey` in the module applies the rules of [Creating](#shared-core) to all
  vaults the extension can open, and to the passkeys which still wait.
- **One file per passkey**, not one per vault as decision 8 in [plan.md](plan.md)
  describes. `WaitingPasskey` seals the passkey into a small kdbx with a random key
  of its own. The extension stores it as `new_passkeys/<vault>/<id>.kdbx` in the app
  group, and the key in the shared keychain. Only the extension creates these
  files and only the app deletes them, so neither can overwrite the other.
- `<vault>` is the uuid of the app's record of the vault. Choosing the file again
  or Save As gives it a new one. The app then removes the copy under the old uuid
  and moves the files to the new one. On iOS, `isSameFileAs` compares the original
  location, because the picker makes a temporary copy each time.
- The small kdbx also names the vault by the uuid of its root group. If the vault
  itself isn't open, but one with this root group is, the app asks before it adds
  the passkey there. That can be a copy which other people have.
- Opening a vault also removes the AutoFill copies of vaults the app has no record
  of any more.
- The site only gets its answer once both the key and the file are stored.
- iOS refuses Face ID (`LAError.notInteractive`) while it still opens the screen of
  the extension, even after `viewDidAppear`. So `AutofillVaultStore.authenticate`
  tries again for up to three seconds. This also concerns passwords.
- A keychain search for all items leaves out those which need Face ID. To see
  whether a vault has a key, ask for that single item.
- The keychain item has no biometric protection, because the app reads it while
  the vault is open. The extension reads it only after Face ID.
- The extension opens waiting passkeys together with their vault, so they can sign
  in at once. Below the list it says that a passkey is not in the vault yet.
- `WaitingPasskeys` in the app adds them once the vault is open, and when the user
  returns to the app. It loads the current vault first, saves with `addSavedEntry`
  and only then deletes the file. It recognizes a passkey the vault already has, in
  case the app ended in between. If saving fails, the file stays and a message says
  so.
- If the key is missing or the file is damaged, for example after restoring a
  backup, the app renames the file to `.unreadable` and tells the user once.
- The manifest says which vaults can take a passkey. After an update that needs
  the vault to be opened once.
- A vault which was switched off for AutoFill keeps its waiting passkeys, but they
  can't sign in or be saved until it is switched on again.

## Windows

Windows 11 can route passkey requests from browsers and apps to a third-party
passkey manager. Microsoft documents the
[plugin model](https://learn.microsoft.com/en-us/windows/apps/develop/security/third-party)
and provides [headers](https://github.com/microsoft/webauthn) and a
[sample](https://github.com/microsoft/Windows-classic-samples/tree/main/Samples/PasskeyManager).

**Requirements**

- Windows 11 24H2 (build 26100.6725) or 25H2 (26200.6725), or later, per the
  sample.
- A COM class implementing `IPluginAuthenticator`: `MakeCredential`,
  `GetAssertion`, `CancelOperation` and `GetLockStatus`.
- Registration through `WebAuthNPluginAddAuthenticator`, then the user enables
  AuthPass under **Settings → Accounts → Passkeys → Advanced options**.
- A package identity. Microsoft's page does not state this, but Windows refuses
  a program without one with `APPMODEL_ERROR_NO_PACKAGE`.

**Tested** on 28 December 2026 with a small probe, on GitHub's Windows 11 25H2 for
ARM (26200.10251):

| Program | Registering | Windows starts it |
|---|---|---|
| Plain, like the portable ZIP | refused, `0x80073D54` | - |
| MSIX, as in the Store | works | works |
| Installed normally, with a signed identity package (`AllowExternalContent`) | works | works |

- A new provider is turned off until the user turns it on in the settings.
- Registering and filling the list for browsers worked without Windows Hello.
- Windows Server 2025 (26100.34034) refuses all three with `E_NOTIMPL`, so our VM on
  AWS can't test this.
- Not tested: the switch in the settings, a request from a browser, Windows Hello,
  and x64. That needs Windows 11 and a person.

**What that means for our three Windows builds**

| Build | Package identity | Plan |
|---|---|---|
| Microsoft Store (MSIX) | yes | Built |
| Installer | when signed | Register an identity package for the installing user. Public distribution requires a trusted signing profile |
| Portable ZIP | no | Not supported. Use the Chrome extension |

**Design**

- `authpass.exe` is the COM server itself. Windows calls the running app, or starts
  it with `-PasskeyProvider`. Then a window opens only for a real request, because
  Windows also starts it to ask whether it is locked.
- `windows/runner/passkey_provider.cpp` has the rules and doesn't know Flutter. It
  only accepts requests which Windows signed, one at a time. It only passes an
  answer on after `WebAuthNPluginPerformUserVerification` returned a signature of
  Windows Hello for this very request.
- `WindowsPasskeys` answers. The site is always on the screen. A single matching
  passkey goes straight to Windows Hello, several are a choice. A new passkey goes
  into the vault which the user picks, as on phones. If no vault is open, a bar
  above AuthPass says who asks until one is.
- `WindowsPasskeyLayer` is above the navigator, because opening a vault replaces
  the pages while the request goes on.
- Questions without a person (`up` is false) are refused.
- Windows shows accounts in browsers from a list the provider fills with site,
  account name, credential id and user handle. This reveals which accounts exist
  to software running as the user. The settings explain that. Only vaults with
  AutoFill turned on are in it. It stays while they are locked, and is cleared when
  a vault is closed or AuthPass is turned off. After AuthPass was started again it
  only knows the vaults which were opened since, and drops the others with the first
  one. Making the list reads no private key.
- The Store and installer editions use different, permanent class IDs.
  `_tools/windows/passkeys/manifest.dart` declares the Store class and
  `standalone.xml` declares the installer class. See the
  [signing and test instructions](../../authpass/_tools/windows/passkeys/README.md).

## Chrome extension

Status: 2026-12-28. Signing in and creating are built and tested on Windows and Linux,
but not released. See [the tests](#tests-of-the-extension). The rules are in
[autofill-and-save.md](../agent-access/autofill-and-save.md) (*Passkeys in
Chrome*). Where this section differs, it is newer and wins.

**Who answers.** AuthPass knows the computer it runs on, so AuthPass decides:

| Computer | Who answers in Chrome |
|---|---|
| Mac | Chrome and macOS. The extension does nothing, because Chrome reaches the system provider (S15) |
| Windows, when the paired copy of AuthPass is enabled as a provider | Windows. The extension leaves the request to the browser |
| Windows otherwise | The extension asks AuthPass |
| Linux | The extension asks AuthPass |

The encrypted status reply gets a list `passkeys` with what AuthPass can do:
`get` and `create`. Without it, the extension doesn't even add its script
to a page. It asks again before each request, because the answer can change.

**What the tests showed (S14, 2026-12-27, Chrome 159 on a Mac).** A made-up
extension, a made-up page and Chrome's virtual authenticator:

- A script registered for `document_start` in the page's own world is there before
  any script of the page. Its answers pass for real ones (`instanceof
  PublicKeyCredential`, `toJSON`).
- The extension's own script can tell whether the user has just clicked and whether
  the page may use passkeys at all (Permissions Policy). The page couldn't fake
  either of them.
- The request can still go to Chrome 8 seconds after the click, for signing in and
  for creating. "Use another passkey" therefore works after a look at AuthPass.
- Requests for Chrome's own suggestions in a field (`conditional`) go straight to
  Chrome, and don't get in the way of a later click.
- Another extension that simply replaces the functions and starts first is asked
  when AuthPass passes a request on. One that locks them, as 1Password does, keeps
  them in either order. AuthPass isn't asked then and nothing breaks. It must not
  fight for them.
- After an update of the extension, open pages keep the old script without a
  connection. It has to pass everything on to Chrome.
- Not tested: the real extensions of 1Password and Bitwarden, and real websites.

**Signing in**

1. The script in the page takes over `navigator.credentials.get`. It only passes
   messages on. Everything the page can touch counts as said by the page. The two
   scripts talk through events on the document, never through `postMessage`, which an
   advertisement in the page could use as well.
2. The extension's own script and its worker check the request: top page only,
   https, focused, just clicked, allowed by the Permissions Policy, on a site that
   the user approved, with [options](#options) that AuthPass supports. The origin
   always comes from Chrome.
3. AuthPass checks the options again and the site id against the origin, with its own
   component (`PasskeySite`) and the public suffix list. A missing site id becomes the
   host of the origin. Then AuthPass comes to the front, names the website and offers
   **Use AuthPass** and **Use another passkey**. It never says at this point whether
   it has one, and looks the same with a locked vault. **Always use Chrome on this
   website** ends the questions there.
4. After **Use AuthPass** it unlocks if needed and shows the matching passkeys. Only
   the vaults that are paired with Chrome and opened for this request count. If there
   is none, the window says so and waits for the user.
5. A passkey that wasn't created on exactly this host, while the site id is a parent
   domain, needs a second look at both addresses. The list also says so if a passkey
   was created on another host than the one asking. This replaces the older rule, which
   didn't offer such passkeys at all. The second look comes before Windows Hello.
6. Windows Hello names the website. The check belongs to this one request, with its
   origin, site id and kind, and never to the pairing. It counts for 60 seconds, so a
   check that unlocked the vault for this request is enough if it named the website.
   The settings for passwords ("every 15 minutes", "never") don't apply.
7. The extension hands over the answer only if it is still the same document and origin
   and the active tab of its window. It can't ask for the focus, as AuthPass has that.
   A new passkey also reaches a page whose tab is in the background: saving can take
   long, the user has already agreed, and the answer has only public data.

**When Chrome takes over.** Only in these two cases:

- Before the request went to AuthPass: it doesn't fit, or AuthPass is busy, doesn't
  offer passkeys, or is closed and can't be started. Every request has begun with a
  click, so the extension may [start it](../agent-access/mode-a-trusted-fill.md#pairing-the-extension).
- AuthPass says so in its encrypted reply: the user chose "another passkey" or "always
  use Chrome", or the site id doesn't fit. In the last case no window opens.

Everything else ends with `NotAllowedError`: cancelling, a refused Windows Hello, a time
limit, a lost connection and silence. Otherwise Chrome could create a second passkey
beside one that AuthPass has just saved. The page gets one answer, later ones are
dropped.

**Creating** follows the rules under [Shared core](#shared-core), within the paired
vaults only. That includes the search for passkeys that exist already. The user picks
one of these vaults. Creating for a parent domain needs the same second look.

- *Until saving starts*, cancelling, leaving the page and a lost connection stop it. The
  last check is right before saving.
- *From then on* nothing stops it. The extension and the helper wait up to 15
  minutes, the app without a limit. If the website goes, AuthPass takes other requests
  again at once, and says how it ended later. A new request for a passkey opens its
  window as usual and waits for the save only after "Use AuthPass", where Cancel still
  works. Without a window, a second reload could end with Chrome creating a second passkey. Loading a newer version of the vault must not drop
  the answer. The answer is made, and its size checked, before saving.
- If the site can't get its answer any more, AuthPass says that the passkey was saved
  and that the website didn't get it. That stays until AuthPass was in front with it, or
  the website got the passkey after all. Trying again within ten minutes from the same
  origin returns the same passkey. Some sites choose a new user id for each attempt, and
  then get a second one.

**Against prompt spam.** One click opens at most one window. A second request after the
same click goes to Chrome. After a cancel, requests of the same origin are refused for
1.5 seconds, also if the page itself ended the request. A new request always starts with a new window, whose buttons react
only after a short moment, and none of them reacts to Enter by itself.

### Options

| Option | AuthPass answers | Goes to Chrome |
|---|---|---|
| `mediation` | missing, `optional`, `required` | `conditional`, `silent`, `immediate` and anything new |
| Together with `password`, `federated`, `identity` or `otp` | never | always |
| `authenticatorAttachment`, `hints` | missing, `platform`, `client-device` | `cross-platform`, or if the first hint is `security-key` or `hybrid` |
| `pubKeyCredParams` | with ES256, or empty, which means the defaults | without ES256 |
| `attestation` | `none`, `indirect`, `direct`. The answer is always `none` | `enterprise` |
| `userVerification`, `residentKey` | any. AuthPass always checks the user and always stores the account | |
| `extensions` | `credProps`. Others are ignored, as WebAuthn allows | `payment`, `largeBlob` if it is required |
| `allowCredentials` | missing, or at least one that isn't only on a security key | all of them only on `usb`, `nfc`, `ble` or `smart-card` |
| Challenge | 16 to 1024 bytes | longer or shorter |
| Whole request | up to 12 KB | longer |

**Whether a website offers passkeys.** Many websites first ask Chrome whether this
computer has its own place for them. Without Windows Hello, and on Linux, Chrome
says no, and they may never show their button. On approved websites the script
therefore answers yes to `isUserVerifyingPlatformAuthenticatorAvailable`, and to the
two entries of `getClientCapabilities` about the same (`passkeyPlatformAuthenticator`
and `userVerifyingPlatformAuthenticator`). All other answers stay those of Chrome, also
an error. It says yes even if AuthPass isn't open, because the website asks before any
click. If another extension has locked `navigator.credentials`, the script changes nothing.

This has a price. If AuthPass is closed or busy, the request goes to Chrome, which
offers a phone or a security key. If the website insists on a passkey of this computer
(`platform`), Chrome probably has nothing to offer and the request fails. And a website
that asks without a click once it hears yes gets Chrome's window right away. Try both
by hand on Linux.

**What a website can notice.** Every approved website can tell that AuthPass is there,
from the replaced functions, their answers and the focus moving away. The older rule kept them off
until the vault holds a first passkey. It no longer applies: nobody could create the
first one, and it would tell something about the vault.

**What earlier work taught us**

- Vaults can take minutes to save. A limit of a few seconds on the Mac lost passkeys
  that were already saved. Only loading the current file has a limit (50 seconds).
- A vault with unsaved edits is refused, and only one passkey is saved at a time.
- One damaged passkey must not hide the others. Names chosen by the site are cleaned
  before they are shown or saved.
- An entry with only a passkey isn't a login. Don't offer it for passwords.
- On the Mac, checking which program asks was not enough on its own, as a program can
  turn into another one. Chrome's requests also carry a signature from the pairing.
  Keep both checks.

**Limits that have to change.** Chrome's messages to AuthPass may only have 1024
bytes. Passkeys need more, so the app and its helpers go to 16 KB. Longer requests go
to Chrome. The helpers ship with the app, but an older app refuses a long message, so
the extension must see `passkeys` in the status reply first.

**Traps in the extension's code**

- AuthPass answers one request at a time and silently drops a second one. It also stays
  busy for a few milliseconds after an answer. The question for the status and the
  request itself must follow each other with that in mind, and both have to wait for
  `checking` like a fill does.
- `ready()` in the worker wants a page that has finished loading. A passkey button can
  be clicked earlier, so passkeys need their own check.
- `syncFields()` knows only the script for fields. The new scripts need the same care
  when access to a site is added or removed.
- Removing a script doesn't take it out of open pages. Without access to the site any
  more, it has to pass everything on to Chrome.

**Permissions.** No new ones. The extension still never asks for all sites by itself.
A page that was open while the user approved its site needs a reload.

**Security review of this plan**, 2026-12-27: no way to get a signature or a passkey
without the user agreeing in AuthPass. Its ten findings are worked into the text above.
Each part gets another review once it is built.

**Security review of signing in and creating**, 2026-12-27: no signature without the
user agreeing in AuthPass and a new check for that request. Its eleven findings are
fixed. Most were requests that hung, or that failed where Chrome should have taken
over. One gap stays: if the page goes just after AuthPass sent its answer, nobody says
that the website doesn't know the new passkey. Trying again within ten minutes helps.

**Second security review**, 2026-12-28, of those fixes and the part for Linux: again no
way around the user. Its five findings are fixed. Three were about requests that arrive
while the last passkey is still being saved.

**Third review**, 2026-12-28, of all of it by another model: nothing serious. Four
smaller findings are fixed. Changing the tab while a new passkey was being saved lost it
for the website, a message about that could go unseen, a second try could keep a session
open after the vault was reloaded, and a message blamed the check without a reason.

**Not in the first version:** suggestions in a field, embedded pages, related domains
(`/.well-known/webauthn`) and extensions such as PRF. All go to Chrome. AI agents
don't get passkeys.

**Parts**, each with its own pull request:

1. AuthPass and its helpers answer sign-ins. Nothing uses that yet.
2. The extension signs in, on Windows.
3. Creating, in both.
4. Linux: the same code with its own tests.

<a id="tests-of-the-extension"></a>**Tests**, 2026-12-28, with Chrome 159 on Windows Server
2025 and on Ubuntu 24.04 (GNOME, X11). The real app and the real extension used a made-up
page, which checked each signature:

- signing in, choosing between two accounts, and a vault that was locked before
- creating a passkey, which was saved in the vault, and signing in with it
- no second passkey for the same account
- cancelling, a failed check, leaving the page, a long request, and "Always use Chrome"

`run.mjs` in [chrome_fill](../../authpass/_tools/chrome_fill/README.md) runs all of it. It
approves by itself, so these are still open: Windows Hello and the password prompt of
Linux with a person, public websites, Wayland, and other password managers in the same
Chrome.

The texts in the Chrome Web Store and the privacy notice changed with extension 0.8.0,
which has these parts. See the
[store notes](../../browser_extensions/autofill/chrome/store/README.md).

The [desktop helper](../../authpass/_tools/chrome_fill/README.md) supports
Edge and Brave using the same Chrome Web Store extension. Test passkey
creation and sign-in in each browser separately.
Firefox needs a separate extension build.

## Linux

**System-wide support is not possible yet.** The Credentials for Linux project
is building it:

- An experimental credentials portal was
  [merged into xdg-desktop-portal](https://github.com/flatpak/xdg-desktop-portal/pull/1889)
  on November 6, 2026.
- The interface that would let password managers supply passkeys is still a
  [draft under discussion](https://github.com/linux-credentials/credentialsd/issues/26).

Do not build on the draft. Check it again every few months, or sooner if
KeePassXC or another manager adopts it.

**Chrome on Linux is possible through the extension.** The helper, the secure
connection to the app and the system password prompt (polkit) are there since
2.0.0, for the regular Chrome package and AuthPass outside of a Snap or Flatpak.
See the [Linux section](../../authpass/_tools/chrome_fill/README.md#linux) for the
limits. A polkit rule of the administrator can approve without asking.
`LinuxSystem.verify` refuses then, so its approval means that the user was asked.

Passwords and passkeys work. For passkeys the app is the same as on Windows, and the
helper has its own size limit. See [the tests](#tests-of-the-extension).

## Steps

Sizes are relative. The week estimates in [plan.md](plan.md) remain the only
ones: 3–4 for the core, 5–8 for Android.

| # | Step | Size | Done when |
|---|---|---|---|
| 0 | Android prototype, thrown away afterwards | S | Works on an emulator, see [Android](#android). Still to do: listed on One UI and signs in there |
| 1 | Shared core | M | Signs with keys made by KeePassXC and KeePassDX, and both can use ours |
| 2 | Android sign-in | L | Works with open and locked vaults, in Chrome and in a native app |
| 3 | Android creation | M | New passkeys survive sync conflicts and a stopped app |
| 4 | Chrome tests on macOS (S15, then S14 and S16) | S | S14 and S15 are done. S16 comes with step 10 |
| 5 | macOS prototype and password AutoFill ([macos.md](macos.md), phases 0–3) | L | The extension fills passwords and can reach the app |
| 6 | macOS passkeys (phase 4 in macos.md) | L | Sign-in and creation work in Safari and a native app |
| 7 | Not needed, see S15: Chrome extension passkeys on macOS | L | Passes the checklist in autofill-and-save.md |
| 8 | iOS passkeys | M | Sign-in and creation work in Safari and an app, and a staged passkey reaches the vault |
| 9 | Windows prototype | S | The Store package registers and signs in from Chrome, Edge and Firefox |
| 10 | The extension on Windows first, then the Windows provider | L | Sign-in and creation work with Windows Hello |
| 11 | Linux helper, passwords first | L | Chrome on Linux fills passwords, then uses passkeys |

Steps 0, 4, 5 and 9 answer questions that could change the plan. Step 4 can run
while Android is being built. Steps 2, 3, 5, 6, 7, 8, 10 and 11 each need
a security review before release.

## Tests

- Synthetic vaults and test accounts only.
- Fixed test vectors for signatures, CBOR and client data.
- Files created by KeePassXC and KeePassDX, including RSA and Ed25519 keys and
  entries without backup flags.
- Refusals: wrong `rpId`, unknown browser, failed `assetlinks.json` check,
  excluded database, cancelled request, vault locked midway.
- Real sites as well as test sites. KeePassium needed about a year of
  site-specific fixes.

## Not in the first version

- Passwords through Credential Manager. AutoFill covers most cases, and in its
  default mode Chrome requests passwords only from Google.
- Extensions such as PRF. Keep existing `KPEX_PASSKEY_PRF` values untouched.
- Automatic passkey creation after a password sign-in.
- Importing and exporting passkeys.

## Decisions needed

| Question | Recommendation |
|---|---|
| Which Android browsers are trusted? | Decided: all release apps on Google's list for passkeys, and only the five in `BrowserSignatures` for passwords |
| Is Windows support limited to the Store build at first? | Yes |
| Should the extension ask for access to all sites? | No, keep per-site approval |
| Does entering the vault password count as user verification? | Yes, if entered for that request |
