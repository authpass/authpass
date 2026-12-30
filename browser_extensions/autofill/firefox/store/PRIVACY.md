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

## When you click AuthPass

Firefox grants access to the current tab. The add-on checks the active
page and form. It listens for navigation to cancel a request if the page
changes. It does not keep a history of pages you visit.

For a supported request, the add-on sends AuthPass the HTTPS site origin
(scheme, host and port) and the fields requested. For a new login it also
sends the form’s existing username, which may be an email address, and
password length limits. It does not capture passwords you type. The app
can save a generated login to the vault you choose before the page is
filled. A cancelled fill can therefore leave a saved login.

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
