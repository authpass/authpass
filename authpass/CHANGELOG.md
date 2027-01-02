# Changelog

The release tooling (`cux_ship`) reads `## <version>` sections, newest first.
In those sections, entries tagged with a platform go to that platform's
release notes. Untagged entries go everywhere.

Google Play allows 500 characters and the Microsoft Store 1500, so keep the
notes for Android and Windows short:
`_tools/check_release_notes.py` shows how long they are.

## 2.0.1

* [ios] On iOS 18 or later, open a text field’s menu and choose AutoFill → Passwords. Search AuthPass and insert just the username, password or one-time code. Check where you’re filling it, since iOS doesn’t tell AuthPass which app or website is asking.
* [android] On Android 12 or later, fill and save logins when the username and password are on separate screens.
* [android] Fill Chrome’s sign-in dialogs for websites that use Basic Auth over HTTPS.
* [android, ios, macos] Improved suggestions for one-time codes and passwords.
* [android, ios, macos] Fix saving to OneDrive.
* [android, ios, linux, macos, windows] Use several Google Drive accounts, WebDAV or Nextcloud servers. Settings → Storage accounts lists them, changes the address of a server that moved, and signs you out.
* [macos] AuthPass locks after 15 minutes without input, when your Mac sleeps and when its screen locks. Change the time in Settings → Security and privacy.
* [macos] Opening a vault in AuthPass also unlocks it for your browser, without another Touch ID.
* [linux, macos, windows] When a login works on two websites, you can now link the second site from the browser login chooser. Check both addresses before linking. Choose Fill once to leave the login unchanged.
* [linux, macos, windows] With version 1.1.0 of the Chrome or Firefox extension, fill and save logins across separate username and password pages.

## 2.0.0

