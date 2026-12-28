# AuthPass colors: "Indigo in order"

Chosen by Herbert on 25 December 2026 as the color basis for the redesign. Comparison with the other palettes: [brand/index.html](brand/index.html), also [as a page](https://claude.ai/artifact/RrwntXwcUguDc3UCa8dyaW).

The idea: one indigo in clear steps, with separate shades for light and dark mode. The grey band of the old logo is replaced by a deep indigo.

## App roles

Names in the first column follow Flutter's `ColorScheme` where one fits. Contrast is WCAG 2.2, computed.

| Role | Light | Dark | Contrast light / dark |
| --- | --- | --- | --- |
| `surface` (background) | `#FFFFFF` | `#12131F` | |
| `surfaceContainer` (panels, fields, navigation) | `#EFF0FC` | `#1C1E30` | |
| `onSurface` (text) | `#181A33` | `#E9EAF6` | 17.0 / 15.4 |
| `onSurfaceVariant` (secondary text) | `#565A78` | `#A9ADCB` | 5.9 / 7.5 on panels |
| `primary` (buttons, links, focus) | `#4A52AE` | `#B4BBFB` | 6.0 / 9.0 on panels |
| `onPrimary` | `#FFFFFF` | `#1A1E55` | 6.8 / 8.4 |
| `primaryContainer` (selected row) | `#DDE0FA` | `#2F3568` | |
| `onPrimaryContainer` | `#252B78` | `#E3E6FF` | 9.5 / 9.3 |
| `outline` (field and control borders) | `#8286A6` | `#7378A0` | 3.1 / 3.9 on panels |
| `outlineVariant` (dividers) | `#DDDFEE` | `#2D3049` | decoration only |
| `error` | `#B3261E` | `#FFB4AB` | 5.8 / 9.7 on panels |
| `onError` | `#FFFFFF` | `#561E19` | 6.5 / 7.8 |
| Success (own role) | `#1C6B43` | `#8ED8AE` | 5.7 / 9.9 on panels |
| Text on success (own role) | `#FFFFFF` | `#0F3320` | 6.5 / 8.3 |
| Warning text on its fill (own role) | `#7A4300` on `#FFEFD9` | `#F6BC78` on `#382A17` | 7.1 / 8.2 |
| Search match, text on its fill (own role) | `#2B2200` on `#FFE08A` | `#FFF3C4` on `#6B5A12` | 12.2 / 6.1 |

## The three bands

Used by the logo, and by the entry view if the key design is built. Top is the username, middle the password, bottom the one-time code.

| Band | Light | Text on it | Dark | Text on it | App icon on `#20245C` |
| --- | --- | --- | --- | --- | --- |
| Top | `#626BC6` | `#FFFFFF` 4.7 | `#7780DE` | `#0C0E2A` 5.3 | `#8790F0` |
| Middle | `#9AA3F5` | `#14163A` 7.4 | `#B4BBFB` | `#14163A` 9.5 | `#CDD2FF` |
| Bottom | `#3B4292` | `#FFFFFF` 8.8 | `#545CB4` | `#FFFFFF` 5.9 | `#6871DA` |

## Rules

- `#626BC6` stays the brand color of the logo. It is not a text or link color any more: it has only 4.0:1 on today's dark background and 4.1:1 on light panels.
- The middle band has 2.4:1 against white. It never marks a control on its own, only together with dark text or a dark button.
- Teal and green are not used for one-time codes, because both reviewers read them as "success".
- A vault's own color is a small mark next to its name. It never colors text or icons.
- Color is never the only sign for a state.

## Notes for the app

- The values are in `authpass/lib/theme.dart`: `authPassColorScheme` for the roles of Material, and the extension `AuthPassColors` for success, warning and search match. They are fixed, because `ColorScheme.fromSeed` would shift them. The app and the Chrome pages use the same ones, and `authpass/test/theme_test.dart` checks their contrast.
- Roles which are not in the table above have derived values, for example the other container surfaces and `errorContainer`.
- Take colors from `Theme.of(context).colorScheme`. Text on `primary` is `onPrimary`, which is dark in the dark theme.
- `#626BC6` is `AuthPassTheme.logoColor` and also one of `defaultFileColors`. The file color must stay as it is, because it can be stored in people's settings.
- The icons of the group list, and the add button with several vaults, still have the color of the vault, because they have no other mark for it yet.
- The pages for setting up have the logo on `#20245C` (`AuthPassTheme.brandColor`) in both modes, with the bands of the app icon.
- The screens for unlocking have the light `primaryContainer` behind the key, and the normal surface in dark mode (`lockedSurface`).
- The app uses `material_ui` since [authpass/authpass#634](https://github.com/authpass/authpass/pull/634), so one theme can reach the app, the Chrome pages in `lib/browser/`, `flutter_speed_dial` and `badges`.
- Packages that still use the old library get only the color scheme, text theme, visual density and platform, through `OldMaterialBridge`. Component themes do not reach them. The bridge depends on a deprecated class, so replace or update these packages when a redesign step touches their screens: `percent_indicator` (entry), `filesystem_picker` (setup), `flutter_colorpicker` (settings). `flutter_linkify` (cloud mail) belongs to no step yet.
- High contrast mode is not defined yet.
- The app icon is the key on `#20245C`, with a simpler key at 32 px and below. The files are in [brand/](brand/README.md).
