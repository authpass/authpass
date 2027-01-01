# Privacy for AuthPass for Firefox

AuthPass for Firefox connects your Firefox profile to the AuthPass desktop
app on this computer. The add-on has no analytics or advertising service.
It does not send your browsing history or logins to an AuthPass server.

## When you connect

Firefox and AuthPass exchange public keys, random values, a pairing
receipt and connection status through the local native messaging helper.
The add-on keeps the pairing record and cryptographic keys in this Firefox
profile’s IndexedDB. The desktop app remembers which vaults you approved.
You never need to type your vault password into the add-on or a website.

## Optional field buttons

You can grant access to individual HTTPS sites or all HTTPS sites in
the add-on options. Firefox remembers your permissions. On allowed sites,
the add-on checks forms locally to show a button in supported fields.
You can remove access in the options and keep using the toolbar.

## When you click AuthPass

Firefox grants access to the current tab. The add-on checks the active
page and form. It listens for navigation to cancel a request if the page
changes. It does not keep a history of pages you visit.

For a supported request, the add-on sends AuthPass the HTTPS site origin
(scheme, host and port) and the fields requested. For a new login it also
sends the form’s existing username, which may be an email address, and
password length limits. The app
can save a generated login to the vault you choose before the page is
filled. A cancelled fill can therefore leave a saved login.

If you click to save a completed form, the add-on sends the username and
password encrypted to the paired app for review. On a password change,
it also sends the current password to help identify the account.

If a website asks for a username first, clicking AuthPass on that page
keeps the username you entered or selected in memory for up to five minutes.
Clicking again on the password page in the same tab and HTTPS origin can
send the previous request identifier to the paired app to offer the same
login. If you have typed a password, the second click sends the username
and password encrypted to that app for review. You decide whether to save
or update the login. Submitting a form never requests a save by itself.

AuthPass returns the selected values for the requested fields. A website
can read your username, password or one-time code as soon as the add-on
fills it. The add-on never submits the form for you. It does not keep a
copy of your vault, passwords or one-time codes in extension storage.

## Your choices

Disconnect Firefox in **Settings → AutoFill** in AuthPass to revoke access.
Remove the add-on to remove its local storage. Neither step deletes logins
already saved to your vault. If you use a synced vault, the desktop app
saves changes through the storage provider you chose. Following the setup
link opens the AuthPass website in a new tab.

See the [AuthPass privacy policy](https://authpass.app/legal/privacy-policy/)
or [contact AuthPass](https://authpass.app/docs/contact/) with questions.
