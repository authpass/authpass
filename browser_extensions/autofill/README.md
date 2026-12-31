# AuthPass browser autofill

The product lives in `browser_extensions/autofill/` alongside the desktop
app in this repository. [src](src) contains the UI, artwork and JavaScript.
The [Chrome target](chrome) owns its manifest, packaging, tests and
[store materials](chrome/store/README.md). The [Firefox target](firefox/README.md)
shares pairing and form inspection with Chrome. It has a separate
[submission package](firefox/store/README.md) and desktop guides.
Put a different extension alongside
`autofill/`. The [desktop integration](../../authpass/lib/browser)
ships in both Mac exports, in the Windows installer and portable ZIP, and in
the .deb and tarball for Linux.
Connecting a Chrome profile remains optional. Test with the
[Windows beta installer](https://data.authpass.app/data/artifacts/AuthPass-setup-latest.exe)
or [portable ZIP](https://data.authpass.app/data/artifacts/AuthPass-portable-latest.zip)
and follow the [Windows beta guide](../../authpass/_tools/chrome_fill/BETA.md#windows-desktop-beta).
For other options see the
[desktop releases and test kits](../../authpass/_tools/chrome_fill/README.md).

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

The upload requests no website access at install time. The test kits add
the local sample site to their own copy of the manifest.

The last check needs the Chrome executable in `chrome`. It verifies the
interactive build's ID in Chrome and loads the extracted upload ZIP in
a temporary profile with no native registration. It checks the missing-app
flow at three widths. For local autofill, follow
the [signed sample setup](../../authpass/_tools/chrome_fill/README.md#install-the-demo).
Use the desktop kit's unpacked directory. The store ZIP omits the
manifest key because Google supplies the identity when signing the package.
Extracting it by hand produces an unrelated ID. The ZIP writer uses a
seekable file so each stored entry has its size in the local header.

The ZIP contains only the allowlisted client files with a root manifest.
The icons are made by [make_icons.py](../../authpass/_tools/icons/make_icons.py)
from the [brand files](../../docs/ux-audit/brand/README.md).

## Build a ZIP for manual installation

For people who can’t use the store. The
[installation page](https://authpass.app/docs/chrome-extension-manual/) links this ZIP.

```sh
node browser_extensions/autofill/chrome/package.mjs "$out/release" --manual
```

This ZIP keeps the manifest key, so Chrome gives it the registered ID and
AuthPass accepts it. Never upload it to the store. To publish it, push a tag
with the extension version on a commit from `main`, such as
`chrome-extension-0.5.1`. The [release workflow](../../.github/workflows/chrome-extension.yml)
tests and packages it, then creates a GitHub pre-release. Update the version in
the download link on the installation page. Chrome doesn't update it. The extension therefore tells
AuthPass its version if it was installed by hand. AuthPass compares it with
`extensionVersion` in [pairing.dart](../../authpass/lib/browser/pairing.dart)
and links to the [manual installation page](https://authpass.app/docs/chrome-extension-manual/)
if it is older. A test keeps that constant and the manifest version equal.
That page sends people to the store first. Betas before
this check, such as build 2508, ignore requests from a manual installation.

## Registered identity

Use the existing [Chrome Web Store dashboard](https://chrome.google.com/webstore/devconsole)
item `ihihmaghjcnhlgihikkiopeikigoicli` for all updates. The
[store notes](chrome/store/README.md) say which version it has. The
[manifest](chrome/manifest.json) contains its [public key](https://developer.chrome.com/docs/extensions/reference/manifest/key).
The [build](chrome/extension_key.mjs) verifies that the key yields the
registered ID before emitting the origin compiled into the native launcher
and Dart bridge. The signed companion uses the same key to register exactly
one allowed origin. Each build with simulated authentication gets a fresh,
unrelated ID. The public ID alone cannot authenticate a browser profile.

For an older development install, disconnect and remove its registration
using the old app first, or start with a fresh preview profile. Rebuild
the app, reset any stale pairing and approve the new synthetic databases.
See the [submission checklist](chrome/store/README.md#before-submission)
before requesting review.

## Test site access

For a headed Chrome check using a fresh profile and no paired app, run
`node authpass/_tools/chrome_fill/check_sites.mjs "$chrome" "$out"`.
Approve two prompts in the test window, first for `accounts.example.com`
and then for all websites. The launcher maps that host and a subdomain to
a loopback fixture. The test checks the default state, the approved host,
another port, a subdomain, and removal on an open page and after reloading.
It then checks all websites, and that turning them off keeps the single
site. No login is requested.

## Which fields it fills

[fields.js](src/fields.js) decides. To try it on many small forms in headless
Chrome, without AuthPass or a pairing, run
`node authpass/_tools/chrome_fill/check_fields.mjs "$chrome" "$out"`.

A site can name its username field in a way that says nothing, such as a bank
with its own customer numbers. It still counts as the username if the form has
nothing else to fill in but this field and then one password. Fields that look
like a search, a code, a card number or a company are left out.

If the username is already there and the password is empty, only the password
is filled. The request ends if the username changes. When the username and
password are both filled, a click offers to save or update the login instead.
On an ordinary login form you can explicitly switch to filling a saved login.

For a username followed by a password on a separate page, click AuthPass on
each step. The second chooser offers **Continue with the same login**. You
can also choose another account. To save a typed pair, click AuthPass after
typing the username, advance, then click again after typing the password
and before submitting. Review the site and username in the desktop app.

Chrome 0.10 and Firefox 1.1 share this behavior on top-level HTTPS pages.
The first input must identify itself as a username. A second page with its
own account field is handled independently. The background keeps one
username in memory after the first click for up to five minutes. Changing
tabs, editing the name, leaving the origin, re-pairing or a background
restart can end the attempt. Neither step starts on submit.

A form can also be in a page embedded in others, if all of them belong to the
same site and use https. See the
[rule for embedded forms](../../docs/agent-access/autofill-and-save.md#embedded-sign-in-forms).
To try the real extension on such pages in headless Chrome, again without
AuthPass, run
`node authpass/_tools/chrome_fill/check_frames.mjs "$chrome" "$out"`. The
decision about shared hosts is in AuthPass and has its tests there.

A one-time code needs a marker or a recognizable OTP name or label. A login
form on the same page comes first. The code must fit a single empty field or
exactly match the number of empty single-digit boxes. See the shared
[AutoFill rules](../../docs/autofill/rules.md#code-fields).

On a form for a new account AuthPass creates a login and fills it in, but never a
saved one. The form needs one field with `autocomplete="new-password"`, or two if
the password has to be repeated, and at most one field for the username. The
extension declines it if any password field is hidden or lacks the marker, or if
there is a `current-password` or `one-time-code` field, even a hidden one. A
login or code form comes first, also one in another frame. If the page has the
username already, AuthPass gets it, also from a hidden field. If a hidden
username contradicts the one on display, the extension declines the form. See the
[plan for saving](../../docs/agent-access/autofill-and-save.md#order-for-people).

The [desktop smoke suite](../../authpass/_tools/chrome_fill/README.md#repeat-the-checks)
uses synthetic KDBX files. It exercises separate approvals for consecutive
username and password steps, delayed form rendering and pages that combine
login, registration and newsletter forms. When two login forms are visible,
the extension declines the request. A standalone email field needs an
explicit `autocomplete="username"` marker.

## Passkeys

[webauthn.js](src/webauthn.js) runs in the page's own world and only passes
messages on. It also tells the website that this computer can use passkeys, as
Chrome says no without Windows Hello and on Linux. [passkeys.js](src/passkeys.js) and the worker check them. To try the
real extension in headless Chrome, with stand-ins for AuthPass and for Chrome's
own passkeys, run
`node authpass/_tools/chrome_fill/check_passkeys.mjs "$chrome" "$out"`.

## Release cycle

[Chrome's version](https://developer.chrome.com/docs/extensions/reference/manifest/version)
is independent of the Flutter app version and build number. Increment
`chrome/manifest.json` for every upload to the same item. Use three numeric
components. Change the manifest's service worker to `worker-<version>.js`
in the same commit. The packager reads `src/worker.js` and emits that
filename so reloading an unpacked build cannot reuse the old worker URL.
The options page and ZIP filename read this version directly.
The manifest asks for Chrome 137, the first version whose Web Crypto has Ed25519.
Pairing needs it.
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
- **Pairing** has a version of its own, currently 2 (extension 0.6.0). The app
  and the extension refuse to pair with an older one, and the newer side asks
  for the update. Never add a fallback. Unlike other bridge changes, version 2
  needs the extension in the store before the app ships, because only the new
  extension protects people and 0.5.2 cannot pair with the new app.
  Connections that are already paired keep working in both directions,
  because later requests did not change.
- **Separate screens** use the nonce of the acknowledged username fill
  as `options` on a password request, only when the paired app advertises
  `splitLogin` in its sealed status. This only offers a shortcut to an
  unchanged entry in the open paired vaults. The user must approve a new
  fill. Older apps get an ordinary password request. Split saves use the
  existing encrypted channel with `replace` set to false.
- **Save on click** (0.9.0) needs a fresh `saveKey` in the sealed status.
  The signed `save-login` request carries base64 of the 12-byte nonce,
  AES-256-GCM ciphertext and 16-byte tag in `options`. The additional data
  is the UTF-8 frame origin. Inside are the username, password, optional
  current password for changes and a flag for whether a fill can be chosen
  instead. Saving returns only `{"saved":true}`. Changing a password never
  fills a saved one. A website gets no save event or automatic submission.
- **Extension version** (0.9.0) is optional on signed fill, new-login and
  passkey requests. Store clients send `version` only after a sealed status
  reply with `extensionVersion: true` for the same app run. They omit it if
  it would exceed the helper's frame limit. Manual installs keep using
  `manual` for update reminders. Neither value grants a capability.
  See [usage statistics](../../docs/analytics.md#chrome-extension-version).
- **One-time codes** (extension 0.7.0) use a new request step, `code`. The app
  answers with the current code only. AuthPass 1.10.0 closes the connection
  on a step it doesn't know. Newer versions add `codes: true` to the status
  reply, so without it the extension asks for an update of the app. Older
  extensions ignore that key and never ask for a code. Logins work in every
  combination.
- **Embedded pages** (extension 0.7.0) add the origins of the pages above to the
  signed request, as `above`. AuthPass 1.10.0 refuses a request with a key it
  doesn't know. Newer versions add `frames: true` to the status reply. Other
  requests stay as they were.
- **Passkeys** (extension 0.8.0) use the new request steps `passkey-get` and
  `passkey-create`, with the website's request as `options`. AuthPass adds
  `passkeys: ["get", "create"]` to the status reply, but only on computers where it should answer. Without that, the extension
  doesn't add its scripts to any website. It asks for the status again before each
  request, as older versions refuse the longer message. The rules are in the
  [plan for passkeys](../../docs/autofill/passkeys.md#chrome-extension).
- **New logins on sign-up forms** (extension 0.8.0) use the new request step
  `new-login`. Its `options` have the `username`, which is empty if AuthPass should
  fill it and missing if the form has no field for it, and the `minLength` and
  `maxLength` of the password. The reply has the username only if it was empty.
  AuthPass adds `newLogin: true` to the status reply. The extension asks for the
  status before each such request, and both are for the same `run`. Without that
  key it asks for an update of the app, and the app doesn't get the request.
- **Starting AuthPass** (extension 0.8.0) is a message for the helper alone:
  `{"start":true}`, answered with `{"started":true}`. The helper of AuthPass
  1.10.0 closes the connection if AuthPass is closed, so everything stays as it
  was there. Only send it after a click.
- **Anything further** needs an announcement in the status reply in the same way,
  never in the discovery reply, which older extensions check strictly.
- **Recovery** uses a higher extension version containing the last working
  code. Recheck permissions, privacy disclosures and screenshots for each
  release. Keep the same origin and database checks on rollback.

## Upload and submit a new version

Use the [release script](chrome/release.mjs) on macOS or Linux with the
same tools and checkout used to build the ZIP. CI tests the API calls with
fake responses. No app build or tag publishes the extension to the store.

1. Follow [Google’s setup guide](https://developer.chrome.com/docs/webstore/using-api).
   Google Cloud needs the Chrome Web Store API and a service account without
   roles or a key. The dashboard has it under **Publisher > Settings**. Your own
   Google account needs the role "Service Account Token Creator" on it. Supply
   the dashboard publisher ID as `CWS_PUBLISHER_ID` and a short-lived token as
   `CWS_ACCESS_TOKEN` through the release environment. Keep tokens out of
   command arguments, logs, the source tree and pull request jobs.

   ```sh
   export CWS_PUBLISHER_ID="$publisher"
   export CWS_ACCESS_TOKEN="$(gcloud auth print-access-token \
     --impersonate-service-account="$service_account" \
     --scopes=https://www.googleapis.com/auth/chromewebstore)"
   ```

2. Verify the listing, privacy answers, tester access and distribution
   settings in the dashboard. Coordinate a single release at a time.
   Google reviews the current draft, including edits made by other people. The
   API can’t read or change these settings.
3. Build the ZIP above and set `zipfile` to its absolute path. Run the
   offline check, then read the current Store status.

   ```sh
   node browser_extensions/autofill/chrome/release.mjs check "$zipfile"
   node browser_extensions/autofill/chrome/release.mjs status
   ```

4. Upload the ZIP as a draft. The script rebuilds and compares it first. This
   doesn't request a review.

   ```sh
   node browser_extensions/autofill/chrome/release.mjs draft "$zipfile"
   ```

5. Enter the [store texts](chrome/store/README.md) of this version in the
   dashboard and save them. They can't be changed during a review.
6. Submit the draft. Set `version` to the exact version you intend to release.

   ```sh
   node browser_extensions/autofill/chrome/release.mjs submit --confirm-submit "$version"
   ```

   If Google has warnings, the request fails and nothing is submitted. The script
   only shows the HTTP status, so look for the reason in the dashboard. After a
   submission, the script checks which version is in review. If it's another one,
   cancel the review in the dashboard.
7. After the approval, publish the version in the dashboard within 30 days. It
   never goes out by itself.

To change something during a review, cancel it in the dashboard and submit
again. The draft stays there. If a request times out, the script stops.
Use `status` and inspect the dashboard before retrying. The
[status API](https://developer.chrome.com/docs/webstore/api/reference/rest/v2/publishers.items/fetchStatus)
does not identify the version of an unsubmitted draft.

## Help page

When someone chooses **Pair Chrome**, AuthPass opens
`https://authpass.app/docs/chrome-autofill/` in Chrome. Its text and script
live in the [website repository](https://github.com/authpass/authpass.app-website).
`chrome/manifest.json` lets only that site find the extension and open
`pair.html`. With the extension in the same Chrome profile, the page goes
straight there. Otherwise it explains the steps.
