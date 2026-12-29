import 'dart:convert';
import 'dart:ui' as ui;

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/icon_selector.dart';
import 'package:authpass/utils/cache_manager.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:clock/clock.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';

import '../../util/test_util.dart';
import '../../util/test_util.mocks.dart';

class _FakeCloudBloc extends Fake
    with ChangeNotifier
    implements AuthPassCloudBloc {
  @override
  final Uri imageBaseUrl = Uri.parse('https://example.com/website/image');
}

/// Fails every download, which is what makes [EntryIcon] show its fallback.
class _OfflineCacheManager extends Fake implements AuthPassCacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => Stream.error(Exception('offline'));
}

const _iconColor = Color(0xffff0000);

/// A square filled with [_iconColor], as a custom icon.
Future<Uint8List> _createPng() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(_iconColor, BlendMode.src);
  final image = await recorder.endRecording().toImage(32, 32);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  late Uint8List customIconPng;
  late KdbxFile file;
  late KdbxEntry entry;
  late MockKdbxBloc kdbxBloc;

  setUpAll(() async {
    customIconPng = await _createPng();
    // The bounds of the real glyphs matter here, so load the icon fonts
    // instead of measuring the squares of the test font.
    final manifest =
        json.decode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final family in manifest.cast<Map<String, dynamic>>()) {
      final loader = FontLoader(family['family'] as String);
      for (final font
          in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

  setUp(() {
    file = TestUtil().createFile();
    entry = KdbxEntry.create(file, file.body.rootGroup);
    file.body.rootGroup.addEntry(entry);
    entry.setString(
      EntryViewModel.websiteKey,
      PlainValue('https://example.com'),
    );

    kdbxBloc = MockKdbxBloc();
    when(kdbxBloc.fileForKdbxFile(any)).thenReturn(
      KdbxOpenedFile(
        fileSource: FileSourceUrl(
          Uri.parse('https://authpass.app/'),
          uuid: AppDataBloc.createUuid(),
        ),
        openedFile: OpenedFile(
          (b) => b
            ..lastOpenedAt = clock.now().toUtc()
            ..uuid = AppDataBloc.createUuid()
            ..sourceType = OpenedFilesSourceType.Url
            ..sourcePath = 'foo'
            ..name = 'bar',
        ),
        kdbxFile: file,
        kdbxFileContent: FileContent(Uint8List(0)),
      ),
    );
  });

  /// Shows the icon the way the entry details screen does.
  Future<void> pumpIcon(
    WidgetTester tester,
    SelectedIcon icon, {
    required bool fetchWebsiteIcons,
    double textScale = 1,
    void Function(SelectedIcon icon)? onChanged,
  }) async {
    final env = await TestUtil.createEnv();
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          Provider<Env>.value(value: env),
          Provider.value(
            value: AppData((b) => b.fetchWebsiteIcons = fetchWebsiteIcons),
          ),
          ChangeNotifierProvider<AuthPassCloudBloc>(
            create: (_) => _FakeCloudBloc(),
          ),
          Provider<AuthPassCacheManager>.value(value: _OfflineCacheManager()),
        ],
        child: MaterialApp(
          theme: ThemeData(
            colorScheme: const ColorScheme.light(primary: _iconColor),
            cardTheme: const CardThemeData(color: Colors.white),
          ),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                child: EntryIcon(
                  vm: EntryViewModel(entry, kdbxBloc),
                  size: 64,
                  fallback: (context) => IconSelectorFormField(
                    initialValue: icon,
                    kdbxFile: file,
                    onChanged: onChanged,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Decoding a custom icon is real asynchronous work.
    await tester.runAsync(() async {
      for (final element in find.byType(Image).evaluate()) {
        final image = (element.widget as Image).image;
        if (image is MemoryImage) {
          await precacheImage(image, element);
        }
      }
    });
    await tester.pumpAndSettle();
  }

  /// The bounds of everything painted in [_iconColor], relative to the tile.
  Future<Rect> paintedIcon(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: find.byType(EntryIcon),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    final (width, pixels) = (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final result = (image.width, data!);
      image.dispose();
      return result;
    }))!;
    Rect? bounds;
    for (var i = 0; i < pixels.lengthInBytes; i += 4) {
      // Red on white: a pixel belongs to the icon when little green is left.
      if (pixels.getUint8(i) > 200 && pixels.getUint8(i + 1) < 128) {
        final pixel = Rect.fromLTWH(
          (i ~/ 4 % width).toDouble(),
          (i ~/ 4 ~/ width).toDouble(),
          1,
          1,
        );
        bounds = bounds?.expandToInclude(pixel) ?? pixel;
      }
    }
    return bounds!;
  }

  void expectCentered(WidgetTester tester, Rect icon, {String? reason}) {
    final center = tester.getSize(find.byType(EntryIcon)).center(Offset.zero);
    // Some glyphs are drawn up to 2.5 pixels off the middle of their font box.
    expect(
      (icon.center - center).distance,
      lessThan(3.5),
      reason: '$reason: $icon is not centered',
    );
  }

  testWidgets('the icon request contains only the web origin', (tester) async {
    entry.setString(
      EntryViewModel.websiteKey,
      PlainValue('https://alex:secret@example.com:8443/a?b=c#private'),
    );
    await pumpIcon(
      tester,
      SelectedIcon.fromObject(entry),
      fetchWebsiteIcons: true,
    );
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(Uri.parse(image.imageUrl).queryParameters, {
      'url': 'https://example.com:8443/',
    });
  });

  for (final (description, value) in [
    ('pasted text', 'private note'),
    ('an overflowing port', 'https://example.com:99999999999999999999'),
  ]) {
    testWidgets('$description uses the fallback without a request', (
      tester,
    ) async {
      entry.setString(EntryViewModel.websiteKey, PlainValue(value));
      await pumpIcon(
        tester,
        SelectedIcon.fromObject(entry),
        fetchWebsiteIcons: true,
      );
      expect(find.byType(CachedNetworkImage), findsNothing);
      expect(find.byType(IconSelectorFormField), findsOneWidget);
    });
  }

  for (final (fetchWebsiteIcons, description) in [
    (true, 'in the box of a website icon which failed to load'),
    (false, 'without website icons'),
  ]) {
    group(description, () {
      testWidgets('the default icon is shown completely', (tester) async {
        await pumpIcon(
          tester,
          SelectedIcon.fromObject(entry),
          fetchWebsiteIcons: fetchWebsiteIcons,
        );
        expect(
          tester.getSize(find.byType(EntryIcon)),
          Size.square(fetchWebsiteIcons ? 64 : 104),
        );
        final icon = await paintedIcon(tester);
        // Antialiased edges can add a pixel on either side.
        expect(icon.width, moreOrLessEquals(46, epsilon: 2));
        expect(icon.height, moreOrLessEquals(24, epsilon: 2));
        expectCentered(tester, icon, reason: 'default');
      });

      testWidgets('a custom icon is shown completely', (tester) async {
        final custom = KdbxCustomIcon(
          uuid: KdbxUuid.random(),
          data: customIconPng,
        );
        await pumpIcon(
          tester,
          SelectedIcon.custom(custom),
          fetchWebsiteIcons: fetchWebsiteIcons,
        );
        final icon = await paintedIcon(tester);
        expect(icon.size, const Size.square(48));
        expectCentered(tester, icon, reason: 'custom');
      });

      testWidgets('every predefined icon is centered', (tester) async {
        for (final icon in KdbxIcon.values) {
          await pumpIcon(
            tester,
            SelectedIcon.predefined(icon),
            fetchWebsiteIcons: fetchWebsiteIcons,
          );
          expectCentered(tester, await paintedIcon(tester), reason: icon.name);
        }
      });

      testWidgets('a large system font does not cut off the icon', (
        tester,
      ) async {
        await pumpIcon(
          tester,
          SelectedIcon.fromObject(entry),
          fetchWebsiteIcons: fetchWebsiteIcons,
          textScale: 2,
        );
        final icon = await paintedIcon(tester);
        expect(icon.width, moreOrLessEquals(46, epsilon: 2));
        expect(icon.height, moreOrLessEquals(24, epsilon: 2));
        expectCentered(tester, icon, reason: 'large font');
      });

      testWidgets('tapping opens the icon picker', (tester) async {
        SelectedIcon? changed;
        await pumpIcon(
          tester,
          SelectedIcon.fromObject(entry),
          fetchWebsiteIcons: fetchWebsiteIcons,
          onChanged: (icon) => changed = icon,
        );
        await tester.tap(find.byType(IconSelectorFormField));
        await tester.pumpAndSettle();
        expect(find.byType(IconSelectorDialog), findsOneWidget);

        await tester.tap(find.byType(IconSelectorIcon).at(1));
        await tester.pump();
        await tester.tap(
          find.text(AppLocalizationsEn().selectIconDialogAction),
        );
        await tester.pumpAndSettle();
        expect(find.byType(IconSelectorDialog), findsNothing);
        expect(changed, SelectedIcon.predefined(KdbxIcon.values[1]));
      });
    });
  }
}
