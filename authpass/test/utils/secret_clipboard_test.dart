import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../util/clipboard_util.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only Android has its own way to copy a secret', () async {
    var copies = recordCopiesOnAndroid();
    await copySecret('s3cret');
    await copyText('s3cret', isSecret: true);
    await copyText('jane', isSecret: false);
    expect(copies, [
      ('s3cret', isSecret: true),
      ('s3cret', isSecret: true),
      ('jane', isSecret: false),
    ]);

    copies = recordCopiesOnAndroid(isAndroid: false);
    await copySecret('s3cret');
    expect(copies, [('s3cret', isSecret: false)]);
  });

  test('a secret is not copied in the other way if Android fails', () async {
    final copies = recordCopiesOnAndroid();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('app.authpass/misc'),
          (_) => throw PlatformException(code: 'error'),
        );
    await expectLater(copySecret('s3cret'), throwsA(isA<PlatformException>()));
    expect(copies, isEmpty);
  });

  test('which fields are secret', () {
    final fields = CommonFields(AppLocalizationsEn());
    final plain = PlainValue('value');
    final protected = ProtectedValue.fromString('value');
    for (final (name, ifPlain) in [
      ('Password', true),
      ('otp', true),
      ('OTPAuth', true),
      ('TOTP Seed', true),
      ('Title', false),
      ('UserName', false),
      ('URL', false),
      ('Notes', false),
      ('Custom', false),
    ]) {
      final key = KdbxKey(name);
      expect(fields.isSecret(key, plain), ifPlain, reason: name);
      expect(fields.isSecret(key, protected), isTrue, reason: name);
    }
  });

  group('a part of a text field', () {
    late TextEditingController controller;
    setUp(() => controller = TextEditingController(text: 'one two'));
    tearDown(() => controller.dispose());

    Future<void> show(WidgetTester tester, {required bool isSecret}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: Scaffold(
            body: SecretTextField(
              isSecret: isSecret,
              child: TextField(
                controller: controller,
                autofocus: true,
                contextMenuBuilder: SecretTextField.contextMenu,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // Selects a word.
      await tester.longPressAt(
        tester.getTopLeft(find.byType(EditableText)) + const Offset(8, 8),
      );
      await tester.pumpAndSettle();
      expect(controller.selection.textInside('one two'), 'one');
    }

    for (final isSecret in [true, false]) {
      testWidgets('copy from the menu, secret: $isSecret', (tester) async {
        final copies = recordCopiesOnAndroid();
        await show(tester, isSecret: isSecret);
        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();
        expect(copies, [('one', isSecret: isSecret)]);
        expect(controller.text, 'one two');
        expect(controller.selection, const TextSelection.collapsed(offset: 3));
        expect(find.text('Copy'), findsNothing);
      });

      testWidgets('cut from the menu, secret: $isSecret', (tester) async {
        final copies = recordCopiesOnAndroid();
        await show(tester, isSecret: isSecret);
        await tester.tap(find.text('Cut'));
        await tester.pumpAndSettle();
        expect(copies, [('one', isSecret: isSecret)]);
        expect(controller.text, ' two');
        expect(controller.selection, const TextSelection.collapsed(offset: 0));
        expect(find.text('Cut'), findsNothing);
      });

      testWidgets('copy and cut with keys, secret: $isSecret', (tester) async {
        final copies = recordCopiesOnAndroid();
        await show(tester, isSecret: isSecret);
        for (final key in [LogicalKeyboardKey.keyC, LogicalKeyboardKey.keyX]) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
          await tester.sendKeyEvent(key);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
          await tester.pumpAndSettle();
        }
        expect(copies, [
          ('one', isSecret: isSecret),
          ('one', isSecret: isSecret),
        ]);
        expect(controller.text, ' two');
      });
    }
  });

  testWidgets('the master password is a secret', (tester) async {
    final copies = recordCopiesOnAndroid();
    final controller = TextEditingController(text: 'master');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: PasswordInputField(
            labelText: 'Password',
            controller: controller,
            autofocus: true,
          ),
        ),
      ),
    );
    await tester.pump();
    Future<void> copy() async {
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 6,
      );
      await tester.pump();
      Actions.invoke(
        primaryFocus!.context!,
        CopySelectionTextIntent.copy,
      );
      await tester.pump();
    }

    // Nothing gets out as long as it is hidden.
    await copy();
    expect(copies, isEmpty);
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    await copy();
    expect(copies, [('master', isSecret: true)]);
    copies.clear();
    await tester.longPressAt(
      tester.getTopLeft(find.byType(EditableText)) + const Offset(8, 8),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(copies, [('master', isSecret: true)]);
  });

  testWidgets('a prompt can ask for a secret', (tester) async {
    final copies = recordCopiesOnAndroid();
    for (final isSecret in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: ThemeData(platform: TargetPlatform.android),
          home: SimplePromptDialog(initialValue: 'seed', isSecret: isSecret),
        ),
      );
      await tester.pump();
      await tester.longPressAt(
        tester.getTopLeft(find.byType(EditableText)) + const Offset(8, 8),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copies, [('seed', isSecret: isSecret)]);
      copies.clear();
    }
  });
}
