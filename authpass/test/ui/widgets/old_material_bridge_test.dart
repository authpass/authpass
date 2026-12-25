import 'dart:io';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/widgets/utils/old_material_bridge.dart';
import 'package:filesystem_picker/filesystem_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:percent_indicator/percent_indicator.dart';

/// These packages use the Material library of the Flutter SDK. If one of the
/// tests also passes without the bridge, that package may not need it any more.
void main() {
  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: authPassDarkTheme,
      locale: const Locale('de'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => OldMaterialBridge(child: child!),
      home: Scaffold(body: Center(child: child)),
    ),
  );

  testWidgets('the file picker lists files', (tester) async {
    final directory = Directory.systemTemp.createTempSync('authpass_picker');
    addTearDown(() => directory.deleteSync(recursive: true));
    File('${directory.path}/example.kdbx').createSync();
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => FilesystemPicker.open(
            context: context,
            rootDirectory: directory,
            fsType: FilesystemType.file,
            fileTileSelectMode: FileTileSelectMode.wholeTile,
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    final file = find.text('example.kdbx');
    // The picker reads the directory with real file access, in several steps.
    for (var i = 0; i < 50 && file.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(file, findsOneWidget);
  });

  testWidgets('the countdown of a code is readable in the dark theme', (
    tester,
  ) async {
    await show(
      tester,
      CircularPercentIndicator(
        radius: 20,
        percent: 0.5,
        center: const Text('30'),
      ),
    );
    final text = tester.widget<RichText>(
      find.descendant(of: find.text('30'), matching: find.byType(RichText)),
    );
    expect(
      text.text.style?.color,
      authPassDarkTheme.textTheme.bodyMedium?.color,
    );
  });
}
