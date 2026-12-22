# Privacy in AuthPass – KeePass Autofill (Beta)

This Chrome extension lets you try autofill with sample accounts on a
local sign-in page. Use only the supplied sample accounts. On macOS and
Windows the beta can offer logins from databases you open in AuthPass
and explicitly approve for this Chrome profile. Other HTTPS sites require
an additional opt-in in AuthPass that expires when you quit the app.

## What stays on your device

Chrome stores pairing keys in this browser profile so it can reconnect
to the AuthPass desktop app. AuthPass remembers which databases
you approved. The extension checks the connection when you open settings
and when you request a login.

Chrome provides navigation events so the extension can cancel a pending
fill when the page changes. The extension checks the local sample page
for empty sign-in fields automatically. You can also add individual HTTPS
hosts in the extension options. Chrome stores these permissions in your
profile. They cover all ports on that host. The extension offers the
button only on its standard HTTPS port, without checking your accounts.
Remove a host in the options to stop those offers. This setting is
independent of pairing and stays in Chrome when you disconnect AuthPass.

The toolbar button or shortcut lets the extension inspect the current
HTTPS page for a login form, even if AuthPass will decline the request.
The extension does not keep a record of the sites you visit.

When you request a login, the extension sends the page’s origin
and the types of fields to AuthPass. After you choose an account,
the app returns only the requested login fields. The extension puts those
details in the form. Like any filled fields, they are visible to the page
and to anyone with access to it. The sample page blocks submissions.

The extension does not keep a password database, send data to AuthPass
servers, use analytics, or share or sell your information to third parties.

## Disconnect and remove

Choose **Disconnect Chrome** in AuthPass to revoke access. This can
leave unusable pairing keys in the Chrome profile. Choose **Remove registration**
in AuthPass to remove the helper's registration. On Mac use the same
profile folder. Registering with regular Google Chrome on Mac or
Windows makes the helper available to all Chrome profiles for that
computer user. Only the paired profile can request a login.
Remove the extension in Chrome to clear its local storage.
Close the sample page to discard the filled form.

For questions, use [AuthPass support](https://github.com/authpass/authpass/issues).
Never post passwords, pairing codes or other private information.
