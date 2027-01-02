# Rules that apply on every platform

AutoFill has separate code for Android, iPhone, Mac, Windows and the browser extensions. These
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
With "sms", "mail", "email", "security", "verification" or "one-time" in the same name
it is a code, also if those words are in the label or placeholder. Next to a card
number, the page has to mark the form as a login, because a bank can ask for
exactly these two fields. A guess of the browser isn't enough.

Saving is stricter: a field called "passcode" gets filled, but never saved.

| Platform | State |
| --- | --- |
| Android | Follows it in `PopupPlan.kt`. On Android 12 and later, Chrome's native HTTP authentication prompt can also offer a login under the conditions below. |
| iPhone, Mac | Nothing to do. The system finds the fields and only asks for a login. |
| Chrome, Edge, Brave, Firefox | The extensions share `fields.js` for markers, names, IDs, labels, placeholders and card exclusions. Firefox also reads exact autocomplete markers from the attribute when the property is empty. |

Both extensions at 1.1.0 require a click on the toolbar or an optional field
button. The button needs site access for an individual host or all HTTPS sites
and only appears on eligible hosts on the standard HTTPS port. A site grant
allows field detection. The app still asks before filling or saving. Firefox
only supports the top-level page. Chromium can also handle eligible frames.

Chrome's [HTTP authentication prompt](https://github.com/chromium/chromium/blob/main/components/browser_ui/http_auth/android/java/src/org/chromium/components/browser_ui/http_auth/LoginPrompt.java)
has two native text fields. Android may add a `passwordAuto` hint. Accept only
the signed Chrome app and its specific username and password fields in the
same dialog window. Both fields must report the same HTTPS site directly.
Never infer the site from the tab behind the dialog or from the dialog text.
Use a separate unlock activity for this prompt so Chrome stays started and
keeps the dialog open while the user unlocks the vault.
This only offers filling. The browser extension handles HTML forms separately.

Android's `SavePlanTest` and the browser's `check_fields.mjs` both read
[the same masked field names](../../authpass/android/app/src/test/resources/autofill-password-fields.txt).
Add new examples there and run both tests when changing this rule.

### Username first

