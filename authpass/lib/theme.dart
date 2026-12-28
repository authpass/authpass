import 'package:authpass/ui/app_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

class AuthPassTheme {
  @NonNls
  static const fontFamily = 'Inter';

  /// For passwords and codes, where l, 1, O and 0 must not look alike.
  @NonNls
  static const monoFontFamily = 'JetBrainsMono';

  /// Shows every character as it is. Both fonts would join some, for example
  /// != to an unequal sign, and Inter turns the x of 0x1F into a times sign.
  @NonNls
  static const exactCharacters = [FontFeature.disable('calt')];

  /// For passwords and codes.
  static const monoStyle = TextStyle(
    fontFamily: monoFontFamily,
    fontFeatures: exactCharacters,
  );

  /// The color of the logo. Text and controls take theirs from
  /// [authPassColorScheme], because this one has too little contrast for them.
  static const Color logoColor = Color(0xFF626bc6);

  /// Behind the logo on the pages for setting up, the same in light and dark.
  /// White text can be on it.
  static const Color brandColor = Color(0xFF20245C);

  /// The bands of the logo on [brandColor], from top to bottom.
  static const keyOnBrand = [
    Color(0xFF8790F0),
    Color(0xFFCDD2FF),
    Color(0xFF6871DA),
  ];

  /// Stored in people's settings, so a color must not be changed.
  static const defaultFileColors = [
    Colors.red,
    Colors.pink,
    Colors.purple,
    Colors.deepPurple,
    Colors.indigo,
    Colors.blue,
    Colors.lightBlue,
    Colors.cyan,
    logoColor,
    Colors.teal,
    Colors.green,
    Colors.lightGreen,
    Colors.lime,
    Colors.yellow,
    Colors.amber,
    Colors.orange,
    Colors.deepOrange,
    Colors.brown,
    Colors.grey,
    Colors.blueGrey,
    Colors.black,
  ];
  static const defaultColorOrder = [
    Colors.teal,
    Colors.orange,
    Colors.blueGrey,
    Colors.deepPurple,
  ];
}

abstract class Breakpoints {
  /// From here the entry has room beside the list, and the main navigation is
  /// at the side.
  static const twoColumns = 840;

  /// A phone held sideways has little height for bars above and below, so there
  /// the entry moves beside the list a bit earlier.
  static const twoColumnsIfLow = 740;
  static const low = 480;

  /// From here the vaults and groups are always visible as well.
  static const threeColumns = 1200;

  /// Longer lines are hard to read, for example in the settings.
  static const maxTextWidth = 720.0;
}

/// The colors for each brightness, as decided in `docs/ux-audit/colors.md`.
///
/// Fixed, because [ColorScheme.fromSeed] would shift them.
ColorScheme authPassColorScheme(Brightness brightness) => switch (brightness) {
  Brightness.light => const ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF4A52AE),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFDDE0FA),
    onPrimaryContainer: Color(0xFF252B78),
    secondary: Color(0xFF565A78),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFE2E4F6),
    onSecondaryContainer: Color(0xFF252B78),
    error: Color(0xFFB3261E),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFF9DEDC),
    onErrorContainer: Color(0xFF8C1D18),
    surface: Color(0xFFFFFFFF),
    onSurface: Color(0xFF181A33),
    onSurfaceVariant: Color(0xFF565A78),
    surfaceDim: Color(0xFFDDDFEE),
    surfaceBright: Color(0xFFFFFFFF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF6F7FE),
    surfaceContainer: Color(0xFFEFF0FC),
    surfaceContainerHigh: Color(0xFFE9EBFA),
    surfaceContainerHighest: Color(0xFFE2E4F6),
    outline: Color(0xFF8286A6),
    outlineVariant: Color(0xFFDDDFEE),
    inverseSurface: Color(0xFF2D3049),
    onInverseSurface: Color(0xFFEFF0FC),
    inversePrimary: Color(0xFFB4BBFB),
  ),
  Brightness.dark => const ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFB4BBFB),
    onPrimary: Color(0xFF1A1E55),
    primaryContainer: Color(0xFF2F3568),
    onPrimaryContainer: Color(0xFFE3E6FF),
    secondary: Color(0xFFA9ADCB),
    onSecondary: Color(0xFF1C1E30),
    secondaryContainer: Color(0xFF2D3049),
    onSecondaryContainer: Color(0xFFE3E6FF),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF561E19),
    errorContainer: Color(0xFF5C1F1B),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF12131F),
    onSurface: Color(0xFFE9EAF6),
    onSurfaceVariant: Color(0xFFA9ADCB),
    surfaceDim: Color(0xFF12131F),
    surfaceBright: Color(0xFF373A55),
    surfaceContainerLowest: Color(0xFF0C0D17),
    surfaceContainerLow: Color(0xFF171828),
    surfaceContainer: Color(0xFF1C1E30),
    surfaceContainerHigh: Color(0xFF25273C),
    surfaceContainerHighest: Color(0xFF2D3049),
    outline: Color(0xFF7378A0),
    outlineVariant: Color(0xFF2D3049),
    inverseSurface: Color(0xFFE9EAF6),
    onInverseSurface: Color(0xFF1C1E30),
    inversePrimary: Color(0xFF4A52AE),
  ),
};

/// What Material has no role for.
extension AuthPassColors on ColorScheme {
  Color _pick(Color light, Color dark) =>
      brightness == Brightness.dark ? dark : light;

