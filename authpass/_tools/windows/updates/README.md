# Standalone Windows updates

Only the Inno Setup build uses WinSparkle. Store and portable builds omit the
DLL and the key. `stage.ps1` checks the upstream archive's SHA-256 before
extracting the x64 DLL and licenses. Check the [upstream release](https://github.com/vslavik/winsparkle/releases)
when updating the version and digest.

## Release

1. Take the **AuthPass-setup-…exe** artifact from the successful **build
   windows** workflow on `stable`. It includes the installer, its build
   manifest and `appcast.xml`. CI checks the manifest, reads the dedicated
   Ed25519 signing key via SOPS, signs the final installer bytes and verifies
   the signature. A signing error stops the upload.
2. Check that the versioned HTTPS URL in the enclosure serves the same
   installer. Compare its SHA-256 with the manifest and check the build
   number is greater than the current feed's. If Authenticode signing is
   added later, it must happen **before** the manifest and WinSparkle signature.
3. When ready to offer that update, atomically replace
   `public_html/authpass-data/data/artifacts/appcast.xml` with that exact
   CI file. Check the public URL serves it. Keep the feed on HTTPS. Only
   the installer bytes carry a signature, so the feed URL, build number,
   release notes and installer arguments still depend on HTTPS and the server.
   Never regenerate the feed with the old unsigned script.

AuthPass 1.9.14 (2385) uses WinSparkle 0.7.0 without a verification key.
That first update relies on the existing HTTPS channel. Once upgraded,
both manual and automatic checks require the embedded key. This does
not establish a Windows publisher identity or suppress SmartScreen.

Keep `secrets/winsparkle.yaml` and `authpass/windows/winsparkle.json` together.
The former holds a SOPS-encrypted base64 PKCS#8 private key. The latter is the
base64 raw public key compiled into AuthPass. Preserve access to the private
key across releases. Changing the embedded key alone would strand old clients.
A planned rotation needs an update signed with the old key that embeds the
new one and a migration path for clients skipping that update.

## Test

Run `node --test authpass/_tools/windows/updates/sign.test.mjs` from the repo
root. The PR workflow uses synthetic keys and checks the public key against
the real DLL without decrypting credentials.

For an authorized [disposable Windows VM](../vm/README.md), pass
`--revision <public commit SHA> --scenario "$PWD/authpass/_tools/windows/updates/upgrade.ps1"`
from the repo root. The test builds a release-mode development installer
with a synthetic build number and installs the published 1.9.14 setup for
the test user. Both apps use a saved opt-out to avoid live update checks.
A separate process loads the actual DLL from each installation so it can
use a loopback feed and a disposable key. The legacy updater runs the
in-place upgrade. The new updater reports the verified download to a
callback instead of launching it. Inspect the screenshots and logs for
both app launches and rejected downloads, then verify VM deletion.
