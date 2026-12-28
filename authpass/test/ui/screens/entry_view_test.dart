import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/hud.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/key_shape.dart';
import 'package:authpass/ui/widgets/swipe_to_copy.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';
import '../../util/passkey_fixture.dart';

/// Like Android, which enlarges small text more than large text.
class _UnevenScaler extends TextScaler {
  const _UnevenScaler();

  @override
  double scale(double fontSize) =>
      fontSize <= 13 ? fontSize * 1.3 : 13 * 1.3 + (fontSize - 13) * 0.6;

  @override
  double get textScaleFactor => 1.3;
}

/// Whether the first letter of [text] is drawn further left than the last one.
bool _startsLeft(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
  double left(int index) => paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      )
      .single
      .left;
  return left(0) < left(text.length - 1);
}

void main() {
  final loc = AppLocalizationsEn();
  final view = find.byType(EntryView);
  final form = find.byType(EntryDetails);
  final unsavedChanges = find.text(loc.unsavedChangesWarningTitle);

  const phone = Size(400, 900);
  const wide = Size(1200, 900);
  const token = 'otpauth://totp/x?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

  /// The code of [token] at this time is 287082.
  final time = DateTime.fromMillisecondsSinceEpoch(59000, isUtc: true);

  final login = <String, StringValue>{
    'UserName': PlainValue('jane'),
    'Password': ProtectedValue.fromString('s3cret'),
  };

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

  /// Shows the app with one entry in the list, next to another one.
  Future<UpgradeHarness> show(
    WidgetTester tester,
    Map<String, StringValue> fields, {
    Size size = phone,
    TargetPlatform platform = TargetPlatform.windows,
    TextScaler? textScaler,
    void Function(KdbxEntry entry)? prepare,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      for (final title in ['Login', 'Other']) {
        final entry = KdbxEntry.create(file, file.body.rootGroup)
          ..setString(KdbxKeyCommon.TITLE, PlainValue(title));
        if (title == 'Login') {
          for (final MapEntry(:key, :value) in fields.entries) {
            entry.setString(KdbxKey(key), value);
          }
          prepare?.call(entry);
        }
        file.body.rootGroup.addEntry(entry);
      }
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      theme: ThemeData(platform: platform),
      textScaler: textScaler,
    );
    return harness;
  }

  Future<void> select(WidgetTester tester, String title) async {
    await tester.tap(
      find.descendant(
        of: find.byType(PasswordList),
        matching: find.text(title),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<UpgradeHarness> open(
    WidgetTester tester,
    Map<String, StringValue> fields, {
    Size size = phone,
    TargetPlatform platform = TargetPlatform.windows,
    TextScaler? textScaler,
    void Function(KdbxEntry entry)? prepare,
  }) async {
    final harness = await show(
      tester,
      fields,
      size: size,
      platform: platform,
      textScaler: textScaler,
      prepare: prepare,
    );
    await select(tester, 'Login');
    expect(view, findsOneWidget);
    return harness;
  }

  Finder band(KeyBandPosition position) => find.byWidgetPredicate(
    (w) => w is KeyBand && w.position == position,
  );

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey modifier = LogicalKeyboardKey.control,
  }) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await tester.pump();
  }

  /// Ends the message about the copy.
  Future<void> wait(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 3));

  group('the key', () {
    testWidgets('copies each value with one tap', (tester) async {
      await withClock(Clock.fixed(time), () async {
        await open(tester, {...login, 'otp': ProtectedValue.fromString(token)});
        expect(find.byType(TextField), findsNothing);
        for (final (position, value) in [
          (KeyBandPosition.top, 'jane'),
          (KeyBandPosition.middle, 's3cret'),
          (KeyBandPosition.bottom, '287082'),
        ]) {
          await tester.tap(band(position));
          await tester.pump();
          expect(copied.removeLast(), value);
          expect(
            find.descendant(
              of: band(position),
              matching: find.text(loc.entryCopied),
            ),
            findsOneWidget,
          );
          await wait(tester);
          expect(find.text(loc.entryCopied), findsNothing);
        }
        expect(copied, isEmpty);
      });
    });

    testWidgets('shows the password only after a tap on the eye', (
      tester,
    ) async {
      await open(tester, login);
      expect(find.text('s3cret'), findsNothing);
      await tester.tap(find.byTooltip(loc.entryShowValue('Password')));
      await tester.pump();
      expect(find.text('s3cret'), findsOneWidget);
      expect(copied, isEmpty);
      await tester.tap(find.byTooltip(loc.entryHideValue('Password')));
      await tester.pump();
      expect(find.text('s3cret'), findsNothing);
    });

    testWidgets('hides a password which is not marked as protected', (
      tester,
    ) async {
      await open(tester, {'Password': PlainValue('s3cret')});
      expect(find.text('s3cret'), findsNothing);
    });

    testWidgets('says when the password is damaged', (tester) async {
      final harness = await open(tester, {'UserName': PlainValue('jane')});
      harness.entry().setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromBinary(Uint8List.fromList([0xff])),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: band(KeyBandPosition.middle),
          matching: find.text(loc.entryValueUnreadable),
        ),
        findsOneWidget,
      );
      await tester.tap(band(KeyBandPosition.middle));
      await tester.pump();
      expect(copied, isEmpty);
    });

    testWidgets('shows a password in the order in which it is typed, also '
        'from right to left', (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('he')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await open(tester, {'Password': ProtectedValue.fromString('abc123!')});
      expect(Directionality.of(tester.element(view)), TextDirection.rtl);
      await tester.tap(
        find.descendant(
          of: band(KeyBandPosition.middle),
          matching: find.byType(IconButton),
        ),
      );
      await tester.pump();
      expect(_startsLeft(tester, 'abc123!'), isTrue);
    });

    testWidgets('shows all values in the order in which they are typed', (
      tester,
    ) async {
      tester.platformDispatcher.localesTestValue = const [Locale('he')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await open(tester, {
        'UserName': PlainValue('admin!'),
        'URL': PlainValue('https://example.com/a!'),
        'Pin hint': PlainValue('blue.'),
        'Hebrew': PlainValue('עדי!'),
      });
      expect(Directionality.of(tester.element(view)), TextDirection.rtl);
      expect(_startsLeft(tester, 'admin!'), isTrue);
      expect(_startsLeft(tester, 'example.com/a!'), isTrue);
      expect(_startsLeft(tester, 'blue.'), isTrue);
      expect(_startsLeft(tester, 'עדי!'), isFalse);
      // They stay on the side of their labels.
      expect(
        tester.getRect(find.text('admin!')).right,
        moreOrLessEquals(
          tester.getRect(find.text('User')).right,
        ),
      );
    });

    testWidgets('has nothing to copy without a user name and a password', (
      tester,
    ) async {
      await open(tester, {});
      expect(find.text(loc.entryValueNone), findsNWidgets(2));
      await tester.tap(band(KeyBandPosition.top));
      await tester.tap(band(KeyBandPosition.middle));
      await tester.pump();
      expect(copied, isEmpty);
      expect(find.text(loc.entryCopied), findsNothing);
    });

    testWidgets('has the website in place of a code', (tester) async {
      await open(tester, {...login, 'URL': PlainValue('https://example.com/')});
      expect(
        find.descendant(
          of: band(KeyBandPosition.bottom),
          matching: find.text('example.com'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byIcon(AppIcons.copy).at(2));
      await tester.pump();
      expect(copied, ['https://example.com/']);
      await wait(tester);
    });

    testWidgets('offers to add a missing website, and starts there', (
      tester,
    ) async {
      final harness = await open(tester, login);
      await tester.tap(
        find.descendant(
          of: band(KeyBandPosition.bottom),
          matching: find.text(loc.entryAddWebsite),
        ),
      );
      await tester.pumpAndSettle();
      expect(form, findsOneWidget);
      // Nothing is changed before something is typed.
      final save = find.widgetWithText(FilledButton, loc.saveButtonLabel);
      expect(tester.widget<FilledButton>(save).enabled, isFalse);
      // Goes to the field which has the cursor.
      tester.testTextInput.enterText('example.com');
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pumpAndSettle();
      expect(form, findsNothing);
      expect(find.text(loc.entryAddWebsite), findsNothing);
      expect(
        find.descendant(
          of: band(KeyBandPosition.bottom),
          matching: find.text('example.com'),
        ),
        findsOneWidget,
      );
      final stored = (await tester.runAsync(harness.readStored))!;
      expect(
        stored.body.rootGroup.entries.first
            .getString(KdbxKeyCommon.URL)
            ?.getText(),
        'example.com',
      );
    });

    testWidgets('the Edit button starts in no field', (tester) async {
      await open(tester, login);
      await tester.tap(find.text(loc.entryAddWebsite));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.byTooltip(loc.cancel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.editAction));
      await tester.pumpAndSettle();
      expect(form, findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('has an empty part for an entry in the recycle bin', (
      tester,
    ) async {
      final harness = await open(tester, login);
      harness.file.deleteEntry(harness.entry('Login'));
      await tester.pumpAndSettle();
      expect(view, findsOneWidget);
      expect(find.byType(KeyShape), findsOneWidget);
      expect(band(KeyBandPosition.bottom), findsNothing);
    });

    testWidgets('has an empty part if the website is protected', (
      tester,
    ) async {
      await open(tester, {
        ...login,
        'URL': ProtectedValue.fromString('https://example.com/'),
      });
      expect(band(KeyBandPosition.bottom), findsNothing);
      expect(find.text(loc.fieldWebsite), findsOneWidget);
    });

    testWidgets('shows the website below a code', (tester) async {
      await withClock(Clock.fixed(time), () async {
        await open(tester, {
          ...login,
          'URL': PlainValue('https://example.com/'),
          'otp': ProtectedValue.fromString(token),
        });
        expect(find.text('https://example.com/'), findsOneWidget);
        expect(
          find.text('287082', findRichText: true),
          findsOneWidget,
        );
      });
    });

    for (final (name, value, message) in [
      (
        'damaged',
        'key=PRIVATE&step=PRIVATE',
        loc.otpErrorMessageGeneration(loc.otpInvalidKeyBody),
      ),
      (
        'counter-based',
        'otpauth://hotp/x?secret=GEZDGNBVGY3TQOJQ&counter=1',
        loc.otpUnsupportedTokenBody,
      ),
    ]) {
      testWidgets('says that a token is $name and copies nothing', (
        tester,
      ) async {
        await open(tester, {...login, 'otp': ProtectedValue.fromString(value)});
        expect(find.text(message), findsOneWidget);
        expect(find.textContaining('PRIVATE'), findsNothing);
        expect(
          tester.widget<KeyBand>(band(KeyBandPosition.bottom)).onTap,
          isNull,
        );
        await tester.tap(band(KeyBandPosition.bottom));
        await press(tester, LogicalKeyboardKey.keyT);
        expect(copied, isEmpty);
      });
    }

    testWidgets('makes a user name smaller before it breaks', (tester) async {
      Future<(double, double)> size(String name) async {
        await open(tester, {'UserName': PlainValue(name)});
        final text = find.text(name);
        final result = (
          tester.widget<Text>(text).style!.fontSize!,
          tester.getSize(text).height,
        );
        await tester.pumpWidget(const SizedBox());
        return result;
      }

      // Each letter of the font in tests is as wide as it is high.
      final (short, line) = await size('jane');
      expect(short, 17);
      final (fitted, height) = await size('jane.doe@mail.ex');
      expect(fitted, inExclusiveRange(12.9, 17));
      expect(height, lessThanOrEqualTo(line));
      final (long, lines) = await size('jane.doe@mail.example.com' * 2);
      expect(long, 15);
      expect(lines, greaterThan(line * 1.5));
    });

    testWidgets('also fits a user name if small text grows more', (
      tester,
    ) async {
      await open(
        tester,
        {'UserName': PlainValue('jane@mail.exa')},
        textScaler: const _UnevenScaler(),
      );
      final text = find.text('jane@mail.exa');
      final size = tester.widget<Text>(text).style!.fontSize!;
      expect(size, inExclusiveRange(12.9, 17));
      expect(
        tester.getSize(text).height,
        lessThan(const _UnevenScaler().scale(size) * 2),
      );
    });

    testWidgets('names each band for a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, login);
      final password = tester.getSemantics(
        find
            .descendant(
              of: band(KeyBandPosition.middle),
              matching: find.byType(InkWell),
            )
            .first,
      );
      expect(password.label, contains('Password'));
      expect(password.label, contains(loc.entryValueHidden));
      expect(password.label, isNot(contains('•')));
      expect(password.flagsCollection.isButton, isTrue);
      semantics.dispose();
    });

    for (final (name, size, scale) in [
      ('large text', phone, 2.0),
      ('a small screen', const Size(310, 700), 1.0),
      ('both', const Size(310, 700), 2.0),
      ('the largest text on a small screen', const Size(320, 700), 3.0),
    ]) {
      testWidgets('is a plain block with $name', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await withClock(Clock.fixed(time), () async {
          await open(tester, {
            'UserName': PlainValue('a.long.account.name@mail.example.com'),
            'Password': ProtectedValue.fromString('s3cret' * 6),
            'otp': ProtectedValue.fromString(token),
          }, size: size);
          final show = find.byTooltip(loc.entryShowValue('Password'));
          // The word makes room for the value.
          if (scale == 3) {
            expect(find.text(loc.entryCopyAction), findsNothing);
          }
          await tester.ensureVisible(show);
          await tester.tap(show);
          await tester.pump();
          expect(find.text('s3cret' * 6), findsOneWidget);
          expect(tester.takeException(), isNull);
          final material = tester.widget<Material>(
            find.descendant(
              of: band(KeyBandPosition.top),
              matching: find.byWidgetPredicate(
                (w) => w is Material && w.shape is KeyBandBorder,
              ),
            ),
          );
          expect((material.shape! as KeyBandBorder).plain, isTrue);
        });
      });
    }
  });

  test('the key is mirrored in languages written from right to left', () {
    const rect = Rect.fromLTWH(10, 20, 300, 60);
    for (final position in [KeyBandPosition.top, KeyBandPosition.bottom]) {
      final border = KeyBandBorder(position: position);
      final cutOff = position == KeyBandPosition.top
          ? rect.topRight + const Offset(-30, 5)
          : rect.bottomRight + const Offset(-30, -5);
      final mirrored = Offset(rect.left + rect.right - cutOff.dx, cutOff.dy);
      final ltr = border.getOuterPath(rect, textDirection: TextDirection.ltr);
      final rtl = border.getOuterPath(rect, textDirection: TextDirection.rtl);
      expect(ltr.contains(cutOff), isFalse);
      expect(ltr.contains(mirrored), isTrue);
      expect(rtl.contains(cutOff), isTrue);
      expect(rtl.contains(mirrored), isFalse);
      expect(ltr.contains(rect.center), isTrue);
      expect(rtl.contains(rect.center), isTrue);
    }
  });

  group('the other fields', () {
    testWidgets('are listed unless they are empty', (tester) async {
      await open(tester, {
        ...login,
        'Notes': PlainValue('One\nTwo'),
        'Pin': ProtectedValue.fromString('4711'),
        'Empty': PlainValue(''),
      });
      expect(find.text('One\nTwo'), findsOneWidget);
      expect(find.text('Pin'), findsOneWidget);
      expect(find.text('4711'), findsNothing);
      expect(find.text('Empty'), findsNothing);

      await tester.tap(find.byTooltip(loc.entryCopyValue('Pin')));
      await tester.pump();
      expect(copied, ['4711']);
      await tester.tap(find.byTooltip(loc.entryShowValue('Pin')));
      await tester.pump();
      expect(find.text('4711'), findsOneWidget);
      expect(find.text('s3cret'), findsNothing);
      await wait(tester);
    });

    testWidgets('leave out how to read a token', (tester) async {
      await withClock(Clock.fixed(time), () async {
        await open(tester, {
          'TOTP Seed': ProtectedValue.fromString(
            'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ',
          ),
          'TOTP Settings': PlainValue('30;6'),
        });
        expect(find.text('287082', findRichText: true), findsOneWidget);
        expect(find.text('TOTP Settings'), findsNothing);
        expect(find.textContaining('GEZD'), findsNothing);
      });
    });

    testWidgets('say when a value is damaged', (tester) async {
      final harness = await open(tester, login);
      harness.entry().setString(
        KdbxKey('Broken'),
        ProtectedValue.fromBinary(Uint8List.fromList([0xff])),
      );
      await tester.pumpAndSettle();
      expect(find.text('Broken'), findsOneWidget);
      expect(find.text(loc.entryValueUnreadable), findsOneWidget);
      expect(find.byTooltip(loc.entryCopyValue('Broken')), findsNothing);
    });

    testWidgets('show a passkey without its fields', (tester) async {
      await open(
        tester,
        login,
        prepare: (entry) => KdbxPasskey.write(
          entry,
          generatePasskey(username: 'jane.doe'),
          origin: 'https://login.example.com',
        ),
      );
      expect(find.text(loc.entryPasskeyLabel), findsOneWidget);
      expect(find.text('jane.doe'), findsOneWidget);
      expect(find.textContaining('PASSKEY'), findsNothing);
      await tester.tap(find.byTooltip(loc.entryPasskeyInfoTitle));
      await tester.pumpAndSettle();
      expect(find.text(loc.entryPasskeyInfoTitle), findsOneWidget);
    });

    testWidgets('show the attachments', (tester) async {
      await open(
        tester,
        login,
        prepare: (entry) => entry.createBinary(
          isProtected: false,
          name: 'codes.txt',
          bytes: Uint8List(3),
        ),
      );
      expect(find.text(loc.entryAttachments), findsOneWidget);
      expect(find.text(loc.sizeBytes(3)), findsOneWidget);
      await tester.tap(find.text('codes.txt'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text(loc.entryAttachmentOpenActionLabel), findsOneWidget);
      // Not possible on Linux, where this would only be an error.
      expect(
        find.text(loc.entryAttachmentShareActionLabel),
        AuthPassPlatform.isLinux ? findsNothing : findsOneWidget,
      );
    });
  });

  group('shortcuts', () {
    for (final (platform, modifier) in [
      (TargetPlatform.windows, LogicalKeyboardKey.control),
      (TargetPlatform.macOS, LogicalKeyboardKey.meta),
    ]) {
      testWidgets('copy and edit on ${platform.name}', (tester) async {
        await withClock(Clock.fixed(time), () async {
          await open(
            tester,
            {...login, 'otp': ProtectedValue.fromString(token)},
            size: wide,
            platform: platform,
          );
          for (final (key, value) in [
            (LogicalKeyboardKey.keyB, 'jane'),
            (LogicalKeyboardKey.keyC, 's3cret'),
            (LogicalKeyboardKey.keyT, '287082'),
          ]) {
            await press(tester, key, modifier: modifier);
            expect(copied.removeLast(), value);
            expect(copied, isEmpty);
          }
          await wait(tester);
          await press(tester, LogicalKeyboardKey.keyE, modifier: modifier);
          await tester.pumpAndSettle();
          expect(form, findsOneWidget);
          expect(view, findsNothing);
        });
      });
    }

    testWidgets('copy the selected text instead of the password', (
      tester,
    ) async {
      await open(tester, {...login, 'Notes': PlainValue('Hello')}, size: wide);
      final notes = find.descendant(
        of: view,
        matching: find.byType(EditableText),
      );
      final position = tester.getRect(notes).centerLeft + const Offset(10, 0);
      await tester.tapAt(position, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(position, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.keyC);
      expect(copied, ['Hello']);
    });

    testWidgets('copy the selected text of a field in the form', (
      tester,
    ) async {
      await open(tester, login, size: wide);
      await press(tester, LogicalKeyboardKey.keyE);
      await tester.pumpAndSettle();
      final user = find.widgetWithText(TextFormField, 'jane');
      await tester.tap(user);
      await tester.pump();
      tester
          .widget<TextFormField>(user)
          .controller!
          .selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 2,
      );
      await press(tester, LogicalKeyboardKey.keyC);
      expect(copied, ['ja']);
      await tester.pumpAndSettle();
    });

    testWidgets('copy the password while the search text is selected', (
      tester,
    ) async {
      await open(tester, login, size: wide);
      await press(tester, LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Log');
      // Selects the text.
      await press(tester, LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.keyC);
      expect(copied, ['s3cret']);
      await wait(tester);
    });
  });

  testWidgets('a right click offers to show a value in large letters', (
    tester,
  ) async {
    await open(tester, login);
    // Anywhere on the band.
    await tester.tapAt(
      tester.getRect(band(KeyBandPosition.top)).center,
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(find.text(loc.entryCopyValue('User')), findsOneWidget);
    await tester.tap(find.text(loc.fieldPresent));
    await tester.pumpAndSettle();
    expect(find.byType(FullScreenHud), findsOneWidget);
    expect(copied, isEmpty);
  });

  testWidgets('a long press on a band opens the menu and copies nothing', (
    tester,
  ) async {
    await open(tester, login, platform: TargetPlatform.android);
    expect(find.text(loc.entryCopyAction), findsOneWidget);
    for (final (position, name) in [
      (KeyBandPosition.top, 'User'),
      (KeyBandPosition.middle, 'Password'),
    ]) {
      await tester.longPressAt(tester.getRect(band(position)).center);
      await tester.pumpAndSettle();
      expect(find.text(loc.entryCopyValue(name)), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.text(loc.entryCopyValue(name)), findsNothing);
    }
    expect(copied, isEmpty);
  });

  group('editing', () {
    testWidgets('saves and shows the entry again', (tester) async {
      final harness = await open(tester, login);
      await tester.tap(find.text(loc.editAction));
      await tester.pumpAndSettle();
      expect(find.text(loc.entryEditTitle), findsOneWidget);
      final save = find.widgetWithText(FilledButton, loc.saveButtonLabel);
      expect(tester.widget<FilledButton>(save).enabled, isFalse);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'jane'),
        'jane.doe',
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).enabled, isTrue);
      await tester.tap(save);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pumpAndSettle();
      expect(form, findsNothing);
      expect(find.text('jane.doe'), findsOneWidget);
      expect(harness.file.hasChangesToSave, isFalse);
      final stored = (await tester.runAsync(harness.readStored))!;
      expect(
        stored.body.rootGroup.entries.first
            .getString(KdbxKeyCommon.USER_NAME)
            ?.getText(),
        'jane.doe',
      );
    });

    testWidgets('does not hold on to an entry which was not changed', (
      tester,
    ) async {
      await open(tester, login, size: wide);
      await press(tester, LogicalKeyboardKey.keyE);
      await tester.pumpAndSettle();
      expect(form, findsOneWidget);
      await select(tester, 'Other');
      expect(unsavedChanges, findsNothing);
      expect(form, findsNothing);
      expect(
        find.descendant(of: view, matching: find.text('Other')),
        findsOneWidget,
      );
    });

    testWidgets('asks before it leaves a change for another entry', (
      tester,
    ) async {
      final harness = await open(tester, login, size: wide);
      await press(tester, LogicalKeyboardKey.keyE);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'jane'),
        'jane.doe',
      );
      await tester.pumpAndSettle();
      await select(tester, 'Other');
      expect(unsavedChanges, findsOneWidget);
      await tester.tap(find.text(loc.unsavedChangesDiscardActionLabel));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: view, matching: find.text('Other')),
        findsOneWidget,
      );
      expect(harness.file.hasChangesToSave, isFalse);
    });

    testWidgets('a new entry opens as a form', (tester) async {
      final harness = await show(tester, login, size: wide);
      await press(tester, LogicalKeyboardKey.keyN);
      await tester.pumpAndSettle();
      expect(form, findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(EntryDetailsScreen),
          matching: find.text(loc.entryNewTitle),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip(loc.cancel));
      await tester.pumpAndSettle();
      expect(find.byType(EntryDetailsScreen), findsNothing);
      expect(harness.file.body.rootGroup.entries, hasLength(2));
    });
  });

  group('the list', () {
    final menu = find.byTooltip(loc.entryCopyAction);

    /// How far the arrow of the menu which stands with [label] points.
    IconData arrow(WidgetTester tester, String label) => tester
        .widget<Icon>(
          find.descendant(
            of: find.widgetWithText(ListTile, label),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Icon &&
                  (widget.icon == AppIcons.swipeLeft ||
                      widget.icon == AppIcons.swipeRight),
            ),
          ),
        )
        .icon!;

    testWidgets('one menu copies all values', (tester) async {
      await withClock(Clock.fixed(time), () async {
        await show(
          tester,
          {...login, 'otp': ProtectedValue.fromString(token)},
          platform: TargetPlatform.android,
        );
        for (final label in [
          loc.swipeCopyUsername,
          loc.swipeCopyPassword,
          loc.entryCopyValue(loc.entryCode),
        ]) {
          // The other entry has nothing to copy, and no menu.
          await tester.tap(menu);
          await tester.pumpAndSettle();
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }
        expect(copied, ['jane', 's3cret', '287082']);
        expect(view, findsNothing);
      });
    });

    testWidgets('the menu offers only what the entry has', (tester) async {
      await show(tester, {'UserName': PlainValue('jane')});
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text(loc.swipeCopyUsername), findsOneWidget);
      expect(find.text(loc.swipeCopyPassword), findsNothing);
      expect(find.text(loc.entryCopyValue(loc.entryCode)), findsNothing);
      // Nobody swipes on a computer.
      expect(find.text(loc.copyMenuSwipeLeft), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(loc.swipeCopyUsername), findsNothing);
      expect(find.text('Login'), findsOneWidget);
      expect(copied, isEmpty);
    });

    testWidgets('Back closes the menu before the entry', (tester) async {
      await show(tester, login, size: wide, platform: TargetPlatform.android);
      await select(tester, 'Login');
      expect(view, findsOneWidget);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text(loc.swipeCopyUsername), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(loc.swipeCopyUsername), findsNothing);
      expect(view, findsOneWidget);
    });

    for (final (language, passwordRight) in [('en', true), ('he', false)]) {
      testWidgets('the menu names the right swipe in $language', (
        tester,
      ) async {
        tester.platformDispatcher.localesTestValue = [Locale(language)];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);
        await show(
          tester,
          login,
          platform: TargetPlatform.android,
          textScaler: const TextScaler.linear(2),
        );
        final loc = lookupAppLocalizations(Locale(language));
        final (password, username) = passwordRight
            ? (AppIcons.swipeRight, AppIcons.swipeLeft)
            : (AppIcons.swipeLeft, AppIcons.swipeRight);
        await tester.tap(find.byTooltip(loc.entryCopyAction));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(arrow(tester, loc.swipeCopyPassword), password);
        expect(arrow(tester, loc.swipeCopyUsername), username);
        await tester.tapAt(Offset.zero);
        await tester.pumpAndSettle();

        // The swipe does what the menu says, and shows it on the free side.
        final row = find.text('Login');
        final gesture = await tester.startGesture(tester.getCenter(row));
        await gesture.moveBy(Offset(passwordRight ? 40 : -40, 0));
        await gesture.moveBy(Offset(passwordRight ? 200 : -200, 0));
        await tester.pump();
        final hint = tester.getCenter(find.text(loc.fieldPassword)).dx;
        expect(hint < 200, passwordRight);
        await gesture.up();
        await tester.pumpAndSettle();
        await tester.drag(row, Offset(passwordRight ? -300 : 300, 0));
        await tester.pumpAndSettle();
        expect(copied, ['s3cret', 'jane']);
      });
    }

    /// Copies [label] from the menu, and stops when the row is moved farthest.
    Future<void> copyFromMenu(
      WidgetTester tester,
      AppLocalizations loc,
      String label,
    ) async {
      await tester.tap(find.byTooltip(loc.entryCopyAction));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
    }

    for (final (language, passwordRight) in [('en', true), ('he', false)]) {
      testWidgets('the menu plays the swipe in $language', (tester) async {
        tester.platformDispatcher.localesTestValue = [Locale(language)];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);
        await show(
          tester,
          login,
          platform: TargetPlatform.android,
          textScaler: const TextScaler.linear(2),
        );
        final loc = lookupAppLocalizations(Locale(language));
        final row = find.text('Login');
        final place = tester.getCenter(row).dx;
        final width = tester.getSize(find.byType(SwipeToCopy).first).width;
        for (final (label, background, right) in [
          (loc.swipeCopyPassword, loc.fieldPassword, passwordRight),
          (loc.swipeCopyUsername, loc.fieldUserName, !passwordRight),
        ]) {
          copied.clear();
          await copyFromMenu(tester, loc, label);
          expect(find.text(label), findsNothing);
          final moved = tester.getCenter(row).dx - place;
          expect(moved, moreOrLessEquals((right ? 0.4 : -0.4) * width));
          // The whole label is next to the row, not behind it.
          final hint = tester.getRect(find.text(background));
          expect(right ? hint.right : width - hint.left, lessThan(moved.abs()));
          await tester.pumpAndSettle();
          expect(find.text(background), findsNothing);
          expect(tester.getCenter(row).dx, place);
          expect(copied, [right == passwordRight ? 's3cret' : 'jane']);
        }
      });
    }

    testWidgets('a real swipe ends the one from the menu', (tester) async {
      await show(tester, login, platform: TargetPlatform.android);
      final row = find.text('Login');
      final place = tester.getCenter(row).dx;
      await copyFromMenu(tester, loc, loc.swipeCopyUsername);
      expect(tester.getCenter(row).dx, lessThan(place));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(SwipeToCopy).first),
      );
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(200, 0));
      await tester.pump();
      expect(find.text(loc.fieldUserName), findsNothing);
      expect(find.text(loc.fieldPassword), findsOneWidget);
      expect(tester.getCenter(row).dx, greaterThan(place));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(row).dx, place);
      expect(copied, ['jane', 's3cret']);
    });

    testWidgets('no swipe is played where it teaches nothing', (tester) async {
      await withClock(Clock.fixed(time), () async {
        await show(
          tester,
          {...login, 'otp': ProtectedValue.fromString(token)},
          platform: TargetPlatform.android,
        );
        final place = tester.getCenter(find.text('Login'));
        // Codes have no swipe.
        await copyFromMenu(tester, loc, loc.entryCopyValue(loc.entryCode));
        expect(tester.getCenter(find.text('Login')), place);
        await tester.pumpAndSettle();

        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        for (final features in const [
          FakeAccessibilityFeatures(disableAnimations: true),
          FakeAccessibilityFeatures(reduceMotion: true),
        ]) {
          tester.platformDispatcher.accessibilityFeaturesTestValue = features;
          await tester.pumpAndSettle();
          await copyFromMenu(tester, loc, loc.swipeCopyPassword);
          expect(tester.getCenter(find.text('Login')), place);
          expect(find.text(loc.fieldPassword), findsNothing);
          await tester.pumpAndSettle();
        }
        expect(copied, ['287082', 's3cret', 's3cret']);
      });
    });

    testWidgets('a computer plays no swipe', (tester) async {
      await show(tester, login);
      final place = tester.getCenter(find.text('Login'));
      await copyFromMenu(tester, loc, loc.swipeCopyPassword);
      expect(tester.getCenter(find.text('Login')), place);
      expect(find.text(loc.fieldPassword), findsNothing);
      expect(copied, ['s3cret']);
    });

    testWidgets('offers a button for each value under the mouse', (
      tester,
    ) async {
      await show(tester, login, size: wide);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('Login')));
      await tester.pump();
      expect(menu, findsNothing);
      await tester.tap(find.byTooltip(loc.swipeCopyUsername));
      await tester.pump();
      await tester.tap(find.byTooltip(loc.swipeCopyPassword));
      await tester.pump();
      expect(copied, ['jane', 's3cret']);
      await mouse.moveTo(tester.getCenter(find.text('Other')));
      await tester.pump();
      expect(find.byTooltip(loc.swipeCopyUsername), findsNothing);
    });
  });
}
