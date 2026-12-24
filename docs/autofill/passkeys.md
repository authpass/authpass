# Passkeys in AuthPass: plan

Status: proposal, 2026-12-24. Nothing here is implemented. This is the separate
passkey plan that [plan.md](plan.md) asks for. Background is in
[research.md](research.md). The rules for Chrome on the desktop stay in
[autofill-and-save.md](../agent-access/autofill-and-save.md) (*Passkeys in
Chrome*). This document covers the order of work, Android, Windows and Linux.

## Summary

All platforms can share one passkey core and one storage format. They differ in
how a request reaches AuthPass.

| Platform | Route | Can we build it now? |
|---|---|---|
| Android 14+ | System API, `CredentialProviderService` | Yes. Covers apps and browsers that use Credential Manager |
| Windows 11 | System API, passkey plugin | Yes for the Store build. The installer and portable ZIP lack the package identity it needs |
| Chrome on Windows and macOS | AuthPass extension | Probably, after a compatibility test. It conflicts with some other password managers |
| Chrome on Linux | AuthPass extension | Only after Linux gets the desktop helper the extension talks to |
| Linux system-wide | `credentialsd` and the desktop portal | No. There is no released interface for password managers |
| iOS and macOS | AutoFill extension | Follows the extensions in [plan.md](plan.md) |

Recommended order:

1. Shared core
2. Android sign-in, then creating passkeys on Android
3. Windows system provider, Store build first
4. Chrome extension on Windows and macOS
5. Linux helper and extension; adopt the system interface once it exists

Windows comes before the extension because the system checks the site for us
and the provider also serves other browsers and apps. The extension has to
replace functions inside web pages and repeat the browser's security checks.

## Shared core

A pure Dart package beside `authpass_totp/`, for example `authpass_passkey/`.
Like that package it must not depend on Flutter.

**Storage.** Use the `KPEX_PASSKEY_*` fields KeePassXC defined
([source](https://github.com/keepassxreboot/keepassxc/blob/develop/src/core/EntryAttributes.cpp)):

| Field | Protected |
|---|---|
| `KPEX_PASSKEY_CREDENTIAL_ID` | yes |
| `KPEX_PASSKEY_PRIVATE_KEY_PEM` | yes |
| `KPEX_PASSKEY_USER_HANDLE` | yes |
| `KPEX_PASSKEY_RELYING_PARTY` | no |
| `KPEX_PASSKEY_USERNAME` | no |
| `KPEX_PASSKEY_FLAG_BE`, `KPEX_PASSKEY_FLAG_BS` | no |

- Also read the older names `KPEX_PASSKEY_GENERATED_USER_ID` and
  `KPXC_PASSKEY_USERNAME`.
- The kdbx format does not change. `kdbx.dart` already has tests that these
  fields survive saving and merging.
- An entry holds one passkey. Never overwrite an existing one.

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

**Logs.** Private keys, user handles, challenges and signatures never appear in
logs, errors or analytics.

**In the app.** Entry details show that an entry has a passkey, with its site
and account name. The private key is hidden from the normal custom field list.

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

- *Browsers:* `callingAppInfo.getOrigin()` with an allowlist of package names
  and signatures. Generate it from the same source as `BrowserSignatures`, so
  there is one list. Unknown browsers are refused.
- *Native apps:* fetch `https://<rpId>/.well-known/assetlinks.json` and check
  the package name, signature and `get_login_creds` relation. On failure,
  including no network, refuse with a clear message.
- The network check tells the site's server that a sign-in is happening. Do not
  route it through an AuthPass server.

**Creating a passkey**

- The popup picker is read-only today, so this adds a new way to write.
- Only one Flutter engine may write the vault. If the main app has it open, the
  main app saves. Otherwise the picker opens, saves and closes it.
- Report success only after the passkey is stored durably. Otherwise the site
  would register a key that AuthPass does not have.
- If a remote file cannot be uploaded, keep the change locally, upload it later
  and tell the user.
- Refuse when the site lists a credential we already hold (`excludeCredentials`).

**Settings.** Show a separate passkey status next to the AutoFill status, with
a button that opens the system screen (`createSettingsPendingIntent()`).
Existing users probably have to select AuthPass again after the update. Test
this, and test Samsung's extra selection screens.

**Limits to explain to users**

- Chrome must allow other providers (**Autofill using another service**).
- Bitwarden users [report](https://github.com/bitwarden/android/issues/5499)
  that Samsung phones sometimes lose the selected provider.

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
- A package identity. The sample is packaged as MSIX, and
  [another developer](https://github.com/OlegG90/pswmanager/issues/274) found
  that an unpackaged program is rejected with `APPMODEL_ERROR_NO_PACKAGE`.
  Microsoft's page does not state this, so confirm it first.

**What that means for our three Windows builds**

| Build | Package identity | Plan |
|---|---|---|
| Microsoft Store (MSIX) | yes | First target |
| Installer | no | Later: register a small identity package during installation |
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
those two systems.

**How it would work.** A script replaces `navigator.credentials.get` and
`create` in the page and sends the request to the app. The app checks it, asks
the user and signs. The private key never reaches the browser. The full rules
are in [autofill-and-save.md](../agent-access/autofill-and-save.md) and apply
unchanged, except that Windows Hello must be accepted wherever they name only
Touch ID.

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

**Chrome on Linux is possible through the extension.** Missing today:

1. A native helper and secure connection to the app. Linux has none.
2. User verification. Linux has no single equivalent of Touch ID or Windows
   Hello. Start with entering the vault password for each request, and consider
   the system password prompt (polkit) afterwards.
3. Packaging. Sandboxed browsers and our snap package may not be able to start
   the helper. Start with the regular Chrome package and a non-sandboxed
   AuthPass build.

The helper also brings password filling to Chrome on Linux. Build and ship that
first, then add passkeys.

## Steps

Sizes are relative. The week estimates in [plan.md](plan.md) remain the only
ones: 3–4 for the core, 5–8 for Android.

| # | Step | Size | Done when |
|---|---|---|---|
| 0 | Android prototype, thrown away afterwards | S | AuthPass is listed on One UI and signs in to a test site with one synthetic passkey |
| 1 | Shared core | M | Signs with keys made by KeePassXC and KeePassDX, and both can use ours |
| 2 | Android sign-in | L | Works with open and locked vaults, in Chrome and in a native app |
| 3 | Android creation | M | New passkeys survive sync conflicts and a stopped app |
| 4 | Windows prototype | S | The Store package registers and signs in from Chrome, Edge and Firefox |
| 5 | Windows provider | L | Sign-in and creation work with Windows Hello |
| 6 | Extension compatibility test (S14, S16) | S | Known results with and without other password managers |
| 7 | Extension passkeys | L | Passes the checklist in autofill-and-save.md |
| 8 | Linux helper, passwords first | L | Chrome on Linux fills passwords, then uses passkeys |

Steps 0, 4 and 6 answer questions that could change the plan. Steps 4 and 6 can
run while Android is being built. Steps 2, 3, 5 and 7 each need a security
review before release.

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
| Which platform first? | Android |
| Which Android browsers are trusted? | Start with the five in `BrowserSignatures`, then add more on request. [Google's list](https://www.gstatic.com/gpm-passkeys-privileged-apps/apps.json) has 82 apps |
| Is Windows support limited to the Store build at first? | Yes |
| Should the extension ask for access to all sites? | No, keep per-site approval |
| Does entering the vault password count as user verification? | Yes, if entered for that request |
