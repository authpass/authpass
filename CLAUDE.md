# AuthPass development guide

`AGENTS.md` points to this file. Keep the guidance shared across coding tools.

## Repository layout

Run each Dart or Flutter command in the package that owns the code. Each package has its own `pubspec.yaml`, lockfile and analyzer configuration.

- `authpass/` — the Flutter app (Dart, plus `android/`, `ios/`, `macos/`, `linux/`, `windows/`, `web/` platform dirs)
- `authpass_totp/` — unpublished pure Dart package for TOTP parsing, generation, timing and KeePass entry fields. The app depends on it by relative path.
- `authpass_passkey/` — unpublished pure Dart package for passkeys: keys, signatures, WebAuthn data and KeePass entry fields. The app uses it to sign in on Android.
- `autofill_shared/` — pure Dart matching and manifest code shared by the app and the credential provider.
- `autofill_module/` — headless Flutter module for credential provider extensions.
- `deps/` — 8 git submodules, several maintained by the same author: `kdbx.dart`, `autofill_service`, `biometric_storage`, `diac`, `analytics_events`, `authpass-cloud`, `package_info_macos`, `clipboard_plugintest`. After cloning: `git submodule update --init`.
- `debian/`, `snap/`, `_docs/` — packaging
- `metadata/` — **three trees with different audiences, not one.**
  - `misc/<locale>/store_metadata.csv` — the real store copy. One CSV per locale carrying Play, Apple App Store *and* Microsoft Store rows, each with its own length limit and a note for translators. Translated on Crowdin.
  - `android/` — **F-Droid's** tree (fastlane shape, versionCode-named changelogs). Play never reads it; see `authpass/README.md`. Translated on Crowdin.
  - `linux/` — desktop entry, AppStream metainfo and icon. Nothing in this repository references these files, so whatever consumes them is external (a distro or flatpak packaging repo); do not assume `debian/` or `snap/` build them.
- **Nothing publishes any store listing.** No script or workflow passes `--metadata`; every release uploads the binary and leaves the listing alone, so listings are maintained by hand in each console. That is how a store limit went stale unnoticed for years — see issue #418.

All packages lock the same version of `kdbx`, because the AutoFill extension has to read what the app writes. When updating it, change every package. CI checks this with `authpass/_tools/check_kdbx_versions.sh`.

Note: `deps/` submodules are normally consumed as *published pub packages*, not path deps. `pubspec.yaml` has many commented-out `dependency_overrides` pointing at `../deps/...` and at absolute paths under `/Users/herbert/dev/`. Uncomment those only when deliberately developing against a local checkout; never commit them enabled. The overrides for `authpass/empty_plugins/` are the exception: they keep plugins out of the app which only other packages need, see its [README](authpass/empty_plugins/README.md).

## Commands

### Standalone TOTP package

Run these checks in `authpass_totp/` with the Dart SDK bundled with the project's Flutter version. The analyze workflow runs the same checks.

```bash
dart pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
dart analyze --fatal-infos
dart test
```

After changing dependencies or the SDK constraint, run `dart pub get` in the package and `flutter pub get` in `authpass/`. Review both lockfiles. Verify changes to TOTP or field handling from `authpass/` with `flutter test test/entry_details_test.dart test/ui/screens/entry_details_screen_test.dart test/ui/screens/entry_view_model_test.dart`.

### Flutter app

Run the following commands in `authpass/`.

```bash
flutter run -t lib/env/development.dart
```

**A target is always required.** `lib/main.dart` deliberately throws `Exception('Run some env/*.dart')`; the real entry points are in `lib/env/`.

Android additionally requires a flavor (dimension `hpdist`): `playstore`, `playstoredev`, `fdroid`, `sideload`, `amazon`, `huawei`, `samsungapps`.

```bash
flutter run --target=lib/env/development.dart --flavor=playstore
```

