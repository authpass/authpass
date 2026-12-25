import 'package:authpass/utils/platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('theme');

class AuthPassTheme {
  @NonNls
  static const monoFontFamily = 'JetBrainsMono';

  /// The color of the logo. Text and controls take theirs from
  /// [authPassColorScheme], because this one has too little contrast for them.
  static const Color logoColor = Color(0xFF626bc6);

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
  static const TABLET_WIDTH = 720;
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

bool _addedInterLicense = false;

Typography _getTypography(ColorScheme colors) {
  if (defaultTargetPlatform == TargetPlatform.macOS &&
      // macos 10.15 -> darwin 19.0
      // https://en.wikipedia.org/wiki/MacOS_Mojave#Release_history
      // https://en.wikipedia.org/wiki/MacOS_Catalina#Release_history
      !_isDarwinVersion(minimumMajor: 19, minimumMinor: 0)) {
    if (!_addedInterLicense) {
      LicenseRegistry.addLicense(() async* {
        final license = await rootBundle.loadString(
          nonNls('assets/fonts/Inter-LICENSE.txt'),
        );
        yield LicenseEntryWithLineBreaks([nonNls('fonts_inter')], license);
      });
      _addedInterLicense = true;
    }
    // As in Typography.material2021.
    final isDark = colors.brightness == Brightness.dark;
    final black = isDark ? colors.surface : colors.onSurface;
    final white = isDark ? colors.onSurface : colors.surface;
    return Typography.material2018(
      platform: defaultTargetPlatform,
      black: Typography.blackCupertino.apply(
        fontFamily: nonNls('Inter'),
        displayColor: black,
        bodyColor: black,
      ),
      white: Typography.whiteCupertino.apply(
        fontFamily: nonNls('Inter'),
        displayColor: white,
        bodyColor: white,
      ),
    );
  } else {
    _logger.info(
      'using default theme $defaultTargetPlatform -- ${AuthPassPlatform.operatingSystemVersion}',
    );
    return Typography.material2021(
      platform: defaultTargetPlatform,
      colorScheme: colors,
    );
  }
}

final macOsVersionPattern = RegExp(r'Darwin (\d+)\.(\d+)');

bool _isDarwinVersion({required int minimumMajor, required int minimumMinor}) {
  final match = macOsVersionPattern.firstMatch(
    AuthPassPlatform.operatingSystemVersion,
  );
  if (match == null) {
    _logger.severe(
      'Unable to parse mac os version ${AuthPassPlatform.operatingSystemVersion}',
    );
    return false;
  }
  final major = int.parse(match.group(1)!);
  final minor = int.parse(match.group(2)!);
  _logger.info(
    'Parsed ${AuthPassPlatform.operatingSystemVersion} as $major.$minor',
  );
  _logger.finest(
    'Parsed ${AuthPassPlatform.operatingSystemVersion} as $major.$minor',
  );
  return major > minimumMajor ||
      (major == minimumMajor && minor >= minimumMinor);
}

ThemeData _createTheme(Brightness brightness) {
  final colors = authPassColorScheme(brightness);
  return _customize(
    ThemeData(
      colorScheme: colors,
      // The default of the dark theme is the background.
      primaryColor: colors.primary,
      typography: _getTypography(colors),
      useMaterial3: true,
      iconTheme: IconThemeData(color: colors.onSurfaceVariant),
      inputDecorationTheme: InputDecorationThemeData(
        fillColor: colors.surfaceContainer,
      ),
    ),
  );
}
