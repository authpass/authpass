# Chrome Web Store listing

**AuthPass – Password Manager Preview** · English · Productivity

Use the title and short description from [the manifest](../manifest.json).
Use the [128 px store icon](../../src/icon128.png) and the screenshots of
[autofill](fill.png), [setup](connect.png) and [the paired profile](connected.png).

## Detailed description

Try filling a login in Chrome with AuthPass on your Mac. This preview
works with sample accounts on one local sign-in page. It requires the
AuthPass Chrome Demo app and its sample site launcher on an Apple Silicon
Mac running macOS 15 or later with Touch ID or a paired Apple Watch. The
standard AuthPass app alone won’t work.

Pair your Chrome profile with the Mac app by comparing the codes in both
windows. Choose which sample databases to use. You can try Personal, Work
or both without opening any of your own password files.

Click AuthPass in an empty sign-in field, use the toolbar button or press
Shift-Command-Y. Check the destination in the Mac app and choose a login.
AuthPass fills the form and leaves it on screen. The sample page blocks
submissions.

You can lock Chrome access or disconnect Chrome in the Mac app
at any time. The preview does not save passwords or fill other websites.

## Privacy practices

**Single purpose** — Fill a sample login on the local sign-in page after
the user chooses an account in the paired AuthPass app.

| Access | Reason |
| --- | --- |
| `nativeMessaging` | Connect to the signed local companion to pair, verify connection status and request the approved fields. |
| `webNavigation` | Identify the active top-level document and cancel an outstanding fill if it navigates. The extension does not record browsing history. |
| `https://login.example.com/*` | Offer the field button and fill the approved login on the local sample page. The client also checks the exact origin including port 8443. |
| Remote code | None. The extension ships all executable code in its package. |

Use [the privacy notice](PRIVACY.md) for the disclosure review. The client
handles local pairing keys, site and form information, user interactions
and synthetic authentication data. No data goes to a developer backend.
Verify the dashboard definitions and certifications for this exact build.

## Reviewer instructions

1. Start the supplied local site launcher on a supported Mac. Install the
   extension in the dedicated Chrome profile it opens. Open AuthPass Chrome
   Demo and open `samples/personal.kdbx` with `sample-personal`. Choose
   **Chrome autofill preview**, then **Register helper**. Select the profile’s
   `demo-profile/NativeMessagingHosts` folder.
2. Open the extension options. Choose **Pair Chrome** in the Mac app and
   **Compare codes** in Chrome. If the codes agree, select Personal and
   confirm in AuthPass with Touch ID or Apple Watch. No online account is needed.
3. Choose **Open sample sign-in** and click **AuthPass** in the empty
   username field. Select the Personal account in the Mac app. Both fields
   should fill without submitting. Disconnect Chrome in the app to revoke access.

## Before submission

- Use the [registered item](../../README.md#registered-identity). Keep the
  preview in draft until both macOS and Windows pass end-to-end testing.
  Update the Mac-only preview copy and instructions for both platforms.
  Provide download links for the tested companions and launchers pinned
  to the Store ID so reviewers can install them without building from source.
- Verify that the [privacy notice](PRIVACY.md) is publicly readable at
  the URL entered in the dashboard. Include the
  [support page](https://github.com/authpass/authpass/issues).
- Test fresh installation, pairing, Chrome and app restarts, disconnection
  and removal with the actual distribution build. Verify the store name,
  site access and screenshots against that build.
- To refresh screenshots, follow the [smoke setup](../../../../authpass/_tools/chrome_fill/README.md#repeat-the-checks)
  and set `AUTHPASS_STORE_SHOTS` to an empty absolute output directory on
  the `--smoke` command. Inspect the 1280 × 800 PNGs before copying them here.
  Never capture pairing codes or populated fields.
- Review Google's [listing](https://developer.chrome.com/docs/webstore/cws-dashboard-listing)
  and [privacy](https://developer.chrome.com/docs/webstore/cws-dashboard-privacy)
  requirements before submitting.