| Task | Command |
| --- | --- |
| Analyze with the CI settings | `flutter analyze --no-fatal-infos` |
| Full CI analysis (string literals + analyze + format check) | `_tools/run_analyse.sh` |
| Format | `dart format .` |
| Unit tests | `flutter test` |
| Single test file | `flutter test test/entry_details_test.dart` |
| Single test case | `flutter test test/entry_details_test.dart --name 'test name'` |
| Tests without the WebDAV docker dependency | `flutter test --exclude-tags=webdav` |
| Kotlin tests, no device needed | `_tools/test-android-native.sh` |
| Integration tests | `flutter test integration_test` |
| Code generation | `dart run build_runner build --delete-conflicting-outputs` |
| Regenerate localizations | `flutter gen-l10n` |

CI mirrors this via `_tools/run_analyse.sh` (analyze workflow) and `_tools/test-coverage.sh` (unit test workflow). The WebDAV-tagged tests need the container in `test/cloud_storage/docker-compose.yaml`; CI runs `bytemark/webdav` as a service on port 10280.

Android builds run on Java 25 (Gradle needs 9.1 or later for it), and the app's own code always becomes Java 17 bytecode. Set the bytecode version explicitly instead of a `jvmToolchain`, which would also need that exact Java wherever the app is built.

On Linux and Windows, `empty_plugins/zx_camera_desktop` takes the place of the scanner's camera plugin. AuthPass links every plugin there, so it wouldn't start on systems without the libraries of each. Check what a new desktop plugin links before adding it. Building and testing on Linux needs clang 16 or later, see `_tools/linux/install_clang.sh`.

F-Droid builds the flavor `fdroid` itself, and refuses closed libraries, including the ones pub only downloads. `_tools/fdroid-prepare.sh` leaves them out before the build. It changes `pubspec.yaml` and `pubspec.lock`, so never commit its result. CI builds this apk and checks it with `_tools/fdroid-check-apk.py`. If that finds a library after adding a package, look for another package, or add an empty plugin.

CI runs the Kotlin tests only when `authpass/android/`, `deps/autofill_service`, the Flutter version, the test script or the CI files changed. For any other change, start the workflow "android native tests" by hand on a branch that contains it.

A pull request runs the iPhone tests only if it changes something that matters mostly for iOS or macOS, such as native code, packages or the Flutter version. The rules are in `.github/ci/suites.py`. All other changes are tested on an iPhone after merging, so look at "Integration Tests" on `main` too. There, only the newest waiting run starts, and it covers the changes since the last successful one.

`_tools/flutter_run.sh` resolves the Flutter SDK out of `.dart_tool/package_config.json` rather than `$PATH` — CI scripts use it so they hit the pinned SDK. The pinned version lives in `_tools/_flutter_version.sh` (autogenerated; update via `_tools/_flutter_version_update.dart`).

### Unattended Windows GUI tests

See the [disposable Windows VM guide](authpass/_tools/windows/vm/README.md) for `_tools/windows/windows-vm-run.sh`. This provisions billable AWS resources and uses a one-time console sign-in. Use only with authorization and synthetic data. Pass `--revision` to test a specific public commit. The default tests a pinned portable release. Inspect the returned screenshots, test result and stack deletion status.

## Architecture

### TOTP

Keep parsing and URI serialization in `authpass_totp/lib/otpauth.dart`. Generate the code and elapsed seconds from the same explicit instant with `Totp.at` in `lib/totp.dart`. Both files must stay independent of Flutter and KDBX. Only `lib/kdbx_totp.dart` knows the entry keys. Keep timers, localized errors, QR migration, editing and clipboard actions in the app.

Use `KdbxTotp.readField` for each displayed field. For a single token, select by presence in the order `otp`, `OTPAuth`, `TOTP Seed`. An empty field counts as missing. An invalid preferred field must never fall through to a different token. A token whose codes AuthPass can't make, such as a counter-based one, throws `UnsupportedTokenException`. Never ignore a setting that changes the codes. Read `TOTP Settings` only for bare seeds. Never include seeds, provisioning URIs, generated codes or input-bearing exceptions in logs or error messages. Use synthetic fixtures and fixed times for tests.

The remaining architecture sections use paths relative to `authpass/`.

### Passkeys

