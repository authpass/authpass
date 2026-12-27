import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx/unfinished_save.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/unfinished_save_screen.dart';
import 'package:authpass/ui/widgets/unfinished_save.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kdbx/kdbx.dart';
// Both files need the same entry.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _Source extends Fake implements FileSource {
  @override
  String get displayName => 'Synthetic vault';
}

class _Bloc extends Fake implements KdbxBloc {
  final changed = StreamController<void>.broadcast();
  final pending = <(FileSource, UnfinishedSave)>[];
  final restored = <UnfinishedSave>[];
  bool failRestore = false;
  bool failOnlySaving = false;

  void report(UnfinishedSave save) {
    pending.add((_Source(), save));
    changed.add(null);
  }

  @override
  Stream<void> get unfinishedSavesChanged => changed.stream;

  @override
  (FileSource, UnfinishedSave)? takeUnfinishedSave() =>
      pending.isEmpty ? null : pending.removeAt(0);

  @override
  void returnUnfinishedSave(FileSource source, UnfinishedSave save) {
    pending.add((source, save));
    changed.add(null);
  }

  final declined = <UnfinishedSave>[];

  @override
  void declineUnfinishedSave(FileSource source, UnfinishedSave save) =>
      declined.add(save);

  @override
  Future<void> restoreUnfinishedSave(
    FileSource source,
    UnfinishedSave save,
  ) async {
    if (failRestore) {
      if (!failOnlySaving) {
        returnUnfinishedSave(source, save);
      }
      throw StateError('synthetic');
    }
    restored.add(save);
  }
}

