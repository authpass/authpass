# AuthPass browser autofill

The product lives in `browser_extensions/autofill/` alongside the desktop
app in this repository. [src](src) contains the UI, artwork and JavaScript.
It currently uses Chrome APIs. [chrome](chrome) owns the manifest, packaging,
tests and [store materials](chrome/store/README.md). Add sibling browser
directories when another target exists. Put a different extension alongside
`autofill/`. The signed Mac host and local website remain in the
[companion project](../../authpass/_tools/chrome_fill/README.md).

## Build a Chrome upload

Run from the repository root on macOS or Linux with Node 22+, Info-ZIP
`zip` and `unzip`. Set `out` to an existing absolute scratch directory.
Use a fresh destination for each release. No Flutter SDK or signing key
is needed for the browser package.

```sh
node browser_extensions/autofill/chrome/extension_test.mjs "$out"
node browser_extensions/autofill/chrome/package.mjs "$out/release"
node browser_extensions/autofill/chrome/check_store.mjs "$chrome" "$out"
```

The last check needs the Chrome executable in `chrome`. It loads a fresh
copy of the upload ZIP in a temporary profile with no native registration.
It checks the missing-app flow at three widths. For local autofill, follow
the [signed sample setup](../../authpass/_tools/chrome_fill/README.md#install-the-demo).
Only the companion build produces an unpacked directory with the matching
development identity. Loading `src/` or unzipping the store package by hand
won't pair with that build.

The ZIP contains only the allowlisted client files with a root manifest.
Run `bash browser_extensions/autofill/icons.sh` with librsvg after changing
the [AuthPass logo](../../_docs/authpass-logo.svg). Check in the PNGs.

## First registration

1. Upload `authpass-autofill-chrome-0.3.0.zip` to a new **draft** in the
   [Chrome Web Store dashboard](https://chrome.google.com/webstore/devconsole).
   Stop before submitting for review. The upload omits the development key.
2. Record the assigned item ID and [public key](https://developer.chrome.com/docs/extensions/reference/manifest/key).
   Replace the local `key` in [manifest.json](chrome/manifest.json) with the
   public key body only. Update the expected ID in [the packaging test](chrome/extension_test.mjs)
   and the companion guide in the same PR. The current unpacked ID is
   `gbcoinhcbgjejclfmmoacjciahhbhbcc`. It is not a reserved store ID.
3. Rebuild the signed companion. Its launcher, Dart bridge and registration
   must all pin the assigned ID. Smoke builds retain a separate random ID.
   Use a fresh preview profile, or disconnect and remove the old helper
   registration with the old app first. Pair again with the new identity.
4. Verify the [submission checklist](chrome/store/README.md#before-submission).
   The planned initial distribution is unlisted. Anyone with the URL can
   install an unlisted item. Use private distribution for restricted tests.

## Release cycle

[Chrome's version](https://developer.chrome.com/docs/extensions/reference/manifest/version)
is independent of the Flutter app version and build number. Increment
`chrome/manifest.json` for every upload to the same item. Use three numeric
components. The options page and ZIP filename read this version directly.
Record the extension version, source commit, tested companion builds and
bridge protocol together. The build never uploads or publishes anything.

- **UI or compatible fixes** can ship independently after packaging tests,
  a clean install and a signed fill and restart test against the oldest
  supported companion and the current build.
- **Bridge changes** ship in the app first with support for the previous
  client. Chrome updates separately. A v1 discovery response contains
  `run` and may include `protocol: 1`. The current app omits the tag for
  older clients. Other versions stop before pairing or requesting a fill.
  Keep the original reply shape for old clients until they support the
  tag. Discovery grants no access.
- **Recovery** uses a higher extension version containing the last working
  code. Recheck permissions, privacy disclosures and screenshots for each
  release. Never widen the preview origin to compensate for version skew.