The plan and its rules are in [passkeys.md](docs/autofill/passkeys.md). `authpass_passkey/` follows the package rules of `authpass_totp/` and has the same checks. It must stay independent of Flutter. Only `lib/kdbx_passkey.dart` knows the entry keys. The windows for new passkeys on iPhone and Android show the site on the brand color, and a tap on a vault saves there. The Mac has a form with a vault chosen in advance, so Return works. Their texts come from `app_en.arb`: `iosAutofillWindow…`, `macAutofillWindow…` and `passkey…`. The caller checks who is asking and whether the user agreed and was verified. A new passkey always gets its own entry. On Windows, only the Store package can provide passkeys. `windows/runner/passkey_provider.cpp` has the rules and `WindowsPasskeys` (`lib/autofill/windows_passkeys.dart`) answers, see [the check](authpass/_tools/windows/passkeys/README.md). Never include private keys, credential ids, user handles or challenges in logs or error messages.

### Environment → Deps → Provider tree

`Env` (`lib/env/_base.dart`) is the configuration root: feature flags, secrets, OAuth redirect URIs, storage namespace, analytics endpoints. Each build target subclasses it (`development.dart`, `production.dart`, `fdroid.dart`, `web.dart`, `test_driver.dart`) and that subclass's `main()` is the app entry point. Behaviour differences between distributions (F-Droid disables website icon fetching, dev uses `EnvSecrets.nullSecrets`) belong here, as `Env` getters — not as scattered platform checks.

`startApp(Env)` in `lib/main.dart` builds a `Deps` (`lib/bloc/deps.dart`), which constructs the four long-lived blocs — `AppDataBloc`, `Analytics`, `CloudStorageBloc`, `KdbxBloc` — and then publishes everything through a `MultiProvider` in `AuthPassApp.build`. Anything app-wide is reached with `Provider.of`/`context.watch`, not singletons.

### KdbxBloc and FileSource

`KdbxBloc` (`lib/bloc/kdbx_bloc.dart`) is the center of the app: opening, saving, closing, creating and merging kdbx databases, plus quick-unlock (credentials cached in `biometric_storage`). It wraps the `kdbx` package (`deps/kdbx.dart`) — cryptography and file format live there, not in this repo. Open files are exposed as a `ValueStream<OpenedKdbxFiles>`; UI reacts to that stream rather than querying state.

`FileSource` (`lib/bloc/kdbx/file_source.dart`) abstracts *where* a database lives, and is the main polymorphism point: `FileSourceLocal`, `FileSourceCloudStorage`, `FileSourceUrl`, `FileSourceWeb`. When adding storage behaviour, extend `FileSource` rather than branching on platform in the blocs.

`KdbxBlocDelegate` is how the bloc reaches the UI (e.g. reporting a merged sync conflict) without holding a `BuildContext`; the implementation is `KdbxBlocDelegateHandler` in `main.dart`, driven by the global `navigatorKey`.

### Cloud storage

`lib/cloud_storage/` implements `CloudStorageProvider` for Dropbox, Google Drive, OneDrive, WebDAV and AuthPass Cloud. Providers declare their auth style via `UserAuthenticationPrompt` (`OAuthTokenFlowPromptData`, `OAuthBrowserPromptData` or `UrlUsernamePasswordPromptData`) and the shared UI in `cloud_storage_ui*.dart` renders the right flow — a new provider should not need its own auth screen.

Google Drive has three providers with the same `type`. Those which extend `GoogleDriveChosenProvider` only get access to the vaults the user chooses on a page of Google (`drive.file`) and to those AuthPass creates. Never ask for more: access to all files needs an approval by Google, and without it only 100 people can ever sign in. Each needs an OAuth client. `GoogleDriveBrowserProvider` uses the user's browser:

- Windows, Linux and macOS: `googleDesktopClientId` and `googleDesktopClientSecret` in `EnvSecrets`, of the type "Desktop app". The browser returns to `OAuthLoopbackRedirect`.
- iOS: `Env.googleIosClientId`, of the type "iOS". It has no secret. The page opens in the window iOS has for signing in, see `OAuthSignInWindow`. `ios/Runner/Info.plist` has to contain its scheme.

