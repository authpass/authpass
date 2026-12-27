import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kdbx/kdbx.dart' show KdbxInvalidKeyException;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _Source extends Fake implements FileSource {
  @override
  String get displayName => 'Synthetic vault';

  @override
  String get uuid => 'synthetic';

  @override
  String location(AppLocalizations loc) => 'This device';

  @override
  String? saveNotice(AppLocalizations loc) => null;

  @override
  Future<void> contentPreCache() async {}
}

class _NoBiometrics extends Fake implements QuickUnlockStorage {
  @override
  Future<bool> supportsBiometricKeyStore() async => false;
}

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Analytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _Events();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The file is damaged until it is restored.
class _Bloc extends Fake implements KdbxBloc {
  final source = _Source();
  final opened = <String>[];
  var stored = Uint8List(0);
  Object? openError;
  Object restoreError = StateError('synthetic');
  bool failRestore = false;
  var restored = 0;

  @override
  final QuickUnlockStorage quickUnlockStorage = _NoBiometrics();

  @override
  Stream<OpenFileResult> openFileWithPassword(
    FileSource file, {
    required String password,
    Uint8List? keyFile,
    bool addToQuickUnlock = false,
  }) {
    opened.add(password);
    if (openError case final error?) {
      return Stream.error(error);
    }
    if (restored > 0) {
      // Keeps the screen, which would show the database otherwise.
      return Stream.error(KdbxInvalidKeyException());
    }
    return Stream.error(
      InterruptedSaveException(
        fileSource: file,
        stored: stored,
        copy: RecoveryCopy(
          Uint8List(1),
          previous: Uint8List(2),
          savedAt: DateTime(2026, 12, 25, 13, 45),
        ),
      ),
    );
  }

  @override
  Future<void> restoreInterruptedSave(
    InterruptedSaveException interrupted,
  ) async {
    if (failRestore) {
      throw restoreError;
    }
    restored++;
  }
}

class _Deps extends Fake implements Deps {
  _Deps(this.kdbxBloc);

  @override
  final KdbxBloc kdbxBloc;

  @override
  final Analytics analytics = _Analytics();
}

void main() {
  final loc = AppLocalizationsEn();
  late _Bloc bloc;

  setUpAll(initializeDateFormatting);

  /// Behind the dialog, the progress indicator never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  setUp(() => bloc = _Bloc());

  Future<void> enterPassword(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<KdbxBloc>.value(value: bloc),
          Provider<Deps>.value(value: _Deps(bloc)),
          Provider.value(value: FormatUtils(locale: 'en')),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: CredentialsScreen(kdbxFilePath: bloc.source),
        ),
      ),
    );
    await tester.enterText(find.byType(EditableText), 'synthetic');
    await tester.tap(find.text(loc.unlockVaultAction));
    await settle(tester);
  }

  Future<void> unlock(
    WidgetTester tester, {
    String body = 'Synthetic vault is damaged',
  }) async {
    await enterPassword(tester);
    expect(find.text(loc.interruptedSaveTitle), findsOneWidget);
    expect(find.textContaining(body), findsOneWidget);
    expect(find.textContaining('12/25/2026'), findsOneWidget);
  }

  testWidgets('restores the file and opens it', (tester) async {
    await unlock(tester);
    await tester.tap(find.text(loc.interruptedSaveRestore));
    await tester.pumpAndSettle();
    expect(bloc.restored, 1);
    expect(bloc.opened, ['synthetic', 'synthetic']);
  });

  testWidgets('does not call an intact file damaged', (tester) async {
    bloc.stored = Uint8List(2);
    await unlock(tester, body: 'Your last changes are not in the file');
    expect(find.textContaining('damaged'), findsNothing);
  });

  testWidgets('only points to the app in the autofill picker', (tester) async {
    const channel = MethodChannel('app.authpass/popup/v1');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'session' ? 'picker' : null,
    );
    await AndroidPopupSession.initialize();
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await AndroidPopupSession.initialize();
    });
    await enterPassword(tester);
    expect(find.textContaining('Open the AuthPass app'), findsOneWidget);
    expect(find.text(loc.interruptedSaveRestore), findsNothing);
    expect(bloc.restored, 0);
    // Only one error can be shown at a time, also in the next test.
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('explains that there is not enough memory', (tester) async {
    bloc.openError = const NotEnoughMemoryException();
    await enterPassword(tester);
    expect(
      find.text(loc.errorUnlockFileMemory(loc.vaultProtection)),
      findsOneWidget,
    );
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();

    bloc
      ..openError = null
      ..failRestore = true
      ..restoreError = const NotEnoughMemoryException();
    await tester.tap(find.text(loc.unlockVaultAction));
    await settle(tester);
    await tester.tap(find.text(loc.interruptedSaveRestore));
    await settle(tester);
    expect(find.text(loc.errorWhileSavingMemory), findsOneWidget);
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('changes nothing if the user cancels', (tester) async {
    await unlock(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(bloc.restored, 0);
    expect(bloc.opened, ['synthetic']);
    expect(find.text(loc.unlockVaultAction), findsOneWidget);
  });

  testWidgets('tells if the file cannot be written', (tester) async {
    await unlock(tester);
    bloc.failRestore = true;
    await tester.tap(find.text(loc.interruptedSaveRestore));
    await settle(tester);
    expect(find.text(loc.errorWhileSavingTitle), findsOneWidget);
    expect(bloc.opened, ['synthetic']);
  });
}