* New look, light and dark. Databases are now vaults.
* Better groups and search. Favorites.
* [linux, macos, web, windows] Tap to copy anything.
* Drag fields into order.
* [android, ios] Tap or swipe to copy.
* [android] See and undo changes.
* [ios, linux, macos, web, windows] The history shows what changed in your vault, and brings back earlier values and deleted entries.
* See how safe passwords are, or make them from words.
* AuthPass Cloud mail shows codes and links.
* Help with your first vault.
* CSV import and export. Thanks to 01000001x01001110x01010011x01001000.
* Fix some one-time codes and freezes.
* [ios, linux, macos] Says if a vault needs too much memory.
* [android] AutoFill saves logins and fills TOTP codes.
* [ios, macos] AutoFill also fills one-time codes (TOTP), from iOS 18 and macOS 15.
* [ios] Fill any text field: tap it, then "AutoFill" and "Passwords", from iOS 18.
* [linux] Usage statistics include the name of your Linux distribution and desktop. You can turn them off in the settings.
* [linux] Fix the Snap, which didn't start. It is only for Intel and AMD processors.
* [linux] Fix opening attachments in the Snap.
* [linux, macos] New shortcuts for adding an entry, generating a password and copying. The start page lists the most useful ones.
* [windows] New shortcuts, for example for adding or editing an entry and generating a password.
* [linux] Google Drive works again. You sign in with your browser.
* [android] Google Drive: choose your vaults again.
* [ios, linux, macos] Google Drive: AuthPass only gets access to the vaults you choose. On an iPhone, iPad or Mac, choose the vaults you already use once more.
* [ios, linux, macos] Google Drive: a new vault shows its name, no longer a long ID.
* [windows] Google Drive works again. You sign in with your browser, and AuthPass only gets access to the vaults you choose.
* [ios, linux, macos, windows] If somebody changes your vault on another device, AuthPass shows the new version by itself.
* [ios, linux, macos] Without a connection, AuthPass says how old the copy of your vault is, and loads the current one later.
* [windows] Without a connection, AuthPass says how old the copy of your vault is.
* [ios, linux, macos] The copy also opens if you are signed out or your storage has a problem.
* [ios, macos] OneDrive, Dropbox, WebDAV: AuthPass asks you to sign in again when your sign-in has expired.
* [linux, windows] Dropbox, WebDAV: AuthPass asks you to sign in again when your sign-in has expired.
* [ios, linux, macos] Signing in to AuthPass Cloud notices typos in your email address, and says when you can ask for another email.
* [ios, linux, macos, web] Your AuthPass Cloud account is in the settings: your address, your vaults, your mail, signing out and deleting the account.
* [ios, linux, macos, web] Sign in to AuthPass Cloud with a code from an email. On a phone or a Mac, a tap on its link does the same.
* [windows] Sign in to AuthPass Cloud with a code from an email.
* [ios, linux, macos, web] See which devices are signed in to your AuthPass Cloud account, and sign them out. One you lost then asks for the master password again.
* [windows] Your AuthPass Cloud account is in the settings, with your vaults, mail, attachments and devices. You can sign out a device you lost.
* [ios, linux, macos, web, windows] Change the email address of your AuthPass Cloud account, also if you can't open the old mailbox any more.
* [ios, linux, macos, web] Delete your AuthPass Cloud account right in AuthPass. It says what goes away and what stays, and you can take it back for 7 days.
* [windows] Delete your AuthPass Cloud account right in AuthPass. You can take it back for 7 days.
* [ios, linux, macos, web] A vault which is in another AuthPass Cloud account says whose it is, and leads to signing in there. Its copy on your device still opens.
* [ios, linux, macos, web] AuthPass remembers the email address of your AuthPass Cloud account, so you don't type it again after signing out.
* [ios, linux, macos, web] Before your first mail address, AuthPass says how mail differs from your vault.
* [ios, linux, macos, web] Your vault in AuthPass Cloud opens right after you sign in. If you have several, you choose from a short list.
* [ios, linux, macos, web] If AuthPass Cloud already has a vault, AuthPass asks before it saves a second one there.
* [ios, macos] Signing out of Dropbox, OneDrive or WebDAV also deletes the saved sign-in.
* [linux] Signing out of Dropbox or WebDAV also deletes the saved sign-in.
* [ios, linux, macos, web] Attachments in AuthPass Cloud open on every device, also if the setting for them is off there.
* [ios, linux, macos, web] AuthPass Cloud no longer gets the names of new attachments.
* [ios, linux, macos, web] See your attachments in AuthPass Cloud, and delete those you no longer need.
* [ios, linux, macos, windows] Attachments you open don't stay on the device unencrypted. AuthPass deletes them after an hour, or at its next start.
* [linux] Fill logins and one-time codes in Chrome with the AuthPass extension. Needs Chrome from google.com. Not in the Snap or Flatpak.
* [ios] Create passkeys and sign in with them, in Safari and apps. Needs iOS 17. A new passkey is added to your vault when you open AuthPass next.
* [ios] AutoFill no longer says at times that it could not read your vaults.
* [macos] AutoFill no longer offers a passkey as a password too.
* [macos] The window opens larger, and remembers its size and position.
* [linux, windows] The window opens as you left it.
* [macos] Chrome: AuthPass can remember another address of the same website, but no longer a different website. You can still add one to the entry.
* [web] Fix opening and saving vaults in the KDBX 3 format that have attachments.
* [web] Keep vaults saved in one browser tab when another tab is open.
* [web] The start page lists every vault stored in the browser, and can delete one after offering to download it.

## 1.10.1

* [macos, windows] Chrome: fill one-time codes too. Needs version 0.7.0 of the Chrome extension.
* [macos, windows] Chrome: fill the password when the website already filled in your username.
* [macos, windows] Chrome: fill sign-in forms that a website embeds from another of its own addresses.
* [macos, windows] Chrome: see which databases Chrome may use, and add or remove them without pairing again. Not all of them have to be open.
* [macos] Preferences: one AutoFill page for Safari, other apps and Chrome shows where each database is used, and why not.
* [windows] Turn AutoFill on or off for each database.
* See what is different between two databases, for example a backup, without changing either.
* [android] Back asks before discarding an edit, and closes the group menu instead of the app.
* [android, macos] If saving was interrupted and the file is damaged, AuthPass offers to restore the last save.
* [android, ios, macos, linux, windows] The log file no longer contains names and locations of your databases, or website addresses. Log files from older versions are deleted.

## 1.10.0