`GoogleDriveAndroidProvider` uses Google Play services, see `android/app/src/googlePlay`. They keep the access, so AuthPass has no refresh token. The app doesn't contain the client: Google needs one of the type "Android" for each package name and signature. F-Droid builds have an empty class instead and must not depend on Google Play services.

Never use a client of the type "Web application" in a phone app, which Google forbids.

OneDrive and Dropbox return through a link, `authpass://links/…`, which the handlers of `FilePickerState` get. Never log such a link, it contains a code.

OneDrive takes the version of a vault only from its API, never from the headers of a download, whose tags Microsoft doesn't document. An upload goes to the address which the API gives out, without the sign-in and with `Content-Range`. If OneDrive refuses it because the file has changed, the `cTag` says whether the vault did, or only something like the name. `MemoryOneDrive` in the tests refuses what Microsoft's documentation doesn't allow.

`GoogleDriveProvider` uses the Google Sign-In plugin and asks for all files. It is only left for the web, and for Macs without the client above.

A storage which works like this implements `CloudStorageFileChooser`. If access is missing, `FileSourceCloudStorage` throws `StorageAccessRequiredException`. `CloudStorageAuthentication.regainAccess` asks the user for it, both for opening and for saving. A vault which is already open with its offline copy says it in the `OfflineCopyNotice`. Only a vault which has to be chosen again also asks by itself, with the `StorageAccessWatcher`. A page of a storage can't filter for vaults, so `chooseFile` looks at the start of the file and throws `ChosenFileNotAVaultException`.

A vault remembers the id of its storage. Find it with `CloudStorageBloc.storageOfVault`, which has an `UnknownStorageProvider` for an id of a newer version, so that the other vaults still work. The plan for several accounts of a storage is in [storage-accounts.md](authpass/docs/storage-accounts.md). WebDAV and Google Drive have several (`CloudStorageWithAccounts`). Each account is its own provider with its own `id`. Take `type` for everything about the kind of storage, such as statistics and route names. Who an account belongs to is a `StorageAccount`, which is only for the screen: never log it or put it into `displayName`. The address of a server can change (`CloudStorageBloc.changeAddress`). Every request for a vault then throws a `FileMovedException` until `KdbxBloc` found it at the new address and compared the id of the vault, so never work around that. A list in which somebody chooses a storage is made of `StoragePlace.of`, and the screen calls `CloudStorageBloc.loadAccounts` when it opens. Show a storage with `nameOnScreen` or `FileSource.storageNameOnScreen`, and take `displayName` for everything else. Somebody can add an account while choosing where to save, so go on with `CloudStorageSelectorSaveResult.provider`. A new sign-in can be for another account than the one a vault needs. So a provider prompts with `AccountPromptData` before it uses or stores one, and `isSameAccount` answers or asks. Without an answer, it stores nothing. A list takes the title and detail of an account from `inList`. `StorageAccountsSettings` is the page about all accounts but the one of AuthPass Cloud. It only says what AuthPass knows (`StorageSignIn`), so never ask a server for it. Call `CloudStorageBloc.signInChanged` after somebody signed in or out. Signing out there goes through `signOutOfStorage`, which loses no change unless somebody chose that. Only `StorageAccountRecords` writes their records, and a record which can't be read is never an empty one. `DialogUtils.showErrorDialog` offers to post an error in the public forum. Pass it the error, as the post never has the text of the dialog, only what `describeForEverybody` (`lib/utils/public_error.dart`) says. Never put the answer of a server into an exception.

A request which reads or writes a vault goes through `provider.reach` (`lib/utils/connection_error.dart`). Without a connection it throws `StorageUnreachableException`, which is nothing to report: show it with `DialogUtils.showNoConnection` and never with the text of the cause. A new way to notice a missing connection belongs into `isConnectionError`, not into a provider. If the storage no longer accepts the sign-in, a provider throws `StorageSignInRequiredException`; those with OAuth use `OAuthSignedIn` for that, which also stores only the refresh token, as Windows has little space for all sign-ins together. If the server of the storage has a problem, `isServerTrouble` knows. The copy of a vault always opens. `KdbxBloc.offlineCopies` has the vaults which are open with it, each with its `OfflineReason`. `OfflineCopyNotice` shows one reason at a time above the list, with one button, and `OfflineCopyWatcher` tries to load the current version.

