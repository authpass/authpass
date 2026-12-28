import 'dart:convert';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/import/csv_table.dart';
import 'package:authpass/import/password_export.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/import_comparison_screen.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';
import '../util/lock_util.dart';

const _rows =
    'name,url,username,password,note\n'
    'Login,https://a.example,ann,secret-new,\n'
    'Fresh,https://b.example,bob,secret-two,\n';

class _Picker extends FileSelectorPlatform with MockPlatformInterfaceMixin {
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile.fromData(utf8.encode(_rows), path: '/synthetic/export.csv');
}

void main() {
  final loc = AppLocalizationsEn();
  late UpgradeHarness harness;
  late AndroidCredentialLock lock;

  setUpAll(() => initializeDateFormatting('en'));

  setUp(() => WidgetController.hitTestWarningShouldBeFatal = true);
  tearDown(() => WidgetController.hitTestWarningShouldBeFatal = false);

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(800, 1200),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      harness = await UpgradeHarness.open(await createKdbx3Fixture());
      harness.entry()
        // It is not a real image.
        ..customIcon = null
        ..setString(KdbxKeyCommon.URL, PlainValue('https://a.example'))
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue('ann'));
      await harness.bloc.saveFile(harness.file);
    });
    addTearDown(harness.bloc.dispose);
    harness.source.written.clear();
    lock = AndroidCredentialLock();
    addTearDown(lock.dispose);
  }

  /// Shows the page for [rows], or runs [onOpen] instead.
  Future<void> show(
    WidgetTester tester, {
    String rows = _rows,
    void Function(BuildContext context)? onOpen,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<KdbxBloc>.value(value: harness.bloc),
          Provider<FormatUtils>.value(value: FormatUtils(locale: 'en')),
          Provider<CommonFields>.value(value: CommonFields(loc)),
          ListenableProvider<AndroidCredentialLock?>.value(value: lock),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => onOpen != null
                  ? onOpen(context)
                  : Navigator.of(context).push(
                      ImportComparisonScreen.route(
                        (
                          fileName: 'export.csv',
                          export: PasswordExport.of(
                            CsvTable.decode(utf8.encode(rows)),
                          ),
                        ),
                        vault: harness.opened,
                        lockEpoch: harness.bloc.lockEpoch,
                      ),
                    ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// Saving needs real time.
  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      // The progress indicator behind a dialog never settles.
      if (find.byType(AlertDialog).evaluate().isNotEmpty ||
          find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pump(const Duration(seconds: 1));
  }

  Finder box(String label) => find.byWidgetPredicate(
    (widget) => widget is Checkbox && widget.semanticLabel == label,
  );

  String password() =>
      harness.entry().getString(KdbxKeyCommon.PASSWORD)!.getText()!;

  final screen = find.byType(ImportComparisonScreen);

  testWidgets('only what is new is selected, and secrets are hidden', (
    tester,
  ) async {
    await open(tester);
    await show(tester);
    expect(tester.widget<Checkbox>(box('Fresh, bob')).value, isTrue);
    expect(tester.widget<Checkbox>(box('Login, ann')).value, isFalse);
    expect(find.text(loc.importPasswordsReplaces(1)), findsOneWidget);
    expect(find.textContaining('ann'), findsOneWidget);
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(find.textContaining('secret', findRichText: true), findsNothing);
    expect(
      find.textContaining('new password', findRichText: true),
      findsNothing,
    );
    // Nothing happened yet.
    expect(harness.file.hasChangesToSave, isFalse);
    expect(harness.source.written, isEmpty);
  });

  testWidgets('imports what is selected', (tester) async {
    await open(tester);
    await show(tester);
    await press(tester, loc.importPasswordsImport(1));
    expect(harness.source.written, hasLength(1));
    expect(password(), 'new password');
    expect(harness.entry('Fresh').label, 'Fresh');
    expect(find.text(loc.importPasswordsLeftOutTitle), findsOneWidget);
    expect(find.textContaining(loc.importPasswordsLeftOut(1)), findsOneWidget);
    // It must not say so behind the dialog either.
    expect(find.text(loc.importPasswordsNotSaved), findsNothing);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
  });

  testWidgets('replaces a password if the user wants that', (tester) async {
    await open(tester);
    await show(tester);
    await tester.tap(box('Login, ann'));
    await tester.pumpAndSettle();
    await press(tester, loc.importPasswordsImport(2));
    expect(password(), 'secret-new');
    expect(
      harness.entry().history.last.getString(KdbxKeyCommon.PASSWORD)!.getText(),
      'new password',
    );
    expect(find.text(loc.importPasswordsDoneTitle), findsOneWidget);
  });

  testWidgets('unsaved changes get into the history first', (tester) async {
    await open(tester);
    harness.entry().setString(
      KdbxKeyCommon.PASSWORD,
      ProtectedValue.fromString('not saved yet'),
    );
    await show(tester);
    await tester.tap(box('Login, ann'));
    await tester.pumpAndSettle();
    await press(tester, loc.importPasswordsImport(2));
    expect(harness.source.written, hasLength(2));
    expect(
      harness.entry().history.map(
        (version) => version.getString(KdbxKeyCommon.PASSWORD)!.getText(),
      ),
      containsAll(['new password', 'not saved yet']),
    );
  });

  testWidgets('a section can be selected as a whole', (tester) async {
    await open(tester);
    await show(tester);
    await tester.tap(box('Select all, ${loc.comparisonAddedEntries(1)}'));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(box('Fresh, bob')).value, isFalse);
    expect(find.text(loc.importPasswordsImport(0)), findsOneWidget);
    await tester.tap(box('Select all, ${loc.comparisonChangedEntries(1)}'));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(box('Login, ann')).value, isTrue);
  });

  testWidgets('can be saved again if that failed', (tester) async {
    await open(tester);
    await show(tester);
    harness.source.failWrite = true;
    await press(tester, loc.importPasswordsImport(1));
    expect(find.text(loc.errorWhileSavingTitle), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(loc.importPasswordsNotSaved), findsOneWidget);
    expect(tester.widget<Checkbox>(box('Login, ann')).onChanged, isNull);

    harness.source.failWrite = false;
    await press(tester, loc.saveButtonLabel);
    expect(find.text(loc.importPasswordsLeftOutTitle), findsOneWidget);
    // It was imported only once.
    expect(harness.entry('Fresh').label, 'Fresh');
  });

  testWidgets('compares again if the entry was changed meanwhile', (
    tester,
  ) async {
    await open(tester);
    await show(tester);
    await tester.tap(box('Login, ann'));
    await tester.pumpAndSettle();
    harness.entry().setString(
      KdbxKeyCommon.PASSWORD,
      ProtectedValue.fromString('from elsewhere'),
    );
    await press(tester, loc.importPasswordsImport(2));
    expect(find.text(loc.importPasswordsVaultChanged), findsOneWidget);
    expect(password(), 'from elsewhere');
    expect(tester.widget<Checkbox>(box('Login, ann')).value, isFalse);
  });

  testWidgets('says if there is nothing new', (tester) async {
    await open(tester);
    await show(
      tester,
      rows:
          'name,url,username,password\n'
          'Login,https://a.example,ann,new password\n',
    );
    expect(find.text(loc.importPasswordsNothingNewTitle), findsOneWidget);
    expect(find.text(loc.importPasswordsDelete('export.csv')), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('shows the differences right after the file was chosen', (
    tester,
  ) async {
    final previous = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = _Picker();
    addTearDown(() => FileSelectorPlatform.instance = previous);
    await open(tester);
    await show(
      tester,
      onOpen: (context) => importIntoOpenVault(context, harness.opened),
    );
    await tester.tap(find.text(loc.importPasswordsChoose));
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    expect(box('Fresh, bob'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(harness.source.written, isEmpty);
  });

  testWidgets('waits until an edit is saved or discarded', (tester) async {
    final navigation = AppNavigation(hasUnsavedEdit: () => true);
    addTearDown(navigation.dispose);
    AppNavigation.current = navigation;
    addTearDown(() => AppNavigation.current = null);
    await open(tester);
    await show(
      tester,
      onOpen: (context) => importIntoOpenVault(context, harness.opened),
    );
    expect(find.text(loc.importPasswordsUnsavedEdit), findsOneWidget);
    expect(find.text(loc.importPasswordsChoose), findsNothing);
  });

  testWidgets('imports nothing if earlier changes could not be saved', (
    tester,
  ) async {
    await open(tester);
    harness.entry().setString(KdbxKey('Custom'), PlainValue('unsaved'));
    await show(tester);
    harness.source.failWrite = true;
    await press(tester, loc.importPasswordsImport(1));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(loc.importPasswordsNotImported), findsOneWidget);
    expect(find.text(loc.importPasswordsNotSaved), findsNothing);
    expect(harness.file.body.rootGroup.getAllEntries(), hasLength(2));

    harness.source.failWrite = false;
    await press(tester, loc.importPasswordsImport(1));
    expect(find.text(loc.importPasswordsNotImported), findsNothing);
    expect(harness.entry('Fresh').label, 'Fresh');
  });

  testWidgets('imports nothing after a lock while saving', (tester) async {
    await open(tester);
    harness.entry().setString(KdbxKey('Custom'), PlainValue('unsaved'));
    await show(tester);
    harness.source.duringWrite = () =>
        lock.reset(forFilePicker: false, hasVault: true);
    await press(tester, loc.importPasswordsImport(1));
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    expect(harness.source.written, hasLength(1));
    expect(harness.file.body.rootGroup.getAllEntries(), hasLength(2));
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('reminds of the file after a lock while saving', (tester) async {
    await open(tester);
    await show(tester);
    harness.source.duringWrite = () {
      lock.reset(forFilePicker: false, hasVault: true);
      showLockScreen(tester);
    };
    await press(tester, loc.importPasswordsImport(1));
    // Saving goes on without the page and its progress indicator.
    for (var i = 0; i < 50 && harness.file.hasChangesToSave; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(harness.file.hasChangesToSave, isFalse);
    expect(harness.source.written, hasLength(1));
    expect(harness.entry('Fresh').label, 'Fresh');
    expect(screen, findsNothing);
    expect(find.byType(LockScreen), findsOneWidget);
    expect(find.text(loc.importPasswordsLeftOutTitle), findsOneWidget);
    expect(find.textContaining(loc.importPasswordsLeftOut(1)), findsOneWidget);
    expect(find.textContaining('export.csv'), findsOneWidget);
    // Anyone can see it there.
    for (final private in ['Fresh', 'Login', 'ann', 'bob', 'secret']) {
      expect(find.textContaining(private), findsNothing);
    }

    showLockScreen(tester);
    await tester.pumpAndSettle();
    expect(find.text(loc.importPasswordsLeftOutTitle), findsOneWidget);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(LockScreen), findsOneWidget);
  });

  testWidgets('closes together with the vault', (tester) async {
    await open(tester);
    await show(tester);
    await tester.runAsync(() => harness.bloc.close(harness.file));
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
  });

  testWidgets('says if a vault keeps no history', (tester) async {
    await open(tester);
    await show(tester);
    expect(
      find.textContaining(loc.importPasswordsHistory),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    harness.file.body.meta.historyMaxItems.set(0);
    await show(tester);
    expect(
      find.textContaining(loc.importPasswordsNoHistory),
      findsOneWidget,
    );
  });

  testWidgets('shows changes even if the list is long', (tester) async {
    await open(tester);
    await show(
      tester,
      rows: [
        'name,url,username,password',
        'Other name,https://a.example,ann,secret-new',
        for (var i = 0; i < 20; i++) ...[
          'Site $i,https://$i.example,user,secret-$i',
        ],
      ].join('\n'),
    );
    expect(find.text('Site 5'), findsNothing);
    expect(box('Login, ann'), findsOneWidget);
    expect(
      find.textContaining(
        loc.importPasswordsInFile('Other name, https://a.example'),
      ),
      findsOneWidget,
    );
    expect(find.text(loc.importPasswordsImport(20)), findsOneWidget);
  });

  testWidgets('closes with a lock', (tester) async {
    await open(tester);
    await show(tester);
    expect(screen, findsOneWidget);
    lock.reset(forFilePicker: false, hasVault: true);
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
  });

  testWidgets('fits a small screen with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, size: const Size(320, 568));
    await show(tester);
    expect(tester.takeException(), isNull);
  });
}