* [android] AutoFill: pick a login right at the login field. Android 12 or later.
* [android] Create and use passkeys. Android 14 or later.
* [macos] AutoFill: fill passwords in Safari and other apps. Needs Touch ID and macOS 14 or later.
* [macos] Create and use passkeys in Safari and other apps. Needs Touch ID. Creating them needs macOS 15 or later.
* [android] Locks after 5 idle minutes or when the screen turns off. Android 12 or later.
* Fix saves that could overwrite changes made elsewhere in local and WebDAV files.
* Upgrading to KDBX 4 offers a copy first and checks the result.
* [android] Fix files lost when using Save As with Google Drive.
* [android, ios, macos, linux, windows] Turn off usage statistics in Preferences.
* [web] Remove analytics from the web vault.
* Scrollbars can be dragged again.

## 1.9.14

* [android] AutoFill checks which app or browser is requesting a password and asks before filling an unverified destination.
* Discard entry edits without changing the saved entry. Renaming a protected field keeps its value hidden.
* Refresh cached vaults without losing drafts. If an entry is deleted elsewhere, you can still copy your edits.
* Fix password generator character selection and copying one-time codes after editing an entry.
* [macos] Requires macOS 13 Ventura or later on Intel and Apple silicon.

## 1.9.13

* Safer local saves and cloud sync, including recovery from interrupted writes.
* Repair duplicate entries and keep unsaved edits when reloading.
* Keep Quick Unlock after Save As and use the standard KeePass format for new one-time passwords.
* Fix WebDAV connections, password editing, and attachment refresh.
* [android] Recover Quick Unlock after a restore, keep vaults open in split screen, and improve saves to picked files.
* [ios] AutoFill follows a vault after Save As, and the app switcher hides vault contents when screenshots are disabled.
* [ios] Fill passwords from Safari and other apps using the AuthPass credential provider.
* [ios, macos] Open the correct App Store review page.
* [macos] Requires macOS 13 Ventura or later. Supports Apple silicon and Intel Macs.
* [linux] Open vaults on removable drives from the Snap and install the missing Debian runtime dependency.
* [windows, linux] Open the platform's store from the review action.
* [web] Fix a crash when logging in and a failure opening a vault.

## Detailed changes in 1.9.13

### Vaults and entries

* Protect local vaults against interrupted saves on destinations that support safe file replacement. Remove copies an interrupted save left behind.
* Keep cached cloud vaults and their sync revisions together. A delayed cloud refresh can no longer replace the open vault with an older copy after a save attempt.
* Keep unsaved edits marked when reloading a vault. If a newer remote edit wins a conflict, keep the local edit in the entry's history.
* Protect settings and the recent-vault list from interrupted writes where safe file replacement is available.
* Warn about duplicate entries left by older vault merges and offer to repair them.
* Open vaults protected with an empty password and show an error when the supplied credentials are rejected.
* Keep Quick Unlock working after saving a vault to a new location.
* Save new one-time password fields in the standard KeePass format so other clients can read them. Existing one-time password fields still work.
* Discarding changes now also discards edits to a password, including a newly generated password.
* Refresh the attachment list immediately when an attachment is added or removed.
* Remove an untouched new entry when its editor is closed.
* Fix connections to WebDAV servers that require an XML content type for directory requests.

### iOS and macOS