`VaultChangesWatcher` notices that an open vault was changed elsewhere: when somebody comes back, at most once a minute, and every five minutes while AuthPass is visible. It never asks in the background, never asks for a sign-in, and has no message for a problem. `KdbxBloc.loadChange` compares the version and only downloads the vault if that differs. So a storage has to implement `loadVersion`, without a download, and `versionOf`, which says the same about a `FileContent`. Take a version which only changes with the content. Without these two, changes are only noticed when saving. `FileSource.changeCheck` says what a source can do. A file which was chosen on a phone has no version, so it is only read when somebody comes back. A storage which could open a window to renew its sign-in must not be asked, so the web app and the Google Sign-In plugin have no version. What isn't saved yet is merged and stays unsaved. The copy for reading offline is only replaced by a version which could be opened (`FileSource.keepCopy`). Whatever must not be interrupted by another version, such as a request of Chrome or a locked app, says so with `KdbxBloc.holdChangesWhile`, and a form with `holdBackgroundRefresh`.

An attachment in AuthPass Cloud is only a reference with its key in the vault. Read every attachment with `KdbxBloc.readAttachment`, as the setting and the place of the vault only decide where new ones go. The server must not learn their names. Each save notes them in the custom data of the vault (`cloudAttachmentKeyPrefix`), so that they are still known after an attachment was removed. Names which older versions sent to the server come back when a vault is opened. The next save stores them, and the server removes them after that.

After opening and after each save, `KdbxBloc` tells AuthPass Cloud which attachments that version of the vault has (`VaultAttachments`), only by their ids. The server then knows what nobody needs any more, and never deletes the others. `CloudAttachmentsSettings` lists them. `CloudAttachment.combine` puts together what the server and the open vaults know: what an open vault uses always counts as in use.

### Analytics

Native analytics use a small allowlist in `lib/bloc/analytics.dart`. Declare events on `AnalyticsEvents` and regenerate `analytics.g.dart`. Only reviewed events and fixed outcomes are sent to Matomo. Never forward the parameter map, raw routes or exception text. See [analytics](docs/analytics.md) for the release dimensions and test instructions.

### UI

Screens live in `lib/ui/screens/`, reusable widgets in `lib/ui/widgets/`. Screens expose a static `route()` factory that supplies **named** `RouteSettings` — `AnalyticsNavigatorObserver._screenNameFor` asserts (in debug) when a non-popup route has no name, so a new screen without a named route will trip that assert.

`MainAppScaffold` (`lib/ui/screens/main_app_scaffold.dart`) picks one of three layouts by `Breakpoints` in `lib/theme.dart`: tabs at the bottom, a side rail with two columns, or a side panel with three. What they show comes from `AppNavigation` (`lib/ui/navigation/`): a section (entries, mail, generator, settings) and a `Place` (all entries, a group). A new filter of the list is a `Place`. Hidden sections keep their state, so an edit survives a visit to the settings. A setting belongs to one `SettingsPage`, each of which is a widget in `lib/ui/screens/settings/`. Use `ChoiceTile` for one with a few values. Whatever Back has to undo without leaving a page goes into a `BackStep`. The AutoFill selector shows the same list without navigation and must not write.

`CloudSignIn` (`lib/ui/screens/cloud/cloud_sign_in.dart`) has the pages for signing in to AuthPass Cloud: the address, the code from the email, and too many emails. Take it for every new place where somebody signs in. Whoever is signed in stays so until the new code counts. The link in the email contains the same code. `CloudCodes` (`lib/bloc/cloud_code.dart`) knows which email it is from, also after a restart. A page which waits for it takes it with `AuthPassCloudBloc.addLinkHandler`, any other link opens `CloudLinkScreen`. iOS hands over the `https` link in its own way, see `CloudLinks`. Never log a code or link. Never sign in with the link of an email which this device didn't ask for: show its code instead. Only a server which doesn't know codes gets the older way with `checkConfirmed`.

