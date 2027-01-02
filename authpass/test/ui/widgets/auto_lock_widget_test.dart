import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/widgets/auto_lock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

class _QuickUnlock extends Fake implements QuickUnlockStorage {
  @override
  Future<bool> supportsBiometricKeyStore() async => false;

  @override
  bool get supportsBiometricKeystoreAlready => false;
}

class _Bloc extends Fake implements KdbxBloc {
  final files = BehaviorSubject.seeded(OpenedKdbxFiles({}));

  @override
  final quickUnlockStorage = _QuickUnlock();

  @override
  final lockedWithOpenVaults = ValueNotifier(false);

  @override
  bool preserveOnLock = false;

  @override
  OpenedKdbxFiles get openedFiles => files.value;

  @override
  ValueStream<OpenedKdbxFiles> get openedFilesChanged => files.stream;

  @override
  List<KdbxFile> get openedFilesKdbx => [
    for (final opened in openedFiles.values) ...[opened.kdbxFile],
  ];

  bool Function() busy = () => false;

  @override
  VoidCallback holdChangesWhile(bool Function() isBusy) {
    busy = isBusy;
    return () {};
  }

  @override
  void cancelPendingUnlocks() {}

  @override
  bool hasQuickUnlockOpen() => true;

  @override
  Future<void> closeAllFiles({required bool clearQuickUnlock}) async {
    expect(clearQuickUnlock, isFalse);
    files.add(OpenedKdbxFiles({}));
  }

  @override
  bool verifyForResume(KdbxFile file, String password, Uint8List? keyFile) =>
      password == 'synthetic';

  Future<void> open() async {
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Personal',
    );
    addTearDown(file.dispose);
    final source = FileSourceLocal(
      FileSourceLocal.localFile('sample.kdbx'),
      uuid: 'source',
    );
    files.add(
      OpenedKdbxFiles({
        source: KdbxOpenedFile(
          fileSource: source,
          openedFile: OpenedFile.fromFileSource(source, 'Personal'),
          kdbxFile: file,
          kdbxFileContent: FileContent(Uint8List(0)),
        ),
      }),
    );
  }
}

class _Deps extends Fake implements Deps {
  _Deps(this.kdbxBloc);

  @override
  final KdbxBloc kdbxBloc;

  @override
  final Analytics analytics = _Analytics();
}

class _Analytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _Events();
}

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  final loc = AppLocalizationsEn();
  late _Bloc bloc;
  late double idle;
  late List<bool> watched;

  /// What macOS tells AuthPass. Completes once macOS may show the window.
  Future<void> system(WidgetTester tester, String method) async {
    var shown = false;
    final call = tester.binding.defaultBinaryMessenger
        .handlePlatformMessage(
          AutoLock.channel.name,
          AutoLock.channel.codec.encodeMethodCall(MethodCall(method)),
          null,
        )
        .then((_) => shown = true);
    await tester.pumpAndSettle();
    await call;
    expect(shown, isTrue);
  }

  Future<void> show(
    WidgetTester tester, {
    IdleTimeout timeout = IdleTimeout.fifteenMinutes,
  }) async {
    bloc = _Bloc();
    idle = 0;
    watched = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      AutoLock.channel,
      (call) async {
        if (call.method == 'watch') {
          watched.add(call.arguments as bool);
          return null;
        }
        return idle;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        AutoLock.channel,
        null,
      ),
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<KdbxBloc>.value(value: bloc),
          Provider<Deps>.value(value: _Deps(bloc)),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          navigatorKey: navigator,
          builder: (_, child) => AutoLock(
            navigatorKey: navigator,
            timeout: timeout,
            child: child!,
          ),
          home: const Scaffold(body: TextField()),
        ),
      ),
    );
    await bloc.open();
    await tester.pumpAndSettle();
  }

  testWidgets('closes all vaults and says why after a while', (tester) async {
    await show(tester);
    expect(watched, [false, true]);
    idle = 60;
    await tester.pump(const Duration(minutes: 15));
    await tester.pumpAndSettle();
    // Somebody typed a minute ago.
    expect(bloc.openedFilesKdbx, hasLength(1));
    idle = 15 * 60;
    await tester.pump(const Duration(minutes: 14));
    await tester.pumpAndSettle();
    expect(bloc.openedFilesKdbx, isEmpty);
    expect(find.byType(LockedScreen), findsOneWidget);
    expect(find.text(loc.autoLockedIdle(15)), findsOneWidget);
    expect(bloc.lockedWithOpenVaults.value, isFalse);
    expect(watched, [false, true, false]);
  });

  testWidgets('a locked screen also counts with Never', (tester) async {
    await show(tester, timeout: IdleTimeout.never);
    idle = 24 * 60 * 60;
    await tester.pump(const Duration(hours: 24));
    expect(bloc.openedFilesKdbx, hasLength(1));
    await system(tester, 'shown');
    expect(bloc.openedFilesKdbx, hasLength(1));
    await system(tester, 'lock');
    expect(bloc.openedFilesKdbx, isEmpty);
  });

  testWidgets('keeps an edit behind the master password', (tester) async {
    await show(tester);
    await tester.enterText(find.byType(TextField), 'my edit');
    bloc.preserveOnLock = true;
    await system(tester, 'lock');
    expect(bloc.openedFilesKdbx, hasLength(1));
    expect(bloc.lockedWithOpenVaults.value, isTrue);
    expect(bloc.busy(), isTrue);
    expect(find.text('my edit'), findsNothing);
    expect(find.text(loc.unlockVaultAction), findsOneWidget);

    final field = find.byType(EditableText);
    await tester.enterText(field, 'wrong');
    await tester.tap(find.text(loc.unlockVaultAction));
    await tester.pumpAndSettle();
    expect(bloc.lockedWithOpenVaults.value, isTrue);
    // Another signal starts again with an empty field.
    await system(tester, 'lock');
    expect(tester.widget<EditableText>(field).controller.text, isEmpty);

    await tester.enterText(field, 'synthetic');
    await tester.tap(find.text(loc.unlockVaultAction));
    await tester.pumpAndSettle();
    expect(bloc.lockedWithOpenVaults.value, isFalse);
    expect(bloc.busy(), isFalse);
    expect(find.text('my edit'), findsOneWidget);
    expect(bloc.openedFilesKdbx, hasLength(1));
  });
}
