import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:authpass/browser/look.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/widgets/utils/old_material_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The contrast as defined by WCAG 2.2.
double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  for (final brightness in Brightness.values) {
    final colors = authPassColorScheme(brightness);

    group('In the ${brightness.name} theme', () {
      final backgrounds = {
        'surface': colors.surface,
        'surfaceContainerLowest': colors.surfaceContainerLowest,
        'surfaceContainerLow': colors.surfaceContainerLow,
        'surfaceContainer': colors.surfaceContainer,
        'surfaceContainerHigh': colors.surfaceContainerHigh,
        'surfaceContainerHighest': colors.surfaceContainerHighest,
      };

      test('every text color is readable on every background', () {
        final texts = {
          'onSurface': colors.onSurface,
          'onSurfaceVariant': colors.onSurfaceVariant,
          'primary': colors.primary,
          'secondary': colors.secondary,
          'error': colors.error,
          'success': colors.success,
          'warning': colors.warning,
        };
        for (final background in backgrounds.entries) {
          for (final text in texts.entries) {
            expect(
              _contrast(text.value, background.value),
              greaterThanOrEqualTo(4.5),
              reason: '${text.key} on ${background.key}',
            );
          }
        }
      });

      test('text is readable on its own fill', () {
        final pairs = {
          'primary': (colors.onPrimary, colors.primary),
          'primaryContainer': (
            colors.onPrimaryContainer,
            colors.primaryContainer,
          ),
          'onSurface on primaryContainer': (
            colors.onSurface,
            colors.primaryContainer,
          ),
          'secondary': (colors.onSecondary, colors.secondary),
          'secondaryContainer': (
            colors.onSecondaryContainer,
            colors.secondaryContainer,
          ),
          'a button on secondaryContainer': (
            colors.primary,
            colors.secondaryContainer,
          ),
          'error': (colors.onError, colors.error),
          'errorContainer': (colors.onErrorContainer, colors.errorContainer),
          'inverseSurface': (colors.onInverseSurface, colors.inverseSurface),
          'inversePrimary': (colors.inversePrimary, colors.inverseSurface),
          'success': (colors.onSuccess, colors.success),
          'warning': (colors.warning, colors.warningContainer),
          'searchMatch': (colors.onSearchMatch, colors.searchMatch),
          'text while locked': (colors.onSurface, colors.lockedSurface),
          'an error while locked': (colors.error, colors.lockedSurface),
          'a button while locked': (colors.primary, colors.lockedSurface),
          'the setup page': (Colors.white, AuthPassTheme.brandColor),
        };
        for (final MapEntry(:key, value: (text, fill)) in pairs.entries) {
          expect(_contrast(text, fill), greaterThanOrEqualTo(4.5), reason: key);
        }
      });

      test('the letter of every tile is readable', () {
        final tiles = {
          for (var i = 0; i < 100; i++) ...{colors.letterTile('entry $i')},
        };
        expect(tiles, hasLength(6));
        for (final (background, letter) in tiles) {
          expect(_contrast(letter, background), greaterThanOrEqualTo(4.5));
          // While the entry is selected.
          expect(_contrast(letter, colors.surface), greaterThanOrEqualTo(4.5));
        }
      });

      test('the border of a control is visible', () {
        for (final name in ['surface', 'surfaceContainer']) {
          expect(
            _contrast(colors.outline, backgrounds[name]!),
            greaterThanOrEqualTo(3),
            reason: name,
          );
        }
      });

      test('the app and the Chrome pages use the same colors', () {
        final theme = brightness == Brightness.dark
            ? authPassDarkTheme
            : authPassLightTheme;
        expect(theme.colorScheme, colors);
        expect(theme.primaryColor, colors.primary);
        expect(theme.textTheme.bodyMedium?.color, colors.onSurface);
        final chrome = chromeTheme(brightness);
        expect(chrome.colorScheme, colors);
        expect(
          chrome.textTheme.bodyMedium?.fontFamily,
          AuthPassTheme.fontFamily,
        );
        expect(chrome.iconTheme, theme.iconTheme);
      });

      testWidgets('icons keep their color below the old library', (
        tester,
      ) async {
        late Color? icon;
        await tester.pumpWidget(
          MaterialApp(
            theme: authPassLightTheme,
            darkTheme: authPassDarkTheme,
            themeMode: brightness == Brightness.dark
                ? ThemeMode.dark
                : ThemeMode.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => OldMaterialBridge(child: child!),
            home: Builder(
              builder: (context) {
                icon = IconTheme.of(context).color;
                return const SizedBox();
              },
            ),
          ),
        );
        expect(icon, colors.onSurfaceVariant);
      });
    });
  }

  test('all text uses Inter with its own letter spacing', () {
    for (final theme in [authPassLightTheme, authPassDarkTheme]) {
      final texts = ThemeData.localize(
        theme,
        theme.typography.englishLike,
      ).textTheme;
      for (final style in [
        texts.headlineSmall!,
        texts.titleMedium!,
        texts.bodyLarge!,
        texts.bodySmall!,
        texts.labelLarge!,
      ]) {
        expect(style.fontFamily, AuthPassTheme.fontFamily);
        expect(style.letterSpacing, 0);
      }
    }
  });

  testWidgets('no characters of a password are joined', (tester) async {
    for (final family in [
      AuthPassTheme.fontFamily,
      AuthPassTheme.monoFontFamily,
    ]) {
      final manifest =
          json.decode(await rootBundle.loadString('FontManifest.json')) as List;
      final font = manifest.cast<Map<String, dynamic>>().firstWhere(
        (font) => font['family'] == family,
      );
      final loader = FontLoader(family);
      for (final file in (font['fonts'] as List).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(file['asset'] as String));
      }
      await loader.load();
    }

    Future<Uint8List> draw(List<String> parts, TextStyle style) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      var x = 10.0;
      for (final part in parts) {
        final text = TextPainter(
          text: TextSpan(text: part, style: style),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(canvas, Offset(x, 10));
        x += text.width;
        text.dispose();
      }
      final image = await recorder.endRecording().toImage(200, 80);
      final data = (await image.toByteData())!;
      image.dispose();
      return data.buffer.asUint8List();
    }

    const base = TextStyle(fontSize: 40, color: Colors.black);
    final mono = base.merge(AuthPassTheme.monoStyle);
    final joined = mono.copyWith(fontFeatures: const []);
    await tester.runAsync(() async {
      // The font does join them, or this would test nothing.
      expect(
        await draw(['!='], joined),
        isNot(await draw(['!', '='], joined)),
      );
      for (final text in ['!=', '->', '==', '&&', '//', '<=', '--', '|>']) {
        expect(
          await draw([text], mono),
          await draw(text.split(''), mono),
          reason: text,
        );
      }
      final exact = base.copyWith(
        fontFamily: AuthPassTheme.fontFamily,
        fontFeatures: AuthPassTheme.exactCharacters,
      );
      final usual = exact.copyWith(fontFeatures: const []);
      for (final text in ['0x1F', '->']) {
        expect(
          await draw([text], exact),
          isNot(await draw([text], usual)),
          reason: text,
        );
      }
    });
  });

  testWidgets('the licenses of the fonts are listed', (tester) async {
    registerFontLicenses();
    final licenses = (await tester.runAsync(LicenseRegistry.licenses.toList))!;
    expect(
      licenses.expand((license) => license.packages),
      containsAll(['Inter', 'JetBrains Mono']),
    );
  });

  test('the colors people chose for their files are still offered', () {
    // The settings store the number, so a changed color would not be found.
    expect(
      AuthPassTheme.defaultFileColors.map((color) => color.toARGB32()),
      contains(0xFF626bc6),
    );
  });
}