`CloudVaultsScreen` opens a vault from AuthPass Cloud: it signs in if needed, opens the only vault right away, and is a list for several. The older `CloudStorageSelector` is only left there for sharing and deleting. `CloudAccountSettings` is the account in the settings. Both show a `CloudVault`, which keeps the id of a vault, so that there is only one copy of it on the device. `CloudAddressBuilder` has the address of the account. `CloudDevicesSettings` lists the devices which are signed in. `CloudAddressSettings` changes the address with a code from each of the two mailboxes, or after three days without the old one. `CloudDeleteSettings` deletes the account: with a code it closes at once and can come back for seven days, without one it closes after three days. The page says first what goes away and what stays, so a new kind of data in the account belongs there, too. Whoever signs in to a deleted account gets a `DeletedCloudAccount` from `signInWithCode` and isn't signed in: `CloudDeletedAccount` asks what to do. Take `AccountCodePart` for everything about the account which needs a code. `CloudAccountNotice` says above the list of logins that the account is about to change, so that the owner can stop it. `AuthPassCloudBloc` tells the server when a sign-in ends here, and keeps its key until the server knows, so that signing out works without a connection. If the server refuses the key of this device, the bloc asks whether somebody reported it as lost, and `onLost` then forgets Quick Unlock and locks the vaults. `checkSignIn` finds that out at the start and when somebody comes back.

`CloudVaultAccounts` (`lib/bloc/cloud_vault_accounts.dart`) remembers to which account a vault on this device belongs, by the id of the account, with its last known address next to it. It is only in the encrypted storage of the system. If the account which is signed in doesn't have a vault, `FileSourceCloudStorage` throws `StorageOtherAccountException`, and `CloudOtherAccountScreen` explains it: when opening, when saving, and from the `OfflineCopyNotice`. A vault opened by a share code never gets there. Take `CloudSignIn.replaces` to sign in to another account while somebody is signed in.

The mail of AuthPass Cloud is in `lib/ui/screens/mail/`. Its places are the inbox and the addresses. `MailContent` (`lib/utils/mail_content.dart`) finds the code or link of a mail and says whether the sender fits the entry. Looking into new mail for that must not mark it as read. Ask `mayCreateAddress` before making an address: it explains before the first one how mail differs from the vault. Plain text comes first, and a mail never loads anything from elsewhere until somebody asks for the designed version. Never log addresses, subjects or texts of mail.

Moving, deleting and editing groups goes through `GroupActions` (`lib/ui/screens/groups/`), which makes a `TreeChange` (`lib/bloc/kdbx/tree_change.dart`) at once and shows a message to undo it. Only deleting for good asks before, as nothing brings it back. Never move an object with `KdbxFile.move` in a screen. The same menu opens by a long press, a right click and the button above the list: add an action to `actionsFor` or `actionsForEntry`, not to one of these places. The selection is in `AppNavigation` and stays when somebody goes to another group. Dragging is only for a mouse (`TreeDraggable`, `TreeDropTarget`), because a finger scrolls, swipes and selects. A shortcut like Delete has to leave text fields alone, see `OutsideTextFieldAction`.

What happened in a vault is read from the vault itself: `VaultHistory` (`lib/bloc/kdbx/vault_history.dart`) makes events from the versions of entries, times and last moves. The page is in `lib/ui/screens/history/` and is a section of `AppNavigation`, opened with `showHistory`. An `EntryPart` (`lib/bloc/kdbx/entry_versions.dart`) is what can be compared and used again as a whole: a passkey or a one-time code consists of several fields. `VaultRollback` finds what has to change to take the whole vault back, which is a `TreeChange` like any other and can be undone. A new kind of data in an entry needs an `EntryPart`, or it is missing in all of this. `EarlierValues` shows them on the page of the entry. What a vault doesn't know, and the plan for AuthPass Cloud, is in [vault-history.md](docs/vault-history.md).

An entry opens in `EntryView` (`lib/ui/screens/entry_view.dart`), which only reads and copies. `EntryDetails` is the form behind the Edit button, and what a new entry starts with. Its parts are in `entry_form.dart`. A value has its label above and its buttons inside the box (`EntryFormPart`, `EntryValueBox`). `EntryFieldDraft` keeps everything until Save, also the order of the fields. Whoever drags a field moves only its name, because the field would lose a text which isn't saved yet.