  /// Something worked, for example copying a password.
  Color get success => _pick(const Color(0xFF1C6B43), const Color(0xFF8ED8AE));
  Color get onSuccess =>
      _pick(const Color(0xFFFFFFFF), const Color(0xFF0F3320));

  Color get warning => _pick(const Color(0xFF7A4300), const Color(0xFFF6BC78));
  Color get warningContainer =>
      _pick(const Color(0xFFFFEFD9), const Color(0xFF382A17));

  /// The part of a text which matches the search.
  Color get searchMatch =>
      _pick(const Color(0xFFFFE08A), const Color(0xFF6B5A12));
  Color get onSearchMatch =>
      _pick(const Color(0xFF2B2200), const Color(0xFFFFF3C4));

  /// The three bands of the key, which are those of the logo.
  Color get keyTop => _pick(const Color(0xFF626BC6), const Color(0xFF7780DE));
  Color get onKeyTop => _pick(const Color(0xFFFFFFFF), const Color(0xFF0C0E2A));
  Color get keyMiddle =>
      _pick(const Color(0xFF9AA3F5), const Color(0xFFB4BBFB));
  Color get onKeyMiddle => const Color(0xFF14163A);
  Color get keyBottom =>
      _pick(const Color(0xFF3B4292), const Color(0xFF545CB4));
  Color get onKeyBottom => const Color(0xFFFFFFFF);

  /// The background and the letter of the tile for an entry without an icon.
  ///
  /// The same [id] always gets the same colors, on every device.
  (Color, Color) letterTile(String id) {
    final tiles = brightness == Brightness.dark ? _darkTiles : _lightTiles;
    final sum = id.codeUnits.fold(0, (sum, unit) => (sum * 31 + unit) & 0xffff);
    return tiles[sum % tiles.length];
  }

  static const _lightTiles = [
    (Color(0xFFD9DDFB), Color(0xFF2B3182)),
    (Color(0xFFD3EBDD), Color(0xFF17543A)),
    (Color(0xFFFBE0D2), Color(0xFF7A3413)),
    (Color(0xFFDCE9F5), Color(0xFF1C4B74)),
    (Color(0xFFF6DCE9), Color(0xFF7A1F4E)),
    (Color(0xFFECE6CF), Color(0xFF574813)),
  ];
  static const _darkTiles = [
    (Color(0xFF343B7E), Color(0xFFD9DDFB)),
    (Color(0xFF1F4735), Color(0xFFC4EBD5)),
    (Color(0xFF5A3020), Color(0xFFFBDCCB)),
    (Color(0xFF234560), Color(0xFFCFE5F8)),
    (Color(0xFF572940), Color(0xFFF8D3E5)),
    (Color(0xFF454024), Color(0xFFEEE6C2)),
  ];

  /// Behind the key while a vault is locked.
  Color get lockedSurface => _pick(primaryContainer, surface);
}

final authPassLightTheme = _createTheme(Brightness.light);
final authPassDarkTheme = _createTheme(Brightness.dark);

ThemeData _customize(ThemeData base) {
  final pageTransitionBuilders = {...const PageTransitionsTheme().builders};
  pageTransitionBuilders[TargetPlatform.macOS] =
      const FadeUpwardsPageTransitionsBuilder();
  return base.copyWith(
    // androidOverscrollIndicator: AndroidOverscrollIndicator.stretch,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: pageTransitionBuilders,
    ),
  );
}

/// Lists the licenses of the fonts on the license page.
void registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (name, path) in nonNls([
      ('Inter', 'assets/fonts/Inter-LICENSE.txt'),
      ('JetBrains Mono', 'assets/fonts/jetbrains/LICENSE'),
    ])) {
      yield LicenseEntryWithLineBreaks(
        [name],
        await rootBundle.loadString(path),
      );
    }
  });
}

/// The sizes of Material 3. Their letter spacing is made for Roboto, Inter has
/// its own.
Typography _typography(ColorScheme colors) {
  final base = Typography.material2021(
    platform: defaultTargetPlatform,
    colorScheme: colors,
  );
  return base.copyWith(
    englishLike: base.englishLike.apply(letterSpacingFactor: 0),
  );
}

ThemeData _createTheme(Brightness brightness) {
  final colors = authPassColorScheme(brightness);
  return _customize(
    ThemeData(
      colorScheme: colors,
      // The default of the dark theme is the background.
      primaryColor: colors.primary,
      typography: _typography(colors),
      fontFamily: AuthPassTheme.fontFamily,
      useMaterial3: true,
      iconTheme: IconThemeData(
        color: colors.onSurfaceVariant,
        // The strokes are drawn for this size. The default is 48.
        opticalSize: 24,
      ),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) => Icon(
          switch (Theme.of(context).platform) {
            TargetPlatform.iOS || TargetPlatform.macOS => AppIcons.backApple,
            _ => AppIcons.back,
          },
        ),
        closeButtonIconBuilder: (_) => const Icon(AppIcons.close),
        drawerButtonIconBuilder: (_) => const Icon(AppIcons.menu),
      ),
      appBarTheme: AppBarThemeData(
        titleTextStyle: TextStyle(
          fontFamily: AuthPassTheme.fontFamily,
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: colors.onSurface,
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        fillColor: colors.surfaceContainer,
      ),
    ),
  );
}
