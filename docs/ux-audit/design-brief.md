# Design brief: one modern AuthPass UI for every platform

You are a senior product designer. Propose two distinct directions for the AuthPass redesign.

## Read first

1. `audit.md`: how the app works, defects D1-D4, usability problems U1-U31, constraints.
2. `guidelines.md`: platform rules with sources. Section 7 has the shared rules.
3. Screenshots, listed on the [plan page](https://claude.ai/artifact/CWdp9RDRQbyKP15XYGQzfk). View at least `android/08`, `09`, `12`, `16`, `06`, `24`, `34` and `web/01`, `08`, `09`, `10`, `13`.
4. The logo in `../../_docs/authpass-logo.svg` and the current theme in `../../authpass/lib/theme.dart`.

Read app code where you need facts. Do not change it.

## Goal

One Flutter UI for Android, iOS, macOS, Windows, Linux and web that feels at home everywhere and is recognizably AuthPass. The most common job is: find a login, copy the password or code, leave.

## Two directions

- **A, evolution:** keeps the current structure recognizable, and can ship in steps.
- **B, bold:** rethinks structure and identity. Still buildable in Flutter by one maintainer.

They must differ in navigation and information architecture, not only in color. You may disagree with section 7 of the guidelines if you say why.

## Decide in each direction

- Navigation on phone, tablet and desktop: vaults, groups, search, codes, generator, settings, lock
- List rows and their actions for touch, mouse and keyboard
- Entry read view and edit view, one-time codes, custom fields, notes, attachments
- Unlock, first run, creating a vault, opening an existing one
- Where notices such as backup and autofill setup go
- Identity: color roles for light and dark with hex values and contrast, type (openly licensed fonts), shape, icons, tone of voice

## Deliverables, in your own folder only

- `variant-a.html` and `variant-b.html`: self-contained, no network requests, no external fonts or images. Inline CSS, JS and SVG.
  - A small control bar outside the mock to switch screen, size (phone 390 x 844, tablet 1024 x 768, desktop 1440 x 900) and light or dark. Also accept `#screen=list&size=phone&theme=light` in the URL, so states can be screenshotted.
  - Screens, with exactly these names: `unlock`, `list`, `search`, `entry`, `edit`, `settings`, `welcome`. Every screen works in all three sizes and both themes.
  - Clickable where it explains the design: open an entry, reveal, copy with confirmation, switch group, edit.
  - Synthetic data like the audit's demo vault. Include an entry with a very long title, one without a title, nested groups, a code, custom fields and notes. Draw simple letter tiles, not real company logos.
- `proposal.md`, at most 200 lines: the idea of each direction, key decisions with reasons, which U numbers each one solves and which it leaves open, color and type tokens, what is hard in Flutter, rollout in steps, risks, and which direction you recommend.

## Quality bar

- It should look like a finished product. Avoid the generic template look: purple gradients, a card around everything, pill badges everywhere, decorative statistics.
- Text contrast at least 4.5:1, controls 3:1. Compute it. Touch targets 48.
- Leave room for German and Russian text.
- Take screenshots of your screens, look at them, and fix what is wrong before you finish.
