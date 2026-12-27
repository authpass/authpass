import 'dart:typed_data';

import 'package:argon2_ffi/argon2_ffi.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/fast_argon2.dart';
import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

class _Argon2 extends FastArgon2 {
  bool fail = false;

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async {
    if (fail) {
      throw const NotEnoughMemoryException();
    }
    return await super.argon2Async(args);
  }
}

void main() {
  testWidgets('the form of an entry explains it once, and keeps the '
      'edit', (tester) async {
    final loc = AppLocalizationsEn();
    final argon2 = _Argon2();
    final format = KdbxFormat(argon2);
    final harness = (await tester.runAsync(() async {
      final file = format.create(kdbx3FixtureCredentials(), 'Synthetic');
      file.body.rootGroup.addEntry(
        KdbxEntry.create(file, file.body.rootGroup)
          ..setString(KdbxKeyCommon.TITLE, PlainValue('Entry')),
      );
      return await UpgradeHarness.open(await file.save(), format: format);
    }))!;
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpMainApp(tester, harness.bloc);

    await tester.tap(find.text('Entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.edit));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Entry'),
      'Renamed',
    );
    await tester.pump();

    argon2.fail = true;
    await tester.tap(find.byIcon(AppIcons.save).first);
    final explanation = find.text(loc.errorWhileSavingMemory);
    for (var i = 0; i < 500 && explanation.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(explanation, findsOneWidget);
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();
    // Not a second one for an unexpected error.
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsNothing);
    expect(harness.source.written, isEmpty);
    expect(harness.file.isDirty, isTrue);
    expect(harness.entry('Renamed'), isNotNull);
    expect(find.byIcon(AppIcons.save), findsOneWidget);
  });
}