void main() {
  final loc = AppLocalizationsEn();
  final recoveryCopy = RecoveryCopy(
    Uint8List(1),
    previous: Uint8List(0),
    savedAt: DateTime(2026, 12, 25, 13, 45),
  );
  final copy = UnfinishedSave(recoveryCopy);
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
          Provider<CommonFields>.value(value: CommonFields(loc)),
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

  testWidgets('waits until nothing covers the page', (tester) async {
    await pumpMain(tester);
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Text('practise')),
      ),
    );
    bloc.report(copy);
    await tester.pumpAndSettle();
    expect(find.text(loc.interruptedSaveTitle), findsNothing);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text(loc.interruptedSaveTitle), findsOneWidget);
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

  testWidgets('does not ask again if only saving failed', (tester) async {
    bloc
      ..failRestore = true
      ..failOnlySaving = true
      ..report(copy);
    await pumpMain(tester);
    await tester.tap(find.text(loc.interruptedSaveRestore));
    await tester.pumpAndSettle();
    expect(find.text(loc.errorWhileSavingTitle), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(bloc.declined, isEmpty);
  });

  testWidgets('has more info even if the changes are not known', (
    tester,
  ) async {
    bloc.report(copy);
    await pumpMain(tester);
    await tester.tap(find.text(loc.unfinishedSaveMoreInfo));
    await tester.pumpAndSettle();
    expect(find.text(loc.unfinishedSaveSummary(0)), findsOneWidget);
    expect(find.byType(ExpansionTile), findsNothing);
    await tester.tap(find.text(loc.interruptedSaveRestore));
    await tester.pumpAndSettle();
    expect(bloc.restored, [copy]);
  });

  group('the changes', () {
    late KdbxFile before;
    late KdbxFile after;

    setUp(() {
      KdbxFile create() => KdbxFormat().create(
        Credentials(ProtectedValue.fromString('synthetic')),
        'Synthetic',
      );
      before = create();
      after = create();
    });

    tearDown(() {
      before.dispose();
      after.dispose();
    });

    KdbxEntry add(KdbxFile file, String title, String password) {
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      return entry
        ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
        ..setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString(password),
        );
    }

    /// The same entry in both files, with another password.
    void change(String title) {
      final old = add(before, title, 'old $title');
      add(after, title, 'new $title').forceSetUuid(old.uuid);
    }

    UnfinishedSave compared({DateTime? fileSavedAt}) => UnfinishedSave(
      recoveryCopy,
      changes: KdbxComparison.of(before, after),
      fileSavedAt: fileSavedAt,
      lastChangeInFile: DateTime(2025, 1, 2),
    );

    Future<void> openMoreInfo(WidgetTester tester) async {
      await tester.tap(find.text(loc.unfinishedSaveMoreInfo));
      await tester.pumpAndSettle();
      expect(find.byType(UnfinishedSaveScreen), findsOneWidget);
    }

    testWidgets('are named in the question', (tester) async {
      change('Shop');
      bloc.report(compared());
      await pumpMain(tester);
      expect(find.textContaining('your last change is not'), findsOneWidget);
      expect(
        find.textContaining('Shop\nChanged: Password', findRichText: true),
        findsOneWidget,
      );
      expect(find.text(loc.unfinishedSaveMore(1)), findsNothing);
    });

    testWidgets('are counted if there are many', (tester) async {
      for (var i = 0; i < 5; i++) {
        add(after, 'Entry $i', 'x');
      }
      bloc.report(compared());
      await pumpMain(tester);
      expect(find.textContaining('your last 5 changes are'), findsOneWidget);
      expect(find.text(loc.unfinishedSaveMore(2)), findsOneWidget);
    });

    testWidgets('hide passwords until they are revealed', (tester) async {
      change('Shop');
      bloc.report(compared(fileSavedAt: DateTime(2026, 12, 24, 21, 14)));
      await pumpMain(tester);
      await openMoreInfo(tester);
      expect(find.text(loc.unfinishedSaveFileDate), findsOneWidget);
      expect(find.textContaining('12/24/2026'), findsOneWidget);
      expect(find.text(loc.unfinishedSaveLastChange), findsNothing);
      expect(find.text(loc.unfinishedSavePasswordHint), findsOneWidget);
      // The only change is shown at once.
      expect(find.textContaining('new Shop'), findsNothing);
      expect(find.textContaining('old Shop'), findsNothing);
      await tester.tap(find.byTooltip(loc.entryFieldActionRevealField));
      await tester.pumpAndSettle();
      expect(find.textContaining('new Shop'), findsOneWidget);
      expect(find.textContaining('old Shop'), findsOneWidget);
      await tester.tap(find.byTooltip(loc.comparisonHideValue));
      await tester.pumpAndSettle();
      expect(find.textContaining('new Shop'), findsNothing);
    });

    testWidgets('can be looked at before answering', (tester) async {
      change('Shop');
      final save = compared();
      bloc.report(save);
      await pumpMain(tester);
      await openMoreInfo(tester);
      expect(find.text(loc.unfinishedSaveLastChange), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // Back at the question, which is not answered yet.
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(bloc.declined, isEmpty);

      await openMoreInfo(tester);
      await tester.tap(find.text(loc.interruptedSaveRestore));
      await tester.pumpAndSettle();
      expect(bloc.restored, [save]);
      expect(find.byType(UnfinishedSaveScreen), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('can be declined where they are shown', (tester) async {
      change('Shop');
      final save = compared();
      bloc.report(save);
      await pumpMain(tester);
      await openMoreInfo(tester);
      await tester.tap(find.text(loc.unfinishedSaveDiscard));
      await tester.pumpAndSettle();
      expect(bloc.declined, [save]);
      expect(bloc.restored, isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('are asked about again if their screen was replaced', (
      tester,
    ) async {
      change('Shop');
      bloc.report(compared());
      await pumpMain(tester);
      await openMoreInfo(tester);
      unawaited(
        navigator.currentState!.pushAndRemoveUntil(
          mainRoute('second'),
          (_) => false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(UnfinishedSaveScreen), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(bloc.declined, isEmpty);
    });

    testWidgets('are grouped if there are many', (tester) async {
      change('Shop');
      for (var i = 0; i < 20; i++) {
        add(after, 'Entry $i', 'x');
      }
      bloc.report(compared());
      await pumpMain(tester);
      await openMoreInfo(tester);
      expect(find.text(loc.comparisonAddedEntries(20)), findsOneWidget);
      expect(find.text('Shop'), findsOneWidget);
      expect(find.byType(ExpansionTile), findsNothing);
      await tester.tap(find.text(loc.comparisonChangedEntries(1)));
      await tester.pumpAndSettle();
      expect(find.byType(ExpansionTile), findsOneWidget);
      await tester.tap(find.text(loc.comparisonChangedEntries(1)));
      await tester.pumpAndSettle();
      expect(find.byType(ExpansionTile), findsNothing);
      await tester.tap(find.text(loc.comparisonChangedEntries(1)));
      await tester.pumpAndSettle();
      expect(find.byType(ExpansionTile), findsOneWidget);
    });

    testWidgets('show a passkey without its fields', (tester) async {
      final old = add(before, 'Shop', 'x');
      add(after, 'Shop', 'x')
        ..forceSetUuid(old.uuid)
        ..setString(KdbxPasskey.relyingParty, PlainValue('example.com'))
        ..setString(
          KdbxPasskey.privateKey,
          ProtectedValue.fromString('synthetic key'),
        );
      bloc.report(compared());
      await pumpMain(tester);
      await openMoreInfo(tester);
      final summary = loc.comparisonChanged(loc.entryPasskeyLabel);
      expect(find.textContaining(summary), findsOneWidget);
      expect(find.byType(ExpansionTile), findsNothing);
      expect(find.textContaining('KPEX'), findsNothing);
    });

    testWidgets('show the user name of a new entry', (tester) async {
      add(after, 'Shop', 'x').setString(
        KdbxKeyCommon.USER_NAME,
        PlainValue('sam@example.com'),
      );
      bloc.report(compared());
      await pumpMain(tester);
      expect(find.textContaining(loc.comparisonAddedEntry), findsOneWidget);
      await openMoreInfo(tester);
      expect(find.textContaining('sam@example.com'), findsNWidgets(2));
      expect(find.text(loc.unfinishedSavePasswordHint), findsNothing);
      expect(find.text(loc.unfinishedSaveHistory), findsNothing);
    });

    testWidgets('fit on a small screen with large text', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 480)
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      change('Shop');
      bloc.report(compared());
      await pumpMain(tester);
      await tester.ensureVisible(find.text(loc.unfinishedSaveMoreInfo));
      await tester.pumpAndSettle();
      await openMoreInfo(tester);
      // The long label next to it must leave space for the date.
      final date = find.textContaining('1/2/2025');
      expect(tester.getSize(date).width, greaterThan(100));
      await tester.scrollUntilVisible(
        find.text(loc.interruptedSaveRestore),
        200,
        scrollable: find
            .descendant(
              of: find.byType(UnfinishedSaveScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text(loc.interruptedSaveRestore));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.interruptedSaveRestore));
      await tester.pumpAndSettle();
      expect(bloc.restored, hasLength(1));
    });
  });
}
