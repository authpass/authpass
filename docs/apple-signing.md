# Apple signing and release

iOS and macOS releases are built and signed by `_tools/build-ios.sh` /
`_tools/build-macos.sh` and uploaded by `_tools/upload-ios.sh` /
`_tools/upload-macos.sh`. None of them uses fastlane, match, or the certificate
repository.

macOS ships twice from one archive: a `.pkg` to the Mac App Store, and a
Developer ID signed, notarized `.zip` for direct download, produced by
`_tools/notarize-macos.sh`. Re-signing the same archive rather than building
again is what makes the two demonstrably the same build.

## The shape of it

Signing is **manual**: the certificate and the provisioning profile are stored
in blackbox and CI signs against them. Nothing on CI can mint a new profile.

That is a deliberate trade against automatic signing, which is genuinely less
to maintain. Automatic signing needs a credential that can create and renew
provisioning profiles, and an App Store Connect **team** key cannot be scoped
to a single app — so CI would hold a key able to publish every app on the
account. Manual signing keeps CI's only Apple credential an app-scoped
*individual* key that can upload builds and do nothing else.

The cost is a yearly manual renewal. See below.

## What CI holds

All blackbox encrypted, under `authpass/_tools/secrets/`:

| file | what |
|---|---|
| `apple_distribution.p12` | Apple Distribution certificate + private key |
| `apple_distribution_p12_password` | its export passphrase |
| `ios_appstore.mobileprovision` | profile `AuthPass iOS AppStore` |
| `macos_appstore.provisionprofile` | profile `AuthPass macOS AppStore` |
| `mac_installer_distribution.p12` | installer certificate, to sign the `.pkg` |
| `mac_installer_distribution_p12_password` | its export passphrase |
| `developer_id_application.p12` | Developer ID certificate, for the direct download |
| `developer_id_application_p12_password` | its export passphrase |
| `macos_developerid.provisionprofile` | profile `AuthPass macOS DeveloperID` |
| `ApiKey_4LJJBK4Z86KR.p8` | individual API key, scoped to AuthPass, upload only |

"Apple Distribution" is universal — the same certificate signs the iOS app and
the macOS app. The Mac App Store additionally requires the installer `.pkg` to
be signed by a separate certificate, which Apple still labels "3rd Party Mac
Developer Installer"; that is the only macOS-specific piece of signing
material.

**Admin API keys never go in the repo, encrypted or not.** They live only in
`~/.appstoreconnect/private_keys/` on a laptop. Anything needing Admin (making
certificates or profiles) is therefore a local operation, never a CI one.

`build-ios.sh` imports the `.p12` into an ephemeral keychain it deletes on
exit, installs the profile by UUID, then runs `xcodebuild archive` and
`-exportArchive` against `ios/ExportOptions.plist`.

## Current certificates and profiles

Team `64ZPC769JY`.

| | id / uuid | expires |
|---|---|---|
| Apple Distribution | `MKK2855C7U` | 2027-08-10 |
| 3rd Party Mac Developer Installer | `WJPHRR6CJ7` | 2027-01-24 |
| `AuthPass iOS AppStore` (`…authpass.ios`) | `73903dfd-e7e7-457d-8951-80c8a363b935` | 2027-08-10 |
| `AuthPass macOS AppStore` (`…authpass`) | `50f37f21-9723-490e-92ed-a9fd4acfd332` | 2027-08-10 |
| `AuthPass macOS AutoFill AppStore` (`…authpass.autofill`) | `7eb9344c-2739-49cb-a35d-0345adb8fdce` | 2027-08-10 |
| Developer ID Application | `3V8HC7P269` | 2031-08-11 |
| `AuthPass macOS DeveloperID` (`…authpass`) | `d4ab4635-a935-4718-a33b-7cfb5125a144` | 2031-08-11 |
| `AuthPass macOS AutoFill DeveloperID` (`…authpass.autofill`) | `51c3507e-e48c-4582-95b0-92070f884f82` | 2031-08-11 |

A profile cannot outlive the certificate it references, so a profile and its
certificate roll together. The installer certificate expires on its own
schedule and is not referenced by any profile.

## Auditing

