# Chrome Web Store listing

**AuthPass – Password Manager Beta** · English · Privacy & Security

Use the title and short description from [the manifest](../manifest.json).
Use the [128 px store icon](../../src/icon128.png) and the screenshots of
[autofill](fill.png), [setup](connect.png) and [the paired profile](connected.png).

## Detailed description

Try filling logins in Chrome with the AuthPass desktop beta. You need
the private test kit for Apple Silicon with macOS 15 or later and Touch ID
or a paired Apple Watch, or Windows 11 x64 with Windows Hello. The sample
launcher requires Node.js 22 or later and OpenSSL.

Use the supplied sample files and local sign-in page for this test. Pair
Chrome by comparing the codes in both windows. Choose which open databases
Chrome can use. Lock access or disconnect at any time in AuthPass.

Click AuthPass in an empty field on the sample page or use the toolbar
button. Check the destination and choose a login in AuthPass. The
extension fills the requested fields without saving or submitting the form.

Other HTTPS sites require a separate opt-in in AuthPass each session.
Use the toolbar or Shift-Command-Y on Mac or Ctrl-Shift-Y on Windows
to request a fill on a compatible page. To show the field button on a
specific site, add its hostname in the extension options, approve access
in Chrome and reload the sign-in page. Remove the site in options at any
time. Keep other sites disabled for the sample test.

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

1. Follow the [kit guide](../../../../authpass/_tools/chrome_fill/BETA.md).
   Start `node sample.mjs` and install the review item in the dedicated
   Chrome profile instead of loading the unpacked copy. Open the supplied
   `personal.kdbx` with `sample-personal` in AuthPass. Choose **Preferences →
   Chrome autofill → Register helper**. On Mac select the profile’s
   `demo-profile/NativeMessagingHosts` folder. On Windows use an isolated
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
  Provide download links for the tested desktop kits and launchers pinned
  to the Store ID so reviewers can install them without building from source.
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
