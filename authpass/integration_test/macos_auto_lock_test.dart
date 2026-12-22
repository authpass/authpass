import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_argon2_ffi.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/test_driver.dart';
import 'package:authpass/main.dart' show AuthPassApp;
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/app_auto_lock.dart';
import 'package:authpass/ui/widgets/auto_lock_preference.dart';
import 'package:authpass/ui/widgets/lock_activity.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
// Match the app's Material widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:provider/provider.dart';

class _MacTest extends TestDriverEnv {
  @override
  String get storageNamespace => 'macos-auto-lock-test';
}

class _MemoryVault extends FileSourceUrl {
  _MemoryVault(this.bytes)
    : super(Uri.parse('https://example.invalid/fixture.kdbx'), uuid: 'fixture');

  final Uint8List bytes;

  @override
  Stream<FileContent> load() => Stream.value(FileContent(bytes));

  @override
  FileSource copyWithDatabaseName(String databaseName) => this;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('macOS locks a dirty vault and restores Preferences', (
    tester,
  ) async {
    QuickUnlockStorage.debugForceNoBiometricSupport = true;
    await _MacTest().start();
    await tester.pumpAndSettle();
    final navigator = AuthPassApp.currentNavigatorKey!.currentState!;
    final bloc = navigator.context.read<KdbxBloc>();
    final data = navigator.context.read<AppDataBloc>();
    await data.update<void>((builder, _) => builder.idleLockMinutes = null);
    unawaited(navigator.push(PreferencesScreen.route()));
    await tester.pumpAndSettle();
    expect(find.byType(AutoLockPreference), findsOneWidget);
    final dropdown = find.byType(DropdownButton<IdleTimeout>);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    final option = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownMenuItem<IdleTimeout> &&
          widget.value == IdleTimeout.oneMinute,
    );
    await tester.tap(option.last);
    await tester.pumpAndSettle();
    expect((await data.load()).idleTimeout, IdleTimeout.oneMinute);
    expect(
      tester.widget<AppAutoLock>(find.byType(AppAutoLock)).timeout,
      IdleTimeout.oneMinute,
    );

    const password = 'synthetic';
    final credentials = Credentials(ProtectedValue.fromString(password));
    final file = KdbxFormat(FlutterArgon2()).create(credentials, 'fixture');
    final source = _MemoryVault(await file.save());
    final opened = (await bloc.openFile(source, credentials).last)
        .kdbxOpenedFile!
        .kdbxFile;
    final root = opened.body.rootGroup;
    root.addEntry(KdbxEntry.create(opened, root));
    expect(bloc.preserveOnLock, isTrue);
    await tester.pump(const Duration(seconds: 62));
    await tester.pumpAndSettle();
    expect(find.byType(AutoLockPreference), findsNothing);
    expect(find.byType(CredentialsScreen), findsOneWidget);
    expect(find.textContaining('1 minute of inactivity'), findsOneWidget);
    expect(find.textContaining('changes are still open'), findsOneWidget);
    expect(find.text('Change timeout'), findsNothing);
    expect(navigator.context.read<LockActivity>().allowCommand(), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CredentialsScreen), findsOneWidget);
    await tester.enterText(find.byType(PasswordInputField), password);
    await tester.ensureVisible(find.byKey(const ValueKey('continue')));
    await tester.tap(find.byKey(const ValueKey('continue')));
    await tester.pumpAndSettle();
    expect(find.byType(AutoLockPreference), findsOneWidget);
    expect(bloc.openedFilesKdbx.single, same(opened));
    expect(opened.isDirty, isTrue);
    await tester.tap(find.text('Change timeout'));
    await tester.pumpAndSettle();
    expect(find.byType(AutoLockPreference), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(AutoLockPreference), findsOneWidget);
  }, skip: !Platform.isMacOS);
}
