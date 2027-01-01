# Firefox Add-ons submission draft

## Listing

**AuthPass for Firefox**

Fill passwords and one-time codes from your AuthPass desktop vault.
Choose each login in the app on your computer.

Click AuthPass in the Firefox toolbar on an HTTPS sign-in page. Check
the site in the desktop app and choose what to fill. If the site asks for
a code on the next page, click again, even for separate digit boxes.
You can turn on a button in supported fields for sites you choose.
Creating an account? AuthPass can
generate and save a password before filling the sign-up form.

If a site asks for a username first, click on both pages to continue
with the same login. To save what you type on separate pages, click
after each field. The add-on sends both fields encrypted to your paired
desktop app for review before you sign in. On a single page, click after
typing your login or changing your password, before submitting the form.

When you click to fill, the add-on sends the site’s origin and the requested
fields to AuthPass on your computer. For a new login it also sends the
username or email address already in the form and the password length
limits. The site can read the values you choose to fill.

Requires the AuthPass desktop app with Firefox support and Firefox 162
or later. See [supported desktop installations and setup](https://authpass.app/docs/firefox-autofill/).
Connect one browser profile at a time. Private windows, embedded login
forms and passkeys through the add-on are unsupported.

## Permissions and disclosures

- `activeTab` and `scripting` inspect and fill the top page after a toolbar
  click. No ongoing site access is required at install time.
- Optional HTTPS access lets the add-on detect fields and offer a button
  on individual sites or all HTTPS sites. Revoke it in the add-on options.
- `webNavigation` identifies the top document and cancels pending requests
  across navigations, including reloads at the same address.
- `nativeMessaging` connects to the local AuthPass helper for pairing,
  status and requests. The desktop app owns the vault and the chooser.
- Submit [the privacy notice](PRIVACY.md) with the listing. The manifest
  declares authentication information, personally identifying information
  (including email addresses used as usernames), browsing activity and
  website content for the requested fields, origin and form constraints. Review
  [Mozilla’s native messaging policy](https://extensionworkshop.com/documentation/publish/add-on-policies/)
  and [consent categories](https://extensionworkshop.com/documentation/develop/firefox-builtin-data-consent/)
  again at submission.

## Reviewer instructions

Use [the offline build instructions](BUILD.md) and the companion desktop
build specified with the submission. No service account is required.
Use a fresh OS user, Firefox profile and two local synthetic vaults. Give
both vaults made-up entries for an HTTPS login page you control.

1. Open both vaults. In Settings → AutoFill, select Firefox and Pair browser.
   Follow the [platform instructions](../README.md#build-and-try-it) for
   local registration. In the add-on options click Compare codes. Compare
   both windows and authorize only the first vault.
2. Click the toolbar action on a top-level form with username and
   current-password fields. Check that the second vault is absent. Choose
   a test login. Verify that the page stays open without submitting.
3. Repeat with a one-time-code field and a test OTP entry. On a form with
   new-password and confirmation fields, generate a login, reopen the vault
   and check that only the authorized vault changed.
4. Type a test login, click before submitting and approve a save. Try a
   password change with matching new passwords. Verify the form stays intact.
5. Grant access to your test host in options, reload and click the field
   button. Try six empty boxes for a six-digit code. Revoke access and
   check the toolbar still works.
6. Cancel the chooser, reload and switch tabs during separate approvals.
   No cancelled request should fill. Disconnect in AuthPass and retry.

## Before distribution

- Verify the signed sandboxed Mac app and helper with the folder picker,
  real device authentication, Windows Hello and Linux polkit on their
  respective systems. Check lock, restart, refusal, update, removal and
  recovery. Repeat the lifecycle checks in the [test plan](../README.md#boundaries-and-remaining-checks).
- Record each passing desktop version and provide the matching download
  and test instructions to reviewers. Publish the setup page before the
  desktop buttons ship. Check the listing links and privacy declarations.
- Confirm ownership of `autofill@authpass.app` and the unused version with
  the Mozilla account owner. Keep credentials outside the repository.
  Generate both ZIPs from the reviewed commit and compare their hashes
  against an independent rebuild. The package script never uploads.
- Obtain publication approval before submitting to Mozilla. Treat a listed
  signing request as publication. Verify the signed XPI in a fresh profile,
  test restart and upgrade, then link the actual listing on the setup page.
  Leave the Chrome Web Store package and listing alone.
