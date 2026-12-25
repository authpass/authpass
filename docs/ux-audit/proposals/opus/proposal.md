# AuthPass redesign: two directions

- **A, Clear places** (`variant-a.html`): keeps today's structure, but every place has a name and a fixed spot.
- **B, One bar, one key** (`variant-b.html`): no tabs, no side panel. One search bar finds everything, and the entry looks like the AuthPass key.

**Recommendation:** build A's navigation and use B's key as the entry view. Reasons are at the end.

The mocks accept `#screen=&size=&theme=`. I added `lang=de` (German text), `bar=0` (hides the control bar, for exact screenshots), `id=` (for example `bank`, `long`, `none`, `visa`), `step=create|open|quick` for `welcome`, and `sheet=` (`places` in A, `hub` and `gen` in B).

## A, Clear places

**Idea:** the drawer, the filter dialog and the overflow menu become one navigation that looks the same everywhere and only changes width.

| | Phone | Tablet | Desktop |
| --- | --- | --- | --- |
| Main navigation | Bottom bar: Entries, Codes, Generator, Settings | Labeled rail | Side panel, 264 wide |
| Vaults and groups | Tap the title, for example "Personal" | Logo opens vaults, Groups opens the tree | Always visible |
| Search | Field above the list | Field above the list | Field above the list, Ctrl/Cmd+F |
| New entry | Labeled "New" button | Top of the rail | Top of the side panel |
| Lock | Top right | Rail | Next to the vault name |
| Panes | 1 | 2 | 3 |

- **Groups are places.** Tapping one goes there. Subgroups are listed first, then the entries of that group.
- **Rows:** tap opens the entry. Copy password is always visible, copy code only if there is one. Username appears on hover and on the selected row. Right click, long press and swipe are extras.
- **Entry:** a read view. Username, password and code share one block with labeled Copy buttons. All other fields follow as plain lines, file details come last.
- **Edit:** a separate form in the same pane with Cancel and Save.
- **Notices:** one quiet line under the search field, one at a time, never during search. Setup that is still open shows a dot in Settings.

## B, One bar, one key

**Idea:** the common job is find, copy, leave. So search is the home, and the best hit is already open.

| | Phone | Tablet | Desktop |
| --- | --- | --- | --- |
| The bar | Bottom, in thumb reach, above the keyboard | Top | Top, centered field |
| Groups | Path plus the next level, as a line that scrolls | Same line | Same line |
| Everything else | Behind the key in the bar | Same, plus New, Generate, Lock in the bar | Same |
| List | Rows that unfold in place | List and details | Table and details |
| Lock | Top right | In the bar | In the bar |

- **The key:** the logo has three bands, and an entry has three things people copy. Username is the bow, password the blade, code the lower bow. The position never changes, so the hand learns it. Without a code, the third band is the website.
- **Unfold:** on a phone, tapping a row turns it into the key. Copying needs no page change. In search the first hit is always unfolded, and Enter copies its password.
- **The bar finds more than entries:** groups ("Servers in Work") and commands ("Generate a password", "Lock").
- **The chosen group is a token in the field**, so the scope of a search is always visible.
- **Status lives in the bar:** what was copied, "Clear now", and a line that shrinks until the clipboard is cleared.
- **Unlock and first run use the same key:** vault, password, key file; or create, open, look around.
- **Type rule:** what you can copy is monospaced, everything else is Inter.
- **Notices:** a dot on the key and a "To set up" section behind it. Nothing sits above the list.

## Decisions shared by both

1. **Read and edit are separate** (U2). Leaving an edit with changes always asks. The draft survives resizing (tested in both mocks).
2. **Copy is confirmed** with the time until clearing: 45 seconds, adjustable, can be turned off.
3. **A wrong password stays in the field**, with a message below it.
4. **Creating a vault asks for the password twice**, names the strength in words and says that nobody can reset it. The next step offers fingerprint and lock timing.
5. **Weak and reused passwords** are flagged on the entry with "Change password", and collected under "To fix". Checked on the device only.
6. **Locations have names**, such as "This device, Downloads folder". The raw address goes into the vault's details.
7. **Shortcuts stay:** Ctrl/Cmd with F, C, B, T, G, U, O. New: E edit, L lock, N new entry. Ctrl+N moves down the list today, so that alias has to go.
8. **Favorites** use the KDBX tag field, which `kdbx` already exposes, so they sync. "Last used" stays on the device and can be turned off.

