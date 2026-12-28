# Rules that apply on every platform

AutoFill has separate code for Android, iPhone, Mac, Windows and Chrome. These
rules should lead to the same result everywhere. The plans say how each platform
works. Windows only asks for passkeys, never for passwords.

Each rule has a name. A comment `AutoFill rule: <name>` marks the code that
follows it:

```bash
git grep "AutoFill rule: protected-names"
```

Whoever changes a rule in one place updates this page and checks the other
places. A gap stays in the table until it is closed.

## password-fields

**Never fill a password into a field for a code or a card, even if it is
masked.** Some websites call their password "passcode", so that alone is fine.
With "sms", "email", "security", "verification" or "one-time" in the same name
it is a code, also if those words are in the label or placeholder. Next to a card
number, the page has to mark the form as a login, because a bank can ask for
exactly these two fields. A guess of the browser isn't enough.

Saving is stricter: a field called "passcode" gets filled, but never saved.

| Platform | State |
| --- | --- |
| Android | Follows it, in `PopupPlan.kt`. |
| iPhone, Mac | Nothing to do. The system finds the fields and only asks for a login. |
| Chrome | **Gap:** `fields.js` checks how a page marks a masked field, but not its name. Without a marker, or marked as the current password, it fills `otp`, `smsPasscode`, `securityCode` and `cvv`. |

## protected-names

**Never show a title or username that is protected in the vault.** Whoever
protected it doesn't want to see it in a list, and suggestions appear outside of
AuthPass. Show another name instead, for example the website.

| Platform | State |
| --- | --- |
| Android | Follows it for logins, passkeys and saving. |
| iPhone, Mac | Titles are fine. **Gap:** `AutofillIdentities.publish` gives a protected username to the system, which shows it as a suggestion. The list of the extension shows it too, from `autofill_module`. |
| Windows | Follows it, in `WindowsPasskeys.nameOf`. |
| Chrome | Doesn't offer logins with a protected username. **Gap:** `PasskeyMatch` shows a protected title or username of a passkey. |

## passkey-vault

**Don't choose the vault for a new passkey silently if several are open for
AutoFill.** If only one of them can take it right now, that can be the wrong
one, for example a shared vault.

| Platform | State |
| --- | --- |
| Android | Follows it. It asks, even if only one vault is left. |
| iPhone | Follows it. A tap on the name of the vault is always needed. |
| Mac | **Gap:** with one vault left, it saves there after Touch ID, without naming it. With several, one is chosen in advance, but visible. |
| Windows | Follows it. A tap on the name of the vault is always needed. |
| Chrome | **Gap:** with one vault left, it saves there without naming it. |

## passkey-retry

**Trying again soon returns the passkey that was just created, but only from
the vault that was chosen now.** The website may never have received the first
answer. If the passkey is in another vault, say that it exists.

| Platform | State |
| --- | --- |
| Android, Mac, Windows, Chrome | Follow it, in `OpenPasskeys.create`. |
| iPhone | **Gap:** `_createPasskey` in `autofill_module` returns the passkey from any vault. |
