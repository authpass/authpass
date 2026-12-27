# Exporting a vault as a CSV file

Nobody should be locked in, so everything a CSV file can hold can leave AuthPass
again. The code is in `authpass/lib/export/`, and the page is
`authpass/lib/ui/screens/vault/export_page.dart`.

The file is not encrypted. The page says so, asks for the master password again
(and the key file, if AuthPass doesn't know it), and afterwards reminds the user
to delete the file. The reminder also comes if the vault was locked while the
system asked for the place. The page is gone by then, and locking can remove a
dialog, so it comes back until somebody closes it.

Never log a value or the place of the file, and never put one into an error
message. Use made-up data in tests.

## The format

The file has the columns of
[Bitwarden](https://github.com/bitwarden/clients/blob/main/libs/tools/export-vault-core/src/services/base-vault-export.service.ts):

    folder, favorite, type, name, notes, fields, reprompt,
    login_uri, login_username, login_password, login_totp

[import.md](import.md) lists the formats this was compared with:

| Format | Folders | Codes | Several addresses | Custom fields |
| --- | --- | --- | --- | --- |
| Bitwarden | yes | yes | yes | yes |
| Proton Pass | one level | yes | yes | no |
| LastPass | yes | yes | no | no |
| KeePassXC | yes | yes | no | no |
| 1Password | no | yes | no | no |
| Apple Passwords | no | yes | no | no |
| Chrome, Firefox | no | no | no | no |

- It is the only one with a place for everything above.
- Other apps read it without knowing AuthPass. The importers of
  [Bitwarden](https://github.com/bitwarden/clients/blob/main/libs/importer/src/importers/bitwarden/bitwarden-csv-importer.ts),
  [Chrome](https://chromium.googlesource.com/chromium/src/+/refs/heads/main/components/password_manager/core/browser/import/csv_password_sequence.cc)
  and [Firefox](https://github.com/mozilla-firefox/firefox/blob/main/toolkit/components/passwordmgr/LoginCSVImport.sys.mjs)
  know these column names (checked in their source code in December 2026).
- Apps which read the format of KeePassXC mostly open the vault itself, which
  loses nothing at all.
- Columns of our own would only be read by AuthPass.

## Details

- UTF-8 without a byte order mark, which would become part of the first column
  name in some importers. Every value has quotes around it, so that spaces at
  its ends stay. A quote is doubled, and a backslash is just that.
- A value which starts with `=`, `+`, `-` or `@` stays as it is. Spreadsheets
  could take it for a formula, but anything added in front of it would change a
  password. So the page says not to open the file in one.
- A one-time code is always an `otpauth://` address, also if the entry has a
  bare secret and settings. One which AuthPass can't generate is a custom field.
- A custom field is a `name: value` line in `fields`. One with line breaks, or
  with `: ` in its name, gets a column of its own. AuthPass reads it back, and
  others ignore it. AuthPass takes a line apart at the first `: `, but Bitwarden
  at the last. So there, the start of a value with `: ` becomes a part of the
  name. That is better than losing the field.
- Several addresses are joined with commas. One which could not be told apart
  afterwards is a custom field.
- Tags are a custom field, except for the favorites.
- An entry with a value which no CSV file can hold is left out. The page names
  it before anything is saved.

What does not come back the way it was:

- A `/` in the name of a group makes two groups out of it. No format above can
  tell them apart. A group without a name is left out of the path.
- Spaces around a title or the name of a group or field are dropped, and an
  entry without a title is named after its address.
- Every custom field is protected afterwards, and nothing else but the password
  and the one-time code is.
- Tags other than the one for favorites come back as a custom field, and custom
  fields without a value don't come back. A field gets a number behind its name
  if that has another meaning, for example `otp`. Fields with a column of their
  own get the same name if only upper and lower case is different.
- The settings of a bare secret become a part of its `otpauth://` address.
- The import also changes line breaks in notes to a line feed, drops control
  characters outside of passwords and fields, drops an address which is there
  twice, and numbers the additional ones.
- A reference to another entry, for example `{REF:P@I:…}`, stays that text.

Attachments, passkeys, earlier versions, icons, dates (also when an entry
expires) and the recycle bin are left out.

## No copy stays behind

On phones, the file picker needs a file before the user has chosen a place.
`authpass/lib/ui/widgets/savefile/save_csv_export.dart` writes it to a folder of
its own, deletes that before it returns, and `startApp` deletes what is left if
AuthPass was ended while the file picker was open. Other platforms write
straight to the chosen place.
