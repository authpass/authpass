# Locking by itself on the Mac

AuthPass locks its vaults when nobody seems to be there any more. There is one
lock: what is open in AuthPass is also open for the paired browser, and locking
AuthPass locks both. Android has its own timeouts, see `android_popup.dart`.
Windows and Linux don't lock by themselves yet, and keep the separate unlock
for the browser.

## When

- After 15 minutes without input. The settings under "Security and privacy"
  have 1, 5, 15 and 30 minutes, and "Never". The time is the one macOS keeps
  for the whole session, so working in the browser counts, and not only what
  happens in AuthPass. Opening a vault starts it again as well.
- When the Mac sleeps, its screen locks, or somebody else signs in to it. This
  also counts with "Never".

A display which only turns off doesn't lock, because the time without input
still runs. Nothing is watched while no vault is open.

## How

`WindowAutoLock` in `MainFlutterWindow.swift` hears from macOS and covers the
window until the lock was drawn. `AutoLock` (`lib/ui/widgets/auto_lock.dart`)
decides what happens. `IdleWatch` (`lib/bloc/auto_lock.dart`) asks for the time
without input only when it could have run out.

- Without unsaved changes, all vaults are closed. Quick Unlock opens them
  again. The lock screen says if the time without input was the reason.
- With an unsaved edit or a save which still runs (`KdbxBloc.preserveOnLock`),
  closing would lose something. So the vaults stay in memory behind
  `VaultLockCover`, which asks for the master password of each.
  `KdbxBloc.lockedWithOpenVaults` is true then. Whatever could show or hand out
  something of a vault has to respect it, such as the browser, a menu or a
  global shortcut.

macOS doesn't document the notification for a locked screen
(`com.apple.screenIsLocked`). If it ever stops, sleep and the time without input
still lock. Never unlock because of its opposite.

## The browser

`Demo.followsApp` (`lib/browser/pairing.dart`) is only on for the Mac. Somebody
who opens a paired vault has shown who they are, so the browser can use it at
once, and that counts as the check before filling. Loading a newer version of
an open vault doesn't count. An edit pauses the browser until it is saved.

New pairings don't check again before filling, unless AuthPass never locks by
itself. Older ones keep what was chosen, as only a person may loosen that.
Saving a login, passkeys and changes of the pairing still ask each time.

What this gives up: a program which runs as the same user and can read the key
of the browser extension could ask for passwords while a vault is open. Whoever
runs programs they don't fully trust should choose a check.