On [Android 12 and later](android-save-plan.md#7-separate-screens), the
first step fills only a username. Continuing with the same account takes
another tap. Saving can combine the two screens when Android supplies both
requests and AuthPass verifies the same attempt.

In Chrome, Edge, Brave and Firefox 1.1.0, click AuthPass
on the username page and again on the password page. The paired app can
offer the same unchanged login after a successful username fill. A new
approval is required for the password. Older apps show the usual chooser.

To save a typed login, click after typing each field, before advancing or
submitting. The second click sends the pair encrypted to the app for review
when the app supports saving. It leaves the fields alone.

Both steps must be on top-level pages in the same active tab and exact
HTTPS origin. The extension keeps one attempt in memory for up to five
minutes. Switching tabs, editing the username or stopping the background
worker can end it earlier. A password page that already identifies an
account cannot use the shortcut.

## code-fields

**Only fill the current one-time code after the person chooses a login.**
Never send the seed. A short numeric field alone is not enough. Never fill
only some digits, or replace a digit somebody already entered.

| Platform | State |
| --- | --- |
| Chrome, Edge, Brave, Firefox | An explicit one-time code marker or a recognizable code name or label. A single field or 6–10 visible, editable boxes of exactly one character each. All must be empty. Check the same fields, order and code length again before filling. Split boxes require an exact length match. |
| Android | `codePlan` in `PopupPlan.kt` requires an explicit marker or a recognizable name, placeholder or app resource ID. The field must be the only text field in its form or, in an app, on its screen. A label or a browser guess alone cannot trigger an offer. A card label rules out a code even with an explicit `one-time-code` marker. When a field has no label, Chromium can supply nearby text. “Credit card” or “CC security code” suppresses the offer, but “CC” alone in a label does not. Android hides the rows once something was typed. An app gets a code without a question only if its login was always allowed at least five minutes ago, as a fake app could otherwise say "wrong password" and get the code with the second fill. **Gap:** boxes for one digit each get no offer. **Gap:** a code of eight digits isn't held back from a field for six. **Gap:** Firefox doesn't tell AuthPass about a page that only asks for a code. |
| iPhone, Mac | The system finds the fields, from iOS 18 and macOS 15. It gets the names and websites of entries with a code, and the finished code after a choice, never the seed. An entry with a code but no password isn't offered as a password. **Gap:** on an iPhone with iOS 18.7, Safari only suggested our code while Apple's Passwords app was turned on and had a code for the same website, too, see [status.md](status.md). The menu of the field fills it anyway, see [insert-text](#insert-text). |

All of them take the code from `authpass_totp/lib/fillable_code.dart`, which leaves
out tokens whose code AuthPass can't make for sure.

## embedded-forms

**A form in a frame gets what is saved for its own address, never what is only
saved for the page around it.** App Store Connect shows the sign-in form of
`idmsa.apple.com` inside `appstoreconnect.apple.com`, for example.

- Both have to be https and belong to the same website, by the public suffix
  list. Two customers of a shared host such as `github.io` don't. Nothing else is
  ever filled.
- Somebody else can run a host of the website, such as a help desk at
  `help.example.com`. So a login that isn't saved for the address of the form
  always needs a question, which names that address and the page around it. Only
  the password right after a username isn't asked about again, if the form, the
  page and the account are the same.
- Only add the address of the form to a login if the person agreed to that next
  to the address. From then on it is suggested there like on any other website.
- Don't offer to save what was typed into such a form.

| Platform | State |
| --- | --- |
| Android | In Chrome, Edge, Brave and Samsung Internet it follows this, in `embeddedTarget` of `PopupPlan.kt` and `isRefused` of `android_autofill.dart`. Before the address is saved there is only "Search", and the question offers to always allow the address. Afterwards the login is suggested by name if "Show matching accounts" is on, which it isn't at first. Without that, the search fills it without a question. All fields of the login have to come from the same address, so a page with a login form of its own next to the frame gets nothing. For two customers of a shared host a locked vault still shows "Unlock AuthPass", and after that the reason why nothing can be filled. Android doesn't tell about pages between the top one and the form. **Gap:** after unlocking a vault for the request, the address can't be added yet. **Gap:** Firefox only reports the address of the form, so AuthPass can neither check nor name the page around it. Tried with Chrome 159 on a Galaxy A54 (Android 17) on 2027-01-02: App Store Connect gets the username, with and without the saved address, and its hidden password field is filled at the same time. A sandboxed frame and the other browsers are untested. What Firefox does was only read in its source code. |
| Chrome, Edge, Brave | Follows it, and checks each page above the form, see [Embedded sign-in forms](../agent-access/autofill-and-save.md#embedded-sign-in-forms). The question doesn't offer to remember the address. |
| Firefox | **Gap:** only the page in the address bar, so an embedded form gets nothing. |
| iPhone, Mac | The system finds the form and says who asks, but not that it is in a frame. Safari on iOS 27.3 has the password button in the form of App Store Connect, seen in the simulator. Logins of every address of the same website match there, and the list names the address from the system instead of asking again. **Not known:** whether that is the address of the form or of the page. Trying it needs a real device. |

## insert-text

**If the system doesn't say which website or app asks, the person chooses the
entry and the field, and only that one value is handed over.** Say that AuthPass
can't check the website. Never offer entries as if they matched, and never show a
password or code before it is chosen.

| Platform | State |
| --- | --- |
| iPhone | Follows it, in `InsertTextViewController` and `_textToInsert` of `autofill_module`. Opened from "AutoFill" in the menu of any text field, from iOS 18. |
| Mac | The system has no such menu for password managers. |
| Android, Chrome | Nothing to do. They always know the website or app. |

## typed-login

**Show the account and destination before saving.** Never add a website
to an existing login as part of an update. Keep protected names out of
suggestions. A failed write must leave the vault unchanged.

| Platform | State |
| --- | --- |
| Android | `LoginWriter` handles saves, updates and undo. Android supplies app identity or website scheme and host, without a reliable port. Dedicated password-change forms are excluded. |
| Chrome, Edge, Brave, Firefox | The same writer, limited to paired vaults. Require an exact HTTPS origin including the port for updates. Check presence for each write. On a marked change form without a username, match by the current password within the app and require an explicit choice. Only an ordinary combined sign-in allows choosing another login to replace typed fields. Saving leaves the form unchanged. |
| iPhone, Mac | No equivalent capture of a typed password through the native provider. |

## protected-names

**Never show a title or username that is protected in the vault.** Whoever
protected it doesn't want to see it in a list, and suggestions appear outside of
AuthPass. Show another name instead, for example the website, and never say that
there is no username.

| Platform | State |
| --- | --- |
| Android | Follows it for logins, passkeys and saving. Searching by a protected title or username still finds the login, with its website as the name. |
| iPhone, Mac | Follows it for suggestions, including retries, and in the extension's list. Searching by a protected username still finds the login or passkey on Mac, and the entry in the list for any text field on iPhone. |
| Windows | Follows it, in `WindowsPasskeys.nameOf`. |
| Chrome, Edge, Brave, Firefox | The desktop chooser excludes logins with a protected username. **Gap for Chromium passkeys:** `PasskeyMatch` shows a protected title or username of a passkey. Firefox has no extension passkey flow. |

## names-in-suggestions

**Never leave out a login because of its title. Where AuthPass writes the
suggestions itself, they never show a whole username or email address.** The
system, the keyboard and whoever looks at the screen see suggestions before
anybody chose one. They also never show another website than the one which is
asking. The windows of AuthPass show whole names, because people have to tell
their logins apart there.

| Platform | State |
| --- | --- |
| Android | Follows it. A suggestion has the first line of the title and the start of the username, see `suggestedTitle` and `_label`. The search looks in the same places as the one of the app (`EntrySearch`), and it and the question show whole names (`_fullNames`). It only finds logins which have everything the form needs. |
| iPhone, Mac | The system shows the suggestions and expects the whole username, see `AutofillIdentities`. No title leaves out a login. |
| Windows | Only passkeys, not compared with this rule yet. |
| Chrome, Edge, Brave, Firefox | The logins are in a window of AuthPass. Not compared with this rule yet. |

## passkey-vault

**Don't choose the vault for a new passkey silently if several are open for
AutoFill.** If only one of them can take it right now, that can be the wrong
one, for example a shared vault.

| Platform | State |
| --- | --- |
| Android | Follows it. It asks, even if only one vault is left. |
| iPhone | Follows it. A tap on the name of the vault is always needed. |
| Mac | Follows it. A form names the vault even if only one is writable or the app didn't say whether to ask. With several, one is chosen in advance, but visible. |
| Windows | Follows it. A tap on the name of the vault is always needed. |
| Chrome | **Gap:** with one vault left, it saves there without naming it. |

## passkey-retry

**Trying again soon returns the passkey that was just created, but only from
the vault that was chosen now.** The website may never have received the first
answer. If the passkey is in another vault, say that it exists.

| Platform | State |
| --- | --- |
| Android, Mac, Windows, Chrome | Follow it, in `OpenPasskeys.create`. |
| iPhone | Follows it, in `_createPasskey` of `autofill_module`. |
