# Importing passwords from CSV files

A CSV export of another password manager or a browser can be imported into a
new vault, or into an open one. The code is in `authpass/lib/import/`:

- `csv_table.dart` reads the file. It never trims or converts a value, and
  refuses a damaged file with the number of the line instead of guessing.
- `password_export.dart` recognizes the app by its columns and turns the rows
  into entries.
- `import_into_vault.dart` puts the entries into a `KdbxFile`, before it is
  saved for the first time.
- `import_comparison.dart` finds out what an import would change in an open
  vault, and applies what the user selected.

Never log a value of the file, and never put one into an error message. The
review page shows titles, usernames and folders only. The comparison shows a
password only after a tap on the eye. Use made-up data in tests.

After the import, AuthPass reminds the user to delete the file, which is not
encrypted. The reminder also comes if the app was locked while the vault was
being saved, and it stays until somebody closes it. So it may name the vault and
the file, but no entry.

## Import into an open vault

The page about a vault leads there. `ImportComparisonScreen` lists what is new
or different, and nothing is changed before the user presses the button.

- An exported entry belongs to the entry with the same username and website.
  `www.`, the path and upper case do not matter, but the port does. Without any
  address, the title and username have to be the same.
- If several entries fit, the one with the same password is taken, then the one
  with the same title. If that is still not clear, it becomes a new entry. No
  entry is changed by two exported ones. The same row twice counts once.
- Two logins with the same username on one host look like the same one. So the
  list shows what the file calls it, if a change would replace something.
- Entries in the recycle bin are not looked at.
- Title, username and group of an entry stay as they are. Notes are added below
  the ones which are there, and other addresses go into `KP2A_URL` fields.
  Whatever the file does not have is kept.
- A change which would replace a password, one-time code or other field is not
  selected at first, because the file does not say which one is newer. The
  previous version goes into the history of the entry. Changes which were not
  saved yet are saved before that, because the history would not get them. The
  page says so if a vault is set to keep no history.
- Importing the same file again changes nothing.

[export.md](export.md) is about the other direction.

## Known formats

The columns come from the source code of the app where it is public, otherwise
from the importers of other apps or from documentation. LastPass, 1Password and
Apple Passwords were not checked with an export of our own yet (December 2026).

`authpass/test/import/exports/` has files which KeePass 2.62, KeePassXC 2.8.0
and Firefox 162 wrote themselves from the made-up logins in `expected.json`.

The sample files of
[pass-import](https://github.com/roddhjav/pass-import/tree/master/tests/assets/db),
[Proton Pass](https://github.com/ProtonMail/WebClients/tree/main/packages/pass/lib/import/providers)
and [Buttercup](https://github.com/buttercup/buttercup-importer) are good to try
a change with. Never search for exports elsewhere, because those are real
passwords which somebody published by accident.

| App | Columns |
| --- | --- |
| [Bitwarden](https://github.com/bitwarden/clients/blob/main/libs/tools/export-vault-core/src/services/base-vault-export.service.ts) | folder, favorite, type, name, notes, fields, reprompt, archivedDate, login_uri, login_username, login_password, login_totp |
| LastPass | url, username, password, totp, extra, name, grouping, fav |
| [1Password](https://support.1password.com/export/) | Title, Url, Username, Password, OTPAuth, Favorite, Archived, Tags, Notes |
| [Chrome](https://chromium.googlesource.com/chromium/src/+/refs/heads/main/components/password_manager/core/browser/export/password_csv_writer.cc) | name, url, username, password, note |
| [Firefox](https://github.com/mozilla-firefox/firefox/blob/main/toolkit/components/passwordmgr/LoginExport.sys.mjs) | url, username, password, httpRealm, formActionOrigin, guid, timeCreated, timeLastUsed, timePasswordChanged |
| Apple Passwords | Title, URL, Username, Password, Notes, OTPAuth |
| [Proton Pass](https://github.com/ProtonMail/WebClients/blob/main/packages/pass/lib/export/csv.ts) | type, name, url, autofillUrls, email, username, password, note, totp, createTime, modifyTime, vault |
| [KeePassXC](https://github.com/keepassxreboot/keepassxc/blob/develop/src/format/CsvExporter.cpp) | Group, Title, Username, Password, URL, Notes, TOTP, Icon, Last Modified, Created |

## Details

- Bitwarden organization exports have `collections` instead of `folder` and
  `favorite`. Several addresses are joined with commas. Custom fields are
  `name: value` lines.
- LastPass marks a secure note with the address `http://sn`, and nests folders
  with a backslash. Some of its files end lines with CR CR LF.
- Chrome writes one row for each address of a login. Logins of Android apps
  have an `android://` address, which becomes `androidapp://`.
- Firefox has no titles. The rows of `chrome://FirefoxAccounts` are keys of the
  browser and are skipped.
- Proton Pass has its addresses as JSON in `autofillUrls`.
- A one-time code which AuthPass can't generate, for example of Steam, stays a
  protected field.
- A row which ends before the password is refused. It is most likely the next
  line of a note without quotes, which some LastPass files have.

Any other file needs a first line with English column names, one of them for
the password. This works for Dashlane and NordPass, for example, but not for
RoboForm, Enpass and Keeper, whose rows don't match their column names.

KeePass is the only app known to write `\\` and `\"` for a backslash and a quote.
Its file is recognized by its first line, because reading it like the others
would change passwords. Its users can open the vault itself instead.

Buttercup works, too. Its folders are rows of their own, which the entries refer
to by an id.

Unknown columns become protected fields, also for the apps above. Only technical
ones are left out, for example the time of the last use, the icon or the kind of
entry. They are in `ignored` in the code.

A secret for one-time codes needs at least 10 bytes. Anything shorter is more
likely a word such as `none`, and stays a protected field.
