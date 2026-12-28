# AuthPass redesign: two directions

Mocks: [variant-a.html](variant-a.html) (evolution) and [variant-b.html](variant-b.html) (bold). Both are single files without network requests. The bar on top switches screen, size and theme. The same state works as a URL, for example `variant-a.html#screen=entry&size=phone&theme=dark`. Add `&bar=0` to hide the bar.

Useful extra parameters: `entry=stadt` (long title), `entry=noname`, `entry=ikea` (weak password), `entry=visa` (custom fields only), `group=work`, `q=reco`, `reveal=pw`, `copied=pw`, `panel=1` (A), `step=create` or `step=open` (welcome), `sec=vault` (settings), `wrong=1` (unlock).

## The two ideas in one paragraph each

**A, "Keyline" (evolution).** The app keeps its model: a vault holds groups, a group holds entries, an entry opens next to the list. What changes is that everything hidden becomes visible. The drawer turns into a side panel with the vault, a group tree you tap to navigate, the generator, settings and Lock. The entry opens as a read view with a copy button on every field, and editing is a separate mode. The look is today's AuthPass, cleaned up: indigo, white surfaces, rounded tiles.

**B, "Keyring" (bold).** The app is organized by job instead of by folder. Four destinations: Logins, Codes, Generator, Settings. Groups stop being navigation and become filter chips above the list. Search is a command field that also runs actions (lock, generate, new). On phones search and navigation sit in one dock at the bottom, in reach of the thumb. An entry starts with three large copy tiles. The identity is stronger: a dark "ink" navigation band in both themes, a brass accent for codes and confirmations, and tiles cut in the shape of the key head from the logo.

## Navigation compared

| | A | B |
| --- | --- | --- |
| Phone | Top bar with group title and Lock, search field below it, "New" button floating. Menu button opens the side panel | No top bar. Bottom dock: search field and "+", below it Logins, Codes, Generator, Settings. Vault switch and Lock at the top |
| Tablet (840 to 1199) | Icon rail (Entries, Favourites, Codes, Groups, Generator, Settings, Lock), list 360, entry | Ink rail (Logins, Codes, Generator, Settings, Lock), top bar with vault switch, search and "New login", list 360, entry |
| Desktop (1200 and up) | Side panel 264 with the group tree, list 412, entry. The panel collapses to the rail | Same as tablet with a 412 list. No tree |
| Groups | Tree in the panel. Tap goes there. Counts per group | Chips above the list. Choosing "Work" shows "All, Work, Servers" |
| Search | Above the list, filters the list in place. Scope chips while searching | One global field: top center on large screens (Ctrl/Cmd+K), bottom dock on phones. Finds logins and commands |
| Codes | A filter in the panel, and a code button on each row | A destination of its own with large codes and one shared countdown |
| Settings | One page with sections, section list on the left from 840 | Categories as a list, one category as the detail. Starts with a setup checklist |
| Lock | In the phone top bar, at the bottom of panel and rail, Ctrl/Cmd+L | Top right on phones, bottom of the rail, a command, Ctrl/Cmd+L |
| Edit | Replaces the read view in the same pane | Full screen on phones, a dialog over the app from 840 |

## Decisions that both directions share

1. **Read view first, edit is a mode.** Opening an entry never puts a cursor in a field. Edit has Cancel and Save, shows "Not saved" after the first change, and asks before discarding. This removes the cause of U2 and makes D1 and D2 visible when they happen.
2. **Copy is visible everywhere.** Rows show at most two actions: copy password, and copy code when the entry has one. Every field in the entry has a copy button. On touch the whole field row also copies. With a mouse a click selects text and only the button copies (guidelines 7.2).
3. **Copy confirms and says when the clipboard clears.** "Password copied. Clipboard clears in 45 s." The button turns into a check mark for a moment. The message is a status region for screen readers.
4. **Secrets are masked with a fixed number of dots** and revealed in place, in JetBrains Mono, with digits and symbols colored (both colors pass 4.5:1). Reveal never selects or focuses.
5. **One-time code:** grouped digits, tabular figures, a countdown as number plus shape. The last five seconds turn red in A. B shows a bar that empties.
6. **Credentials first, metadata last.** Group path is one line under the title, dates are a footer line.
7. **Unlock:** a full-width Unlock button directly under the field, so the keyboard cannot cover it. A wrong password keeps the text and the focus, and the error says what to check. The file location reads "On this device · Downloads / authpass-ux-demo.kdbx", never a `content://` address.
8. **Create vault:** password twice, a strength meter with words, the sentence that nobody can reset it, and the biometric option right there (SOUPS 2025: people never found it later).
9. **First run:** "Open my vault" and "Create a new vault" as two equal choices. Storage places are a plain list with the device first and AuthPass Cloud as one option among others.
10. **Letter tiles** replace the green key for entries without an icon. Website icons stay as an option.
11. **Widths are capped.** Forms 440 to 460, entry column 680, settings 720.

## Where they differ, and why

