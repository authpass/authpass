# Privacy in the AuthPass extension for Chrome, Microsoft Edge and Brave

This Chrome extension fills logins from the AuthPass desktop app for Mac,
Windows and Linux. AuthPass offers logins only from databases you open there
and approve for this Chrome profile.

## What stays on your device

Chrome stores pairing keys in this browser profile so it can reconnect
to the AuthPass desktop app. AuthPass remembers which databases
you approved. The extension checks the connection when you open settings
and when you request a login.

The toolbar button or shortcut lets the extension inspect the current
HTTPS page for a login form, even if AuthPass will decline the request.
Chrome provides navigation events so the extension can cancel a pending
fill when the page changes. The extension does not keep a record of the
sites you visit.

The extension has no access to any website when you install it. After
pairing, it asks whether to show a button in login fields on all
websites. You can decline, change this later in the extension options, or
add only individual HTTPS hosts there. Chrome asks for your permission
each time.

Where you allow it, the extension checks each HTTPS page for sign-in
fields automatically. This check stays in the page. The extension sends
nothing about it to AuthPass and does not check your accounts until you
click the button. Chrome stores the permission in your profile. It covers
all ports, but the extension offers the button only on the standard HTTPS
port. Turn it off in the options to stop those offers. This setting is
independent of pairing and stays in Chrome when you disconnect AuthPass.

When you request a login, the extension sends the page’s origin
and the types of fields to AuthPass on the same computer. After you choose
an account, the app returns only the requested login fields. The extension
puts those details in the form. Like any filled fields, they are visible to
the page and to anyone with access to it. The extension never submits the form.
From version 0.9.0, the extension includes its version in fill, save and passkey
requests when the desktop app supports it. Copies installed by hand also
tell the app their version so it can remind you to update.

From version 0.7.0, the extension can also fill the current one-time code
for a page that asks for one. You choose the entry in AuthPass in the same
way. The app returns only that code, which works for a short time. The key
that creates your codes never leaves the app. The extension looks for a code
field whenever it looks for a login form, under the same conditions.

Also from version 0.7.0, the extension can fill a sign-in form that a website
embeds from another of its own addresses. It then looks for a form in those
embedded pages too, under the same conditions. If Chrome doesn't allow that yet,
the extension names the addresses and asks you first. When you request a login
there, it sends AuthPass the origin of the embedded page and the origins of the
pages around it. AuthPass uses them to check that they all belong to the same
website, and shows you the page in the address bar.

From version 0.8.0, the extension can also sign you in with a passkey from
AuthPass, and create new ones there, on computers where AuthPass handles passkeys. This works only on
websites where you allowed the button in login fields. When such a website asks
for a passkey just after you clicked something or pressed a key, the extension
sends its origin and its request to AuthPass on the same computer. The request
has a random number from the website and can name the passkeys it accepts. For a
new passkey, it also has the name and number of your account on that website.
AuthPass then asks you whether to use one of yours, and checks each time that it
is you. The private key of a passkey never leaves the app. The website only gets the
proof that signs you in, or the public key of a new passkey. You can always choose a passkey from somewhere else, or let Chrome
handle passkeys on a website. The extension keeps the names of those websites in
your Chrome profile, and you can remove them in its options.

If a website already filled in your username and the password field is empty,
the extension asks for only the password. It doesn't send that username.

From version 0.10.0, if the website asks for a username first, clicking
AuthPass there keeps that username in memory for up to five minutes in
the extension. This works for a username you type or choose. Click again
on the password page in the same tab and HTTPS origin. For a fill, the
extension can send the previous request identifier to the desktop app to
offer the same account. For a save, it sends the pair encrypted for your
review as described below. Neither action submits the form.

From version 0.9.0, clicking AuthPass or using its shortcut on a completed
login, sign-up or password-change form can also request a save. The extension
sends the username and password, including the current and new passwords on
a change form, encrypted to your paired AuthPass app on the same computer.
The app compares them with logins saved for that exact website in the vaults
you paired. You decide whether to save or update and confirm on your device.
The extension keeps no saved copy. It never requests a save just because you
submit a form.

Also from version 0.8.0, the extension can create a login on a form that asks
for a new password, such as a sign-up. When you request it there, the extension
sends AuthPass the username that is already in the form, if any, and how short or
long the password may be. The username can also be in a field that the website
hides. AuthPass shows you that username. It saves a login only after you confirm
it, and then fills in the new password.

AuthPass allows requests from other HTTPS sites by default, once you pair
Chrome. You still choose each login yourself. To stop filling on websites,
turn off **Fill logins on websites** in AuthPass. The app saves your choice
and keeps it when you quit. Disconnecting Chrome restores the default.

When you choose **Pair browser**, AuthPass opens a help page on
authpass.app in your selected browser. That site can check whether this extension is
installed and open its pairing page. No other website can.

In AuthPass you can also save a new login for the page, or remember its
address for a login you already have. AuthPass does this only when you
choose it. It saves the page’s origin, and for a new login the username and
password you see there, in your own database. If you keep that database in cloud
storage, they sync there with it.

## Usage statistics in the desktop app

The extension keeps no password database and sends no analytics directly.
If **Share usage statistics** is on in the desktop app, the app reports
Chrome pairing state and the outcomes of fill, save and passkey requests
to AuthPass's Matomo server. Those outcomes include the extension version
when known. Reports exclude sites, usernames, passwords, codes and passkey
data. You can turn reporting off in **Settings → Security and privacy**.
See the [app privacy policy](https://authpass.app/legal/privacy-policy/).

## Limited use

The use of information received from Google APIs will adhere to the
[Chrome Web Store User Data Policy](https://developer.chrome.com/docs/webstore/program-policies/user-data-faq),
including the Limited Use requirements. The extension uses page and login
information only to fill the login or one-time code you choose, to sign you in
with the passkey you choose, or to save a login in your own database when you ask for that. Nobody at AuthPass can read it.

## Disconnect and remove

Choose **Disconnect browser** in AuthPass to revoke access. This can
leave unusable pairing keys in the Chrome profile. Choose **Remove registration**
in AuthPass to remove the helper's registration. The helper is available
to all Chrome profiles of that computer user. Only the paired profile can
request a login. Remove the extension in Chrome to clear its local storage.

For questions, use [AuthPass support](https://github.com/authpass/authpass/issues).
Never post passwords, pairing codes or other private information.