* Use the iOS AutoFill credential provider to fill passwords in Safari and apps.
* Keep iOS AutoFill usable while a vault revision is being published. If the AutoFill copy of a vault cannot be removed, closing or moving the vault still works and the copy is removed later.
* Move iOS AutoFill to the destination after Save As and retire the original encrypted copy and its cached key. If the destination write fails, restore the original mirror. [#498](https://github.com/authpass/authpass/pull/498)
* Hide vault contents from the iOS app switcher when screenshots are disabled.
* Open the correct App Store page from the review action and support native review prompts on macOS.

### Android

* Let Quick Unlock recover when its key is missing after a restore. Exclude biometric Quick Unlock files from backups and device transfers.
* Keep vaults open when switching to split screen or a floating window.
* Ignore a leading `www.` when searching for entries from a browser AutoFill request.
* Avoid truncating a picked document before writing when its provider supports the required access.

### Linux, Windows, and web

* Open the platform's store from the review action on Linux and Windows.
* Let Snap users connect the removable-media permission to open vaults on removable drives.
* Install the missing system library required to launch AuthPass from the Debian package.
* Fix a crash when logging in on the web and a failure opening a vault.

### Build, release, and development

* Build with Flutter 3.50.0 and update dependencies, including KDBX merge fixes.
* Add build manifests for the notarized macOS download and the Linux Snap.
* Declare release destinations and add tooling to start and track internal builds and guide manual promotions.
* Shorten the English Google Play title in the listing source and check store text against length limits.
* Build the iOS app in Swift 5 language mode and update the Android build tools.
* Make the vault-opening integration test wait for the UI and fix test-fixture loading and emulator setup.
* Share project guidance across development tools and update the dependency submodule pins.

## 1.9.12 - 2026-08-25

* [ios] AutoFill support — fill passwords from AuthPass directly in Safari and apps.
* Upgrade to the latest Flutter and many dependency updates.
* Update translations.

## 1.9.11 - 2024-02-02

* Switch Google Drive integration to using Google SignIn plugin.
* Update translations.

## 1.9.10 - 2024-01-30

* Fix WebDAV Support
* Android: Fix autofill popup background color in dark mode (on some devices).

## 1.9.9 - 2022-09-02

* Support for importing TOTP codes from Google Authenticator using export QR codes.
* Fix preventing screenshots on Android #320
* MacOS: Raise minimum to MacOS 10.14 (was 10.12.2): https://github.com/flutter/flutter/issues/114445
* Updated Translationsl

## 1.9.8

* Windows Store Bugfix release

## 1.9.7 - 2022-06-30

* MacOS: Added system menu.
* Linux: Cleanup of directory usage: 
  appdata will go to `$XDG_CONFIG_HOME`, cached password files to `$XDG_CACHE_HOME`
* Linux: Flatpak release, [published to flathub](https://flathub.org/apps/details/app.authpass.AuthPass).
* Linux: Debian package with apt repository at https://packagecloud.io/authpass/authpass
* Dropbox: Fix authentication flow to request a valid/long lived `refresh_token`.

## 1.9.6 - 2022-06-13

* Android: Fixed autofill (broken due to various dependency upgrades in 1.9.5)

## 1.9.5 - 2022-06-08

* Update/Improve translations.
* Upgrade to Flutter 3.0, Upgrade dependencies.

## 1.9.4 - 2021-09-13

* Allow customizing of search fields.
* Support for storing attachments outside password file on AuthPass Cloud (Not enabled by default)
* Updated all languages
  If you find untranslated strings, help us at https://translate.authpass.app/
* Keyboard shortcut for copy TOTP (ctrl+t) #262
* Desktop: system wide shortcuts (ctrl+alt+f for opening search). #262

## 1.9.3 - 2021-08-27

* Allow removing of files from the list of "recent files". [#260](https://github.com/authpass/authpass/pull/260).
* Improve AuthPass Cloud authentication #259
* Minor bugfixes

## 1.9.2 - 2021-08-17

* Share password databases/files with friends using AuthPass Cloud.
  * Create tokens and send them to your friends.
  * Possibility to share read-only access.
* Allow closing password entry view while saving files. #252
* When an error happens during save, changes will not be marked as saved.
* fix selecting of group for newly created entries #251
* fix deleting password entry permanently when in entry details view. #253
* Allow changing of master password #46

## 1.9.1 - 2021-08-09

* BETA: Custom AuthPass Cloud backend to store and share passwords. #29
* Properly handle invalid file types when opening.
* Fix background color in dark theme when swiping over password #210
* Make all (remaining) strings translatable. #78
* Allow *opening* of kdbx files with empty passwords. #249
* Enable website icon fetching by default.

## 1.9.0 - 2021-08-02

* Fixed null exception when copying username/password from entry which has none defined.
* Fixes #188 - Show banner to users to suggest activating autofill (@ATofighi)
* KDBX: Fix merging of files with incoming deleted objects.
* Add support for permanently deleting groups and password entries. #99
* When a conflict is detected during save, automatically merge files #80
* Dropbox: Fixed conflict detection.
* Google Drive: Implement rudimentary conflict detection #34

## 1.8.2 - 2021-07-22

* Add `CONTRIBUTORS.md` to about dialog. #237 (@ATofighi)
* Fixed potential crash in Preferences screen.
* Fixed broken 'manage groups'.
* Add links to forum, report error to forum https://forum.authpass.app/
* WebDAV: Improve file not found error message.
* Fix bug when changing database name.
* Added Dutch translations.

## 1.8.1 - 2021-07-13

* Fixed bug when reading cloud email.
* Fixed bug with cloud storage ui.

## 1.8.0 - 2021-07-09

* Upgrade to Flutter 2.4 / Migrate all code to nnbd to improve stability.
* Support for v2 keyfiles https://forum.authpass.app/t/issuues-with-keyfile/84/4
* Enable Keyboard shortcuts for Android app. (Should allow shortcuts on android).

## 1.7.11 - 2021-02-21

* Allow changing of custom icons #157 (thanks @PatrikKoscelansky)
* Added Traditional Chinese (thanks Bob Chao)
* Added Brazilian Portuguese (thanks igorruckert)
* Added Slovak (thanks @draxe)
* Improve a couple of accessibility labels #214

## 1.7.10 - 2020-10-19

* Fix bug which broke android autofill.
* Fix protected field overlay alignment.
* Add Chinese Simplified

## 1.7.9 - 2020-10-17

* Allow opening of URLs of entries. (On desktop using shift+cmd+U). #140
* Disable autocorrect/suggestions and text capitalization for URL and Username fields. #145
* Translations: Added Indonesian.
* Translations: Added Italian.
* Show icon to present protected values #161 (Thanks @Trekky12)
* DEV: update flutter to 1.22.0-12.1.pre (from 1.22.0-1.0.pre)
* Compatibility with KeePassXC: Accept arbitrary sort order of binaries in kdbx 3.
* Fix unprotecting field causes the field to be empty #162 (Thanks @stalkopat)
* Recommend cloud storage to users of local storage. #167 (Thanks @stalkopat)
* Android: Disable autocomplete for password fields.

## 1.7.8 - 2020-09-18

* Android: improve autofill input field detection for usernames.
* Improve locking with biometric storage.
  (Files can now be closed/locked without removing saved master passwords)
* File Create: Show password strength #143
* Password generator: include accented characters in 'Umlauts'
* French translations.
* Create "Onboarding" screen for new users.
* Cleanup 'Select File' dialog.
* Use 'JetBrains Mono' font in "Present' view.

## 1.7.7

* Fix: Make sure files can only be opened once at the same time, even from different sources.
  (ie. prevent opening a copy of a file at the same time as the original)
* Fix: Synchronized saving of kdbx files - previously saving the same file twice at the same time
  could lead to corrupted database files.
* Desktop: copy with ctrl/cmd+c will now only copy selected text (if there is a selection, 
  otherwise copy full field).

## 1.7.6

* Password generator: Allow generated passwords of custom length >40 characters.
* Kdbx: Improved compatibility with other KeePass apps.
* OneDrive: Add conflict detection.
* WebDAV: Improved conflict detection on some webdav servers.
* Android: Improve Autofill Field detection.

## 1.7.5

* Password fields: Do not obscure if they are empty.
* Fix length selector in password generator.
* Desktop: Improvements to keyboard handling:
  * cmd/ctrl+c: Will only copy password if not in another text field.
  * ESC: Will blur the current text field. If inside the search bar, will cancel the search.
  * Linux: Workaround for pasting into text fields.
* iOS: Allow copying of kdbx files from/to application docs dir with iTunes/Finder. #110
* Linux: Fix argon2 lib loading for kdbx 4. #131

## 1.7.4

* Show custom icons for passwords and groups #68
* Show encryption options in file options, allow upgrading to kdbx 4.
* By default create kdbx v4 files (instead of kdbx 3.1)
* Desktop: Fixed wrong locale.
* Android: Improved autofill (automatically filter by app or web domain).
* Android: Fix autofill error unsupported errors on devices prior to Android Oreo (8.0).
* Android/iOS: Use new FilePickerWritable API to correctly clean up temporary files.

## 1.7.3

* Fixed possible error dialogs #124 ("The method 'markNeedsBuild' was called on null")
* Fixed error in group list when adding new subgroups while a filter is active.
* UI: Progress overlay on initial page now matches screen height.
* UI: allow displaying of plain text master password during unlocking. #86
* KDBX: fix bug saving files with history entries which contain attachments.
* KDBX: fix saving of history entries.

## 1.7.2

* Android: Remove erroneously requested READ_PHONE_STATE permission.
  (A flutter plugin had a dummy android plugin without a targetSdkVersion defined, which defaults
  to requesting READ_PHONE_STATE)

## 1.7.1

* Bug fix for Entry display

## 1.7.0

* Windows: Initial Windows Support 🎉️
* Improved group filter by showing recursive filter and trash.
* Password Entry: Only show "generate password" button if value is blank. #108
* Entry: Fix: Adding a custom field discards previous changes. #106
* WebDAV: Connect UI: Make dialog scrollable. #103
* WebDAV: Fixed Compatibility with servers returning trailing slashes for directories.
* WebDAV: Support for digest authentication (next to basic auth). #112
* Android: allow disabling of screenshots #100
* Linux: support for keyring storage (for Dropbox, Google Drive, WebDav, One Drive)

## 1.6.4

* Group Management/Filter: Add Drawer for easy filtering by Groups.
* Fixed saving files in Dropbox root folder.
* Use default colors when opening files (do not use gray).
* iOS: Support for Quick Unlock with Face ID.
* MacOS: Fixed adding file attachments.
* Android: Allow installation on sdcard.

## 1.6.3

* Initial support for Linux
* Fix OTP codes with spaces in 'TOTP Seed' field #26
* Password List: Improved search by search for each word separately.
* iOS: added iCloud capability to fix local file crashes on ios <= 10

## 1.6.2

* Revamped Group management, filtering and editing, support for changing icons, renaming, deleting.
* MacOS: Fixed font for older MacOS Versions

## 1.6.1

* Support for Microsoft OneDrive (#71)
* Improved Authorization flow for Dropbox.
* Allow customizing of visual density and font scale.
* TOTP: Disable OTP secret padding (makes it more compatible with e.g. GitHub, Amazon, etc.)
* TOTP: Fix barcode scanner (missing camera permissions)

## 1.6.0

* Added support for file attachments/binaries.
* Filter by groups, show/hide deleted trash items, etc.
* Fix reading/writing timestamps correctly.
* Fix compatibility problems with kdbx 4 timestamps.
* Correctly display modification timestamp in local time zone.

## 1.5.8 - 2020-04-06

* Critical bugfix, Error opening files with missing Recycle Bin.
 
## 1.5.7 - 2020-04-05

* By default hide recycle bin/deleted items, allow changing of filter by group.
* Add `Help` menu item to open https://authpass.app/docs/
* Fix potential bug in argon2 hashing.

## 1.5.6 - 2020-04-27

* Android: Add file handler to open  *.kdbx files.
* Android/iOS: Improved opening of existing files through document picker APIs.
  * Previously changes were not correctly persisted back to the original location.
* Android: Improved autofill username/password field detection.
* fixed appbar menu not refreshing correctly.

## 1.5.5

* Allow changing of database name.
* Large Screens (Tablet/Desktop): Improved responsiveness of search box.
* Update flutter dependency to 1.17 (beta).
* Fixed potential crash on iOS file picker. 
  https://github.com/miguelpruivo/flutter_file_picker/issues/200
* Decryption: Improved performance and fixed potential crash
  for larger kdbx files.

## 1.5.3

* Fixed a few dark mode problems, Fixed potential crash.

## 1.5.2

* Support for AES-KDF and ChaCha20
* Fixed bugs/compatibility with keyfiles in hex and base64 formats.

## 1.5.0

* Initial support for kdbx 4.0 🎉️
* Add support for 2fa (2nd Factor Authentication) based on Time-based One Time Passwords (TOTP).

## 1.4.2

* Added dark mode - either through configuration, or taken from android 10 system.
* Show groups/categories of password entries
* Allow basic management of groups/categories.
* Added built-in way to send log file via email to support.

## 1.4.0

* Add support for 2fa (2nd Factor Authentication) based on Time-based One Time Passwords (TOTP).
* A couple of bug fixes and improvements to error messages.

See also https://authpass.app/articles/time-based-one-time-tokens-for-2nd-factor-otpauth/

## 1.2.1

* Fixed bug which made search field lose focus while typing.
* Fixed entry editing inconsistencies when protected values or creating new passwords.

## 1.2.0

* Initial support for Android AutoFiill Service (Activate in the Preferences)
* Support for WebDAV (e.g. for using with NextCloud, OwnCloud)
* Many other usability improvements and bug fixes.

## 1.0.2

* A few UI improvements and bug fixes. * Improved kdbx 2.x compatibility.

## 1.0.0

Initial release 🎉️
