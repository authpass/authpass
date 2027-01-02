# Several accounts of the same storage

AuthPass remembers one sign-in for each storage. Whoever has vaults on two WebDAV servers, or in two Dropbox accounts, can't use both ([#243](https://github.com/authpass/authpass/issues/243), [#287](https://github.com/authpass/authpass/issues/287)). This is the plan to change that: first for WebDAV, then for Google Drive, Dropbox and OneDrive. Steps 1 to 4 are built. So several WebDAV servers and several accounts of Google Drive and Dropbox work, while OneDrive still has one account.

## What goes wrong without it

For WebDAV, this was so up to 2.0.1. A vault remembers the storage and its path there, but not the server or account. If somebody signs in to a second WebDAV server, AuthPass looks for the vaults of the first one there, too. Usually it finds nothing. If both servers have a file at the same path, it takes the one for the other.

With Dropbox and OneDrive, each file has its own id, so AuthPass finds nothing instead of the wrong file. The vault is still out of reach until somebody signs in to the first account again.

## The idea

**Each account is its own `CloudStorageProvider`.** A vault already stores the id of its provider, and each provider has its own client and sign-in. So loading, saving, the copy for reading offline, conflicts and noticing changes can stay as they are.

The id gets two parts:

| | Example | For |
| --- | --- | --- |
| `type` (new) | `WebDavProvider` | Which kind of storage: statistics, route names, icons |
| `id` | `WebDavProvider` or `WebDavProvider:6f1c…` | Which account: the vault, its sign-in, AutoFill in the browser |

The first account keeps the id without an addition. So nobody has to sign in again, and browsers stay paired with the vaults in it. The addition is random and says nothing about the account.

`CloudStorageBloc.providerById` makes the provider of a known type when a vault asks for it, always the same object for the same id. It needs no list for that, so vaults can open before the accounts are loaded.

A storage which can have several accounts implements `CloudStorageWithAccounts`. WebDAV, Google Drive and Dropbox do so far. For any other, an id with an addition still is an `UnknownStorageProvider`.

## Where the sign-ins are kept

Today all storages share one record, `CloudProviderCreds`. Windows allows at most 2560 bytes for a record, and our plugin doesn't split larger ones. Several accounts would soon be too much.

- **The sign-in of the first account stays in the shared record.** Nothing is moved, so nothing can get lost on the way, and an older version still finds it. Further accounts don't make that record larger.
- **Each further account gets its own record** with its sign-in.
- **What to show**, such as the address of the server and the user name, is in a record for each account, too, also for the first one. It stays after signing out, so that AuthPass still knows which account a vault needs.
- **One small record lists the ids** of the accounts, and nothing else. The plugin can't list records, so this is the only way to find them. 40 accounts fit on Windows, which is the limit everywhere.

`StorageAccountRecords` has all of these but the shared record, which is in `CloudStorageHelper`. `StorageAccount` is who an account belongs to.

A record which can't be read, for example because the keyring is locked, isn't an empty one. AuthPass must not replace the list or remove an account because of that. AutoFill on Android runs next to the app with its own objects, so it only reads the list.

AuthPass can be closed between two writes, and each of them can fail:

- **Adding** writes the sign-in first, then what to show, and the list last. A further account only exists once it is in the list. The first account doesn't need the list, because its id is fixed. If a step fails, AuthPass deletes what it wrote and says so, and the other accounts are as before.
- **A sign-in which is left over** isn't in the list, so nobody would find it. So its id is written into a second list before, and removed from there at the end. The next time AuthPass loads the accounts after a start, it deletes what is still in it and not in the list of accounts. It only does that if it could read both lists. AutoFill on Android never does.
- **Removing** goes the other way: the id goes into the second list, then it leaves the first one, then the records are deleted, and at last it leaves the second list, too.
- **A full list** is noticed before the sign-in, not after it.
- **A new token which arrives late** must not bring back an account. Each request remembers with which sign-in it started (`signInMarker`). After signing out or in again, its token is thrown away. The same goes for a sign-in which is answered after its account was removed (`signOuts`).
- **Writing waits** for the write before it. The shared record belongs to several storages, so all of them wait for each other there. AutoFill on Android has its own objects, so it can't wait. It only stores a renewed sign-in if the one it started with is still stored. Otherwise, the app signed in again or out, and AutoFill uses the new token until it is done. It can't just never store one: OneDrive gives out a new refresh token each time, and while the earlier one [still works](https://learn.microsoft.com/en-us/entra/identity-platform/refresh-tokens), each only lasts for 90 days. Whoever only uses AutoFill would have to sign in again. Both writing in the same moment stays possible, as before.

These records are in the encrypted storage of the system. On the web there is none, but there is also no WebDAV.

## Rules for every storage

1. **Adding is not signing in again.** Adding makes a new account. Signing in again is only for the account the vault belongs to, and must never lead its vaults to another one.
2. **The same account exists only once.** Adding it again updates its sign-in.
3. **A wrong account is noticed before its sign-in is stored.** Today each provider stores it at once. Instead, it first finds out which account it is. If it is another one, the vaults stay with theirs, and AuthPass offers to add the other one. For an existing account, AuthPass learns who it is from the stored sign-in.
4. **Signing out keeps the vaults.** They stay in the list and ask for a sign-in. An account without a sign-in and without vaults disappears once somebody leaves its page or its list of files, not while it is open.
5. **Names are only for the screen.** Addresses of servers and accounts never go into logs, statistics, exceptions or error reports. Nor into the name of a vault for the browser, which the browser stores. `storageName`, and the texts of `StorageUnreachableException` and `StorageAccessRequiredException`, have `displayName` in them today. So the name of an account needs its own getter.

## Steps

### 1. Fixes which help on their own

Two small pull requests, which can be released before the rest.

**An unknown storage must not break the app (built).** Up to 2.0.1, `OpenedFile.toFileSource` throws if it doesn't know the storage of a vault. One such vault is enough, and neither the list of recent vaults nor Quick Unlock works, not even for other vaults. This happens to whoever adds a second server and then goes back to an older version. Now such a vault gets an `UnknownStorageProvider`, and only this vault says that this version can't open it. The earlier this is released, the fewer versions have the problem. It can't be fixed for versions which are already out.

One thing gets lost: Quick Unlock only keeps the vaults which are open. If the older version changes that, for example because Quick Unlock is turned on for another vault, it forgets the one it can't open. After the update, that vault needs its master password once. It is the same for any vault which couldn't be opened. Step 2 tests going back, changing Quick Unlock and updating again.

Also built: a report for the forum, which everybody can read, no longer has the text of the dialog. It only has the kind of error and its own text, if AuthPass knows that there is no name in it (`describeForEverybody`). The dialog still shows everything. Errors of WebDAV no longer have the answer of the server. Without a connection, signing in and the list of files now say that, and there is nothing to report.

**Dropbox and OneDrive keep only the refresh token (built)**, like Google Drive. Dropbox is offered on Windows and stored its access token as well, which can be larger than 1 KB. Together with other storages, that could be too much for the record, and nobody noticed until the sign-in was gone after a restart. The format is the same as before with an empty, expired access token, so that an older version can read it. A sign-in which an earlier version stored gets smaller with its next renewal.

AuthPass now waits until a new sign-in is stored. If that fails, it says so, and the sign-in works until AuthPass is closed. WebDAV still refuses such a sign-in, and Google Drive only logs it. A renewed token which can't be stored is only logged, as the one before still works, and the next renewal tries again. A token which arrives after signing out is thrown away.

As the access token is no longer stored, AutoFill on Android renews it each time. It doesn't undo what the app stored in the meantime, see above. Still needs a test by hand with real accounts.

### 2. Several WebDAV servers

This is the largest step. If it gets too big, the groundwork becomes its own pull request.

Groundwork (built):

- `type` next to `id`. Statistics, `StorageBackend.cloud` and route names use `type`, or each further account would count as "other".
- `CloudStorageBloc` keeps the accounts, makes providers by id and tells the screens about changes. What can be added (`availableCloudStorage`) and what is there (`accountsOf`) are two lists. The second one needs `loadAccounts`, which the screens call, and which never throws. It also remembers who the first account belongs to, as earlier versions only stored its sign-in.
- The records for further accounts.

For users (built):

- **Open a vault:** one row for each server, named by its host, then "Add WebDAV or Nextcloud". If two accounts have the same host, the row also has what tells them apart: the user name, or else the port or path. Without a server, everything looks like before.
- **Save as, second place, new vault:** the same list.
- **Recent vaults and the page of a vault:** the host instead of "WebDAV".
- **Sign in again:** shows the address and the user name, and only asks for the password.
- **Moved server:** "Change address" on the page of the account and in the menu of its list of files, as it is no longer part of signing in. It asks for the new address and the password. The user name stays: with another one, it is another account. See below.
- **The same account** is the same address and user name. Upper case in the host, the usual port and a slash at the end make no difference.

How it works:

- A list of storages is made of `StoragePlace`s: an account, or adding one. Whoever chooses one gets `StoragePlace.choose`, which opens the list of files.
- Somebody who adds an account signs in to a provider of its own, which keeps the sign-in in memory (`NewStorageAccount`). Only then AuthPass knows whether that account is already there. `finish` stores it, and the page goes on with the real provider. So `CloudStorageSelectorSaveResult.provider` can be another one than the one which was chosen.
- `nameOnScreen` is the name of the account. Errors without a connection only have "WebDAV" in their own text, because of rule 5. Messages say the server, with `StorageUnreachableException.nameOnScreen`.
- The backup of a phone has the list of vaults, but no sign-ins and accounts. Such a vault asks for the address once more, and its account is then there again with the same id (`CloudStorageHelperBase.saveSignIn`). If somebody added the same server anew before, it is in the list twice.
- AutoFill on Android can sign in again, but not add an account.

**Changing the address of a server** is not only a new address for the account. A vault remembers its file as the server wrote it, and WebDAV allows two ways: with the whole address (`https://old.example/dav/a.kdbx`) or only the path (`/dav/a.kdbx`). With a new address, the first one still leads to the old server, and the second one to the old path. So:

- Each vault gets its new place by itself: the part after the old address of the account, added to the new one. If a file is not below the old address, the vault has to be opened from the list of files.
- AuthPass loads the file there and compares the id of the vault before it changes the record. That id is encrypted, so for a vault which isn't open this only happens the next time somebody opens it. Until then, the record keeps the old place, and the copy for reading offline still opens. If it is another vault or none, the record stays, and AuthPass says so.
- The stored version of the file is thrown away. Another server can have the same one (`ETag`) for another content, and AuthPass would save without looking. So the next save merges first.
- Nothing is saved or merged before that is done.
- Independent of moving: AuthPass never sends a sign-in to another host than the one of the account, even if a stored file says so. For the same host, it takes the scheme and port which somebody entered, as a server behind a proxy can have wrong ones in its answers.

How it is built:

- Each change of the address is a `StorageMove` with a random id and the address before. They are stored with the sign-in, so that both change in one write, and with what to show, which stays after signing out.
- A vault has the id of the last move it followed (`CloudStorageEntity.move`). If the account has a newer one, the provider throws a `FileMovedException` for every request about that file. So no way of loading or saving can forget about it.
- `findMovedFile` says where the file should be. `KdbxBloc` looks there, compares and goes on: right after the change for open vaults (`followMovedVaults`), otherwise when opening, and at the latest before saving.
- The new place is only stored once the vault there has everything. If the one on the new server is older, somebody has to save first. Until then, a restart does the same again, and nothing replaces the copy for reading offline. That copy comes first, as its version must never be taken for one of the new server.
- A file which is stored with another host is treated the same way, even if the address never changed: a server can call itself something else, or the record is from a time when somebody switched between two servers. AuthPass looks at the same path of the server it knows.
- An account remembers five moves, about 120 bytes each. Those of the first account are in the shared record, too. If that gets too large for Windows, the address stays as it was, and AuthPass says so. Whoever opens a vault even later opens it from the list of files.
- A server can't get the address of another account which is already there.

A browser can ask to be paired again with a vault whose server moved, as the address is part of how it recognizes the vault. AutoFill on Android can't change an address. Somebody who goes back to an older version and signs in there loses the moves, and has to open the vaults from the list of files.

Tests for that (`moved_webdav_test.dart`): both ways to write a file, the same `ETag` on both servers, and another vault, an older, a newer or none at the new place. Also closing AuthPass after each single write. Tests for the accounts (`several_webdav_test.dart`, `several_servers_test.dart` and `storage_accounts_test.dart`): two servers in the test itself, once with different vaults at the same path, once with a copy of the same vault. Open, save, sign out of one, sign in again and read offline, each time without touching the other. An unreadable record removes nothing. Closing AuthPass after each single write leaves all earlier accounts usable. The same if a write fails, or if the list is full. A late token doesn't bring back an account. Going back to an older version, changing Quick Unlock there and updating again only costs the one vault its Quick Unlock. Then once by hand with two real servers.

**A copy of the same vault (#287):** the report is about a vault with a backup of it on a second server. AuthPass refuses to open the same vault from two places at once, whatever the servers are. Now both copies are in the list and each opens, but not at the same time. The message about it names the servers, as it only showed two equal paths before.

**Not solved:** AuthPass can't know that an existing vault in the list belongs to an earlier server. Whoever switched between servers adds the other one, opens the vault from there and removes the old entry.

### 3. Google Drive

Built, also for iPhone and Android. It needs no other permission than before (`drive.file`).

**Who an account is.** AuthPass asks Google Drive right after each sign-in (`about.get`) and stores the answer with the sign-in: the `permissionId` and the email address. Only the email address is on the screen. Google doesn't say that the `permissionId` always stays the same, so it isn't the only thing that counts (`SignedInAccount.compareWith`):

- The same id is the same account, also if the email address changed.
- With another id but the same email address, the vaults tell: if AuthPass can reach one of them with the new sign-in, it is the same account, and its id gets updated.
- Another id and another email address is another account, even if it can reach a vault. Two people can share a file.
- If Google doesn't say whose it is, nothing is stored, and somebody can try again.

**A sign-in from before 2.0.1** has no id, and on Android perhaps no email address. AuthPass asks for it with the first request which works, before signing in again, and before somebody adds another account. If the sign-in has expired by then, nobody knows whose it was (`CloudStorageBloc.matchSignIn`):

- The new sign-in belongs to another account in the list: it is another one.
- The new sign-in can reach all of its vaults: it is the same account. One of them isn't enough, as two people can share a file.
- There are no vaults: there is nothing to lose, so it is used.
- Otherwise AuthPass says which vaults it didn't find, and asks.

Somebody can also go back to an older version and sign in to another account there. AuthPass still remembers the account from before, but asks Google whose the sign-in is, like above. If it has expired by then, AuthPass expects the account from before, and offers to add the other one.

**The wrong account.** Each provider asks with an `AccountPromptData` before it uses or stores a sign-in, and `isSameAccount` answers. If it is another account, a dialog says which one and which vaults stay where they are, and offers to add it. Nothing else changes: somebody has to sign in again to open a vault of the first one.

**On the screen.** With one account, everything still says "Google Drive", and the lists have the email address below it. With several, or if only a further one is left, a list has the email address as the title (`inList`), and a text says "Google Drive (anna@example.com)" (`nameOnScreen`). To add one, there is "Add another Google Drive account".

**Choosing the account.** In a browser and on an iPhone, Google asks for the account (`select_account`) if AuthPass doesn't know it yet, and gets the email address (`login_hint`) otherwise. Android always asks. Google Play services don't say which account somebody chose. So the first token stays in use until AuthPass knows the account, as another token could be for another one.

**Adding while choosing a vault.** With Google Drive, somebody signs in and chooses a vault on the same page. The account is stored first, and the vault then opens with the provider it really has. If it can't be stored, nothing opens.

**Tests:** `several_google_test.dart`, both for the accounts and for the screens, have a made-up Google with two accounts. Not tested with real ones: two accounts in the browser, on an iPhone and on Android, and a sign-in of 2.0.0 after an update.

### 4. Dropbox

Built. Everything about a wrong account and about sign-ins of earlier versions is the same as for Google Drive, and is now in one place, `AccountSignIn`. A storage only has to answer three questions: who somebody signed in as (`accountOf`), whether that account has a file (`hasFileWith`), and how somebody can choose another account.

**Who an account is.** AuthPass asks Dropbox right after each sign-in (`/users/get_current_account`) and stores the answer with the sign-in: the `account_id`, which never changes, and the email address for the screen. Older versions ignore both, so somebody can go back to one. The question needs the permission `account_info.read`. Dropbox [requires it for every app which signs in users](https://dropbox.tech/developers/customizing-scopes-in-oauth-flow), and AuthPass always asked for all permissions of its app. So nobody has to agree to anything new.

**Choosing the account.** Dropbox takes the account the browser is signed in to, and has no page to choose another one. `force_reauthentication` signs the browser out of Dropbox first. That is a nuisance, so AuthPass only does it if there are several accounts, or right after somebody signed in with the wrong one.

**If Dropbox doesn't answer.** Before somebody signs in again, AuthPass asks whose the sign-in from before is. It waits five seconds for that at most, also with Google Drive, and ignores a later answer. Without one, it takes the account it remembers, and if there is none, the vaults have to tell.

**Tests:** `several_dropbox_test.dart`, both for the accounts and for the screens, have a made-up Dropbox with two accounts. Not tested with real ones: two accounts, above all with `force_reauthentication`, about which people [reported errors](https://community.dropbox.com/en/discussion/831154/oauth-broken-missing-client-id-if-force-reauthentication-true) in the past, and a sign-in of 2.0.0 after an update.

### 5. OneDrive

`AccountSignIn` has everything but these answers:

| Choose another account | Name of the account | Recognize the same account |
| --- | --- | --- |
| `prompt=select_account` | Name of the owner from `/me/drive`, allowed with our permission | Id of the drive |

To sign in again, Microsoft can be told which account it is (`login_hint`).

**To find out:** Microsoft only documents the name of the owner, no email address. Two accounts can have the same name, so they need something else to tell them apart, perhaps a name by the user.

## What stays as it is

- **AuthPass Cloud** has one account. Mail, attachments and sharing depend on it, and `CloudOtherAccountScreen` already explains a vault of another account.
- **Google Drive on the web**, and on a Mac without a client of its own, uses the Google Sign-In plugin, which only knows one account.

## Decided

1. **Two copies of the same vault are never open at once.** AuthPass recognizes an open vault by its id, and two copies have the same one. The message about it names the servers.
2. **Own names for servers**, such as "Work": not now, the host is enough. They may be useful later, for example for OneDrive, so nothing should rule them out.
3. **A page for all storages in the settings:** yes, "Storage accounts". See below.

### The page "Storage accounts"

It is a `SettingsPage` after "Vaults" (built), and its line in the overview says how many accounts need a sign-in.

- **The list** starts with the accounts which need a sign-in, each with the reason and a button. Then those which are signed in, and at last "Add an account". Each row names its vaults.
- **It only says what AuthPass knows.** Nobody knows whether a sign-in still works without asking the server, and this page doesn't ask just for that.
- **An account** has its vaults, "Open another vault", the user name, the address (only WebDAV can change it) and "Sign out".
- **Signing out asks what happens to the vaults.** They stay in the list unless somebody chooses otherwise: the copies on this device still open, and saving needs a sign-in. Removing them closes those which are open and deletes their copies here. Nothing is deleted on the server.
- **Unsaved changes** are saved before signing out. If that fails because the server can't be reached, somebody can sign out without saving, and the page says what gets lost. Nothing is lost without that choice, and a failed save leaves everything as it was.
- **Changing the address** is a page which also lists the vaults: those which are open are checked at once, the others the next time they are opened.
- **AuthPass Cloud** keeps its own page, and this one links to it.

What the design didn't say:

- **A refused sign-in** is only known until AuthPass is closed (`isSignInRefused`), as nothing stores it. Google Drive forgets a sign-in which was refused, so after the next start it says "Signed out".
- **A sign-in which can't be read**, for example with a locked keyring, is among those which need a sign-in, and says so.
- **Storages with one account** (OneDrive for now) are only there if somebody is signed in or has a vault from there. Otherwise they are below "Add an account".
- **Many accounts or vaults:** the list scrolls, and a row names two vaults and says how many others there are.
- **Without vaults,** signing out only asks once, and the account is gone then. An account which is already signed out has no "Sign out".
- **Unsaved changes of a vault which stays in the list:** it stays open after signing out without saving, so the changes are only lost once it is closed. Until then, somebody can sign in again and save.
- **If saving was refused** and not only out of reach, the page offers to sign in again and to save then. Signing out without saving is possible after any failed save.
- **Signing out comes before removing the vaults.** If the sign-in can't be deleted, everything stays. A change which arrives in between, for example from AutoFill, keeps its vault open.
- **A vault which may only be up to date here** (`StoredVault.mayBeOnlyHere`): its server has another address and AuthPass didn't find it there or couldn't compare it, or nobody can tell, for example with a locked keyring. Only a server can move, so this is never about the other storages. Removing asks about it separately, also if nothing is unsaved, and suggests to keep it.
- **If a vault can't be removed,** the others still are, and a message names it. The account is signed out by then.

`StoragesInUseBuilder` loads the accounts for these pages (`storage_in_use.dart`), and `signOutOfStorage` has the questions. Tests: `storage_accounts_test.dart` in `test/ui/screens`.