Read-only, needs a key with at least App Manager:

```bash
cd authpass/_tools/cux_ship && dart run cux_ship appstore signing --bundle-id design.codeux.authpass.ios
```

It lists certificates, bundle ids and profiles with their expiry dates, so it
answers "what is about to expire" without opening the portal.

**It does not see Xcode-managed certificates.** `/v1/certificates` returns
every certificate created from a CSR and none of the ones Xcode minted itself —
the portal shows those with a "Managed" suffix. This account has three the
audit is blind to, so its certificate count reads lower than the portal's, and
the cap warning it prints is against the wrong number. Check the portal before
concluding there is room.

## Notarization, and why it is not on CI

`notarytool` refuses the app-scoped individual key the uploaders use — it
answers 401 — and accepts only a team key, which cannot be limited to one app.
Storing one in blackbox would give anything with CI access the ability to
publish every app on the account, which is the thing this whole arrangement
avoids. So `notarize-macos.sh` runs from a laptop and reads a team key from
`~/.appstoreconnect`, overridable with `AUTHPASS_NOTARY_KEY`.

The Developer ID profile matters more than it looks: `Release.entitlements`
asks for `keychain-access-groups`, and a keychain group needs a profile to
authorize it whatever the distribution channel. The profile grants
`64ZPC769JY.*`, which covers both the app's group and Google Sign-In's.

## Renewal

Before the certificate expires, from a laptop, with an **Admin** key:

1. Create a new Apple Distribution certificate. Generate the private key
   locally (Keychain Access → Certificate Assistant → Request a Certificate
   from a Certificate Authority) and upload only the CSR — the private key
   should never have existed anywhere else.
2. Regenerate the App Store profile for `design.codeux.authpass.ios` against
   the new certificate, and download it.
3. Export the certificate and its private key as a `.p12` with a fresh random
   passphrase.

   In Keychain Access, export from **My Certificates**, not **Keys** — select
   the *certificate* row, having expanded it to confirm the private key sits
   underneath. Exporting from the Keys category yields a `.p12` holding a bare
   key with no certificate, and key items carry legacy names, so it is easy to
   export a key belonging to some older certificate entirely. Check before
   trusting one:

   ```bash
   openssl pkcs12 -in cert.p12 -nokeys -clcerts | openssl x509 -noout -pubkey | openssl pkey -pubin -outform DER | openssl dgst -sha256
   openssl pkcs12 -in cert.p12 -nodes -nocerts | openssl pkey -pubout -outform DER | openssl dgst -sha256
   ```

   Those two digests must match, or the file is not a usable identity.

   If a `.p12` is ever rebuilt with `openssl pkcs12 -export`, pass `-legacy
   -macalg sha1`. macOS `security import` rejects OpenSSL 3's defaults
   (AES-256 + SHA-256 MAC) with "MAC verification failed during PKCS12 import
   (wrong password?)", which is about the algorithms and not the password.
   Add `-legacy` when *reading* a Keychain Access export too.
4. Replace the four files above and re-encrypt:
   `blackbox_edit_start` / `blackbox_edit_end`, or `blackbox_register_new_file`
   for anything new.
5. Run a release build and confirm the `.ipa` is signed by the new certificate
   before revoking the old one.

If the app gains an app extension, each extension is a separate App ID with its
own profile, and every one of them needs an entry in the `provisioningProfiles`
dict in `ios/ExportOptions.plist` and in the `PROFILES` array in
`_tools/build-ios.sh`. Omitting one does not fail the export — it produces an
`.ipa` that Apple rejects at upload.

Profiles can also be created through the App Store Connect API rather than the
portal: `POST /v1/profiles` with the bundle id and certificate ids, which is
how `AuthPass macOS AppStore` was made. `cux_ship appstore signing` reads the
ids back but deliberately writes nothing.

## Still on fastlane

**Android**, which uses fastlane `supply` to reach the Play Store — a different
tool for a different store, unaffected by any of this. `android/Gemfile` is
its own.

`ios/Gemfile` survives for `xcodeproj`, not fastlane: scripts that edit
`Runner.xcodeproj` rather than hand-editing `project.pbxproj`.
