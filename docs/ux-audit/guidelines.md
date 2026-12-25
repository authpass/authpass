# Platform guidelines and password manager UX: factual basis for the redesign

Checked on 2026-12-25. Every claim links to the page it came from, and the page itself was read unless marked otherwise. Text is paraphrased. Markers:

- **[inference]**: my conclusion from the sources, not something a source states.
- **[search only]**: seen in a search result, primary page not read.
- **[not confirmed]**: looked for, no primary source found.

Units: dp (Android), pt (Apple), epx (Windows) and Flutter logical pixels are treated as equivalent for layout. Section 8 has the unconfirmed items.

## 1. Material Design 3 and M3 Expressive

### 1.1 Window sizes

Material now calls these "breakpoints" (previously "window size classes"). The Android docs still use the old name with the same numbers ([M3 breakpoints](https://m3.material.io/foundations/layout/breakpoints/overview), [Android](https://developer.android.com/develop/ui/compose/layouts/adaptive/use-window-size-classes)).

| Class | Width | Panes | Navigation | Margins and pane gap |
| --- | --- | --- | --- | --- |
| Compact | < 600 | 1 | Navigation bar, or modal expanded rail | not checked |
| Medium | 600-839 | 1 recommended, 2 only for low density | Navigation bar or rail | [24 / 24](https://m3.material.io/foundations/layout/breakpoints/medium) |
| Expanded | 840-1199 | 2 recommended | Rail, collapsed or expanded | [24 / 24, fixed pane 360](https://m3.material.io/foundations/layout/breakpoints/expanded) |
| Large | 1200-1599 | 2 recommended | Rail, collapsed or expanded | [24 / 24, fixed pane 412](https://m3.material.io/foundations/layout/breakpoints/large-extra-large) |
| Extra-large | >= 1600 | up to 3 | Expanded rail fits best | same, side sheet max 400 |

- Height classes on Android: compact < 480, medium 480-899, expanded >= 900. A phone in landscape is compact height ([Android](https://developer.android.com/develop/ui/compose/layouts/adaptive/use-window-size-classes)).
- Two panes at medium width are discouraged for dense content. If used, split 50/50 and use a bottom bar, not a rail ([medium](https://m3.material.io/foundations/layout/breakpoints/medium)).
- On tablets held in landscape, the top 25% of the screen is hard to reach ([medium](https://m3.material.io/foundations/layout/breakpoints/medium)).
- Apps targeting Android 16 (API 36) are always resizable at smallest width >= 600dp. Orientation locks are ignored there, with a temporary opt-out ([Android](https://developer.android.com/develop/ui/compose/layouts/adaptive/app-orientation-aspect-ratio-resizability)).

### 1.2 Navigation: what is deprecated

| Component | Status since M3 Expressive | Replacement |
| --- | --- | --- |
| [Navigation drawer](https://m3.material.io/components/navigation-drawer/overview) | No longer recommended | Expanded navigation rail |
| [Baseline (tall) navigation bar](https://m3.material.io/components/navigation-bar/overview) | No longer recommended | Flexible navigation bar: shorter, horizontal items at medium |
| [Bottom app bar](https://m3.material.io/components/toolbars/overview) | No longer recommended | Docked toolbar |
| [Small FAB, surface-colored FAB](https://m3.material.io/components/floating-action-button/overview) | No longer recommended | FAB, medium FAB, large FAB |

- Navigation bar: 3-5 top-level destinations, always labeled, 1-2 word labels, never scrolling. Not for desktop. With fewer than three destinations use tabs ([guidelines](https://m3.material.io/components/navigation-bar/guidelines)).
- Navigation rail: 3-7 items when collapsed, on the leading edge, outside all panes. The collapsed rail should not be hidden. Never show rail and bar together ([guidelines](https://m3.material.io/components/navigation-rail/guidelines)).
- Expanded rail: opened from a menu icon, standard (beside content) or modal (over content). It may show secondary destinations that the collapsed rail hides ([guidelines](https://m3.material.io/components/navigation-rail/guidelines)). This is the M3 home for a long group or vault list **[inference]**.
- A FAB in a rail goes at the top, above the destinations ([guidelines](https://m3.material.io/components/navigation-rail/guidelines)).
- Lag: the Compose [drawer page](https://developer.android.com/develop/ui/compose/components/drawer) carries no deprecation note, so Google's two sites disagree in tone.

### 1.3 List-detail

- One pane below 840 (medium may use two), two panes from 840 up ([M3 list-detail](https://m3.material.io/foundations/layout/canonical-examples/list-detail)).
- Back button only in one-pane mode. Selected row state only in two-pane mode. Nothing selected in two-pane mode means a placeholder in the detail pane ([M3](https://m3.material.io/foundations/layout/canonical-examples/list-detail)).
- Resizing keeps state. Two panes to one: normally keep the detail visible. One to two: show both and mark the open item in the list ([Android](https://developer.android.com/develop/ui/compose/layouts/adaptive/canonical-layouts)).
- Detail views keep their scroll position when the user switches items ([M3](https://m3.material.io/foundations/layout/canonical-examples/list-detail)).

### 1.4 Search

- Persistent search app bar when search is the primary global function. Search bar inside a view for that view's content. Icon button only when search is secondary ([search](https://m3.material.io/components/search/guidelines)).
- Focused search is full screen in compact, docked (list below the bar) in medium and expanded ([search](https://m3.material.io/components/search/guidelines)).
- Search may show suggestions before typing and results while typing. Filter chips can narrow results. At most two trailing icons ([search](https://m3.material.io/components/search/guidelines)).

### 1.5 FAB, toolbars, lists

- FAB: the single most common or important action of a screen, persistent while scrolling ([FAB](https://m3.material.io/components/floating-action-button/overview)).
- Toolbars: page-level actions, docked or floating. Do not show one together with a navigation bar ([toolbars](https://m3.material.io/components/toolbars/overview)).
- Lists: expressive style since December 2025, standard or segmented, with stronger selection. Baseline row heights are 56, 72 or 88dp ([lists](https://m3.material.io/components/lists/overview)).

### 1.6 Shape, motion, type, color

- Corner scale has ten steps: 0, 4, 8, 12, 16, 20, 28, 32, 48, full. Products may remap a component to another step ([shape](https://m3.material.io/styles/shape/corner-radius-scale)).
- Motion uses springs instead of duration and easing. Two schemes exist: expressive (bouncy) and standard, which is meant for utilitarian products ([motion](https://m3.material.io/styles/motion/overview/how-it-works)).
- Type: 15 baseline plus 15 emphasized styles. Emphasized suits selected items, primary actions and headlines ([type](https://m3.material.io/styles/typography/type-scale-tokens)).
- Static color is recommended for products built for iOS. Dynamic color means the UI will not look the same on every device, and it adds user-controlled contrast ([schemes](https://m3.material.io/styles/color/choosing-a-scheme)). It needs Android 12+ ([Android](https://developer.android.com/develop/ui/compose/designsystems/material3)).

### 1.7 Sizes, contrast, desktop

- Touch targets 48 x 48dp with 8dp between them. Pointer targets 44 x 44dp ([M3 structure](https://m3.material.io/foundations/designing/structure), [Android](https://developer.android.com/develop/ui/compose/accessibility/api-defaults)).
- Contrast 4.5:1 for text, 3:1 for large text and for clustered control containers ([M3 contrast](https://m3.material.io/foundations/designing/color-contrast)).
- Desktop: denser layouts, more information, faster motion for small elements ([overview](https://m3.material.io/foundations/desktop/overview)). A single pane must be capped in width and centered ([layout](https://m3.material.io/foundations/desktop/layout)).
- Context menus open by secondary click, long press or an overflow icon. Hover may reveal actions but must not be the only way to reach them ([interaction](https://m3.material.io/foundations/desktop/interaction)).

## 2. Flutter 3.50

### 2.1 Decoupling

- The in-SDK Material and Cupertino libraries were frozen from 3.44. Standalone `material_ui` and `cupertino_ui` 1.0 arrived with 3.47. The in-SDK copies are **formally deprecated in 3.50** ([migration guide](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui), [3.50 post](https://flutter.dev/blog/whats-new-in-flutter-3-50)). Removal is planned without a date ([decoupling post](https://flutter.dev/blog/decoupling-material-cupertino)).
- `dart fix --apply --code=migrate_design_widgets` rewrites imports. A compatibility bridge passes theme and localizations to old packages, but not ancestors: an unmigrated `InkWell` or `ScaffoldMessenger.of` fails ([guide](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui)).
- New design work lands only in the standalone packages. So any M3 Expressive widget requires migrating first **[inference]**.
- AuthPass today: 56 imports of `flutter/material`, 5 of `material_ui`, lockfile at `material_ui` 1.11.1 as a transitive dependency (repository check).

### 2.2 M3 Expressive in `material_ui`

Latest version is 1.14.0 of 2026-12-14. Source: [changelog](https://pub.dev/packages/material_ui/changelog).

| Shipped | Version |
| --- | --- |
| `StyleVariant` enum (material3 / expressive) | 1.2.0 |
| Expressive `IconButton` | 1.5.0 |
| `MaterialShapes`, `RoundedPolygon`, shape morphing border | 1.8.0 |
| Expressive `ElevatedButton`, `Springs` motion tokens | 1.11.0 |
| Expressive `FilledButton`, `FilledButton.tonal`, `OutlinedButton` | 1.13.0 |
| Expressive `TextButton`, `FloatingActionButton`, `LoadingIndicator`, `Typography.material2025` with emphasized styles | 1.14.0 |

- These are opt-in. For example, the FAB switches through `FloatingActionButtonThemeData.variant` ([changelog](https://pub.dev/packages/material_ui/changelog)).
- Open pull requests: wavy progress indicator [#14140](https://github.com/flutter/packages/pull/14140), slider [#14138](https://github.com/flutter/packages/pull/14138), medium FAB [#13970](https://github.com/flutter/packages/pull/13970), extended FAB draft [#14065](https://github.com/flutter/packages/pull/14065).
- **Not in the changelog up to 1.14.0:** flexible navigation bar, expanded (wide) navigation rail, docked and floating toolbars, segmented lists, contained search. AuthPass would have to build these itself or use the baseline widgets **[inference from absence]**.
- Conflict: [m3.material.io](https://m3.material.io/develop/flutter) still says Expressive is unavailable on Flutter. The package changelog is newer and more specific. The [umbrella issue](https://github.com/flutter/flutter/issues/168813) is open and its header text dates from 2025.

### 2.3 Liquid Glass in `cupertino_ui`

- The team says official work on Liquid Glass is underway ([decoupling post](https://flutter.dev/blog/decoupling-material-cupertino)).
- The latest release, 1.1.8, contains no glass widgets ([changelog](https://pub.dev/packages/cupertino_ui/changelog)). Shaders and internal variants were merged into the repository in December 2026 ([#13971](https://github.com/flutter/packages/pull/13971), [#14092](https://github.com/flutter/packages/pull/14092)). No release date found.

### 2.4 Building blocks

- `SearchAnchor` offers full-screen and sized search views, close to M3 focused search ([API](https://api.flutter.dev/flutter/material/SearchAnchor-class.html)). Version 1.9.0 added external focus control for its bar, useful for Ctrl/Cmd+F ([changelog](https://pub.dev/packages/material_ui/changelog)).
- `NavigationRail` has an animated `extended` state ([API](https://api.flutter.dev/flutter/material/NavigationRail-class.html)). It takes a flat list of destinations, so a group tree needs a custom widget **[inference]**.
- `flutter_adaptive_scaffold` is [discontinued](https://pub.dev/packages/flutter_adaptive_scaffold). I found no official list-detail scaffold to replace it **[not confirmed that none exists]**.
- `PlatformMenuBar` renders the native menu bar and supports macOS out of the box only ([API](https://api.flutter.dev/flutter/widgets/PlatformMenuBar-class.html)).
- Desktop multi-window APIs are still experimental in 3.50 ([3.50 post](https://flutter.dev/blog/whats-new-in-flutter-3-50)).
- Default [visual density](https://api.flutter.dev/flutter/material/VisualDensity-class.html) is standard on mobile and [compact (-2)](https://api.flutter.dev/flutter/material/VisualDensity/compact-constant.html) on desktop. [Tap targets](https://api.flutter.dev/flutter/material/ThemeData/materialTapTargetSize.html) are padded on mobile and shrink-wrapped on desktop. Both follow the platform, not the input device, so touch laptops get the dense UI **[inference]**.
- `MediaQueryData` exposes `highContrast`, `boldText`, `disableAnimations` and, new in 3.50, `reduceMotion` ([API](https://api.flutter.dev/flutter/widgets/MediaQueryData-class.html), [3.50 post](https://flutter.dev/blog/whats-new-in-flutter-3-50)).

### 2.5 Official adaptive guidance

- Branch on window size (`MediaQuery.sizeOf`, `LayoutBuilder`), never on device type or orientation, and do not lock orientation ([best practices](https://docs.flutter.dev/ui/adaptive-responsive/best-practices)).
- Bottom bar below 600, rail from 600 ([general approach](https://docs.flutter.dev/ui/adaptive-responsive/general)).
- Solve touch first, then adjust density for mouse and add accelerators. Do not stretch text fields to full window width ([best practices](https://docs.flutter.dev/ui/adaptive-responsive/best-practices)).
- Behavior that belongs to the OS (scroll physics, text editing, back gestures, page transitions) adapts automatically on Android and iOS. App-level conventions are the app's choice ([platform adaptations](https://docs.flutter.dev/ui/adaptive-responsive/platform-adaptations)).
- Release checklist: 48 x 48 targets, 4.5:1 contrast, large text scales, screen reader pass, undo for important actions ([accessibility](https://docs.flutter.dev/ui/accessibility)).

## 3. Apple Human Interface Guidelines

Read through the data feed behind the HIG site. The pages carry change logs up to October 2026.

### 3.1 Liquid Glass

- Glass is for the control and navigation layer (tab bars, toolbars, sidebars). It does not belong in the content layer, and custom use should be sparing ([materials](https://developer.apple.com/design/human-interface-guidelines/materials)).
- Color on glass is reserved for emphasis such as a primary action ([color](https://developer.apple.com/design/human-interface-guidelines/color)).
- Express brand in the content layer, and avoid custom toolbar backgrounds and tinted controls ([toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)). I found no HIG rule that non-native apps must imitate glass.

### 3.2 Navigation and layout

- Tab bar: navigation only, never actions. Labeled, single words, few tabs, no overflow, always visible except under modals ([tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)).
- iPad: prefer a tab bar near the top that can convert to a sidebar, with five or fewer default tabs ([tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)).
- Sidebar: at most two levels. For deeper data, put a list between sidebar and detail. Let people hide it, but show it by default. On macOS nothing critical goes at the bottom ([sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars)).
- Split view: only in regular width. Keep the selection highlighted in every pane that leads to the detail. macOS dividers are 1pt and draggable. Give several ways to restore a hidden pane ([split views](https://developer.apple.com/design/human-interface-guidelines/split-views)).
- Layout follows size classes (compact or regular), not device or orientation, and functionality must not change with size ([layout](https://developer.apple.com/design/human-interface-guidelines/layout)).

### 3.3 Toolbars, search, sheets, settings

- Toolbar: at most about three groups. Back and sidebar toggle leading, primary action trailing, extra actions in a More menu. Titles under 15 characters and never the app name ([toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)).
- Search on iPhone: at the bottom if there is room, since it stays in reach. Search on iPad and Mac: trailing side of the toolbar, or above the list column when narrow ([search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields)).
- One clear search location, visible scope, broad scope by default, results while typing. Search history needs privacy care and a way to clear it ([searching](https://developer.apple.com/design/human-interface-guidelines/searching), [search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields)).
- Sheets: one at a time. Cancel leading, Done trailing. Swipe down dismisses, with a confirmation if there are unsaved changes. Long editing flows should use a full-screen view instead ([sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)).
- Settings: few options and good defaults, with task options placed in the task. On macOS open them from the App menu with Cmd+, and not from a toolbar button ([settings](https://developer.apple.com/design/human-interface-guidelines/settings)).
- Context menus are a shortcut only: every item must also exist in the main interface. Destructive items go last ([context menus](https://developer.apple.com/design/human-interface-guidelines/context-menus)).

### 3.4 macOS

- Menu order: App, File, Edit, Format, View, app-specific, Window, Help. Unavailable items are disabled, not hidden ([menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)). Every toolbar action also needs a menu command ([toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)).
- Standard shortcuts keep their meaning, such as Cmd+C, F, N, S and comma. Support Full Keyboard Access ([keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)).
- **New, 28 October 2026:** guidance for Macs with a touch display. Tap targets should be larger, while visual density stays the same for pointer use ([macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos)). Essential hover-only controls need a touch path and a context menu entry ([pointing devices](https://developer.apple.com/design/human-interface-guidelines/pointing-devices)).

### 3.5 Numbers

| | iOS / iPadOS | macOS |
| --- | --- | --- |
| Control size, default / minimum ([accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)) | 44 / 28 pt | 28 / 20 pt |
| Text size, default / minimum ([typography](https://developer.apple.com/design/human-interface-guidelines/typography)) | 17 / 11 pt | 13 / 10 pt |

- The buttons page asks for a hit region of at least 44 x 44pt in general ([buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)).
- Contrast 4.5:1 up to 17pt, 3:1 from 18pt or bold. Text should enlarge by at least 200%. Avoid controls that dismiss themselves on a timer ([accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)).

### 3.6 Minimum for a non-native app **[inference from the pages above]**

1. Edge swipe back on iOS, system scroll physics, safe areas.
2. Real macOS menu bar, Cmd shortcuts, Cmd+comma, resizable window, standard window controls.
3. System text size, light/dark, Increase Contrast and Reduce Motion.
4. Correct biometric names (Face ID, Touch ID). The same page advises against an in-app biometrics opt-in, which password managers commonly offer anyway ([managing accounts](https://developer.apple.com/design/human-interface-guidelines/managing-accounts)).
5. Cancel and Done where Apple users expect them, and swipe to dismiss sheets.

## 4. Windows 11 and Fluent 2

- Breakpoints: small up to 640, medium 641-1007, large 1008+ ([breakpoints](https://learn.microsoft.com/en-us/windows/apps/design/layout/screen-sizes-and-breakpoints-for-responsive-design)).
- `NavigationView` default: menu button only up to 640, icon-only pane 641-1007, expanded pane from 1008. Top navigation for 5 or fewer categories, left for 5-10. Two hierarchy levels are considered ideal ([NavigationView](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/navigationview)).
- List/details: stacked at 320-640, **side by side from 641** ([list/details](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/list-details)).
- Settings is the last item, pinned to the bottom of the navigation pane. The page has a maximum width of about 1000-1100px, and changes apply immediately ([settings](https://learn.microsoft.com/en-us/windows/apps/design/app-settings/guidelines-for-app-settings)).
- Command bar: ordered by importance, overflow into a "..." menu. About four primary commands fit at 320 epx. Top on large screens, bottom on handhelds ([command bar](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/command-bar)).
- Title bar: 32px, or 48px with a search box. Global search belongs centered in the title bar. Empty areas must drag the window, and a double-click maximizes it ([title bar](https://learn.microsoft.com/en-us/windows/apps/design/basics/titlebar-design)).
- Touch targets at least 40 x 40 epx, or 32 tall if at least 120 wide. For touch-optimized UI use 44 x 44 with 4 epx gaps ([touch](https://learn.microsoft.com/en-us/windows/apps/develop/input/touch-interactions)).
- Controls are touch-sized by default. A compact style exists for mouse and keyboard apps ([compact sizing](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/compact-sizing)).
- Item commands: everything in the context menu, plus accelerators per input: hover buttons (mouse), shortcuts (keyboard), swipe (touch) ([collection commanding](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/collection-commanding)).
- Keyboard: a tab stop for every actionable control, arrow keys inside groups, sensible initial focus, visible focus, access keys ([keyboard](https://learn.microsoft.com/en-us/windows/apps/develop/input/keyboard-interactions)). Show shortcuts in menus and tooltips. Conventions: Ctrl+E edit, Ctrl+N new, F2 rename ([accelerators](https://learn.microsoft.com/en-us/windows/apps/develop/input/keyboard-accelerators)).
- Mica is an opaque, wallpaper-tinted base layer behind long-lived windows. It falls back to a solid color in battery saver, with transparency off, or when the window is inactive ([Mica](https://learn.microsoft.com/en-us/windows/apps/design/style/mica)). So a solid background is a legitimate Windows look **[inference]**.
- Corners: 8px for windows, dialogs and flyouts, 4px for controls ([geometry](https://learn.microsoft.com/en-us/windows/apps/design/signature-experiences/geometry)). Text at least 12px regular or 14px semibold, in sentence case ([typography](https://learn.microsoft.com/en-us/windows/apps/design/signature-experiences/typography)). Sizes in multiples of 4 epx ([breakpoints](https://learn.microsoft.com/en-us/windows/apps/design/layout/screen-sizes-and-breakpoints-for-responsive-design)).
- Fluent 2 asks for WCAG AA contrast, reflow down to 320px and text zoom to 200% ([Fluent 2](https://fluent2.microsoft.design/accessibility)).

## 5. Accessibility baseline: WCAG 2.2 AA

Normative text: [WCAG 2.2](https://www.w3.org/TR/WCAG22/). For native apps, W3C has non-normative guidance, a Group Draft Note dated May 2025 ([WCAG2Mobile](https://www.w3.org/TR/wcag2mobile-22/)).

| Criterion | Requirement | Meaning for AuthPass **[inference]** |
| --- | --- | --- |
| 1.4.3 Contrast | 4.5:1, large text 3:1 | Also for secondary text, usernames and colored password characters |
| 1.4.11 Non-text contrast | 3:1 for controls, states and needed graphics | Field borders, focus ring, TOTP ring, strength meter |
| 1.4.4 / 1.4.10 | 200% text, reflow at 320px | No clipped rows; actions stay reachable |
| 1.4.13 Hover or focus content | Dismissible, hoverable, persistent | Tooltips and hover actions |
| 2.1.4 Character shortcuts | Can be turned off, remapped or focus-bound | No global single-letter shortcuts |
| 2.2.1 Timing | Turn off, adjust or extend limits | Auto-lock and clipboard delay need settings; warn if edits could be lost |
| 2.4.7 / 2.4.11 Focus | Visible and not fully hidden | Floating bars must not cover the focused row |
| 2.5.7 Dragging | Single-pointer alternative | Moving entries between groups needs "Move to..."; swipe needs a button |
| 2.5.8 Target size | 24 x 24 CSS px, or enough spacing | An absolute floor. Platform sizes are larger |
| 3.3.7 Redundant entry (A) | Do not ask twice in one process | Exception exists for security; still offer reveal |
| 3.3.8 Accessible authentication | No memory test without an alternative or help | See below |
| 4.1.3 Status messages | Announced without focus | "Password copied", "Saved", "Sync failed" |

- 3.3.8 treats remembering a password as a cognitive test. Pasting, password manager autofill and biometrics count as support or alternatives ([Understanding 3.3.8](https://www.w3.org/WAI/WCAG22/Understanding/accessible-authentication-minimum.html)).
- For the unlock screen: allow paste, allow platform autofill, offer reveal, offer biometrics and key files. Never require copying characters by hand **[inference]**. NIST likewise recommends allowing paste and offering to show the password ([SP 800-63B-4](https://pages.nist.gov/800-63-4/sp800-63b.html)).
- TOTP time limits can count as essential and be exempt from 2.2.1 ([Understanding 2.2.1](https://www.w3.org/WAI/WCAG22/Understanding/timing-adjustable.html)). Copying the code still removes transcription.
- WCAG's strict focus style is level AAA, but a good target: 2px perimeter with 3:1 change ([2.4.13](https://www.w3.org/TR/WCAG22/#focus-appearance)).

## 6. Password manager UX

### 6.1 Research

- **SOUPS 2025**, 37 novices, three-month 1Password license ([page](https://www.usenix.org/conference/soups2025/presentation/cabarcos), [PDF](https://www.usenix.org/system/files/soups2025-cabarcos.pdf)): first impressions dominate, and the primary password is the main early hurdle. Trust grows but perceived usability does not. Frequent primary password entry was among the top complaints, although biometrics and lock timing would have solved it, so onboarding failed to show them. Almost 80% had bad passwords and saw the health dashboard weekly without acting. The authors ask for actionable warnings, shown when a weak password is entered. Small, young, German sample.
- **SOUPS 2023** on setup ([PDF](https://usenix.org/system/files/soups2023-klivan.pdf)): users are driven by convenience more than security. Adding many accounts is tedious. Suggestions include guided additions, better imports, and clear security explanations.
- **SOUPS 2019**, 30 interviews ([page](https://www.usenix.org/conference/soups2019/presentation/pearman)): users of built-in managers want convenience, users of separate managers want security. Design for both.
- **CCS 2019**, four smartphone managers, 20 users each: barely acceptable SUS, with weaknesses in app integration, security, and guidance and interaction ([DOI](https://doi.org/10.1145/3319535.3354192)) **[search only]**.
- **2026 preprint** on VR managers ([arXiv](https://arxiv.org/abs/2612.11220)): missing or hard-to-find functions reduced effectiveness.
- No controlled study was found on list row actions, copy gestures, search-first design or KeePass-type apps against others. Section 6.2 is therefore convention, not evidence.

### 6.2 Product patterns

| Topic | What the products do |
| --- | --- |
| Row actions | Bitwarden: optional quick copy buttons per item ([settings](https://bitwarden.com/help/app-settings/)), or a copy icon that opens a menu; tapping a suggested item fills it ([autofill](https://bitwarden.com/help/auto-fill-browser/)). KeePassium: OTP button in the row reveals and copies ([OTP](https://support.keepassium.com/docs/one-time-passwords/)) |
| Tap to copy a field | Proton Pass on Android ([help](https://proton.me/support/use-pass-android)). KeePassium keeps it on iOS but **removed click-to-copy on macOS** in 2.6 (December 2026): text selection there, actions on right click ([2.6](https://keepassium.com/blog/2026/12/keepassium-2.6)). KeePassXC turned double-click copy off by default ([guide](https://keepassxc.org/docs/KeePassXC_UserGuide)) |
| Search first | 1Password Quick Access: global shortcut, suggestions by open app and frequent use, then type ([Quick Access](https://support.1password.com/quick-access/)). Bitwarden: suggestions section above all items ([autofill](https://bitwarden.com/help/auto-fill-browser/)) |
| TOTP | Proton shows a countdown ([2FA](https://proton.me/support/pass-2fa)). KeePassium shows a thin time line in the entry and hides codes in the list ([OTP](https://support.keepassium.com/docs/one-time-passwords/)). Bitwarden copies the TOTP after autofill by default ([autofill](https://bitwarden.com/help/auto-fill-browser/)) |
| View and edit | Separate read view with an Edit command in 1Password (Cmd/Ctrl+E, Esc cancels) ([shortcuts](https://support.1password.com/keyboard-shortcuts/)) and Apple Passwords ([iPhone guide](https://support.apple.com/guide/iphone/use-passwords-iphd18e98624/ios)). KeePassXC has a preview panel usable without opening the editor ([guide](https://keepassxc.org/docs/KeePassXC_UserGuide)) |
| Reveal | Holding Option reveals all secret fields for a moment: 1Password ([shortcuts](https://support.1password.com/keyboard-shortcuts/)), KeePassium 2.6 ([blog](https://keepassium.com/blog/2026/12/keepassium-2.6)). KeePassium also offers large type and a QR code |
| Unlock | 1Password: biometrics or device unlock, password again after a chosen time, and named presets with a preview ([auto-lock](https://support.1password.com/unlock-auto-lock/)) |
| Health | 1Password: dashboard plus banner on affected items ([Watchtower](https://support.1password.com/watchtower/)). Bitwarden: reports computed locally ([reports](https://bitwarden.com/help/reports/)). Proton: weak, reused, missing 2FA, and an exclusion list ([Pass Monitor](https://proton.me/support/how-to-use-pass-monitor)). Apple: Security section ([support](https://support.apple.com/en-us/120758)) |

### 6.3 Clipboard

| Product | Default clearing |
| --- | --- |
| KeePassXC | 10 seconds; idle lock setting 900 seconds ([source](https://github.com/keepassxreboot/keepassxc/blob/develop/src/core/Config.cpp)) |
| Proton Pass (Android) | 60 seconds, adjustable ([help](https://proton.me/support/use-pass-android)) |
| 1Password | 90 seconds, can be turned off ([help](https://support.1password.com/copy-passwords/)) |
| Bitwarden extension | 5 minutes ([help](https://bitwarden.com/help/auto-fill-browser/)) |

- Android: copied secrets must carry the sensitive flag, so the system preview hides them ([Android](https://developer.android.com/develop/ui/views/touch-and-input/copy-paste)).
- Windows: dedicated formats keep an item out of clipboard history and cloud sync ([Win32](https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-formats)).
- iOS: pasteboard items can [expire](https://developer.apple.com/documentation/uikit/uipasteboard/optionskey/expirationdate) and stay [local](https://developer.apple.com/documentation/uikit/uipasteboard/optionskey/localonly).

### 6.4 Copy shortcuts differ

| Action | 1Password ([source](https://support.1password.com/keyboard-shortcuts/)), Windows / Mac | KeePassXC ([source](https://keepassxc.org/docs/KeePassXC_UserGuide)) |
| --- | --- | --- |
| Copy username | Ctrl+C / Cmd+C | Ctrl+B |
| Copy password | Ctrl+Shift+C / Shift+Cmd+C | Ctrl+C |
| Copy TOTP | Ctrl+Alt+C / Opt+Cmd+C | Ctrl+T |
| Search / lock | Ctrl+F, Ctrl+Shift+L | Ctrl+F, Ctrl+L |

AuthPass users come from the KeePass family, so the KeePassXC set is the closer habit **[inference]**.

## 7. Where the platforms agree, where they conflict, and what one shared UI should do

### 7.1 Agreement

All of these are requirements, not style choices:

- Layout follows window width, not device type.
- List and detail side by side when there is room, stacked otherwise.
- Few top-level destinations with labels, and at most two hierarchy levels in side navigation (Apple, Microsoft).
- Context menus hold item actions, and nothing is available only on hover or only by swipe.
- Text contrast 4.5:1, non-text 3:1, text scaling to 200%.
- Few settings with good defaults.

### 7.2 Conflicts and decisions

The decisions are recommendations **[inference]**.

| Topic | Conflict | Shared rule |
| --- | --- | --- |
| Two-pane threshold | Material 840, Windows 641, Apple "regular" width | Two panes from **840**. Allow them from 700 only if both panes keep at least 320 |
| Side navigation | Rail (Material), sidebar (Apple), icon pane from 641, expanded from 1008 (Windows) | One side panel: hidden below 600, icon rail 600-1199, expanded from **1200**, user can toggle |
| Bottom navigation | Material and Apple phones yes, desktop no | Only below 600, 3-5 labeled items. With fewer than 3 real destinations, use none |
| Search place | Material top, iPhone bottom, Mac trailing toolbar, Windows title bar center | Always visible above the list from 600. Below 600 the designers choose top or bottom, but one place on all phones |
| New entry | FAB (Material), toolbar button (Apple, Windows) | One labeled "New" action: FAB below 600, button in the side panel or list header above |
| Settings place | Mac app menu, Windows bottom of pane, mobile in-app | Bottom of the side panel, plus Cmd+comma and the App menu on Mac |
| Dialog buttons | Apple: Cancel leading, primary trailing. Windows: OK left of Cancel | Primary trailing everywhere, swapped on Windows only if cheap. Label with verbs |
| Click on a field | Mobile taps copy, Mac clicks select text | Touch: tap copies. Mouse: visible copy button, click selects |
| Corners | Material up to full, Windows 4/8, Apple concentric | One AuthPass scale from Material steps: 8 controls, 12 cards and rows, 16-28 dialogs and sheets |
| Surface effects | Liquid Glass, Mica, tonal surfaces | Solid tonal surfaces everywhere. No imitation glass. Mica at most as an optional extra |
| Color | Dynamic color vs brand | Fixed AuthPass scheme by default, dynamic color as an Android option |

### 7.3 Concrete rules

**Layout**
1. Breakpoints 600, 840, 1200, 1600. Test at 320, 360, 600, 840, 1024, 1280 and 1920.
2. List pane 360 wide at 840-1199, 412 from 1200. Resizable, with a minimum around 280-320 **[inference]**. Margins 24.
3. Cap a lone detail or settings column at about 640-720 **[inference]**. Microsoft allows 1000-1100 for settings.
4. Resizing never loses selection, scroll position, search text or unsaved edits.

**Sizes**
5. Touch: hit area 48 x 48, spacing 8. That covers Apple's 44 and Windows' 40.
6. Mouse: controls may look 28-32 high, but keep a 40 hit area where possible and never below 24.
7. Choose density by input or user setting, not by operating system. Touch Macs and touch Windows laptops exist.
8. Rows: 56 for one or two lines in dense mode, 72 for comfortable touch **[inference from Material's 56/72/88]**.
9. Body text 16-17 on phones, 14 on desktop, nothing below 12.

**Interaction**
10. Every entry action is in the context menu (right click, long press, visible "..." button) and has a shortcut. Hover and swipe are extras.
11. At most two visible row actions: copy password, and copy TOTP if present. All others go into the menu.
12. Tap on a row opens the entry and never copies silently.
13. Read view and edit view are separate. Edit has Save and Cancel, and asks before discarding changes.
14. Copy gives a visible, announced confirmation with the time until clearing.
15. Clear the clipboard by default after 30-90 seconds **[inference from the table in 6.3]**, adjustable and can be turned off. Set the Android sensitive flag, the Windows history exclusion and the iOS expiry.
16. TOTP: grouped digits in tabular figures, countdown as number and shape, not color alone. Tap copies.

**Unlock and health**
17. Offer biometrics during first setup, explain lock timing there, and keep password entry as fallback. Paste and reveal always work.
18. Auto-lock never discards unsaved edits silently.
19. Show a weak or reused password warning on the entry and in the editor, with a direct fix action. A dashboard alone did not change behavior in the SOUPS 2025 study.
20. Compute health locally and let people exclude items.

**Keyboard**
21. Full keyboard path: Ctrl/Cmd+F search, arrows in the list, Enter opens, Esc goes back, Ctrl/Cmd+N new, Ctrl/Cmd+E edit, Ctrl/Cmd+L lock.
22. Focus ring 2px with 3:1 contrast, never hidden under floating bars.
23. On macOS every command is in the menu bar. On Windows and Linux shortcuts appear in tooltips and menus.

**Identity**
24. Identity comes from color, type, icon style, shape and copy tone in the content layer. Behavior that belongs to the OS (scrolling, back, text editing, window controls, menu bar) stays native.
25. Use the standard motion scheme rather than the bouncy one, and honor `reduceMotion` and `highContrast`.

**Feasibility**
26. Migrate to `material_ui` before building new components. Expressive buttons, FAB, typography and springs can then be used today.
27. Plan custom widgets for the side panel, list-detail scaffold, segmented rows and toolbars. Do not depend on Expressive versions of these arriving.

## 8. Not confirmed

- A Flutter release date for the flexible navigation bar, wide rail, toolbars, Expressive lists or search, and for Liquid Glass in `cupertino_ui`.
- A removal date for the in-SDK Material and Cupertino libraries.
- An official Flutter replacement for `flutter_adaptive_scaffold`.
- Strongbox: tap, swipe and edit behavior. Its public pages did not document them.
- Proton Pass desktop: clipboard default and keyboard shortcuts. A search result named two minutes, which the pages read did not confirm.
- Apple Passwords: row gestures, clipboard clearing and the exact iOS 27 interface. The support pages do not describe them.
- The full text of the CCS 2019 study. Only its abstract was seen, through a search result.
- A minimum target size for mouse on Windows. Current pages give touch sizes only.
- Linux (GNOME, KDE) guidelines were not part of this research.