**Where I disagree with section 7 of the guidelines**

- B has no side panel and no bottom navigation. It has too few real destinations, and the bar covers them.
- B colors the bar with the brand color, although Apple advises against that. A solid bar is the cheapest way to look the same on six platforms.
- B copies on click with a mouse too, but only on the key. Below it, every value has a visible copy button.
- B's corners are 4 to 6 instead of 8 to 12, to match the logo.

## Usability problems

| | A | B |
| --- | --- | --- |
| Solved | U1-U6, U8-U22, U24-U28, U30, U31 | U1-U6, U8-U22, U24-U28, U30, U31 |
| Partly | U7: no fast scroller. U23: hover and no stray back arrow, but pane resizing is not in the mock | U7: also no letters between entries. U23: same as A |
| Open | U29: 200% text is a rule here, not tested | U29: same, and riskier because of the key's shape |

- **U10:** showing several groups at once is gone. The search filter could take several groups later.
- **U11:** one tree remains. Managing groups should be an edit mode of that tree, which is not drawn.
- **U24:** two panes start at 840, so a phone in landscape keeps one pane.
- D1 to D4 are bugs and should be fixed first, independent of this. Decision 1 and the shared state in step 2 below keep D1 and D2 from coming back.

## Color

Computed with the WCAG formula. Text pairs used in the mocks reach at least 4.5:1, control borders at least 3:1.

| Role | A light | A dark | B light | B dark |
| --- | --- | --- | --- | --- |
| Background | `#FFFFFF` | `#14151E` | `#FFFFFF` | `#10111D` |
| Panel | `#F2F3FA` | `#1C1E2A` | `#EEEFFA` | `#191B2C` |
| Text (on background) | `#1B1D2E` 16.6 | `#E7E8F3` 14.9 | `#181A33` 17.0 | `#E9EAF6` 15.7 |
| Secondary text (on panel) | `#585B73` 6.0 | `#A9ACC3` 7.4 | `#565A78` 5.9 | `#A7ABC9` 7.5 |
| Primary (on background) | `#4A52AE` 6.8 | `#B7BDFB` 10.1 | `#4C55B4` 6.4 | `#A9B1FA` 9.3 |
| Text on primary | `#FFFFFF` 6.8 | `#1E2466` 7.8 | `#FFFFFF` 6.4 | `#14163A` 8.6 |
| Selection | `#E0E3FB` | `#333A74` | `#DDE0FA` | `#2B3060` |
| Control border (on panel) | `#8387A0` 3.2 | `#767A96` 3.9 | `#8286A6` 3.1 | `#7378A0` 4.0 |
| Error (on background) | `#B3261E` 6.5 | `#FFB4AB` 10.7 | `#B3261E` 6.5 | `#FFB4AB` 11.0 |
| Warning on its fill | `#7A4300` / `#FFEFD9` 7.1 | `#F6BC78` / `#382A17` 8.2 | `#7A4300` / `#FFEFD9` 7.1 | `#F6BC78` / `#352817` 8.4 |

**B's key and bar, the same in light and dark:**

| Part | Fill | Text | Contrast |
| --- | --- | --- | --- |
| Username | `#626BC6` | `#FFFFFF` | 4.7 |
| Password | `#8A93EE` | `#14163A` | 6.2 |
| Code | `#6B6F99` | `#FFFFFF` | 4.8 |
| Bar | `#23264F` | `#FFFFFF` | 14.4 |

- The three key colors are exactly the logo's. The password band has only 2.9:1 against white, so its dark Copy button and text mark the control, not the fill.
- Vault color is an accent only: a small mark next to the vault name.

## Type, shape, icons, tone