`PasswordRecipe` (`lib/utils/password_generator.dart`) is what a new password is made of: characters or words. `AppData.passwordRecipe` is the one used last. Take it for every new password in the app. `GeneratePassword` is both the page of the generator and the sheet of the form, and only remembers a recipe once its password is used.

The page about a vault is `ManageFileScreen`, with its parts in `lib/ui/screens/vault/`. `AppNavigation.showVault` leads to it. What it says about the master password (`MasterPasswordRating`) stays in memory: never log it, and never store it unencrypted. `VaultProtection` (`lib/bloc/kdbx/vault_protection.dart`) is how much work a guess takes. New vaults get `VaultProtection.standard`. Change it only with `KdbxBloc.saveFile(updateProtection:)`, which undoes it if saving fails.

A new vault starts with `CreateFile`, which suggests five words (`Passphrase` in `lib/utils/passphrase.dart`) and has them typed once. `OnboardingProgress` (`lib/bloc/onboarding_progress.dart`) counts the steps, only for the first vault. An event is a step and a fixed outcome, never anything about the password.

What is left to do after that is a `SetupTask` (`lib/bloc/kdbx/setup_progress.dart`): `SetupCard` suggests one at a time in the list, `SetupSettings` shows all of them. The app data keeps a `VaultSetup` only for a vault which was created here. Change it with `AppDataBloc.updateSetup`. Other vaults keep the older notices in the list.

`FirstLoginScreen` is the short form for the first login. A site which `LoginSite` (`lib/utils/login_site.dart`) knows gets the address of its sign-in page, as AutoFill finds logins by address. `AutofillSetupScreen` then leads to turning on AutoFill and to trying it. Ask with `AutofillSwitch.isOnHere`, which knows the system and Chrome.

`NewVaultPlaceScreen` asks where to keep a vault right after it was created, and lies on top of it. Its choices open `SecondPlaceScreen` where they belong (`SecondPlaceStart`). Whoever keeps the vault only here gets the suggestion of a second place later. `SecondPlaceScreen` leads to AuthPass Cloud first, and carries on by itself once the link in the email is opened. Before it saves there, it looks at what the account has. `KdbxBloc.joinIfSame` goes on with the same vault if it is there already, and for another one the page asks (`VaultsThere`). `FileSourceCloudStorage` keeps the copy for reading offline in the persistent directory, never in a temporary one. `PaperSheet` (`lib/ui/screens/paper/`) is a sheet to write the master password on. It never has the password itself.

`PractiseScreen` asks for the master password now and then, after Quick Unlock opened a vault which was created here. `Practise` (`lib/bloc/kdbx/practise.dart`) knows when. The vault is open by then, so nobody gets locked out. AuthPass keeps no copy of the password for this.

On a Mac, AuthPass locks by itself, see [auto-lock.md](docs/auto-lock.md). The browser follows that lock (`Demo.followsApp`). While `KdbxBloc.lockedWithOpenVaults` is true, vaults are only open to keep an edit: nothing may show or use them, so check it in every new way into the app from outside its window, such as a menu or a global shortcut.

The code of each desktop system remembers the window, so that it has the right size from the start: `MainFlutterWindow.swift`, `windows/runner/window_placement.cpp` and `linux/window_state.cc`. Don't set the size from Dart. The portable version for Windows remembers nothing: `windows/runner/CMakeLists.txt` finds its define. The workflow "windows passkeys" also runs `_tools/windows/check-window.ps1`.

Show the picture of an entry with `EntryAvatar` (`lib/ui/widgets/entry_avatar.dart`). Sort titles with `foldForSorting` (`lib/utils/text_sort.dart`), which ignores accents.

Copy a password, a code or a protected value with `copySecret` (`lib/utils/secret_clipboard.dart`), never with `Clipboard.setData`, as Android shows a preview of what was copied. `CommonFields.isSecret` knows which fields are secret. A text field with a secret goes into a `SecretTextField`. From Kotlin use `SecretClipboard`.