| Topic | A | B | Reason |
| --- | --- | --- | --- |
| Group model | Tree, as KeePass users know it | Filter chips | A fits deep trees. B is faster for flat vaults and frees the side for destinations |
| Top fields | One list of rows | Username, password and code as large tiles, the rest as rows | B makes the most common job one obvious tap. It costs height on phones |
| Notices | One slim notice above the list, one at a time, hidden while searching | No banners. A badge on Settings and a checklist there | A keeps the backup warning in sight. B keeps the list clean and risks that the warning is ignored |
| Phone search | Top | Bottom | Guidelines 7.2 leave this open. B follows the iPhone rule (reach), A follows Material and today's habit |
| Search and navigation bar together | Not needed | Dock holds both | Material says not to pair a toolbar with a navigation bar. I disagree for B: they form one block, and search is the primary job |
| Selected row | Tinted fill with a bar | Outline | B keeps tints for the ink and brass elements |

I also disagree with one line of guidelines 7.2 in both directions: a rail on tablets hides groups again (U21). A answers with a "Groups" rail item that opens the panel. B answers with chips that are always visible.

## Usability problems covered

| | A | B |
| --- | --- | --- |
| Solved | U1 to U6, U8 to U10, U12 to U15, U17, U19 to U22, U25 to U28, U30 | The same, plus U7 fully (Codes view, recents in search) |
| Partly | U7: favourites, sort control and code buttons, but recents only in the empty search. U11: one tree for navigation, "Manage groups" moves to Settings and context menus, not drawn. U16: no minimum length rule drawn. U18: recent vaults are in the vault switch, not drawn on the first screen. U23: no hover actions needed, back arrow only on phones, panes are not resizable in the mock. U29: label above value removes the icon overlap, not tested at 200% | U11, U16, U18, U23, U29 as in A |
| Open | U24 (a phone in landscape is 832 wide and gets one pane under the 840 rule, not drawn). U31 (generator not drawn). D1 to D4 are code defects | Same. In addition, deep group trees are weaker than today |

## Identity

**Tone of voice, both:** short sentences, sentence case, verbs on buttons ("Unlock", "Back up", "Choose storage"). Say what happens and what to do ("That password does not open this vault. Check Caps Lock and try again."). "Vault" for a file, "entry" in A and "login" in B for an item, "one-time code" instead of token.

**Type, both:** Inter (SIL OFL) for text and JetBrains Mono (SIL OFL) for secrets and codes. Both are already in `assets/fonts`, so nothing new ships. Inter needs the 600 weight added. Sizes: body 16 on phones and 14 on desktop, labels 12.5, titles 20 to 28. B uses weight 800 with tight spacing for titles. The mocks name these fonts and fall back to system fonts when they are not installed.

**Icons, both:** one outline family at one stroke weight. I recommend Material Symbols Rounded (Apache 2.0), weight 400. The icons in the mocks are simple stand-ins drawn for this purpose. No emoji.

**Shape:** A uses 8 for controls, 12 for rows and cards, 20 for dialogs, and rounded square tiles. B uses 6, 10 and 14, and pentagon tiles that repeat the key head.

### Color tokens, A

| Role | Light | Dark | Contrast light / dark |
| --- | --- | --- | --- |
| Background | #F4F5F9 | #111218 | |
| Surface | #FFFFFF | #1A1B23 | |
| Sunken (search field) | #ECEEF5 | #22232D | |
| Text | #1A1B25 | #E7E7EF | 17.1 / 13.9 on surface |
| Secondary text | #555869 | #A8AABC | 7.0 / 7.5 on surface, 6.1 / 6.8 on sunken |
| Primary | #4850B5 | #AEB4F6 | 6.8 / 8.7 on surface |
| On primary | #FFFFFF | #171C66 | 6.8 / 7.6 |
| Primary container, text on it | #E3E5F8, #2A3190 | #2D3270, #DDE0FF | 8.7 / 9.0 |
| Outline (field borders, switches) | #858899 | #7C7F94 | 3.5 / 4.3 on surface, 3.0 / 4.0 on sunken |
| Success, error, warning | #18704A, #B3261E, #8A4B00 | #7FD6A8, #FFB4AB, #F0BD72 | 6.1, 6.5, 6.8 / 9.9, 10.1, 10.0 |
| Warning container | #FFF1DC | #3A2A10 | text on it 15.4 / 11.2 |
| Brand (logo, large shapes only) | #626BC6 | #8A93EE | 4.7 / 6.1, not for small text on the grey background (4.3) |

The logo indigo #626BC6 is too light for small text on the app background, so the primary is one step darker from the same family.

### Color tokens, B