| | A | B |
| --- | --- | --- |
| Fonts | Inter 400, 500, 700. JetBrains Mono for passwords and codes | Same fonts. Mono for every value |
| Sizes | Title 26 / 22, row 16 / 15, value 17 / 16, label 13, smallest 12 | Title 27 / 23, row 17 / 15, value 18, label 13, smallest 12 |
| Corners | Controls 10-12, blocks 14-16, sheets 24 | Controls 4-6, sheets 10-12, tiles in the shape of the key's bow |
| Icons | One outline set, round ends | One outline set, square ends |

- Both fonts already ship with the app under the Open Font License. The mocks embed a subset. Both cover Cyrillic.
- The mock icons were drawn for this. In the app, use one open set instead of today's two, for example Material Symbols or Lucide.
- Tone: short, direct, no exclamation marks. "Vault", not "file" or "database". Say what happens next: "Change it on the website first, then here."

## What is hard in Flutter

- **Both:** a scaffold with one, two and three panes that keeps selection, scroll position, search and draft at every width. This is the largest single piece, and it fixes D2 properly.
- **Both:** the split of `entry_details.dart` into a read and an edit view.
- **Both:** clipboard clearing and the sensitive flag need native code on each platform.
- **A:** the group tree and the labeled rail are custom widgets. `NavigationRail` takes only a flat list.
- **B, the key:** a `CustomClipper` per band. Focus rings, ripples, semantics and 200% text have to follow the shape. The bands grow in the mock, but only long values were tested.
- **B, the table:** columns, sorting and keyboard selection, built from slivers for large vaults.
- **B, the bar:** keyboard insets, back handling and unfolding rows without jumps.
- B's bar could later merge with the window title bar on desktop. That needs a plugin and is not planned here.

## Rollout

1. Fix D1 to D4. Mark copied secrets as sensitive and clear them.
2. Move to `material_ui`. Add the color, type and shape tokens. The app gets its own color for the first time (U25, U26).
3. New scaffold with breakpoints 600, 840 and 1200, and shared state.
4. Entry: read view with visible copy, then the edit form. This brings the largest daily gain (U1 to U5).
5. Navigation: side panel, rail, bottom bar, groups as places. Remove the drawer, the filter dialog and the long menu.
6. List: row actions, favorites, sorting, notices. Search: filters and scope.
7. Unlock, create, open, settings.
8. Generator with words, "To fix", codes view.

Steps 1, 2 and 4 are useful on their own and can ship before the navigation changes. For B, steps 5 and 6 become the bar, unfolding rows and the table, and have to ship together.

## Risks

- **A** looks more conventional. Without the key it is tidy, but not memorable.
- **A** has four tabs on the phone. If few people use Codes or Generator, two of them waste space. Decide after a few user tests, analytics should not be extended for this.
- **B** hides settings and vaults behind the logo. The dot and labels help, but new users may not find them.
- **B** shows one level of groups. With 40 groups the line gets long, and people who navigate by tree will miss it.
- **B** opens the last used entry in the list. That shows a site name and username to anyone looking. It needs a setting.
- **B's** key may feel decorative to some. Test it with five people before building more than the entry view.
- **Both** move things that long-time users know. Release notes should show where groups, lock and vaults went.

## Recommendation

**A as the structure, with B's key as the entry view.**

- A's tree suits KeePass vaults with many nested groups, which B handles worst.
- A ships in steps. B's navigation has to arrive at once, which is risky for one maintainer.
- The key is B's strongest idea and does not depend on its navigation. It replaces A's username, password and code block, which holds the same three things, so it fits into step 4.
- Also take from B: the first hit is selected and Enter copies its password, groups and commands in search results, and monospaced values.
- Left out: the bottom bar, the table and unfolding rows. The table could return later as an option for wide windows.

**Decisions needed:** the key as the entry view, yes or no; four tabs or three on the phone; "last used" on or off by default.

## Checked and not checked

- Checked in headless Chrome: seven screens, three sizes, both themes, German text on all screens, and scripted clicks for unlock, copy, reveal, edit, discard, save, groups, search and keyboard.
- Not checked: Russian text, 200% text, widths other than the three, screen readers, real phones, other browsers, other people.
