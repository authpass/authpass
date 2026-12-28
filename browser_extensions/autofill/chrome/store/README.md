# Chrome Web Store listing

Copy each field below into the [dashboard](https://chrome.google.com/webstore/devconsole)
item `ihihmaghjcnhlgihikkiopeikigoicli`. The title and short description
come from [the manifest](../manifest.json) when you upload the ZIP.
These fields are for version 0.7.0, which adds one-time codes and embedded
sign-in forms. The store has it since 2026-12-28 at the latest.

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
• No match? Search all your logins, or save a new one and fill it right away.
• Want a button right in the login fields? Turn it on for all websites or just the ones you pick.
• Does the website ask for a one-time code next? Click AuthPass again to fill it. This needs AuthPass 2.0.0 or later.
• Your logins stay in AuthPass. The extension only gets the one you choose.

WHAT YOU NEED
• The AuthPass desktop app, version 1.10.0 or later. Download and setup: https://authpass.app/docs/chrome-autofill/#download
• Windows 11 with Windows Hello, and Chrome installed for all users. AuthPass from the Microsoft Store can’t connect to Chrome yet.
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
Fill a username and password, or the current one-time code, into the sign-in form on the current HTTPS page after the user chooses the login in the AuthPass desktop app.
```

**nativeMessaging justification**

```text
Logins are stored in the AuthPass desktop app, not in the extension. Native messaging connects the extension to that app on the same computer to pair, check the connection and request the login or one-time code the user chooses.
```

**activeTab justification**

```text
When the user clicks the toolbar button or presses the shortcut, the extension needs temporary access to the current tab to find its sign-in form or one-time code field and fill what the user chooses.
```

**scripting justification**

```text
Used to check and fill the sign-in form in the current tab when the user asks for a login, and to register the AuthPass button for login fields on the sites the user has allowed, either all HTTPS sites or single ones. The extension has no site access when installed. Access to https://*/* is optional and requested only if the user chooses to show the button on all websites, because sign-in pages can be on any host. If a website embeds its sign-in form from another of its own hosts, the extension asks for access to those hosts only. On allowed pages, the script looks for empty sign-in and one-time code fields and sends nothing until the user clicks the button. Every script is part of the package.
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
| Personally identifiable information | A username filled into a form can be an email address. |
| Authentication information | The username and password or the current one-time code the user chooses, and local pairing keys. Never the key that creates the codes. |
| Web history | The origin of the page goes to the local app when the user requests a login, and for a form in an embedded page also the origins of the pages around it. The extension does not store it. AuthPass saves it in the user's own database only when they create a login or remember the website. |
| Website content | The extension looks for sign-in and one-time code fields on the current page, and on every page the user allows for the button in login fields. |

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

The field takes at most 500 characters. The installer link names the exact build
that was tested, because every push to a `windows` branch moves the `latest`
link. For each submission, link the newest build you tested. Extension 0.6.0
pairs only with build 2654 or later, and 0.5.2 only with 2629 or earlier. The
server deletes builds after 3 days, except the 10 newest of each kind and those
that the website or a `latest` or stable link refers to. Link a stable build if
you can, and check the link again during the review. Codes and embedded forms
need 2.0.0, so never link 1.10.0 for 0.7.0.

```text
No account needed. Needs Windows 11 x64, Windows Hello (PIN is enough) and Chrome installed for all users.
1. Install https://data.authpass.app/data/artifacts/AuthPass-setup-2.0.0_2904.exe (unsigned: More info > Run anyway)
2. Create a vault with a login for https://web.authpass.app/autofill-test.html
3. Settings > AutoFill > Pair Chrome
4. In Chrome: Compare codes. If they match, confirm in AuthPass
5. On the test page, click the AuthPass toolbar icon and pick the login
```

There is no public Mac download with Chrome support yet. The Mac App Store has
1.9.13, so the reviewer steps use Windows. A Mac tester confirms
Chrome's `NativeMessagingHosts` folder in step 3 and uses Touch ID, Apple
Watch or, on a Mac with neither, the Mac password.

## Changes for 0.8.0, which adds passkeys and new logins on sign-up forms

Not submitted. The fields above belong to 0.7.0. Change these with the upload:

- **Description**, a new point under *Good to know*: `Sign in with
  passkeys from AuthPass and save new ones there, on Windows and Linux with AuthPass <version> or later. You can always use
  another place instead.` Fill in the first release that has them. Another point:
  `Signing up somewhere? Click AuthPass to create a password, save the login and
  fill it in. This needs AuthPass <version> or later.`
- **Single purpose**: `Sign in to or sign up for the website in the current tab with
  what the user chooses in the AuthPass desktop app: a username and password, saved
  or new, the current one-time code, or a passkey.`
- **activeTab**, replace `to find its sign-in form or one-time code field` with
  `to find its sign-in form, sign-up form or one-time code field`.
- **nativeMessaging**, add: `On a sign-up form, it sends the username that is already
  in the form and how short or long the password may be, so that the app can save a new
  login when the user asks for one. It also passes on a website’s request for a passkey and
  returns the answer that AuthPass made after asking the user: a signature, or the
  public key of a new passkey. The private key never leaves the app.`
- **scripting**, add: `If the desktop app can handle passkeys on this computer, the
  extension also registers two scripts on the allowed sites. One runs in the page’s own
  world, because websites ask for passkeys through navigator.credentials. It only
  passes a request on to the other one, gives it to Chrome if the user doesn’t want
  to use AuthPass, and answers the website’s question whether this computer can use
  passkeys.` Replace `sends nothing until the user clicks the button` with
  `sends nothing until the user clicks the button or the website asks for a passkey
  right after a click`, and `looks for empty sign-in and one-time code fields` with
  `looks for sign-in forms, sign-up forms and one-time code fields`.
- **Data usage**: *Personally identifiable information* also covers the username that
  is already in a sign-up form. It goes to the local app when the user asks for a new
  login. *Website content* also covers sign-up forms. *Authentication information* also covers the answer to a request
  for a passkey. *Web history* also covers the origin of a website that asks for one,
  and the list of websites where the user prefers Chrome.
- **Test instructions**: how to try a passkey on Windows or Linux, with a public test page.

## Before submission

- The website can follow later. On 2026-12-27, the
  [Chrome help page](https://authpass.app/docs/chrome-autofill/) still had the
  menu of 1.10.0 and no Linux. But the extension explains the pairing itself,
  and the description links the Linux downloads. Merging in the website's
  repository doesn't publish it.
- The description offers the extension for the Mac, but the Mac App Store still
  has 1.9.13. The help page says so. Keep that note there until a newer version
  is out.
- Choose not to publish automatically after the review. Then you decide when
  the new version goes out. After 30 days, an approved version needs a new review.
- If an older version is still in review, choose **Cancel review** in the
  dashboard first. Only then can you upload the new package.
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
  matches the [reviewed form](../../../../authpass/web/autofill-test.html).
  The web release deploys it separately.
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
