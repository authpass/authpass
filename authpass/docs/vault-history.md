# The history of a vault

The History page shows what happened in a vault, and leads back. So far it only uses what is in the vault itself. This says what that covers, and plans the part with AuthPass Cloud, which isn't built yet.

## What the vault itself knows

| What | Known |
| --- | --- |
| Values of an entry | The last versions, 20 unless the vault says otherwise |
| Where an entry was | Before its last move. AuthPass keeps up to five earlier moves in the versions of the entry. Once those are full, it notes up to ten in the custom data of the vault. A version which makes room for a change takes its move along. Other apps don't keep any |
| Where a group was | The same, but AuthPass keeps up to ten earlier moves in the custom data of the vault |
| New entries | When they were created |
| Deleted for good | Only how many and when |
| Name and icon of a group | Only the current ones |
| Master password | Only when it was changed last |

Other apps don't keep earlier moves, and neither did AuthPass before 2.0.0. The vault doesn't show whether one is missing. So going back never puts anything in the trash which already existed then, even if it seems to have been there. It stays where it is, and the preview says so. Only what was added later goes to the trash.

If a move is missing, something can still end up in another group than the one it was in. The preview lists where everything goes. The message afterwards only says that the vault went back, not that it is exactly the same.

Going back is a move as well. So that somebody can go back and then go back further, AuthPass notes earlier moves (`EarlierMoves`). Such a note only has ids and times, and stays after the group or entry was deleted for good, because custom data can't be deleted. If two devices move the same group before they sync, only the notes of one of them stay. In a vault older than KDBX 4.1, a merge can also bring back older notes, as nothing there says which ones are newer. A vault which keeps no older versions gets no notes either.

An app can turn off the versions of entries. Then there is only what was added, moved and deleted.

## What AuthPass Cloud can add

The server keeps older states of a vault and removes them step by step (`cleanup` in `filecloud_tables.dart` of `authpass-cloud`). With them, AuthPass could bring back entries which were deleted for good, and changes from before the last versions.

Nobody should notice where something comes from. The page shows what the vault knows at once, and adds the rest once it is loaded. Without a connection, it says that older changes are missing and offers to try again.

### 1. Server: keep the right states

A state counts as the first of its week only if it was saved on a Monday. Whoever doesn't save on a Monday has no weekly state, and nothing between the daily ones of the last 7 days and the first of the month. `VersionSignificanceExt.forDates` has to compare the weeks of both dates instead. The quarters are wrong as well: `month % 4 == 1` is January, May and September.

Existing states keep their old mark. That needs no migration, as the next saves are right.

### 2. Server: list and load states

- `GET /filecloud/file/versions`: id, time and size of each state.
- `POST /filecloud/file/version/retrieve`: the content of one.

Only the owner of a vault may use them. Somebody with a shared link must not see what was in the vault before it was shared.

### 3. App: compare states

The app loads a state, opens it with the credentials of the open vault and compares it by the ids of entries. Decrypting takes as long as unlocking, so it loads only the states it needs, the last ones first, and not on a metered connection without asking. Nothing of them is written to the device.

### 4. A new master password

The states on the server stay encrypted with the master password from before. Somebody who knows it could still open them, and the user would have to remember it to go back. So after a change of the master password, the key file or the encryption, AuthPass encrypts them again:

1. The vault is saved with the new master password first. It contains the old key until everything is done, so that another device or a later start can carry on.
2. For each state: load, open with the old key, save with the new one, and replace it on the server. The server keeps its time and mark, and refuses if the state changed meanwhile. A state is therefore always complete, with one key or the other.
3. Once no state needs the old key, it is removed from the vault. As versions of the vault with that key exist until then, those are replaced last.

A state which can't be opened stays as it is, and the user can delete it. Whoever changes the master password because somebody else knows it can delete all older states right away instead.

This can't reach copies elsewhere, such as backups of the server, other storages or files on a computer. The app has to say so.

## To decide

- Whether deleting an entry for good also removes it from the states on the server. Otherwise "for good" needs other words, because AuthPass Cloud could bring it back.
- For how long the last password stays visible below the current one. It is a week now.
