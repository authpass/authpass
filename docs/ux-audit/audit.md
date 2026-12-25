# AuthPass UX and UI audit

25 December 2026, version 1.10.0 (build 169).

- **Phone:** Samsung A54, Android, 384 x 832 dp, system text at 110%, debug build.
- **Web:** web.authpass.app at 1440, 1024, 768 and 600 px, light and dark.
- **Data:** a synthetic vault with 30 entries, nested groups, one-time codes, custom fields, an empty title and a very long title.
- **Not covered:** iOS, the native macOS, Windows and Linux builds, AuthPass Cloud screens, the autofill popup, passkeys, biometric unlock, screen readers.

References such as `android/38` name the pictures under "All audit screenshots" on the [plan page](https://claude.ai/artifact/CWdp9RDRQbyKP15XYGQzfk). They are not in git. Platform rules and sources are in [guidelines.md](guidelines.md).

## Summary

AuthPass has the features. The problems are in how the everyday path is presented:

1. **Reading an entry looks like editing it.** Every entry opens as a form. There is no copy button, so copying a password from the entry takes a three-dot menu.
2. **Navigation is hidden.** Groups are a checkbox filter in a drawer, and one overflow menu holds groups, settings, vaults, support and Lock.
3. **Large screens show a stretched phone app.** Forms run the full width, groups stay in a drawer, and nothing uses the space.
4. **There is no consistent identity.** Light mode shows stock Material purple instead of AuthPass indigo.
5. **Four defects lose work or block use.** They should be fixed now, independent of any redesign. All four were fixed on 25 December 2026, after this audit: D1 and D4 in [authpass/authpass#624](https://github.com/authpass/authpass/pull/624) for phones and in [authpass/authpass#632](https://github.com/authpass/authpass/pull/632) for tablets, D2 also in [authpass/authpass#632](https://github.com/authpass/authpass/pull/632), and D3 in [authpass/authpass#629](https://github.com/authpass/authpass/pull/629). What is left of D2: the search text and pages such as Preferences still close when the layout changes.

## Defects to fix first

| | Defect | Evidence | Cause |
| --- | --- | --- | --- |
| D1 | **Android system Back silently discards unsaved edits.** The toolbar arrow asks first, Back does not. | `android/38`, `39`, `41`, `42` | `back_button_navigator_delegate.dart` calls `pop()`, which bypasses the `PopScope` guard in `entry_details.dart`. `maybePop()` respects it. Read from code, fix not tested. |
| D2 | **Crossing 720 px discards unsaved edits, the open entry and the search**, without asking. | `web/15a` to `15c` | `main_app_scaffold.dart` swaps two unrelated widget trees at `TABLET_WIDTH`. Reproduced on the web. A phone in landscape is 832 dp wide, so rotating should trigger it too; that was not isolated on the phone. |
| D3 | **Opening a local file on the web shows an empty grey screen.** Existing KeePass users cannot open their file at all. | `web/05`, console: `Unsupported operation: Platform._operatingSystem` | `file_source_local.dart:195` reads `file.absolute.path`, which throws in a browser. |
| D4 | **Back with the group drawer open leaves the app and closes the vault.** The user expects the drawer to close, and has to unlock again. | `android/09`, reproduced from a launcher start | Probably the nested navigator does not report the open drawer to `NavigatorPopHandler`. Not confirmed. |

Also security relevant, already reported:

- Copied passwords are not marked as sensitive and are never cleared. On the A54, Samsung confirmed the password was "copied to your connected devices" ([authpass/authpass#467](https://github.com/authpass/authpass/issues/467), [authpass/authpass#215](https://github.com/authpass/authpass/issues/215)).

## How the app works today

| Screen | What it does | Screenshot |
| --- | --- | --- |
| Onboarding | Asks "Have you used a password manager before?" and branches to open or create | `android/03`, `web/01` |
| Create vault | Name, master password, strength bar | `android/04`, `web/02` |
| Select file | Three tiles (AuthPass Cloud, Load from, Create) and recent files | `android/01`, `05`, `web/03` |
| Unlock | Password, key file, biometric checkbox | `android/06`, `07`, `web/07` |
| List | All entries A to Z with icon, title, username, group. Swipe right copies the password, swipe left the username | `android/08`, `19`, `20`, `web/08` |
| Search | Replaces the title bar, filters while typing | `android/11`, `11b`, `web/14` |
| Groups | Drawer with checkboxes; the same tree again under Filter > Customize and under Manage Groups | `android/09`, `10c`, `29` |
| Entry | Metadata, then an always editable form | `android/16`, `17`, `web/09` |
| Field menu | Copy, Rename, Generate Password, Protect, Delete, Present | `android/21`, `22` |
| Generator | Character classes, length | `android/28` |
| Vault settings | Name, path, color, autofill, format, reload, password, lock | `android/30`, `31` |
| Preferences | One flat list | `android/24`, `25` |

From 720 px the list gets a fixed 384 px pane next to the entry. Nothing else changes with size.

## Usability problems

Severity: **high** hurts a daily task or many users, **medium** causes errors or confusion, **low** is polish.

### Finding and using a login

| | Severity | Problem |
| --- | --- | --- |
| U1 | high | No visible copy action anywhere. In the entry it is three-dot menu, then Copy Field. In the list it is an unlabeled swipe ([#443](https://github.com/authpass/authpass/issues/443)). |
| U2 | high | No read view. Tapping a value puts the cursor in it, and revealing a password selects all of it with the keyboard open, so one keystroke replaces it (`android/23`). |
| U3 | high | "Protected field. Click to reveal." is drawn on top of the Password label, and wraps at 768 px (`android/16`, `web/12`). |
| U4 | high | The first 40% of an entry is file, group and modification date. The credentials come after it. |
| U5 | medium | The one-time code is small, ungrouped, centered away from its label, and has no visible copy. In dark mode the ring's track is nearly invisible (`android/34`). |
| U6 | medium | Two banners cover a third of the list, stay during search and leave room for about one result above the keyboard (`android/11b`). |
| U7 | medium | No favorites, recent entries, sorting or section letters. Codes are not visible in the list. |
| U8 | medium | Search has no scope or filters. The fields it covers are set as a typed, comma separated list in Preferences ([#298](https://github.com/authpass/authpass/issues/298), [#82](https://github.com/authpass/authpass/issues/82)). |

### Navigation and structure

| | Severity | Problem |
| --- | --- | --- |
| U9 | high | The list overflow menu has 11 unrelated items. **Lock is the last one**, below About. |
| U10 | high | Groups act as multi-select checkboxes labeled "Select which Groups to show (recursively)". Tapping a group to go there is the common expectation ([#75](https://github.com/authpass/authpass/issues/75)). |
| U11 | medium | The same tree exists on three screens with different purposes. |
| U12 | medium | The entry's overflow menu repeats the app menu (Preferences, Open another File, Support), which hides Delete, the one entry action. |
| U13 | medium | Open vaults are listed in an overflow menu. The list title is "AuthPass", so it never says which vault or group is showing. |

### Unlock, create, onboarding

| | Severity | Problem |
| --- | --- | --- |
| U14 | high | "Continue" is a plain text link, and on the phone the keyboard covers half of it (`android/06`). |
| U15 | medium | Raw `content://...%2F` addresses appear on select, unlock, menu and vault screens, where they take up six lines (`android/30`). |
| U16 | medium | Creating a vault asks for the master password once, although it cannot be recovered. A four letter password is accepted. The strength bar has no text. |
| U17 | medium | A wrong password clears the field and hides the keyboard. |
| U18 | medium | The select screen gives the paid cloud first place and gives returning users, who want their recent file, the bottom (`android/01`). |
| U19 | low | The title "AuthPass - Select KeePass File" is cut off on phones. "Credentials", "KeePass (.kdbx)" and "Load from ..." assume prior knowledge. |

### Large screens

| | Severity | Problem |
| --- | --- | --- |
| U20 | high | Buttons and fields stretch to the full window: 1400 px wide on onboarding, create and unlock (`web/01`, `02`, `07`). |
| U21 | high | Groups stay in a drawer that covers the list even at 1440 px ([#267](https://github.com/authpass/authpass/issues/267)). Clicking the entry pane does not close the drawer. |
| U22 | medium | With nothing selected, the pane shows a large white logo image on a tinted background, plus a second "add" button that competes with the floating one (`web/08`). |
| U23 | medium | No resizable panes, no hover actions, and a back arrow in a pane that has nothing to go back to. |
| U24 | medium | A phone in landscape gets the two pane layout, where the banners leave room for one entry (`android/40`). |

### Visual design and accessibility

| | Severity | Problem |
| --- | --- | --- |
| U25 | high | **The brand color is missing in light mode.** `createTheme()` sets only `primarySwatch`, which Material 3 ignores, so buttons are stock purple (#6750A4). Links and dark mode use AuthPass indigo (#626BC6). |
| U26 | medium | Contrast below 4.5:1: indigo on the dark background 3.96:1, search highlight green 2.64:1 in light mode. The teal vault color reaches 3.49:1, enough for icons but not for text. The group edit pencil disappears in dark mode, and the selected row title turns grey (`web/13`). |
| U27 | medium | Mixed styles: two icon families with different widths, so menu labels do not line up; emoji folders; switches, checkboxes, steppers and cycling rows in one settings list; upper case and sentence case buttons in the same banner. |
| U28 | medium | Group rows in the drawer have a solid teal block that grows with depth, and the folder icon sits above its label. |
| U29 | medium | At 200% text the list stays usable, but the entry's field text runs under its icon (`android/37`). |
| U30 | low | Preferences are one flat list. Security, appearance and autofill are not grouped, and "Allow Screenshots" sits between timeouts and theme. |
| U31 | low | The generator offers "Umlauts", has symbols off by default, and no passphrase or strength display. |

## What works and should stay

- Fast, filter-as-you-type search with highlighted matches.
- Website icons make the list easy to scan.
- Per-vault color, once it is an accent and not a block.
- Swipe to copy, as an extra for people who know it.
- Undo after deleting or moving an entry, and save conflicts handled by merging.
- Keyboard shortcuts for copy, search, open and generate. They only need to be visible.
- The key logo: distinctive, and a real source for color and shape.

## Technical constraints for the redesign

- Flutter 3.50 deprecates the built-in Material library. The app moved to `material_ui` on 25 December 2026 ([authpass/authpass#634](https://github.com/authpass/authpass/pull/634)).
- Expressive navigation bars, wide rails and toolbars are not available in Flutter. Plan them as custom widgets.
- One breakpoint exists today. The redesign needs several and must keep state across all of them (D2).
- All text goes through `app_en.arb` and is translated, so layouts must allow for text about 35% longer.
- KDBX allows any field name, any number of custom fields, attachments and nested groups. Designs must handle more than username and password.
