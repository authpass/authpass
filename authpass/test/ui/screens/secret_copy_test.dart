import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/entry_form.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/widgets/copy_button.dart';
import 'package:authpass/ui/screens/mail/found_band.dart';
import 'package:authpass/ui/screens/password_generator.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/key_shape.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/clipboard_util.dart';
import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

/// Android shows a preview of what was copied. These go through the app and
/// check for each value whether it is copied as a secret.
void main() {
  final loc = AppLocalizationsEn();
  const seed = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

  /// The code of [seed] at this time is 287082.
  final time = DateTime.fromMillisecondsSinceEpoch(59000, isUtc: true);

  Future<void> show(
    WidgetTester tester,
    Map<String, StringValue> fields,
  ) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final entry = KdbxEntry.create(file, file.body.rootGroup)
        ..setString(KdbxKeyCommon.TITLE, PlainValue('Login'));
      for (final MapEntry(:key, :value) in fields.entries) {
        entry.setString(KdbxKey(key), value);
      }
      file.body.rootGroup.addEntry(entry);
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      theme: ThemeData(platform: TargetPlatform.android),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(PasswordList),
        matching: find.text('Login'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(EntryView), findsOneWidget);
  }

  Future<void> showAlone(WidgetTester tester, Widget child) =>
      tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: child),
        ),
      );

  final fields = {
    'UserName': PlainValue('jane'),
    'Password': ProtectedValue.fromString('s3cret'),
    'otp': ProtectedValue.fromString('otpauth://totp/x?secret=$seed'),
    'URL': PlainValue('https://example.com'),
    'PIN': ProtectedValue.fromString('1234'),
    'Member': PlainValue('42'),
  };

  testWidgets('the menu of the list', (tester) async {
    final copies = recordCopiesOnAndroid();
    await withClock(Clock.fixed(time), () async {
      await show(tester, fields);
      for (final (label, copy) in [
        (loc.swipeCopyUsername, ('jane', isSecret: false)),
        (loc.swipeCopyPassword, ('s3cret', isSecret: true)),
        (loc.entryCopyValue(loc.entryCode), ('287082', isSecret: true)),
      ]) {
        await tester.tap(find.byTooltip(loc.entryCopyAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pump();
        expect(copies, [copy], reason: label);
        copies.clear();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
    });
  });

  testWidgets('an entry', (tester) async {
    final copies = recordCopiesOnAndroid();
    await withClock(Clock.fixed(time), () async {
      await show(tester, fields);
      await open(tester);
      Finder band(KeyBandPosition position) => find.byWidgetPredicate(
        (w) => w is KeyBand && w.position == position,
      );
      Finder button(String label) => find.byTooltip(loc.entryCopyValue(label));
      for (final (target, copy) in [
        (band(KeyBandPosition.top), ('jane', isSecret: false)),
        (band(KeyBandPosition.middle), ('s3cret', isSecret: true)),
        (band(KeyBandPosition.bottom), ('287082', isSecret: true)),
        (button(loc.fieldWebsite), ('https://example.com', isSecret: false)),
        (button('PIN'), ('1234', isSecret: true)),
        (button('Member'), ('42', isSecret: false)),
      ]) {
        await tester.tap(target);
        await tester.pump(const Duration(seconds: 3));
        expect(copies, [copy]);
        copies.clear();
      }
    });
  });

  testWidgets('the form of an entry', (tester) async {
    final copies = recordCopiesOnAndroid();
    await withClock(Clock.fixed(time), () async {
      await show(tester, fields);
      await open(tester);
      await tester.tap(find.text(loc.editAction));
      await tester.pumpAndSettle();
      for (final (key, copy) in [
        ('UserName', ('jane', isSecret: false)),
        ('Password', ('s3cret', isSecret: true)),
        ('otp', ('287082', isSecret: true)),
        ('URL', ('https://example.com', isSecret: false)),
        ('PIN', ('1234', isSecret: true)),
        ('Member', ('42', isSecret: false)),
      ]) {
        final field = find.byWidgetPredicate(
          (w) => w is EntryField && w.fieldKey == KdbxKey(key),
        );
        await tester.ensureVisible(field);
        await tester.tap(
          find.descendant(of: field, matching: find.byIcon(AppIcons.more)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(loc.swipeCopyField).last);
        await tester.pumpAndSettle();
        expect(copies, [copy], reason: key);
        copies.clear();
      }
    });
  });

  testWidgets('a part of a text in the form of an entry', (tester) async {
    final copies = recordCopiesOnAndroid();
    // Showing the value selects all of it. The menu only opens for another
    // selection, like the first word.
    await show(tester, {
      'UserName': PlainValue('jane doe'),
      'PIN': ProtectedValue.fromString('secret pin'),
    });
    await open(tester);
    await tester.tap(find.text(loc.editAction));
    await tester.pumpAndSettle();
    for (final (key, copy) in [
      ('UserName', ('jane', isSecret: false)),
      ('PIN', ('secret', isSecret: true)),
    ]) {
      final field = find.byWidgetPredicate(
        (w) => w is EntryField && w.fieldKey == KdbxKey(key),
      );
      final reveal = find.descendant(
        of: field,
        matching: find.byType(ObscuredEntryFieldEditor),
      );
      if (copy.isSecret) {
        await tester.tap(reveal);
        await tester.pumpAndSettle();
      }
      final text = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      await tester.longPressAt(
        tester.getTopLeft(text) + const Offset(8, 8),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(copies, [copy], reason: 'shortcut for $key');
      copies.clear();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copies, [copy], reason: 'menu of $key');
      copies.clear();
    }
  });

  /// Takes the password which the generator of the form suggests.
  Future<void> usePassword(WidgetTester tester) async {
    await tester.tap(find.byType(EntryGenerateButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.generatorUse));
  }

  testWidgets('a password from the generator', (tester) async {
    final copies = recordCopiesOnAndroid();
    await show(tester, {});
    await tester.tap(find.text(loc.navGenerator));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PasswordGeneratorScreen),
        matching: find.byType(CopyButton),
      ),
    );
    await tester.pump();
    expect(copies.single.$1, isNotEmpty);
    expect(copies.single.isSecret, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('a generated password in a field without protection', (
    tester,
  ) async {
    final copies = recordCopiesOnAndroid();
    await show(tester, {'Password': PlainValue('')});
    await open(tester);
    await tester.tap(find.text(loc.editAction));
    await tester.pumpAndSettle();
    await usePassword(tester);
    await tester.pumpAndSettle();
    expect(copies.single.$1, isNotEmpty);
    expect(copies.single.isSecret, isTrue);
  });

  group('a copy which fails is not called copied:', () {
    /// [copy] tries once.
    Future<void> check(
      WidgetTester tester,
      Future<void> Function() copy, {
      Map<String, StringValue>? values,
      bool isInForm = true,
    }) async {
      final copies = recordCopiesOnAndroid(fails: true);
      await withClock(Clock.fixed(time), () async {
        await show(tester, values ?? fields);
        if (isInForm) {
          await open(tester);
          await tester.tap(find.text(loc.editAction));
          await tester.pumpAndSettle();
        }
        // The app shows a dialog for an error which nobody handles.
        final errors = <Object>[];
        await runZonedGuarded(copy, (error, _) => errors.add(error));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(copies, hasLength(1));
        expect(errors, [isA<PlatformException>()]);
        expect(find.text(loc.doneCopiedField), findsNothing);
        expect(find.text(loc.copiedToClipboard), findsNothing);
        expect(find.text(loc.entryCopied), findsNothing);
        await tester.pumpAndSettle();
      });
    }

    Finder field(String key) => find.byWidgetPredicate(
      (w) => w is EntryField && w.fieldKey == KdbxKey(key),
    );

    for (final key in ['UserName', 'Password', 'otp']) {
      testWidgets('the field $key', (tester) async {
        await check(tester, () async {
          await tester.ensureVisible(field(key));
          await tester.tap(
            find.descendant(
              of: field(key),
              matching: find.byIcon(AppIcons.more),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(loc.swipeCopyField).last);
          // The menu closes first.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        });
      });
    }

    testWidgets('a selected text', (tester) async {
      await check(tester, () async {
        final text = find.descendant(
          of: field('UserName'),
          matching: find.byType(EditableText),
        );
        await tester.longPressAt(
          tester.getTopLeft(text) + const Offset(8, 8),
        );
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      });
    });

    testWidgets('a generated password', (tester) async {
      await check(
        tester,
        values: {'Password': PlainValue('')},
        () => usePassword(tester),
      );
    });

    testWidgets('the generator', (tester) async {
      await check(tester, isInForm: false, () async {
        await tester.tap(find.text(loc.navGenerator));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(PasswordGeneratorScreen),
            matching: find.byType(CopyButton),
          ),
        );
      });
    });
  });

  testWidgets('a code, a link and an address of a mail', (tester) async {
    final copies = recordCopiesOnAndroid();
    const link = 'https://example.com/login?token=abc';
    await showAlone(tester, const FoundBand.code('482913'));
    await tester.tap(find.text(loc.entryCopyAction));
    await tester.pump(const Duration(seconds: 3));
    await showAlone(tester, FoundBand.link(Uri.parse(link)));
    await tester.tap(find.byTooltip(loc.mailCopyLink));
    await tester.pumpAndSettle();
    await showAlone(tester, const CopyButton(text: 'jane@example.com'));
    await tester.tap(find.text(loc.entryCopyAction));
    await tester.pump(const Duration(seconds: 3));
    expect(copies, [
      ('482913', isSecret: true),
      (link, isSecret: true),
      ('jane@example.com', isSecret: false),
    ]);
  });
}
