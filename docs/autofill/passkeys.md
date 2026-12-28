# Passkeys in AuthPass: plan

Status: 2026-12-24. Creating passkeys and signing in on Android are built and
work in Chrome, Firefox, Brave, Edge and Samsung Internet on a Samsung phone.
Both are also built for the Mac and work in Safari with a development build, see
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
| Chrome on macOS and Windows | AuthPass extension | Probably, after a compatibility test. It conflicts with some other password managers |
| Windows 11 | System API, passkey plugin | Yes for the Store build. The installer and portable ZIP lack the package identity it needs |
| Chrome on Linux | AuthPass extension | Not started. The extension fills logins there since 2.0.0, through the same helper |
| Linux system-wide | `credentialsd` and the desktop portal | No. There is no released interface for password managers |
| iOS 17+ | System AutoFill extension | Yes. Signing in and creating are written, not released |

Order:

1. Shared core
2. Android sign-in, then creating passkeys on Android
3. macOS system provider, for Safari, native apps and probably Chrome
4. Chrome extension on macOS, only if a test shows Chrome does not reach the
   system provider
5. iOS passkeys, in the AutoFill extension that already fills passwords
6. Windows: system provider in the Store build, and the Chrome extension
7. Linux helper and extension; adopt the system interface once it exists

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

**Settings.** Show a separate passkey status next to the AutoFill status, with
a button that opens the system screen (`createSettingsPendingIntent()`).
Existing users probably have to select AuthPass again after the update. Test
this, and test Samsung's extra selection screens.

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

**Chrome probably uses it too.** Chrome's source and Apple's documentation say
so ([details and a hands-on test](macos.md#7-chrome-on-macos-s15)). If the test
confirms it, the Chrome extension does not need passkeys on macOS.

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

**Tested** on 28 December 2026 with a
[probe](../../authpass/_tools/windows/passkeys/README.md) on GitHub's Windows 11
25H2 for ARM (26200.10251):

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
| Microsoft Store (MSIX) | yes | First target |
| Installer | no | Later: register a small identity package during installation. It needs a certificate which Windows trusts |
| Portable ZIP | no | Not supported. Use the Chrome extension |

**Design**

- A small C++ COM server receives requests, verifies Windows' request signature
  and passes them to the running app. If AuthPass is closed it starts it.
- Windows Hello verifies the user through
  `WebAuthNPluginPerformUserVerification`.
- Requests and responses are CTAP2 CBOR, which the shared core handles.
- Windows shows accounts in browsers from a cache the provider fills with site,
  account name and credential id. This reveals which accounts exist to
  software running as the user. Make it a setting that explains this, and
  clear the cache when AuthPass is disabled or the database is removed.

## Chrome extension

Yes, the new extension in `browser_extensions/autofill/` can support passkeys.
It already has what they need: a paired connection to the desktop app, and
device authentication on macOS and Windows. It currently ships for Chrome on
those two systems. Passkeys come to macOS first, then Windows.

**How it would work.** A script replaces `navigator.credentials.get` and
`create` in the page and sends the request to the app. The app checks it, asks
the user and signs. The private key never reaches the browser. The full rules
are in [autofill-and-save.md](../agent-access/autofill-and-save.md) and apply
unchanged, except that they name only Touch ID. Windows Hello, and on Linux the
vault password entered for that request, must be accepted too.

**Evidence that supports that design's warnings**

- *Two password managers clash.* Bitwarden's passkeys
  [stopped working](https://github.com/bitwarden/clients/issues/20973) when
  1Password's extension was installed too.
- *Chrome's proxy API is not a way out.* Its
  [documentation](https://developer.chrome.com/docs/extensions/reference/api/webAuthenticationProxy)
  says it is for remote desktop software and allows one extension at a time.
  Bitwarden [tried it and gave up](https://github.com/bitwarden/clients/pull/20849)
  in October 2026.

**Permissions.** The extension now gets access only on sites the user approves.
Offering passkeys everywhere would need access to all sites. Keep per-site
approval for the first version. The script must be in place before the page
runs, so a newly approved site needs a reload.

**When both routes exist.** On Windows the system provider and the extension
could both answer. If the system provider is enabled, the extension leaves
passkey requests alone. The same applies on macOS if Chrome turns out to reach
the system provider (spike S15).

**AI agents.** A system provider can also be reached from an agent's Chrome
profile, with a prompt that does not name the agent. The design requires agents
to run in a separate environment, or with the provider off, once the vault is
exposed this way. That now applies to Windows as well as macOS.

**Other browsers.** Edge and Brave need their own registration of the desktop
helper and their own tests. Firefox needs a separate extension build.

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

Ship password filling first, then add passkeys.

## Steps

Sizes are relative. The week estimates in [plan.md](plan.md) remain the only
ones: 3–4 for the core, 5–8 for Android.

| # | Step | Size | Done when |
|---|---|---|---|
| 0 | Android prototype, thrown away afterwards | S | Works on an emulator, see [Android](#android). Still to do: listed on One UI and signs in there |
| 1 | Shared core | M | Signs with keys made by KeePassXC and KeePassDX, and both can use ours |
| 2 | Android sign-in | L | Works with open and locked vaults, in Chrome and in a native app |
| 3 | Android creation | M | New passkeys survive sync conflicts and a stopped app |
| 4 | Chrome tests on macOS (S15, then S14 and S16) | S | We know whether Chrome uses the system provider, and how the extension behaves beside other password managers |
| 5 | macOS prototype and password AutoFill ([macos.md](macos.md), phases 0–3) | L | The extension fills passwords and can reach the app |
| 6 | macOS passkeys (phase 4 in macos.md) | L | Sign-in and creation work in Safari and a native app |
| 7 | Chrome extension passkeys on macOS, if S15 shows they are needed | L | Passes the checklist in autofill-and-save.md |
| 8 | iOS passkeys | M | Sign-in and creation work in Safari and an app, and a staged passkey reaches the vault |
| 9 | Windows prototype | S | The Store package registers and signs in from Chrome, Edge and Firefox |
| 10 | Windows provider, and the extension on Windows | L | Sign-in and creation work with Windows Hello |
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
