import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/key_shape.dart';
import 'package:clock/clock.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/main_app_util.dart';
import '../../util/setup_util.dart';

class _Picker extends FileSelectorPlatform {
  XFile? file;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => file;
}

void main() {
  final loc = AppLocalizationsEn();
  final field = find.byType(EditableText);
  late SetupBloc bloc;

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    AppData? appData,
    ThemeData? theme,
    Locale? locale,
    Widget? home,
    bool quickUnlock = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bloc = (await tester.runAsync(SetupBloc.create))!;
    bloc.quickUnlock.supported = quickUnlock;
    await pumpMainApp(
      tester,
      bloc,
      home: home ?? CredentialsScreen(kdbxFilePath: bloc.source),
      appData: appData,
      theme: theme,
      locale: locale,
    );
  }

  Future<void> unlock(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('continue')));
    await tester.pumpAndSettle();
  }

  testWidgets('a wrong password stays in the field', (tester) async {
    await show(tester);
    expect(find.text(loc.unlockWrongPassword), findsNothing);
    await tester.enterText(field, 'wrong');
    await unlock(tester);

    final message = find.text(loc.unlockWrongPassword);
    expect(message, findsOneWidget);
    expect(tester.widget<EditableText>(field).controller.text, 'wrong');
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    expect(
      tester.getTopLeft(message).dy,
      greaterThan(tester.getBottomLeft(find.byType(KeyShape)).dy),
    );

    // It would be wrong again.
    await unlock(tester);
    expect(bloc.attempts, [('wrong', null)]);

    await tester.enterText(field, 'wrong2');
    await tester.pump();
    expect(message, findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(bloc.attempts.last, ('wrong2', null));
    expect(message, findsOneWidget);
  });

  testWidgets('an empty password can be wrong as well', (tester) async {
    await show(tester);
    await unlock(tester);
    expect(bloc.attempts, [('', null)]);
    expect(find.text(loc.unlockWrongPassword), findsOneWidget);
  });

  testWidgets('a key file is used, named and removed', (tester) async {
    final platform = FileSelectorPlatform.instance;
    final picker = _Picker()
      ..file = XFile.fromData(
        Uint8List.fromList('synthetic'.codeUnits),
        path: '/home/jane/secret/my.key',
      );
    FileSelectorPlatform.instance = picker;
    addTearDown(() => FileSelectorPlatform.instance = platform);

    await show(tester);
    await tester.enterText(field, 'same');
    await unlock(tester);
    expect(find.text(loc.unlockWrongPassword), findsOneWidget);

    await tester.tap(find.text(loc.keyFileNone));
    await tester.pumpAndSettle();
    expect(find.text('my.key'), findsOneWidget);
    expect(find.textContaining('jane'), findsNothing);
    expect(find.text(loc.unlockWrongPassword), findsNothing);

    // The same password can be right now.
    await unlock(tester);
    expect(bloc.attempts, [('same', null), ('same', 'synthetic')]);
    expect(find.text(loc.unlockWrongPasswordOrKeyFile), findsOneWidget);

    // Closing the file picker changes nothing.
    picker.file = null;
    await tester.tap(find.text('my.key'));
    await tester.pumpAndSettle();
    expect(find.text('my.key'), findsOneWidget);
    expect(find.text(loc.unlockWrongPasswordOrKeyFile), findsOneWidget);

    await tester.tap(find.byTooltip(loc.keyFileRemove));
    await tester.pumpAndSettle();
    expect(find.text(loc.keyFileNone), findsOneWidget);
    expect(find.text(loc.unlockWrongPasswordOrKeyFile), findsNothing);
  });

  group('the right password', () {
    Future<void> open(WidgetTester tester, {bool turnOff = false}) async {
      await show(tester, quickUnlock: true);
      await tester.runAsync(bloc.openVault);
      bloc.password = 'right';
      if (turnOff) {
        await tester.tap(find.byType(Switch));
        await tester.pump();
      }
      await tester.enterText(field, 'right');
      await unlock(tester);
      expect(find.byType(CredentialsScreen), findsNothing);
      expect(find.byType(MainAppScaffold), findsOneWidget);
    }

    testWidgets('opens the vault and adds it to quick unlock', (tester) async {
      await open(tester);
      expect(bloc.addToQuickUnlock, isTrue);
    });

    testWidgets('is not stored with the switch off', (tester) async {
      await open(tester, turnOff: true);
      expect(bloc.addToQuickUnlock, isFalse);
    });

    testWidgets('is never stored while filling in another app', (tester) async {
      const channel = MethodChannel('app.authpass/popup/v1');
      final messenger = tester.binding.defaultBinaryMessenger;
      String? session = 'legacy';
      messenger.setMockMethodCallHandler(channel, (call) async => session);
      await AndroidPopupSession.initialize();
      addTearDown(() async {
        session = null;
        await AndroidPopupSession.initialize();
        messenger.setMockMethodCallHandler(channel, null);
      });

      await show(tester, quickUnlock: true);
      expect(find.byType(Switch), findsNothing);
      await tester.enterText(field, 'wrong');
      await unlock(tester);
      expect(bloc.addToQuickUnlock, isFalse);
    });
  });

  testWidgets('says where the vault is and when it was open', (tester) async {
    await withClock(Clock.fixed(DateTime(2026, 12, 25, 9)), () async {
      for (final (lastOpened, expected) in [
        (DateTime(2026, 12, 25, 1), loc.vaultOpenedToday),
        (DateTime(2026, 12, 24, 23), loc.vaultOpenedYesterday),
        (
          DateTime(2026, 12, 3),
          (String location) => loc.vaultOpenedOn(location, 'Dec 3, 2026'),
        ),
      ]) {
        bloc = (await tester.runAsync(SetupBloc.create))!;
        final location = bloc.source.location(loc);
        await show(
          tester,
          appData: AppData(
            (b) => b.previousFiles.add(
              recentVault(
                bloc.source.uuid,
                '/x.kdbx',
                lastOpenedAt: lastOpened,
              ),
            ),
          ),
        );
        expect(find.text(expected(location)), findsOneWidget);
        expect(find.textContaining('/synthetic'), findsNothing);
      }
    });
  });

  testWidgets('a vault which is open already is no error', (tester) async {
    // The button shows progress until the dialog is closed.
    Future<void> unlock() async {
      await tester.tap(find.byKey(const ValueKey('continue')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await show(tester);
    await tester.runAsync(bloc.openVault);
    final open = bloc.fileForFileSource(bloc.source)!.kdbxFile;
    bloc.openError = FileAlreadyOpenException(
      newFileSource: bloc.source,
      newFile: open,
      openFileSource: bloc.source,
      openFile: open,
    );
    await unlock();
    expect(find.text(loc.errorOpenFileAlreadyOpenTitle), findsOneWidget);
    expect(find.text(loc.dialogReportErrorForum), findsNothing);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // Everything else can be reported.
    bloc.openError = StateError('synthetic');
    await unlock();
    expect(find.text(loc.errorUnlockFileTitle), findsOneWidget);
    expect(find.text(loc.dialogReportErrorForum), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  });

  testWidgets('another vault can be chosen', (tester) async {
    await show(tester);
    await tester.tap(find.byIcon(AppIcons.expandMore));
    await tester.pumpAndSettle();
    expect(find.byType(SelectFileScreen), findsOneWidget);
    expect(find.byType(CredentialsScreen), findsNothing);
  });

  testWidgets('a draft is only unlocked, not exchanged', (tester) async {
    final verified = <String>[];
    bloc = (await tester.runAsync(SetupBloc.create))!;
    await show(
      tester,
      quickUnlock: true,
      home: CredentialsScreen(
        kdbxFilePath: bloc.source,
        verifyDraft: (password, keyFile) {
          verified.add(password);
          return password == 'right';
        },
      ),
    );
    expect(find.byIcon(AppIcons.expandMore), findsNothing);
    expect(find.byType(Switch), findsNothing);
    await tester.enterText(field, 'wrong');
    await unlock(tester);
    expect(find.text(loc.unlockWrongPassword), findsOneWidget);
    await tester.enterText(field, 'right');
    await unlock(tester);
    expect(find.text(loc.unlockWrongPassword), findsNothing);
    expect(verified, ['wrong', 'right']);
    expect(bloc.attempts, isEmpty);
  });

  group('fits', () {
    for (final (kind, size, scale, theme, locale) in [
      ('on a phone', const Size(400, 900), 1.0, authPassLightTheme, null),
      ('on a small phone', const Size(320, 568), 1.0, authPassDarkTheme, null),
      ('with large text', const Size(400, 900), 3.0, authPassLightTheme, null),
      (
        'with large text on a small phone',
        const Size(320, 568),
        3.0,
        authPassLightTheme,
        null,
      ),
      ('on a desktop', const Size(1200, 900), 1.0, authPassDarkTheme, null),
      (
        'from right to left',
        const Size(400, 900),
        1.0,
        authPassLightTheme,
        const Locale('ar'),
      ),
    ]) {
      testWidgets(kind, (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await show(
          tester,
          size: size,
          theme: theme,
          locale: locale,
          quickUnlock: true,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(Switch), findsOneWidget);
        await tester.enterText(field, 'wrong');
        final button = find.byKey(const ValueKey('continue'));
        await tester.ensureVisible(button);
        await unlock(tester);
        expect(tester.takeException(), isNull);
        final key = tester.getRect(find.byType(KeyShape));
        // The bow is at the start.
        final eye = tester.getCenter(find.byType(IconButton).last);
        expect(eye.dx > key.center.dx, locale == null);

        // The whole message is on the screen, or as much as there is space for.
        final message = tester.getRect(
          find.textContaining(RegExp('not the right password')),
        );
        final body = tester.getRect(find.byType(SingleChildScrollView));
        expect(message.top, greaterThanOrEqualTo(body.top));
        if (message.height > body.height) {
          expect(message.top, body.top);
        } else {
          expect(message.bottom, lessThanOrEqualTo(body.bottom));
        }
      });
    }
  });

  testWidgets('the locked screen names no vault', (tester) async {
    await show(tester, home: const SizedBox(), quickUnlock: true);
    await tester.runAsync(bloc.openVault);
    expect(
      await tester.runAsync(() => bloc.enableQuickUnlock(bloc.source)),
      isTrue,
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(LockedScreen.route())
        .ignore();
    await tester.pumpAndSettle();
    expect(find.text(loc.lockedTitle), findsOneWidget);
    expect(find.text(loc.unlockVaultAction), findsOneWidget);
    expect(find.text(loc.closePasswordFiles), findsOneWidget);
    expect(find.textContaining(bloc.source.displayName), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
