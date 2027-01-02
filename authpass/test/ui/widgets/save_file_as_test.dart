import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/widgets/savefile/save_file.dart';
import 'package:authpass/ui/widgets/savefile/save_file_diag_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../util/no_accounts_util.dart';

class _File extends Fake implements KdbxOpenedFile {}

class _CloudStorage extends Fake
    with NoStorageAccounts
    implements CloudStorageBloc {
  @override
  Set<CloudStorageProvider> get availableCloudStorage => {};
}

class _Bloc extends Fake implements KdbxBloc {
  final saves = <Completer<KdbxOpenedFile?>>[];

  @override
  final OpenedKdbxFiles openedFiles = OpenedKdbxFiles({});

  @override
  Future<KdbxOpenedFile?> saveAsPickedFile(
    KdbxOpenedFile oldFile,
    Future<FileSource?> Function(Uint8List bytes) create,
  ) {
    saves.add(Completer());
    return saves.last.future;
  }
}

void main() {
  final entry = find.text(AppLocalizationsEn().saveAsEntryLocalFile);

  late _Bloc bloc;
  late List<Object> results;

  setUp(() {
    bloc = _Bloc();
    results = [];
    final usesFilePicker = SaveFileAs.usesFilePicker;
    SaveFileAs.usesFilePicker = true;
    addTearDown(() => SaveFileAs.usesFilePicker = usesFilePicker);
  });

  /// Opens the sheet on a second page, so that closing too much is noticed.
  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<KdbxBloc>.value(value: bloc),
          Provider<CloudStorageBloc>.value(value: _CloudStorage()),
          Provider<AppData>.value(value: AppData()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: SaveFileAsDialogButton(
                      file: _File(),
                      includeLocal: true,
                      onSave: (saving) => saving.then<void>(
                        results.add,
                        onError: (Object error) => results.add(error),
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SaveFileAsDialogButton));
    await tester.pumpAndSettle();
  }

  testWidgets('a second tap does not save again', (tester) async {
    await openSheet(tester);
    await tester.tap(entry);
    await tester.pump();
    await tester.tap(entry);
    await tester.pump();
    expect(bloc.saves, hasLength(1));

    final saved = _File();
    bloc.saves.single.complete(saved);
    await tester.pumpAndSettle();
    expect(entry, findsNothing);
    expect(find.byType(SaveFileAsDialogButton), findsOneWidget);
    expect(results.single, saved);
  });

  testWidgets('the sheet stays usable after a cancel', (tester) async {
    await openSheet(tester);
    await tester.tap(entry);
    bloc.saves.single.complete(null);
    await tester.pumpAndSettle();
    expect(results, isEmpty);

    await tester.tap(entry);
    expect(bloc.saves, hasLength(2));
  });

  for (final settled in [true, false]) {
    testWidgets('reports the save after the sheet was closed, '
        'closing finished: $settled', (tester) async {
      await openSheet(tester);
      await tester.tap(entry);
      await tester.pump();
      await tester.tapAt(const Offset(10, 10));
      if (settled) {
        await tester.pumpAndSettle();
      } else {
        await tester.pump(const Duration(milliseconds: 20));
      }

      final saved = _File();
      bloc.saves.single.complete(saved);
      await tester.pumpAndSettle();
      expect(results.single, saved);
      expect(find.byType(SaveFileAsDialogButton), findsOneWidget);
    });
  }

  testWidgets('reports an error after the sheet was closed', (tester) async {
    await openSheet(tester);
    await tester.tap(entry);
    await tester.pump();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    bloc.saves.single.completeError(StateError('synthetic'));
    await tester.pumpAndSettle();
    expect(results.single, isStateError);
  });
}