| Role | Light | Dark | Contrast light / dark |
| --- | --- | --- | --- |
| Background (warm paper) | #F6F4EE | #0E0F1E | |
| Surface | #FFFFFF | #17182C | |
| Text | #15162A | #ECECF6 | 16.2 / 16.2 on background |
| Secondary text | #55566A | #A9ABC4 | 6.5 / 8.4 on background |
| Primary | #3A42A8 | #AEB4F6 | 7.6 / 9.6 on background |
| Outline | #84857F | #7B7E99 | 3.4 / 4.8 on background |
| Ink (rail, dock, password tile) | #191A38 | #1D1F42 | text on it #F1F1FA 15.0 / 14.1, secondary #B3B6D6 8.5 / 8.0 |
| Brass (code tile, selected mark, "+") | #F2B33D | #F2B33D | text on it #231700 9.5. On ink 9.1. Never used as text on light surfaces (1.9) |

Letter tiles use one formula for all hues. The worst case is 4.85:1 in light and 7.35:1 in dark. The per-vault color is a small mark next to the vault name. White on the default teal needed a darker teal (#0B766C, 5.5:1).

## What is hard in Flutter

| Piece | A | B |
| --- | --- | --- |
| List-detail scaffold that keeps state across breakpoints (fixes D2) | Needed | Needed |
| Side panel with a group tree, collapsible to a rail | Custom widget, medium | Not needed |
| Rail | `NavigationRail` works | Custom (ink band, badge), small |
| Bottom dock with search and tabs, above the keyboard | Not needed | Custom, medium. Needs care with insets, the Android back gesture and focus |
| Read view and edit view as separate widgets | Large: `entry_details.dart` is one form today | The same |
| Quick copy tiles | Not needed | Small |
| Command search | Not needed | Medium: a registry of commands with shortcuts |
| Chips with drill-down | Not needed | Small, but needs a fallback for long lists |
| Pentagon tiles | Not needed | Small: one `ShapeBorder` |
| Edit as a dialog from 840 | Not needed | Small, and it separates edit state from the pane layout |
| Theme | `ColorScheme` with fixed roles, medium | The same plus the ink and brass extension |

Both need the move to `material_ui` first (audit, constraints). Neither depends on Expressive components that Flutter lacks.

## Rollout

**A can ship in six releases, each useful alone:**
1. Theme: color roles, type, one icon family, shapes. Fixes U25 to U28. No structure changes.
2. Unlock, create and first run: capped widths, button under the field, readable locations (U14 to U20).
3. Copy buttons in rows and fields, the confirmation with the clearing time, clipboard clearing (U1, issue 467).
4. Read view and edit mode (U2 to U5, U12), together with the D1 and D2 fixes.
5. Side panel, rail and group navigation; the overflow menu disappears (U9 to U13, U21).
6. Settings in sections, search scopes, favourites, sorting, one notice at a time (U6 to U8, U30).

**B needs steps 1 to 4 as well**, then one large release that replaces navigation, list header, search and settings at once. Shipping the dock without the destinations, or the chips next to the old drawer, makes no sense.

## Risks

- **A:** it may read as a tidy-up and not as a new product. The tree in a panel is still a file manager model that new users do not need. On tablets groups are one tap away, not zero.
- **B:** KeePass users with deep trees lose the overview. Chips do not scale past about 12 groups without a "More" picker, and that picker is the tree again. A bottom search field is unusual on Android. Without banners the backup warning depends on a badge. The ink and brass identity is a brand change that also touches the website and the store listings.
- **Both:** letter tiles next to real website icons can look uneven. Favourites need a storage convention in KDBX (a tag, as other KeePass apps do). Translations: the mocks use English only. Labels sit above values and buttons wrap, but German and Russian were not rendered.

## Recommendation

**Build A, and take three things from B.**

A solves the high-severity problems, keeps the model that KeePass users rely on, and ships in steps that one maintainer can finish. B is the better product for someone with 40 logins and no folders, but it bets the release on one large change and on a group model that the current audience may reject.

Take from B:
1. **The Codes view.** In A it is a filter, and it can use B's layout with large digits and one countdown.
2. **The setup checklist in Settings**, in addition to A's single notice. The notice then links to it.
3. **Commands in search**, later. It costs little once shortcuts are registered in one place.

The quick copy tiles are worth a test with users before deciding. They are the clearest answer to "copy and leave", but they take a third of a phone screen.

A cheaper way to decide between the group models than building both: ship A's step 5 with the tree, and count in the opt-in analytics how many vaults have more than one group level. If most are flat, B's chips become the default for small vaults.

## Not done or not verified

- Generator, AuthPass Cloud, autofill popup, passkeys, manage groups, attachments preview, history and move dialogs are not drawn.
- Mocks are HTML. Nothing was built in Flutter, and motion is not designed.
- Checked by screenshot: every screen at 390 x 844, 1024 x 768 and 1440 x 900 in light and dark, in headless Chrome. An automated run clicked through open, reveal, copy, edit, discard, save, group switch, search, settings and unlock in all three sizes, checked that nothing overflows the frame, and measured 48 px touch targets on the phone screens.
- Not checked: 320 and 360 px widths, 200% text, right-to-left, translated strings, screen readers, real devices, phone landscape.
- B's `codes` screen is an extra screen beyond the seven required names.
