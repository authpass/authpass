import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/earlier_values.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';
import '../../util/passkey_fixture.dart';

typedef _Change = void Function(KdbxEntry entry);

_Change _set(KdbxKey key, String value) =>
    (entry) => entry.setString(key, PlainValue(value));

_Change _setPassword(String value) =>
    (entry) => entry.setString(
      KdbxKeyCommon.PASSWORD,
      ProtectedValue.fromString(value),
    );

void main() {
  final loc = AppLocalizationsEn();
  final now = DateTime(2026, 12, 28, 14, 30);
  final pin = KdbxKey('Support PIN');
  final useAgain = find.text(loc.earlierUseAgain);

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

  /// Opens an entry after each of [changes] was saved at its time.
  Future<(UpgradeHarness, KdbxEntry)> open(
    WidgetTester tester,
    Map<DateTime, _Change> changes, {
    Size size = const Size(400, 1100),
    TextScaler? textScaler,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      late KdbxFile file;
      late KdbxEntry entry;
      withClock(Clock.fixed(changes.keys.first), () {
        file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
        entry = KdbxEntry.create(file, file.body.rootGroup)
          ..setString(KdbxKeyCommon.TITLE, PlainValue('Bank'))
          ..setString(KdbxKeyCommon.USER_NAME, PlainValue('jane'));
        file.body.rootGroup.addEntry(entry);
      });
      for (final MapEntry(key: time, value: change) in changes.entries) {
        withClock(Clock.fixed(time), () {
          change(entry);
          file.markClean(file.dirtyObjects);
        });
      }
      return UpgradeHarness.open(await file.save());
    }))!;
    await pumpMainApp(tester, harness.bloc, textScaler: textScaler);
    await tester.tap(
      find.descendant(
        of: find.byType(PasswordList),
        matching: find.text('Bank'),
      ),
    );
    await tester.pumpAndSettle();
    return (
      harness,
      harness.bloc.openedFilesKdbx.single.body.rootGroup.entries.single,
    );
  }

  void testAt(String name, Future<void> Function(WidgetTester) test) =>
      testWidgets(
        name,
        (tester) => withClock(Clock.fixed(now), () => test(tester)),
      );

  final start = DateTime(2026, 3, 2, 9);

  testAt('says nothing if there never was another value', (tester) async {
    await open(tester, {start: _setPassword('first')});
    expect(find.byType(EntryView), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(EarlierValues),
        matching: find.byType(TextButton),
      ),
      findsNothing,
    );
  });

  testAt('shows the last password for a few days', (tester) async {
    final (_, entry) = await open(tester, {
      start: _setPassword('first'),
      DateTime(2026, 9, 2, 9): _setPassword('second'),
      DateTime(2026, 12, 28, 8, 47): _setPassword('third'),
    });
    expect(
      find.text(loc.earlierPasswordUntil(loc.timeToday('8:47 AM'))),
      findsOneWidget,
    );
    // Too close to what somebody taps every day.
    expect(useAgain, findsNothing);
    expect(find.text('second'), findsNothing);

    final row = find.byType(EarlierValues).first;
    await tester.tap(
      find.descendant(
        of: row,
        matching: find.byTooltip(loc.entryShowValue(loc.fieldPassword)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: row,
        matching: find.byTooltip(loc.entryCopyValue(loc.fieldPassword)),
      ),
    );
    await tester.pumpAndSettle();
    expect(copied, ['second']);
    expect(entry.isDirty, isFalse);

    await tester.tap(find.text(loc.earlierMore(1)));
    await tester.pumpAndSettle();
    expect(useAgain, findsNWidgets(2));
    expect(find.text(loc.earlierUntil('Sep 2')), findsOneWidget);
  });

  testAt('uses an older password again, and undoes that', (tester) async {
    final (_, entry) = await open(tester, {
      start: _setPassword('first'),
      DateTime(2026, 9, 2, 9): _setPassword('second'),
    });
    String? password() => entry.getString(KdbxKeyCommon.PASSWORD)?.getText();

    expect(useAgain, findsNothing);
    await tester.tap(find.text(loc.earlierPassword(1)));
    await tester.pumpAndSettle();
    await tester.tap(useAgain);
    await tester.pumpAndSettle();
    expect(password(), 'first');
    expect(find.text(loc.earlierPasswordBack), findsOneWidget);
    // It is saved like every other change.
    expect(find.byTooltip(loc.saveButtonLabel), findsWidgets);

    await tester.tap(find.text(loc.undoButtonLabel));
    await tester.pumpAndSettle();
    expect(password(), 'second');
    expect(find.text(loc.changeUndone), findsOneWidget);
  });

  testAt('has the earlier values of other fields', (tester) async {
    final (_, entry) = await open(tester, {
      start: (e) {
        _setPassword('first')(e);
        _set(pin, '4417')(e);
        _set(KdbxKey('Notes'), 'Old notes')(e);
      },
      DateTime(2026, 9, 2, 9): _set(KdbxKey('Notes'), 'New notes'),
      DateTime(2026, 9, 3, 9): (e) => e.removeString(pin),
    });
    await tester.tap(find.text(loc.earlierValue(1)));
    await tester.pumpAndSettle();
    expect(find.text('Old notes'), findsOneWidget);
    await tester.tap(find.text(loc.earlierValue(1)));
    await tester.pumpAndSettle();
    expect(find.text('Old notes'), findsNothing);

    // Nothing else says that there was one.
    await tester.tap(find.text(loc.earlierRemoved(pin.key)));
    await tester.pumpAndSettle();
    await tester.tap(useAgain);
    await tester.pumpAndSettle();
    expect(entry.getString(pin)?.getText(), '4417');
    expect(find.text(loc.earlierValueBack(pin.key)), findsOneWidget);
    expect(find.text(loc.earlierRemoved(pin.key)), findsNothing);
  });

  testAt('brings back a removed passkey', (tester) async {
    final (_, entry) = await open(tester, {
      start: (e) => KdbxPasskey.write(e, generatePasskey()),
      DateTime(2026, 9, 2, 9): (e) =>
          KdbxPasskey.fields.forEach(e.removeString),
    });
    expect(find.text('example.com'), findsNothing);
    await tester.tap(find.text(loc.earlierPasskey(1)));
    await tester.pumpAndSettle();
    expect(find.text('example.com'), findsOneWidget);
    await tester.tap(useAgain);
    await tester.pumpAndSettle();
    expect(KdbxPasskey.isPresent(entry), isTrue);
    expect(find.text(loc.earlierPasskeyBack), findsOneWidget);
    expect(entry.earlierValues(const PasskeyPart()), isEmpty);
  });

  testAt('never shows the key of an earlier code', (tester) async {
    const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    await open(tester, {
      start: _set(KdbxKey('otp'), 'otpauth://totp/x?secret=$secret'),
      DateTime(2026, 9, 2, 9): (e) => e.removeString(KdbxKey('otp')),
    });
    await tester.tap(find.text(loc.earlierCode(1)));
    await tester.pumpAndSettle();
    expect(find.text(loc.earlierCodeSince('Mar 2')), findsOneWidget);
    expect(find.textContaining(secret), findsNothing);
    expect(
      find.descendant(
        of: find.byType(EarlierValues),
        matching: find.byTooltip(loc.entryCopyValue('')),
      ),
      findsNothing,
    );
  });

  testAt('has room for large text', (tester) async {
    await open(
      tester,
      {
        start: _setPassword('first-but-very-long-password-0123456789-abcdef'),
        DateTime(2026, 9, 2, 9): _setPassword('second'),
      },
      size: const Size(320, 1400),
      textScaler: const TextScaler.linear(2),
    );
    await tester.tap(find.text(loc.earlierPassword(1)));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(EarlierValues).first,
        matching: find.byTooltip(loc.entryShowValue(loc.fieldPassword)),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(useAgain);
    expect(useAgain.hitTestable(), findsOneWidget);
  });
}
