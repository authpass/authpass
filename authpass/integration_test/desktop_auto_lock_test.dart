import 'dart:async';
import 'dart:io';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/recovery_store.dart';
import 'package:authpass/bloc/kdbx_argon2_ffi.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/test_driver.dart';
import 'package:authpass/main.dart' show AuthPassApp;
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/app_auto_lock.dart';
import 'package:authpass/ui/widgets/auto_lock_preference.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/lock_activity.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/utils/path_utils.dart';
// Match the app's Material widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:provider/provider.dart';

import 'windows_lock_messages.dart';

class _DesktopTest extends TestDriverEnv {
  @override
  String get storageNamespace => '${Platform.operatingSystem}-auto-lock-test';
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('desktop releases a dirty vault and restores unsubmitted edits', (
    tester,
  ) async {
    QuickUnlockStorage.debugForceNoBiometricSupport = true;
    final env = _DesktopTest();
    final phase = Platform.environment['AUTHPASS_TEST_RECOVERY_PHASE'];
    final restart = phase == 'restore';
    final workstation = Platform.isWindows && phase == 'workstation';
    const password = 'synthetic';
    final credentials = Credentials(ProtectedValue.fromString(password));
    final directory = await PathUtils().getAppDataDirectory();
    final source = FileSourceLocal(
      directory.childFile('fixture.kdbx'),
      uuid: 'fixture',
    );
    if (!restart) {
      await RecoveryStore().remove(source.uuid);
      final file = KdbxFormat(FlutterArgon2()).create(credentials, 'fixture');
      await source.file.writeAsBytes(await file.save(), flush: true);
      file.dispose();
    }
    await env.start();
    await tester.pumpAndSettle();
    // The test window may be inactive behind another window.
    final lock = tester.state<AppAutoLockState>(find.byType(AppAutoLock));
    lock.didChangeAppLifecycleState(AppLifecycleState.resumed);
    final navigator = AuthPassApp.currentNavigatorKey!.currentState!;
    final bloc = navigator.context.read<KdbxBloc>();
    Finder field(String text) => find.byWidgetPredicate(
      (widget) => widget is EditableText && widget.controller.text == text,
    );
    KdbxFile? opened;
    if (!restart) {
      final data = navigator.context.read<AppDataBloc>();
      await data.update<void>((builder, _) => builder.idleLockMinutes = null);
      unawaited(navigator.push(PreferencesScreen.route()));
      await tester.pumpAndSettle();
      expect(find.byType(AutoLockPreference), findsOneWidget);
      final dropdown = tester.widget<DropdownButton<IdleTimeout>>(
        find.byType(DropdownButton<IdleTimeout>),
      );
      final selected = workstation ? IdleTimeout.never : IdleTimeout.oneMinute;
      dropdown.onChanged!(selected);
      IdleTimeout timeout() =>
          tester.widget<AppAutoLock>(find.byType(AppAutoLock)).timeout;
      for (var i = 0; i < 50 && timeout() != selected; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      expect((await data.load()).idleTimeout, selected);
      expect(timeout(), selected);

      opened = (await bloc.openFile(source, credentials).last)
          .kdbxOpenedFile!
          .kdbxFile;
      final root = opened.body.rootGroup;
      final entry = KdbxEntry.create(opened, root);
      root.addEntry(entry);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('original title'));
      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/test-editor'),
            builder: (_) => KeyboardHandler(
              systemWideShortcuts: false,
              child: EntryDetailsScreen(entry: entry),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(field('original title'), 'unsubmitted change');
      await tester.pumpAndSettle();
      expect(entry.getString(KdbxKeyCommon.TITLE)?.getText(), 'original title');
      expect(bloc.preserveOnLock, isTrue);
      if (workstation) {
        // A dedicated desktop operator can now press Win+L. This test never
        // locks the host itself.
        debugPrint('Ready for Windows workstation lock');
      } else {
        await tester.pump(const Duration(seconds: 62));
      }
      for (
        var i = 0;
        i < 100 && find.byType(CredentialsScreen).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      expect(find.byType(AutoLockPreference), findsNothing);
      expect(
        find.textContaining(
          workstation ? 'Your device was locked' : '1 minute of inactivity',
        ),
        findsOneWidget,
      );
    }
    expect(find.byType(CredentialsScreen), findsOneWidget);
    expect(find.textContaining('encrypted recovery copy'), findsOneWidget);
    expect(bloc.openedFilesKdbx, isEmpty);
    expect(find.byType(EntryDetailsScreen, skipOffstage: false), findsNothing);
    final encrypted = await RecoveryStore().read(source.uuid);
    expect(encrypted, isNotNull);
    expect(
      String.fromCharCodes(encrypted!),
      isNot(contains('unsubmitted change')),
    );
    final original = await bloc.kdbxFormat.read(
      await source.file.readAsBytes(),
      credentials,
    );
    expect(original.body.rootGroup.getAllEntries(), isEmpty);
    original.dispose();
    if (phase == 'lock' || workstation) {
      return;
    }
    expect(find.text('Change timeout'), findsNothing);
    expect(navigator.context.read<LockActivity>().allowCommand(), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CredentialsScreen), findsOneWidget);
    lock.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.enterText(find.byType(PasswordInputField), password);
    await tester.ensureVisible(find.byKey(const ValueKey('continue')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('continue')));
    for (var i = 0; i < 50 && bloc.openedFilesKdbx.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(bloc.openedFilesKdbx, hasLength(1));
    final restored = bloc.openedFilesKdbx.single;
    if (opened != null) {
      expect(restored, isNot(same(opened)));
    }
    expect(restored.isDirty, isTrue);
    expect(field('unsubmitted change'), findsOneWidget);
    expect(
      restored.body.rootGroup
          .getAllEntries()
          .single
          .getString(KdbxKeyCommon.TITLE)
          ?.getText(),
      'original title',
    );
    if (!restart) {
      await tester.tap(find.text('Change timeout'));
      await tester.pumpAndSettle();
      expect(find.byType(AutoLockPreference), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    expect(field('unsubmitted change'), findsOneWidget);
    final save = find.widgetWithIcon(IconButton, Icons.save).hitTestable();
    expect(save, findsOneWidget);
    await tester.tap(save);
    final store = RecoveryStore();
    for (var i = 0; i < 50 && await store.read(source.uuid) != null; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(restored.isDirty, isFalse);
    expect(await store.read(source.uuid), isNull);
    final saved = await bloc.kdbxFormat.read(
      await source.file.readAsBytes(),
      credentials,
    );
    expect(
      saved.body.rootGroup
          .getAllEntries()
          .single
          .getString(KdbxKeyCommon.TITLE)
          ?.getText(),
      'unsubmitted change',
    );
    saved.dispose();
    if (Platform.isWindows) {
      await _windowsSignals(tester, navigator, bloc, source, credentials);
    }
    await source.file.delete();
  }, skip: !Platform.isMacOS && !Platform.isWindows);
}

Future<void> _windowsSignals(
  WidgetTester tester,
  NavigatorState navigator,
  KdbxBloc bloc,
  FileSourceLocal source,
  Credentials credentials,
) async {
  final messages = WindowsLockMessages();
  final data = navigator.context.read<AppDataBloc>();
  await data.update<void>(
    (builder, _) => builder.idleLockMinutes = IdleTimeout.never.storedMinutes,
  );
  await tester.pumpAndSettle();
  final host = tester.widget<AppAutoLock>(find.byType(AppAutoLock));
  expect(host.timeout, IdleTimeout.never);
  expect(host.nativeSignals, isTrue);
  expect(bloc.openedFilesKdbx, hasLength(1));

  Future<void> reopen() async {
    await bloc.openFile(source, credentials).last;
    unawaited(
      navigator.pushAndRemoveUntil(MainAppScaffold.route(), (_) => false),
    );
    await tester.pumpAndSettle();
    expect(bloc.openedFilesKdbx, hasLength(1));
  }

  Future<void> locked(String text, {bool covered = false}) async {
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (bloc.openedFilesKdbx.isEmpty &&
          messages.covered == covered &&
          find.textContaining(text).evaluate().isNotEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
    expect(bloc.openedFilesKdbx, isEmpty);
    expect(find.textContaining(text), findsOneWidget);
    expect(messages.covered, covered);
    expect(messages.inputEnabled, !covered);
  }

  const system = 'Your device was locked';
  const sleep = 'Your computer went to sleep';
  messages.lock();
  messages.unlock();
  await locked(system);
  await reopen();
  messages.disconnect();
  messages.reconnect();
  await locked(system);
  await reopen();
  messages.suspend();
  // A session check cannot remove the cover while power is suspended.
  messages.reconnect();
  await locked(sleep, covered: true);
  // An unattended wake can have no follow-up user-present broadcast.
  messages.resume();
  await locked(sleep);
  await reopen();
  messages.resume();
  messages.userPresent();
  await locked(sleep);
  debugPrint(
    'Verified Windows session, disconnect, suspend, cover and missed suspend with Never',
  );
}
