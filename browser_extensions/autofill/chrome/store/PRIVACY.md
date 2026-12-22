# Privacy in AuthPass – Password Manager Preview

This Chrome extension lets you try autofill with sample accounts on a
local sign-in page. Use only the supplied sample accounts. On macOS and
Windows the preview can offer logins from databases you open in AuthPass
and explicitly approve for this Chrome profile.

## What stays on your device

Chrome stores pairing keys in this browser profile so it can reconnect
to the AuthPass preview app. AuthPass remembers which databases
you approved. The extension checks the connection when you open settings
and when you request a login.

Chrome provides navigation events so the extension can cancel a pending
fill when the page changes. The extension checks the active tab and inspects
the local sign-in form, including whether the fields are empty. It does
not keep a record of the sites you visit.

When you request a login, the extension sends the sample page’s origin
and the types of fields to AuthPass. After you choose an account,
the app returns only the requested login fields. The extension puts those
details in the form. Like any filled fields, they are visible to the page
and to anyone with access to it. The sample page blocks submissions.

The extension does not keep a password database, send data to AuthPass
servers, use analytics, or share or sell your information to third parties.

## Disconnect and remove

Choose **Disconnect Chrome** in AuthPass to revoke access. This can
leave unusable pairing keys in the Chrome profile. Choose **Remove registration**
on Mac or close the Windows preview browser to end its temporary registration.
Remove the extension in Chrome to clear its local storage.
Close the sample page to discard the filled form.

For questions, use [AuthPass support](https://github.com/authpass/authpass/issues).
Never post passwords, pairing codes or other private information.
