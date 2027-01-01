# Several accounts of the same storage

AuthPass remembers one sign-in for each storage. Whoever has vaults on two WebDAV servers, or in two Dropbox accounts, can't use both ([#243](https://github.com/authpass/authpass/issues/243), [#287](https://github.com/authpass/authpass/issues/287)). This is the plan to change that: first for WebDAV, then for Google Drive, OneDrive and Dropbox. Only the first fix of step 1 is built.

## What goes wrong today

A vault remembers the storage and its path there, but not the server or account. If somebody signs in to a second WebDAV server, AuthPass looks for the vaults of the first one there, too. Usually it finds nothing. If both servers have a file at the same path, it takes the one for the other.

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

## Where the sign-ins are kept

Today all storages share one record, `CloudProviderCreds`. Windows allows at most 2560 bytes for a record, and our plugin doesn't split larger ones. Several accounts would soon be too much.

- **The sign-in of the first account stays in the shared record.** Nothing is moved, so nothing can get lost on the way, and an older version still finds it. Further accounts don't make that record larger.
- **Each further account gets its own record** with its sign-in.
- **What to show**, such as the address of the server and the user name, is in a record for each account, too, also for the first one. It stays after signing out, so that AuthPass still knows which account a vault needs.
- **One small record lists the ids** of the accounts, and nothing else. The plugin can't list records, so this is the only way to find them. About 40 accounts fit on Windows.

A record which can't be read, for example because the keyring is locked, isn't an empty one. AuthPass must not replace the list or remove an account because of that. AutoFill on Android runs next to the app with its own objects, so it only reads the list.

These records are in the encrypted storage of the system. On the web there is none, but there is also no WebDAV.

## Rules for every storage

1. **Adding is not signing in again.** Adding makes a new account. Signing in again is only for the account the vault belongs to, and must never lead its vaults to another one.
2. **The same account exists only once.** Adding it again updates its sign-in.
3. **A wrong account is noticed before its sign-in is stored.** Today each provider stores it at once. Instead, it first finds out which account it is. If it is another one, the vaults stay with theirs, and AuthPass offers to add the other one. For an existing account, AuthPass learns who it is from the stored sign-in.
4. **Signing out keeps the vaults.** They stay in the list and ask for a sign-in. An account without a sign-in and without vaults disappears once somebody leaves its list of files, not while it is open.
5. **Names are only for the screen.** Addresses of servers and accounts never go into logs, statistics, exceptions or error reports. Nor into the name of a vault for the browser, which the browser stores. `storageName` is part of that today, so the name of an account needs its own getter.

## Steps

### 1. Fixes which help on their own

Two small pull requests, which can be released before the rest.

**An unknown storage must not break the app (built).** Up to 2.0.1, `OpenedFile.toFileSource` throws if it doesn't know the storage of a vault. One such vault is enough, and neither the list of recent vaults nor Quick Unlock works, not even for other vaults. This happens to whoever adds a second server and then goes back to an older version. Now such a vault gets an `UnknownStorageProvider`, and only this vault says that this version can't open it. The earlier this is released, the fewer versions have the problem. It can't be fixed for versions which are already out.

Also built: a report for the forum, which everybody can read, leaves out addresses, paths and names like the log file does. The dialog of an error still shows them. Errors of WebDAV no longer have the whole answer of the server. Without a connection, signing in and the list of files now say that, and there is nothing to report.

**Dropbox and OneDrive keep only the refresh token**, like Google Drive. Dropbox is offered on Windows and stores its access token as well, which can be larger than 1 KB. Together with other storages, it may already be too much for the record. AuthPass doesn't wait for the result, so nobody would notice until the sign-in is gone after a restart. So it also has to wait for it. The format stays the same with an empty, expired access token, so that an older version can read it. Needs a test by hand with real accounts.

### 2. Several WebDAV servers

This is the largest step. If it gets too big, the groundwork becomes its own pull request.

Groundwork:

- `type` next to `id`. Statistics, `StorageBackend.cloud` and route names use `type`, or each further account would count as "other".
- `CloudStorageBloc` keeps the accounts, makes providers by id and tells the screens about changes. What can be added and what is there become two lists.
- The records for further accounts.

For users:

- **Open a vault:** one row for each server, named by its host, then "Add WebDAV or Nextcloud". The user name is only there if two accounts have the same host. Without a server, everything looks like today.
- **Save as, second place, new vault:** the same list.
- **Recent vaults and the page of a vault:** the host instead of "WebDAV".
- **Sign in again:** shows the address and the user name, and only asks for the password.
- **Moved server:** "Change address" for the server, as it is no longer part of signing in. If there is another vault at the same path, AuthPass must notice it before it saves or merges anything.
- **The same account** is the same address and user name. Upper case in the host, the usual port and a slash at the end make no difference.

Tests: two servers in the test itself, once with different vaults at the same path, once with a copy of the same vault. Open, save, sign out of one, sign in again and read offline, each time without touching the other. An unreadable record removes nothing. Then once by hand with two real servers.

**A copy of the same vault (#287):** the report is about a vault with a backup of it on a second server. AuthPass refuses to open the same vault from two places at once, whatever the servers are. After this step, both copies are in the list and each opens, but not at the same time. The message about it has to name the servers, because today it only shows two equal paths.

**Not solved:** AuthPass can't know that an existing vault in the list belongs to an earlier server. Whoever switched between servers adds the other one, opens the vault from there and removes the old entry.

### 3. to 5. Google Drive, OneDrive, Dropbox

After step 2, a storage only has to answer three questions. Accounts, records, screens and rules are there.

| | Choose another account | Name of the account | Recognize the same account |
| --- | --- | --- | --- |
| **Google Drive** in the browser and on iPhone | `select_account` next to `consent` | Email address, already loaded | The same email address |
| **Google Drive** on Android | Google already asks for the account each time | Email address, already stored | The same email address |
| **OneDrive** | `prompt=select_account` | Name of the owner from `/me/drive`, allowed with our permission | Id of the drive |
| **Dropbox** | `force_reauthentication=true` | `/users/get_current_account` | `account_id`, which comes with the sign-in |

To sign in again, Google and Microsoft can be told which account it is (`login_hint`).

**To find out:**

- **OneDrive:** Microsoft only documents the name of the owner, no email address. Two accounts can have the same name, so they need something else to tell them apart, perhaps a name by the user.
- **Dropbox:** whether our app has the permission `account_info.read`, which is only needed for the name. The package for OAuth drops `account_id`, so we have to read it ourselves. `force_reauthentication` signs the user out of Dropbox in the browser, and people reported errors with it in the past.

**Order:** Google Drive first, as it needs the least. Then OneDrive, which is common at work. Dropbox last, because of the open questions.

## What stays as it is

- **AuthPass Cloud** has one account. Mail, attachments and sharing depend on it, and `CloudOtherAccountScreen` already explains a vault of another account.
- **Google Drive on the web**, and on a Mac without a client of its own, uses the Google Sign-In plugin, which only knows one account.

## To decide

1. **Open two copies of the same vault at once?** Suggestion: no, only a better message. AuthPass recognizes an open vault by its id, and two copies have the same one.
2. **Own names for servers**, such as "Work"? Suggestion: not at first, the host is enough. OneDrive may need them later.
3. **A page for all storages in the settings?** Suggestion: not at first. Signing out stays in the list of files of each storage, as today. It makes more sense after step 3.
