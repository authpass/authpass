import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/entry_form.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/password_generator.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  const own = ['Alpha', 'Beta', 'Gamma'];
  late List<String> copied;

  setUp(() {
    copied = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final data = call.arguments as Map<Object?, Object?>;
            copied.add(data['text']! as String);
          }
          return null;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Finder field(String name) => find.byWidgetPredicate(
    (w) => w is EntryField && w.fieldKey == KdbxKey(name),
  );
  Finder within(String name, Finder matching) =>
      find.descendant(of: field(name), matching: matching);

  /// Opens the form of an entry.
  Future<KdbxEntry> edit(
    WidgetTester tester, {
    Size size = const Size(400, 1800),
    TextScaler? textScaler,
    TargetPlatform platform = TargetPlatform.windows,
    String password = 'original',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final entry = KdbxEntry.create(file, file.body.rootGroup)
        ..setString(KdbxKeyCommon.TITLE, PlainValue('Login'))
        ..setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString(password),
        );
      for (final name in own) {
        entry.setString(KdbxKey(name), PlainValue('text of $name'));
      }
      file.body.rootGroup.addEntry(entry);
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      theme: ThemeData(platform: platform),
      textScaler: textScaler,
    );
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.editAction));
    await tester.pumpAndSettle();
    return harness.file.body.rootGroup.getAllEntries().single;
  }

  Future<void> save(WidgetTester tester) async {
    // The button follows the last edit.
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text(loc.saveButtonLabel));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.byType(EntryView), findsOneWidget);
  }

  /// The names of the fields of the user, from top to bottom.
  List<String> shown(WidgetTester tester) => [...own]
    ..sort(
      (a, b) => tester
          .getTopLeft(field(a))
          .dy
          .compareTo(tester.getTopLeft(field(b)).dy),
    );
  List<String> stored(KdbxEntry entry) => [
    for (final string in entry.stringEntries) ...[
      if (own.contains(string.key.key)) ...[string.key.key],
    ],
  ];

  Future<TestGesture> grab(WidgetTester tester, String name) async {
    final gesture = await tester.startGesture(
      tester.getCenter(within(name, find.byType(EntryFieldDragHandle))),
    );
    await gesture.moveBy(const Offset(0, 20));
    return gesture;
  }

  Future<void> drag(WidgetTester tester, String name, String target) async {
    final to = tester.getCenter(field(target));
    final gesture = await grab(tester, name);
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  group('dragging a field', () {
    testWidgets('up gives it the place of the other one', (tester) async {
      final entry = await edit(tester);
      await drag(tester, 'Gamma', 'Alpha');
      expect(shown(tester), ['Gamma', 'Alpha', 'Beta']);
      expect(stored(entry), own);
      await save(tester);
      expect(stored(entry), ['Gamma', 'Alpha', 'Beta']);
    });

    testWidgets('down keeps a text which is not saved', (tester) async {
      final entry = await edit(tester);
      await tester.enterText(
        within('Alpha', find.byType(TextField)),
        'typed',
      );
      await drag(tester, 'Alpha', 'Gamma');
      expect(shown(tester), ['Beta', 'Gamma', 'Alpha']);
      expect(within('Alpha', find.text('typed')), findsOneWidget);
      await save(tester);
      expect(stored(entry), ['Beta', 'Gamma', 'Alpha']);
      expect(entry.getString(KdbxKey('Alpha'))!.getText(), 'typed');
    });

    testWidgets('elsewhere changes nothing', (tester) async {
      await edit(tester);
      await drag(tester, 'Alpha', 'Password');
      await drag(tester, 'Beta', 'Notes');
      expect(shown(tester), own);
      final saveButton = tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(loc.saveButtonLabel),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      );
      expect(saveButton.enabled, false);
    });

    testWidgets('scrolls at the edge of the screen', (tester) async {
      await edit(tester, size: const Size(400, 600));
      await tester.ensureVisible(field('Gamma'));
      await tester.pumpAndSettle();
      final scrollable = Scrollable.of(tester.element(field('Gamma')));
      final before = scrollable.position.pixels;
      final gesture = await grab(tester, 'Gamma');
      await gesture.moveTo(const Offset(20, 70));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(scrollable.position.pixels, lessThan(before));
      await gesture.up();
      await tester.pumpAndSettle();
      final after = scrollable.position.pixels;
      await tester.pump(const Duration(seconds: 1));
      expect(scrollable.position.pixels, after);
    });
  });

  group('the password', () {
    final generate = find.text(loc.entryFormGenerate);
    final sheet = find.byType(GeneratePassword);

    testWidgets('is only replaced with the button in the generator', (
      tester,
    ) async {
      final entry = await edit(tester, platform: TargetPlatform.android);
      await tester.tap(generate);
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.byType(ObscuredEntryFieldEditor), findsOneWidget);

      await tester.tap(generate);
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.generatorUse));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'original');
      final password = copied.single;
      expect(password, isNot('original'));
      await save(tester);
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), password);
    });

    testWidgets('waits for the generator if the vault changes', (tester) async {
      final entry = await edit(tester);
      final bloc = tester.element(find.byType(EntryDetails)).read<KdbxBloc>();
      void change() => bloc.changeEntries(entry.file, () {});
      await tester.tap(generate);
      await tester.pumpAndSettle();
      // Like with other changes, which wait until the form is done.
      expect(change, throwsA(isA<StorageConflictException>()));
      await tester.tap(find.text(loc.generatorUse));
      await tester.pumpAndSettle();
      expect(change, throwsA(isA<StorageConflictException>()));
      await save(tester);
      expect(
        entry.getString(KdbxKeyCommon.PASSWORD)!.getText(),
        copied.single,
      );
    });

    testWidgets('does not wait any more once the generator is closed', (
      tester,
    ) async {
      final entry = await edit(tester);
      final bloc = tester.element(find.byType(EntryDetails)).read<KdbxBloc>();
      await tester.tap(generate);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      bloc.changeEntries(entry.file, () {});
      await tester.pumpAndSettle();
      expect(copied, isEmpty);
    });

    testWidgets('takes exactly the password which the generator shows', (
      tester,
    ) async {
      final entry = await edit(tester);
      final bloc = tester.element(find.byType(EntryDetails)).read<KdbxBloc>();
      await tester.tap(generate);
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.generatorWords));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.generatorAnother));
      await tester.pump();
      final shown = tester
          .widget<Text>(
            find.descendant(of: sheet, matching: find.byType(Text)).first,
          )
          .textSpan!
          .toPlainText();
      expect(shown.split('-'), hasLength(5));
      await tester.tap(find.text(loc.generatorUse));
      await tester.pumpAndSettle();
      expect(copied.single, shown);
      // The next password starts like the one which was used.
      expect((await bloc.appDataBloc.load()).passwordRecipe.isWords, isTrue);
      await save(tester);
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), shown);
    });

    testWidgets('can be shown and hidden again', (tester) async {
      await edit(tester);
      final text = within('Password', find.text('original'));
      expect(text, findsNothing);
      await tester.tap(find.byTooltip(loc.entryShowValue(loc.fieldPassword)));
      await tester.pumpAndSettle();
      expect(text, findsOneWidget);
      await tester.tap(find.byTooltip(loc.entryHideValue(loc.fieldPassword)));
      await tester.pumpAndSettle();
      expect(text, findsNothing);
      expect(find.byType(ObscuredEntryFieldEditor), findsOneWidget);
    });

    testWidgets('is rated while it is typed', (tester) async {
      await edit(tester, password: '');
      final strength = find.byType(PasswordStrengthDisplay);
      expect(strength, findsNothing);
      for (final (password, expected) in [
        ('123456', PasswordStrength.weak),
        ('vK7#mQ2x!pLw9TzR', PasswordStrength.strong),
      ]) {
        await tester.enterText(
          within('Password', find.byType(TextField)),
          password,
        );
        await tester.pump();
        expect(
          tester.widget<PasswordStrengthDisplay>(strength).strength!.strength,
          expected,
        );
      }
    });

    testWidgets('is asked about once typed, before it is saved', (
      tester,
    ) async {
      await edit(tester, password: '');
      await tester.enterText(
        within('Password', find.byType(TextField)),
        'typed',
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(loc.entryShowValue(loc.fieldPassword)));
      await tester.pumpAndSettle();
      expect(within('Password', find.text('typed')), findsOneWidget);
    });
  });

  testWidgets('the notes are always there', (tester) async {
    final entry = await edit(tester);
    await tester.enterText(within('Notes', find.byType(TextField)), 'one\ntwo');
    await save(tester);
    expect(entry.getString(KdbxKey('Notes'))!.getText(), 'one\ntwo');
  });

  testWidgets('a new field is in view and ready for its value', (tester) async {
    await edit(tester);
    await tester.ensureVisible(find.text(loc.entryAddField));
    await tester.tap(find.text(loc.entryAddField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Membership');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final value = within('Membership', find.byType(EditableText));
    expect(value.hitTestable(), findsOneWidget);
    expect(
      tester.widget<EditableText>(value).focusNode.hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets('an own field can be hidden', (tester) async {
    final entry = await edit(tester);
    await tester.tap(within('Beta', find.text(loc.entryFormHideValue)));
    await tester.pumpAndSettle();
    expect(within('Beta', find.text('text of Beta')), findsNothing);
    await save(tester);
    expect(entry.getString(KdbxKey('Beta')), isA<ProtectedValue>());
    expect(entry.getString(KdbxKey('Beta'))!.getText(), 'text of Beta');
  });

  group('deleting the entry', () {
    testWidgets('moves it to the recycle bin and can be undone', (
      tester,
    ) async {
      final entry = await edit(tester);
      await tester.tap(find.text(loc.entryFormDelete));
      await tester.pumpAndSettle();
      expect(entry.isInRecycleBin(), true);
      await tester.tap(find.text(loc.undoButtonLabel));
      await tester.pumpAndSettle();
      expect(entry.isInRecycleBin(), false);
    });

    testWidgets('asks about changes first', (tester) async {
      final entry = await edit(tester);
      await tester.enterText(
        within('Alpha', find.byType(TextField)),
        'typed',
      );
      await tester.pump();
      await tester.tap(find.text(loc.entryFormDelete));
      await tester.pumpAndSettle();
      expect(find.text(loc.unsavedChangesWarningTitle), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(entry.isInRecycleBin(), false);
      expect(within('Alpha', find.text('typed')), findsOneWidget);
    });
  });

  for (final size in [const Size(320, 2600), const Size(1200, 2600)]) {
    testWidgets('fits with large text and ${size.width} wide', (tester) async {
      await edit(tester, size: size, textScaler: const TextScaler.linear(2));
      expect(find.text(loc.entryFormDelete), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a screen reader hears the name with each value', (tester) async {
    final semantics = tester.ensureSemantics();
    await edit(tester);
    for (final name in [loc.fieldTitle, loc.fieldWebsite, 'Alpha']) {
      expect(
        tester.getSemantics(
          find
              .descendant(
                of: find.ancestor(
                  of: find.text(name).last,
                  matching: find.byType(EntryField),
                ),
                matching: find.byType(EditableText),
              )
              .first,
        ),
        isSemantics(isTextField: true, label: name),
      );
    }
    semantics.dispose();
  });

  // On the web each semantics node is an element of its own. If a field with
  // the focus gets a new one, the web engine empties the field.
  testWidgets('a field stays the same for screen readers once it is copied', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await edit(tester, password: '');
    int node() =>
        tester.getSemantics(within('Password', find.byType(EditableText))).id;
    final before = node();
    final highlight = find.text(loc.doneCopiedField);
    tester
        .state<HighlightWidgetState>(
          within('Password', find.byType(HighlightWidget)),
        )
        .triggerHighlight();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(highlight, findsOneWidget);
    expect(node(), before);
    await tester.pumpAndSettle();
    expect(highlight, findsNothing);
    expect(node(), before);
    semantics.dispose();
  });

  testWidgets('a screen reader never hears a hidden value', (tester) async {
    final semantics = tester.ensureSemantics();
    await edit(tester);

    /// Everything on the screen which has a name or a value.
    String spoken() {
      var node = tester.getSemantics(find.byType(EntryDetails));
      while (node.parent != null) {
        node = node.parent!;
      }
      final all = StringBuffer();
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        all.writeln('${data.label} ${data.value} ${data.hint}');
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(node);
      return all.toString();
    }

    expect(spoken(), contains('text of Alpha'));
    expect(spoken(), isNot(contains('original')));
    await tester.tap(within('Beta', find.text(loc.entryFormHideValue)));
    await tester.pumpAndSettle();
    expect(spoken(), isNot(contains('text of Beta')));
    // Typed, and then left for another field.
    await tester.tap(find.byTooltip(loc.entryShowValue(loc.fieldPassword)));
    await tester.pumpAndSettle();
    await tester.enterText(within('Password', find.byType(TextField)), 'typed');
    await tester.pump();
    expect(spoken(), contains('typed'));
    await tester.tap(within('Alpha', find.byType(TextField)));
    await tester.pumpAndSettle();
    expect(spoken(), isNot(contains('typed')));
    semantics.dispose();
  });

  testWidgets('the name of an own field is a button of its own', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await edit(tester);
    final name = tester.getSemantics(within('Alpha', find.text('Alpha')));
    expect(
      name,
      isSemantics(
        isButton: true,
        hasTapAction: true,
        label: 'Alpha',
        tooltip: loc.fieldRename,
      ),
    );
    // Not the whole field, which can be swiped.
    expect(name.rect.height, lessThan(60));
    semantics.dispose();
  });

  testWidgets('leaves the list alone', (tester) async {
    await edit(tester, size: const Size(1200, 900));
    expect(find.byType(PasswordList), findsOneWidget);
    expect(find.byType(EntryDetails), findsOneWidget);
  });
}