Hand a file to another program with `PathUtils().saveToTempDirectory`. It makes the name safe, and `OpenedFiles` (`lib/utils/opened_files.dart`) deletes the file an hour after its last change. Any other file name which comes from a vault, a mail or a server goes through `safeFileName`.

Take icons from `AppIcons` (`lib/ui/app_icons.dart`), one per meaning, never from `Icons`. Passwords and codes use `AuthPassTheme.monoFontFamily`, everything else the font of the theme. In texts for users, a kdbx file is a "vault". Say "file" only where the file itself is meant, for example its path or a key file.

## Conventions

### Localization

Translations are managed on Crowdin (<https://translate.authpass.app/authpass>). **Only `lib/l10n/app_en.arb` is edited by hand** — never touch another `app_XX.arb`. `lib/l10n-generated/` is generated output (`flutter gen-l10n`, config in `l10n.yaml`); it is excluded from analysis and should not be edited or reformatted.

In code:

```dart
final loc = AppLocalizations.of(context);  // package:authpass/l10n-generated/app_localizations.dart
```

New user-visible strings must be added to `app_en.arb` with a useful `description`.

### string_literal_finder

`string_literal_finder` flags string literals that should be localized. CI runs it as a CLI from `_tools/run_analyse.sh` (`pub run string_literal_finder --path lib --exclude-path l10n/`). `analysis_options.yaml` *also* registers it as an analyzer plugin via an absolute path under `/Users/herbert/dev/dart/` — that entry only resolves on the maintainer's machine and will need removing or repointing elsewhere.

Non-user-facing literals must be marked, and the codebase does this ~250 times:

- `// NON-NLS` trailing comment on the line
- `nonNls(...)` wrapper around a value or collection
- `@NonNls` annotation on a member

Codebase migration to fully externalized strings is incomplete (issue #78), so CI reports counts rather than failing. Still mark new literals.

### Generated files

`*.g.dart` (built_value, json_serializable, analytics_event_gen), `*.freezed.dart` and `*.mocks.dart` are generated by `build_runner` and are excluded in `analysis_options.yaml`. Edit the source class and rerun build_runner; never hand-edit generated output.

### Analyzer strictness

Use stable Dart features supported by the owning package's SDK floor. For `authpass_totp/`, use Dart 3.14, primary constructors for simple value types and pattern matching where it clarifies validation. Keep recommended lints, strict casts, strict inference and strict raw types enabled. Resolve every analyzer diagnostic in this package, including infos.

Use braces and a separate line for every control-flow body. In collections, use spread blocks for conditional and repeated elements. Prefer final locals, single quotes and the package formatter's trailing comma policy.

The Flutter app's `analysis_options.yaml` uses `package:flutter_lints`, strict casts and strict raw types. App CI fails on warnings and errors. Keep new code free of additional infos.

Formatting is enforced in CI with `dart format --set-exit-if-changed`, excluding `secrets.dart`, `generated_plugin_registrant.dart`, `.dart_tool/` and `lib/l10n-generated/`.

### Encrypted secrets

Real credentials are GPG-encrypted with [blackbox](https://github.com/StackExchange/blackbox); see `.blackbox/blackbox-files.txt`. `lib/env/production.dart`, `lib/env/secrets.dart` and `test/_testSecrets.json` exist only as `.gpg` in the repo and are decrypted in CI by `_tools/postdeploy.sh` using `BLACKBOX_SECRET`. Without the key, use `lib/env/development.dart`, which supplies `EnvSecrets.nullSecrets` — cloud storage providers requiring OAuth client secrets will not work locally.

### Pull requests

If a change can be seen and testing it made screenshots or videos, attach a few representative ones in a comment on the pull request. Two to five are enough, each with a short caption: the new state, before and after if something was changed, and other platforms or dark mode only if they look different. Say which build and system they show. Only use synthetic vaults and accounts, and check each picture for real names, email addresses, passwords, codes and notifications first, because the repository is public.

```bash
gh pr comment 123 --body-file comment.md --attach './list.png#The list with the new button'
```

`--attach` needs `gh` 2.99 or later. A picture that the text refers to with `![…](./list.png)` appears there, any other at the end.

### Licensing

GPLv3, and contributors sign a CLA. New files should be compatible with that.
