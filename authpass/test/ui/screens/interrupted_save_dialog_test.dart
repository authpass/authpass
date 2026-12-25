import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kdbx/kdbx.dart' show KdbxInvalidKeyException;
import 'package:provider/provider.dart';

class _Source extends Fake implements FileSource {
  @override
  String get displayName => 'Synthetic vault';

  @override
  String get displayPath => 'synthetic.kdbx';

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
      throw StateError('synthetic');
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

  Future<void> unlock(
    WidgetTester tester, {
    String body = 'Synthetic vault is damaged',
  }) async {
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
    await tester.tap(find.text(loc.dialogContinue));
    await settle(tester);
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

  testWidgets('changes nothing if the user cancels', (tester) async {
    await unlock(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(bloc.restored, 0);
    expect(bloc.opened, ['synthetic']);
    expect(find.text(loc.dialogContinue), findsOneWidget);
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
