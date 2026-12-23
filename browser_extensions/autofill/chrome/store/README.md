# Chrome Web Store listing

**AuthPass – KeePass Autofill (Beta)** · English · Privacy & Security

Use the title and short description from [the manifest](../manifest.json).
Use the [128 px store icon](../../src/icon128.png) and the screenshots of
[autofill](fill.png), [setup](connect.png) and [the paired profile](connected.png).

## Detailed description

Use your KeePass logins in Chrome without copying and pasting passwords.

Click AuthPass in the Chrome toolbar and choose a login in the desktop
app. AuthPass shows you which site is asking, then fills in your
username and password. You decide when to sign in.

Two accounts on the same site? Pick the right one each time. You can
also keep work and personal logins separate by choosing which databases
your paired Chrome profile can use.

Your KeePass files stay where they are. There’s no need to import them
into Chrome or sign up for another service.

This private beta requires the AuthPass desktop beta for Mac or Windows.
Please use test logins and a separate Chrome profile.

## Privacy practices

**Single purpose** — Fill a login on a compatible HTTPS form after
the user chooses an account in the paired AuthPass app.

| Access | Reason |
| --- | --- |
| `nativeMessaging` | Connect to the local AuthPass app to pair, verify connection status and request the approved fields. |
| `activeTab` | Temporarily access the current tab when the user invokes the toolbar action or shortcut. |
| `scripting` | Check and fill the current top-level sign-in form on request and register the field button on hosts the user adds. |
| `webNavigation` | Identify the active top-level document and cancel an outstanding fill if it navigates. The extension does not record browsing history. |
| `https://login.example.com/*` | Offer the field button and fill the approved login on the local sample page. The client also checks the exact origin including port 8443. |
| Optional `https://*/*` | Request access to one exact HTTPS host when the user adds it. Show the login button on that host's standard HTTPS port. The toolbar also works without saving a host grant. |
| Remote code | None. The extension ships all executable code in its package. |

Use [the privacy notice](PRIVACY.md) for the disclosure review. The client
handles local pairing keys, site and form information, user interactions
and authentication data. No data goes to a developer backend.
Verify the dashboard definitions and certifications for this exact build.

## Reviewer instructions

### Desktop release test

For Windows testing, use the [latest beta installer](https://data.authpass.app/data/artifacts/AuthPass-setup-latest.exe)
or [portable ZIP](https://data.authpass.app/data/artifacts/AuthPass-portable-latest.zip).
Check the [installer build](https://data.authpass.app/data/artifacts/AuthPass-setup-latest.exe.txt)
or [portable build](https://data.authpass.app/data/artifacts/AuthPass-portable-latest.zip.txt)
for **1.10.0 build 2499** or later. These links change as new builds arrive.
For store review, send the exact installer you tested, such as
[Windows Setup 1.10.0 build 2499](https://data.authpass.app/data/artifacts/AuthPass-setup-1.10.0_2499.exe),
or a verified notarized Mac download. The [artifact directory](https://data.authpass.app/data/artifacts/)
lists other builds.

Check that the [live test page](https://web.authpass.app/autofill-test.html)
matches the [reviewed form](../../../../authpass/web/autofill-test.html).
The web release deploys it separately. The test needs no AuthPass account,
command-line tools or real passwords.

1. Use a separate test user with Google Chrome Stable and the review
   extension. Install the linked desktop beta. Use Windows 11 x64 with
   machine-installed Chrome and Windows Hello, or Apple Silicon with
   macOS 15+ and Touch ID or a paired Apple Watch.
2. Create and save an empty KeePass database in AuthPass. Add one entry
   for `https://web.authpass.app/autofill-test.html`, with username
   `sam@example.invalid` and a made-up password. Save and leave it open.
3. In **Preferences → Chrome autofill**, choose **Register helper**. On
   Mac, select or create `~/Library/Application Support/Google/Chrome/NativeMessagingHosts`.
   Choose **Pair Chrome**, then **Compare codes** in extension options.
   If both codes match, select just the test database and approve with
   device authentication.
4. Turn on **Allow other HTTPS sites until AuthPass quits**. Navigate
   directly to the test page above. The extension's **Open sample sign-in**
   link is for the local kit below. Click AuthPass in the Chrome toolbar,
   verify `https://web.authpass.app` and choose the test entry. Check that
   both fields fill and the page stays open. Click **Clear fields**.
5. In AuthPass, disconnect Chrome and remove the registration. On Mac
   select the same folder again. Remove the extension and the test file.

### Local test kit

1. Follow the [kit guide](../../../../authpass/_tools/chrome_fill/BETA.md).
   Start `node sample.mjs` and install the review item in the dedicated
   Chrome profile instead of loading the unpacked copy. Open the supplied
   `personal.kdbx` with `sample-personal` in AuthPass. Choose **Preferences →
   Chrome autofill → Register helper**. On Mac choose **Test profile** and select
   the `demo-profile/NativeMessagingHosts` folder. On Windows use an isolated
   test user because registration applies to all of that user's profiles.
2. Open the extension options. Choose **Pair Chrome** in AuthPass and
   **Compare codes** in Chrome. If the codes agree, select Personal and
   confirm with Touch ID, Apple Watch or Windows Hello. No AuthPass account is needed.
3. Choose **Open sample sign-in** and click **AuthPass** in the empty
   username field. Select the Personal account in AuthPass. Both fields
   should fill without submitting. Disconnect Chrome and remove the registration.

## Before submission

- Use the [registered item](../../README.md#registered-identity). Keep the
  beta in draft until both platforms pass with real device authentication.
  Provide the tested desktop release links and matching instructions.
  Use the local kit steps only when supplying a kit with its launcher.
  Check all links from a signed-out browser.
- Verify that the [privacy notice](PRIVACY.md) is publicly readable at
  the URL entered in the dashboard. Include the
  [support page](https://github.com/authpass/authpass/issues).
- Test fresh installation, pairing, Chrome and app restarts, disconnection
  and removal with the actual distribution build. Verify the store name,
  site access and screenshots against that build.
- To refresh screenshots, follow the [smoke setup](../../../../authpass/_tools/chrome_fill/README.md#repeat-the-checks)
  and set `AUTHPASS_STORE_SHOTS` to an empty absolute output directory on
  the `--smoke-headed` command. Inspect the 1280 × 800 PNGs before copying them here.
  Never capture pairing codes or populated fields.
- Review Google's [listing](https://developer.chrome.com/docs/webstore/cws-dashboard-listing)
  and [privacy](https://developer.chrome.com/docs/webstore/cws-dashboard-privacy)
  requirements before submitting.
