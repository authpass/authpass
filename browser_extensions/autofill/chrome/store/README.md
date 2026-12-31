# Chrome Web Store listing

Copy each field below into the [dashboard](https://chrome.google.com/webstore/devconsole)
item `ihihmaghjcnhlgihikkiopeikigoicli`. The title and short description
come from [the manifest](../manifest.json) when you upload the ZIP.
Before submitting 0.10.0, ship the companion app with support for separate
login screens, publish the revised privacy notice and update
the dashboard answers below. No new Chrome permissions are needed.

## Store listing tab

**Description**

```text
AuthPass is an open source password manager for your computer and phone. This extension fills in your logins in Chrome, so you don’t have to copy and paste passwords.

HOW IT WORKS
1. On a login page, click the AuthPass button in Chrome.
2. Choose the login in the AuthPass app. It shows you which website is asking.
3. AuthPass fills in your username and password. You decide when to sign in.

GOOD TO KNOW
• Several accounts on one website? Pick the right one each time.
• Username and password on separate pages? Click AuthPass on both. To save what you type, click after completing each field.
• Already typed a login or changed a password? Click AuthPass before submitting the form to save or update it. Confirm in the latest desktop app.
• Fill one-time codes even when the website has a separate box for each digit.
• No match? Search all your logins, or save a new one and fill it right away.
• Want a button right in the login fields? Turn it on for all websites or just the ones you pick.
• Does the website ask for a one-time code next? Click AuthPass again to fill it. This needs AuthPass 2.0.0 or later.
• Your logins stay in AuthPass. The extension only gets the one you choose.
• Signing up somewhere? Click AuthPass to create a password, save the login and fill it in. This needs AuthPass 2.0.0 or later.
• Sign in with passkeys from AuthPass and save new ones there, on Windows and Linux with AuthPass 2.0.0 or later. You can always use another place instead.

WHAT YOU NEED
• The AuthPass desktop app, version 1.10.0 or later. Download and setup: https://authpass.app/docs/chrome-autofill/#download
• Windows 11 with Windows Hello and your browser installed for all users. Use the latest desktop app and choose Chrome, Microsoft Edge or Brave under Settings → AutoFill.
• Or an Apple Silicon Mac with macOS 15 or later.
• Or Linux x64 with AuthPass 2.0.0 or later, and Chrome from google.com/chrome. Install AuthPass from its apt repository, not from the Snap Store or Flathub: https://authpass.app/docs/install/linux-installation/

Try it with a made-up login at https://web.authpass.app/autofill-test.html

Questions and problems: https://github.com/authpass/authpass/issues
```

| Field | Value |
| --- | --- |
| Category | Privacy & Security |
| Language | English |
| Store icon | [icon128.png](../../src/icon128.png) |
| Screenshots | [fill.png](fill.png), [connect.png](connect.png), [connected.png](connected.png) |
| Small promo tile, marquee, video | Leave empty |
| Homepage URL | `https://authpass.app/` |
| Support URL | `https://github.com/authpass/authpass/issues` |
| Mature content | No |

## Privacy tab

**Single purpose**

```text
Sign in to or sign up for the website in the current tab with what the user chooses in the AuthPass desktop app: a username and password, saved or new, the current one-time code, or a passkey.
```

**nativeMessaging justification**

```text
Native messaging connects the extension to the AuthPass desktop app on the same computer to pair, check the connection and request a login or one-time code. On a sign-up form it sends the existing username and password length limits. When the user clicks AuthPass on a completed form it sends the username and passwords, including the old and new passwords on a change form, encrypted to the paired app for confirmation. The extension also passes on passkey requests and returns the signature or public key the user approves. The private key never leaves the app.
```

**activeTab justification**

```text
When the user clicks the toolbar button or presses the shortcut, the extension needs temporary access to find and fill a login, sign-up form or code, or send a completed login or password change to the local app for approval.
```

**scripting justification**

```text
Checks and fills the form in the current tab when the user asks for it, and registers the AuthPass button for login fields on the sites the user allowed: all HTTPS sites or single ones. The extension has no site access when installed. Access to https://*/* is optional and only requested if the user wants the button on all websites, as sign-in pages can be on any host. For a sign-in form embedded from another host of the same website, it asks for those hosts only. The script looks for sign-in forms, sign-up forms and one-time code fields. It sends nothing until the user clicks the button or the website asks for a passkey right after a click. If the app can handle passkeys on this computer, two more scripts run on the allowed sites. One is in the page’s own world, as websites use navigator.credentials. It passes requests to the other one, or to Chrome if the user prefers that, and tells the website whether passkeys are available. Every script is part of the package.
```

The dashboard had no field for the optional host permission `https://*/*` when
0.7.0 was submitted, so this text explains it too.

**webNavigation justification**

```text
Used to identify the document that asked for a login and to cancel the request if the tab navigates before the user chooses, so a login never goes to a different page. If the sign-in form is in an embedded page, it also gives the origins of the pages around it, so that a login is only filled if all of them belong to the same website. Browsing history is not recorded.
```

**Remote code** — No, I am not using remote code.

**Data usage** — tick these and nothing else:

| Category | Why |
| --- | --- |
| Personally identifiable information | A username filled into a form can be an email address. So can one that is already in a sign-up form, which goes to the local app when the user asks for a new login. |
| Authentication information | Usernames and passwords, including typed logins and old and new passwords for updates, the current one-time code, a passkey response and local pairing keys. Never the key that creates the codes or the private key of a passkey. |
| Web history | The origin of the page goes to the local app when the user requests a login, and for a form in an embedded page also the origins of the pages around it. The same goes for a website that asks for a passkey. The extension only stores the websites where the user prefers Chrome for passkeys. AuthPass saves it in the user's own database only when they create a login or remember the website. |
| Website content | The extension looks for sign-in forms, sign-up forms and one-time code fields on the current page, and on every page the user allows for the button in login fields. |

The extension sends all of it only to AuthPass on the same computer. A login
or website the user saves there goes wherever they keep that database, which
can be cloud storage. Compare these answers with the
dashboard's own definitions before you tick them. The three certifications
(no sale, no unrelated use, no creditworthiness use) match this build. They
are statements by the publisher, so read and tick them yourself.

**Privacy policy URL**

```text
https://github.com/authpass/authpass/blob/main/browser_extensions/autofill/chrome/store/PRIVACY.md
```

Merge [the privacy notice](PRIVACY.md) to `main` before submitting so the
URL shows this version. Google also wants the
[Limited Use statement](https://developer.chrome.com/docs/webstore/program-policies/user-data-faq)
on a website you own. Add the notice's **Limited use** paragraph
to the [AuthPass privacy policy](https://authpass.app/legal/privacy-policy/).

## Distribution tab

Choose **Public**, free, all regions.

## Test instructions tab

The field takes at most 500 characters. The installer link is a copy of one
exact build, `AuthPass-setup-beta.exe`. No build moves it, unlike the `latest`
link, which every push to a `windows` branch moves. Replace the copy on the
server by hand, and only with a build that was tested with this version of the
extension, above all during a review. The nightly cleanup leaves it alone. Since
2026-12-28 it is build 3111, which nobody had tried on a real Windows PC by
then. New logins need at least that one.

```text
No account needed. Windows 11 x64, Windows Hello (PIN works), Chrome for all users.
1. Install https://data.authpass.app/data/artifacts/AuthPass-setup-beta.exe (unsigned: More info > Run anyway)
2. Create a vault with a login for https://web.authpass.app/autofill-test.html
3. Settings > AutoFill > Pair Chrome, compare codes
4. On that page, click the AuthPass icon, pick the login
5. New login: click the icon on a sign-up form
6. Passkeys: allow all websites, try https://webauthn.io
```

The test page got its own [sign-up form](../../../../authpass/web/autofill-test-sign-up.html)
after 0.8.0 was submitted. Once it is live, use this for step 5 in the next
submission: `5. New login: same on the sign-up form linked there`.

There is no public Mac download with Chrome support yet. The Mac App Store has
1.9.13, so the reviewer steps use Windows. A Mac tester confirms
Chrome's `NativeMessagingHosts` folder in step 3 and uses Touch ID, Apple
Watch or, on a Mac with neither, the Mac password.

## Before submission

- The website can follow later. On 2026-12-27, the
  [Chrome help page](https://authpass.app/docs/chrome-autofill/) still had the
  menu of 1.10.0 and no Linux. But the extension explains the pairing itself,
  and the description links the Linux downloads. Merging in the website's
  repository doesn't publish it.
- The description offers the extension for the Mac, but the Mac App Store still
  has 1.9.13. The help page says so. Keep that note there until a newer version
  is out.
- Submit with the [release script](../../README.md#upload-and-submit-a-new-version),
  or choose in the dashboard not to publish automatically after the review. Then
  you decide when the new version goes out. After 30 days, an approved version needs a new review.
- If an older version is still in review, choose **Cancel review** in the
  dashboard first. Only then can you upload a new package or change the texts.
- The first AuthPass release after 1.10.0 asks people with an extension older
  than 0.7.0 installed by hand to update it.
- Test with real device authentication on every platform before publishing: a
  fresh installation, pairing, Chrome and app restarts, disconnection and
  removal with the actual distribution builds.
- Once AuthPass 2.0.0 is released, link the released installer in the test
  instructions above instead of the test build.
- The description and the extension send people to the Chrome help page for
  AuthPass. Keep `#download` in those links. Without it, the page opens the
  extension.
- Publish the [Windows guide](https://authpass.app/docs/chrome-extension-windows/)
  that the help page links to. Its pictures and menu names must match the build
  that people download.
- Turn on 2-Step Verification for the publisher's Google account.
- Check that the [live test page](https://web.authpass.app/autofill-test.html)
  and its sign-up form match the
  [reviewed form](../../../../authpass/web/autofill-test.html) and the
  [one for signing up](../../../../authpass/web/autofill-test-sign-up.html).
  The web release deploys them separately.
- Open every link above from a signed-out browser. The
  [artifact directory](https://data.authpass.app/data/artifacts/) lists all
  builds. The `latest` links change as new builds arrive.
- Refresh the screenshots after changing the options page. Set `out` to an
  empty absolute directory, inspect the PNGs and copy them here. The script
  uses the public test page and needs no desktop app. It never shows a
  pairing code or a filled field.

  ```sh
  node browser_extensions/autofill/chrome/store_shots.mjs "$chrome" "$out"
  ```

- Review Google's [listing](https://developer.chrome.com/docs/webstore/cws-dashboard-listing)
  and [privacy](https://developer.chrome.com/docs/webstore/cws-dashboard-privacy)
  requirements before submitting.

To test with the local sample page instead, follow the
[kit guide](../../../../authpass/_tools/chrome_fill/BETA.md). Only the kit's
unpacked extension has access to that page and shows the button there.
