import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/widgets/unfinished_save.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

class _Source extends Fake implements FileSource {
  @override
  String get displayName => 'Synthetic vault';
}

class _Bloc extends Fake implements KdbxBloc {
  final changed = StreamController<void>.broadcast();
  final pending = <(FileSource, RecoveryCopy)>[];
  final restored = <RecoveryCopy>[];
  bool failRestore = false;

  void report(RecoveryCopy copy) {
    pending.add((_Source(), copy));
    changed.add(null);
  }

  @override
  Stream<void> get unfinishedSavesChanged => changed.stream;

  @override
  (FileSource, RecoveryCopy)? takeUnfinishedSave() =>
      pending.isEmpty ? null : pending.removeAt(0);

  @override
  void returnUnfinishedSave(FileSource source, RecoveryCopy copy) {
    pending.add((source, copy));
    changed.add(null);
  }

  final declined = <RecoveryCopy>[];

  @override
  void declineUnfinishedSave(FileSource source, RecoveryCopy copy) =>
      declined.add(copy);

  @override
  Future<void> restoreUnfinishedSave(
    FileSource source,
    RecoveryCopy copy,
  ) async {
    if (failRestore) {
      throw StateError('synthetic');
    }
    restored.add(copy);
  }
}

void main() {
  final loc = AppLocalizationsEn();
  final copy = RecoveryCopy(
    Uint8List(1),
    previous: Uint8List(0),
    savedAt: DateTime(2026, 12, 25, 13, 45),
  );
  late _Bloc bloc;
  final navigator = GlobalKey<NavigatorState>();

  setUpAll(() => initializeDateFormatting('en'));
  setUp(() => bloc = _Bloc());
  tearDown(() => bloc.changed.close());

  MaterialPageRoute<void> mainRoute(String label) => MaterialPageRoute(
    builder: (_) => UnfinishedSaveWatcher(child: Scaffold(body: Text(label))),
  );

  /// Opens the way unlocking does, which replaces the screen with the main one.
  Future<void> pumpMain(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<KdbxBloc>.value(value: bloc),
          Provider<FormatUtils>.value(value: FormatUtils(locale: 'en')),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Text('select file'),
        ),
      ),
    );
    unawaited(navigator.currentState!.pushReplacement(mainRoute('first')));
    await tester.pumpAndSettle();
  }

  testWidgets('asks about a file opened before, and restores it', (
    tester,
  ) async {
    bloc.report(copy);
    await pumpMain(tester);
    expect(find.text(loc.interruptedSaveTitle), findsOneWidget);
    expect(find.textContaining('Synthetic vault'), findsOneWidget);
    expect(find.textContaining('2026'), findsOneWidget);
    expect(bloc.restored, isEmpty);

    await tester.tap(find.text(loc.interruptedSaveRestore));
    await tester.pumpAndSettle();
    expect(bloc.restored, [copy]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('asks about a file opened later, and only once', (tester) async {
    await pumpMain(tester);
    expect(find.byType(AlertDialog), findsNothing);
    bloc.report(copy);
    await tester.pumpAndSettle();

    await tester.tap(find.text(loc.unfinishedSaveDiscard));
    await tester.pumpAndSettle();
    expect(bloc.restored, isEmpty);
    expect(bloc.declined, [copy]);
    expect(bloc.pending, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('cannot be closed without an answer', (tester) async {
    bloc.report(copy);
    await pumpMain(tester);
    for (final close in <Future<void> Function()>[
      () => tester.tapAt(const Offset(5, 5)),
      () => tester.binding.handlePopRoute(),
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
    ]) {
      await close();
      await tester.pumpAndSettle();
      expect(find.text(loc.interruptedSaveTitle), findsOneWidget);
    }
    expect(bloc.restored, isEmpty);
    expect(bloc.declined, isEmpty);
  });

  testWidgets('asks about one file after the other', (tester) async {
    bloc
      ..report(copy)
      ..report(copy);
    await pumpMain(tester);
    for (var i = 0; i < 2; i++) {
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text(loc.interruptedSaveRestore));
      await tester.pumpAndSettle();
    }
    expect(bloc.restored, hasLength(2));
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('asks again if the screen was replaced', (tester) async {
    bloc.report(copy);
    await pumpMain(tester);
    unawaited(
      navigator.currentState!.pushAndRemoveUntil(
        mainRoute('second'),
        (_) => false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(loc.interruptedSaveTitle), findsOneWidget);
    await tester.tap(find.text(loc.interruptedSaveRestore));
    await tester.pumpAndSettle();
    expect(bloc.restored, [copy]);
  });

  testWidgets('tells if it cannot be restored, and asks again', (
    tester,
  ) async {
    bloc
      ..failRestore = true
      ..report(copy);
    await pumpMain(tester);
    await tester.tap(find.text(loc.interruptedSaveRestore));
    await tester.pumpAndSettle();
    expect(find.text(loc.errorWhileSavingTitle), findsOneWidget);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(loc.errorWhileSavingTitle), findsNothing);
    bloc.failRestore = false;
    await tester.tap(find.text(loc.interruptedSaveRestore));
    await tester.pumpAndSettle();
    expect(bloc.restored, [copy]);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
