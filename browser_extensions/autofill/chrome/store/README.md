# Chrome Web Store listing

Copy each field below into the [dashboard](https://chrome.google.com/webstore/devconsole)
item `ihihmaghjcnhlgihikkiopeikigoicli`. The title and short description
come from [the manifest](../manifest.json) when you upload the ZIP.

## Store listing tab

**Description**

```text
THIS EXTENSION IS FOR BETA TESTING

Use your KeePass logins in Chrome without copying and pasting passwords.

Click AuthPass in the Chrome toolbar and choose a login in the desktop app. AuthPass shows you which site is asking, then fills in your username and password. You decide when to sign in.

Two accounts on the same site? Pick the right one each time. You can also keep work and personal logins separate by choosing which databases your paired Chrome profile can use.

Want a button right in the login fields? Turn it on for all websites or just the ones you pick. Chrome asks for your permission first. The toolbar works without it.

No match for the site? Search all your logins in AuthPass, or save a new one there and fill it right away.

Your KeePass files stay where they are. There’s no need to import them into Chrome or sign up for another service.

WHAT YOU NEED
• The AuthPass desktop beta, version 1.10.0 or later.
• Windows 11 with Windows Hello, and Chrome installed for all users (in C:\Program Files): https://data.authpass.app/data/artifacts/AuthPass-setup-latest.exe
• Or an Apple Silicon Mac with macOS 15 or later. The Mac beta is in TestFlight, by invitation.

This is a beta, so please start with a test database. Try it at https://web.authpass.app/autofill-test.html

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
Fill a username and password into the sign-in form on the current HTTPS page after the user chooses the login in the AuthPass desktop app.
```

**nativeMessaging justification**

```text
Logins are stored in the AuthPass desktop app, not in the extension. Native messaging connects the extension to that app on the same computer to pair, check the connection and request the login the user chooses.
```

**activeTab justification**

```text
When the user clicks the toolbar button or presses the shortcut, the extension needs temporary access to the current tab to find its sign-in form and fill the login the user chooses.
```

**scripting justification**

```text
Used to check and fill the sign-in form in the current tab when the user asks for a login, and to register the AuthPass button for login fields on the sites the user has allowed, either all HTTPS sites or single ones. Every script is part of the package.
```

**webNavigation justification**

```text
Used to identify the document that asked for a login and to cancel the request if the tab navigates before the user chooses, so a login never goes to a different page. Browsing history is not recorded.
```

**Host permission justification** (optional `https://*/*`)

```text
The extension has no site access when installed. It uses optional access only to show an AuthPass button in login fields, so the user can ask for a login from the form. After pairing, the extension asks whether to show the button on all websites. Only if the user chooses that does it request https://*/*, because sign-in pages can be on any host. Users can instead allow single hostnames in the options, or turn access off again there. On allowed pages a packaged script looks for empty sign-in fields. It sends nothing until the user clicks the button. The toolbar button works without this access.
```

**Remote code** — No, I am not using remote code.

**Data usage** — tick these and nothing else:

| Category | Why |
| --- | --- |
| Personally identifiable information | A username filled into a form can be an email address. |
| Authentication information | The username and password the user chooses, and local pairing keys. |
| Web history | The origin of the page goes to the local app when the user requests a login. The extension does not store it. AuthPass saves it in the user's own database only when they create a login or remember the website. |
| Website content | The extension looks for sign-in fields on the current page, and on every page the user allows for the button in login fields. |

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

Choose **Private** and add the tester accounts or a Google Group you own.
Private items get the same review. Free, all regions.

## Test instructions tab

No user name or password is needed. The installer link names the exact build
that was tested, because every push to a `windows` branch moves the `latest`
link. For each submission, link the newest build you tested, 2608 or later.
The server deletes builds after 60 days unless the website or a `latest` or
stable link refers to them, so check the link again if a review takes long.

```text
The extension needs the AuthPass desktop app. No account is required. This page shows every step with pictures: https://authpass.app/docs/chrome-extension-windows/

You need Windows 11 x64 with Windows Hello (a PIN is enough) and the stable version of Google Chrome installed for all users, so that chrome.exe is in C:\Program Files\Google\Chrome\Application. AuthPass refuses other copies of Chrome, and the extension then shows "Can’t reach AuthPass".

1. Install the AuthPass 1.10.0 beta with this installer, not the one linked on the page above: https://data.authpass.app/data/artifacts/AuthPass-setup-1.10.0_2608.exe. It is unsigned, so Windows SmartScreen shows a warning. Choose More info, then Run anyway.
2. In AuthPass, create a new password database. Add an entry with website https://web.authpass.app/autofill-test.html, user name sam@example.invalid and any made-up password. Save, and keep the database open.
3. In AuthPass, open Preferences > Chrome autofill. Choose Pair Chrome. AuthPass opens a help page in Chrome.
4. In Chrome, click the AuthPass button in the toolbar. Its page opens because Chrome is not paired yet. Choose Compare codes. If AuthPass shows the same code, keep your database selected there, choose "Codes match · Pair" and confirm with Windows Hello. The extension then asks whether to show AuthPass in login fields. Choose Not now to try the toolbar first.
5. Open https://web.authpass.app/autofill-test.html and click the AuthPass button in the Chrome toolbar. AuthPass comes to the front and shows https://web.authpass.app. Choose the login.
6. Both fields are filled and the form is not submitted. Choose Clear fields.
7. Optional: in the extension options, turn on "On all websites" under "Show AuthPass in login fields" and approve Chrome's prompt. Reload the page and click into the empty username field to see the button.
8. To clean up, choose Disconnect Chrome and Remove registration in AuthPass.
```

There is no public Mac download with Chrome support yet. The Mac beta is
only in TestFlight, so the reviewer steps use Windows. A Mac tester confirms
Chrome's `NativeMessagingHosts` folder in step 3 and uses Touch ID, Apple
Watch or, on a Mac with neither, the Mac password.

## Before submission

- Keep the item in draft until both platforms pass with real device
  authentication. Test a fresh installation, pairing, Chrome and app
  restarts, disconnection and removal with the actual distribution builds.
- Publish the [Windows guide](https://authpass.app/docs/chrome-extension-windows/)
  that the test instructions link to. Its pictures must match the build that
  reviewers install. Once the extension is listed, remove the note there that
  the store doesn't have it yet.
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
