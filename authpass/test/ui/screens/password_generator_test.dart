import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/password_generator.dart';
import 'package:authpass/ui/widgets/copy_button.dart';
import 'package:authpass/utils/passphrase_words.dart';
import 'package:authpass/utils/password_generator.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../util/clipboard_util.dart';
import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

/// Stores a little later, like the real one, which writes a file.
class _SlowAppData extends Fake implements AppDataBloc {
  _SlowAppData(this._inner);

  final AppDataBloc _inner;

  @override
  Future<T> update<T>(
    T Function(AppDataBuilder builder, AppData data) updater,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return _inner.update(updater);
  }
}

void main() {
  final loc = AppLocalizationsEn();

  String password(WidgetTester tester) =>
      tester.widget<CopyButton>(find.byType(CopyButton)).text;

  PasswordRecipe stored(WidgetTester tester) => tester
      .element(find.byType(GeneratePassword))
      .read<AppData>()
      .passwordRecipe;

  Future<AppDataBloc> show(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    TextScaler? textScaler,
    bool isSlow = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      home: const PasswordGeneratorScreen(),
      textScaler: textScaler,
      liveAppData: true,
      wrapApp: (app) => isSlow
          ? Provider<AppDataBloc>.value(
              value: _SlowAppData(harness.bloc.appDataBloc),
              child: app,
            )
          : app,
    );
    await tester.pumpAndSettle();
    return harness.bloc.appDataBloc;
  }

  testWidgets('makes a strong password, and another one', (tester) async {
    await show(tester);
    final first = password(tester);
    expect(first, hasLength(20));
    expect(
      tester
          .widget<PasswordStrengthDisplay>(find.byType(PasswordStrengthDisplay))
          .strength!
          .strength,
      PasswordStrength.strong,
    );
    await tester.tap(find.text(loc.generatorAnother));
    await tester.pump();
    expect(password(tester), hasLength(20));
    expect(password(tester), isNot(first));
  });

  testWidgets('tells screen readers the length', (tester) async {
    final semantics = tester.ensureSemantics();
    final appData = await show(tester);
    expect(
      tester.getSemantics(find.byType(Slider)),
      isSemantics(
        label: loc.length,
        value: '20',
        increasedValue: '21',
        decreasedValue: '19',
      ),
    );
    expect(
      tester.getSemantics(find.text('20')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    // More than the slider has.
    await appData.update((b, _) => b.passwordGeneratorLength = 64);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byType(Slider)),
      isSemantics(value: '64', decreasedValue: '39'),
    );
    semantics.dispose();
  });

  testWidgets('remembers how a copied password was made', (tester) async {
    final copies = recordCopiesOnAndroid();
    await show(tester);
    await tester.tap(find.text(loc.characterSetSpecial));
    await tester.pumpAndSettle();
    final made = password(tester);
    expect(made, matches(RegExp(r'^[a-zA-Z0-9]{20}$')));
    // Only looking around changes nothing.
    expect(stored(tester), const PasswordRecipe());

    await tester.tap(find.text(loc.entryCopyAction));
    await tester.pump();
    expect(copies, [(made, isSecret: true)]);
    expect(find.text(loc.entryCopied), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(stored(tester).characterSets, {
      CharacterSet.alphabetAsciiLowerCase,
      CharacterSet.alphabetAsciiUpperCase,
      CharacterSet.numeric,
    });
    // It is still the one which was copied.
    expect(password(tester), made);

    await tester.tap(find.text(loc.generatorAnother));
    await tester.pumpAndSettle();
    expect(find.text(loc.entryCopied), findsNothing);
  });

  testWidgets('keeps a change which follows a copy at once', (tester) async {
    recordCopiesOnAndroid();
    await show(tester, isSlow: true);
    await tester.tap(find.text(loc.generatorWords));
    await tester.pump();
    await tester.tap(find.text(loc.entryCopyAction));
    await tester.pump();
    // Before the words are stored.
    await tester.tap(find.text(loc.generatorCharacters));
    await tester.pump();
    final made = password(tester);
    expect(made, hasLength(20));
    await tester.pump(const Duration(seconds: 3));
    expect(stored(tester), const PasswordRecipe(isWords: true));
    expect(password(tester), made);
  });

  testWidgets('keeps the password if something else changes', (tester) async {
    final appData = await show(tester);
    final made = password(tester);
    await appData.update((b, _) => b.lastBuildId = 4711);
    await tester.pumpAndSettle();
    expect(password(tester), made);
    // Used in an entry meanwhile.
    await appData.update((b, _) => b.passwordGeneratorLength = 31);
    await tester.pumpAndSettle();
    expect(password(tester), hasLength(31));
  });

  testWidgets('makes words', (tester) async {
    recordCopiesOnAndroid();
    await show(tester);
    await tester.tap(find.text(loc.generatorWords));
    await tester.pumpAndSettle();
    expect(passphraseWords, containsAll(password(tester).split('-')));
    expect(find.byType(Slider), findsNothing);
    expect(find.text(loc.generatorWordsHint), findsOneWidget);
    await tester.tap(find.text(loc.entryCopyAction));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(stored(tester), const PasswordRecipe(isWords: true));
    await tester.tap(find.text(loc.generatorCharacters));
    await tester.pumpAndSettle();
    expect(password(tester), hasLength(20));
  });

  testWidgets('always has something to choose from', (tester) async {
    await show(tester);
    Finder tile(String name) => find.widgetWithText(SwitchListTile, name);
    await tester.tap(find.text(loc.generatorLetters));
    await tester.pumpAndSettle();
    for (final name in [
      loc.characterSetLowerCase,
      loc.characterSetUpperCase,
      loc.characterSetSpecial,
    ]) {
      await tester.ensureVisible(tile(name));
      await tester.tap(tile(name));
      await tester.pumpAndSettle();
    }
    expect(password(tester), matches(RegExp(r'^\d{20}$')));
    final digits = tile(loc.characterSetNumeric);
    expect(tester.widget<SwitchListTile>(digits).onChanged, isNull);
  });

  testWidgets('can be longer than the slider', (tester) async {
    await show(tester);
    Future<void> type(String text) async {
      await tester.tap(find.byTooltip(loc.customLength));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    await type('64');
    expect(password(tester), hasLength(64));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 40);
    await type('3');
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(password(tester), hasLength(64));
    await type('10000');
    expect(password(tester), hasLength(10000));
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(320, 640), const Size(740, 400)]) {
    testWidgets('fits with large text and ${size.width} wide', (tester) async {
      await show(tester, size: size, textScaler: const TextScaler.linear(2));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text(loc.generatorLetters));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.generatorLetters));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
