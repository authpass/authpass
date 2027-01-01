import 'dart:async';
import 'dart:convert';

import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/chooser.dart';
import 'package:authpass/browser/frame.dart';
import 'package:authpass/browser/main.dart' show DemoConnection, handle;
import 'package:authpass/browser/new_login.dart';
import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/request_screen.dart';
import 'package:authpass/browser/sample_files.dart';
import 'package:authpass/browser/setup.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// Duplicates have the same ID, which only the library can assign.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';

import '../util/test_util.dart';
import '../util/test_util.mocks.dart';
import 'recording_analytics.dart';

// A request must not record anything, so nothing here is implemented.
class _Analytics extends Fake implements Analytics {}

class _Cloud extends Fake with ChangeNotifier implements AuthPassCloudBloc {}

/// One open database that saves in memory.
class _Files implements ChromeFiles {
  _Files(this.file);

  final KdbxFile file;
  bool rejectWrite = false;
  String? savedWithVersion;

  /// Runs while a save is in progress.
  void Function()? during;

  @override
  List<Database> get available => const [Database.personal];

  @override
  Database resolve(String name) => Database.personal;

  @override
  Map<Database, ({Database database, DatabaseState state})> find(
    Set<Database> scope,
  ) => {
    for (final db in scope) ...{
      db: (database: db, state: DatabaseState.ready),
    },
  };

  @override
  Map<Database, DatabaseState> others(Set<Database> scope) => const {};

  @override
  String identity(Set<Database> scope) => 'pin';

  @override
  Future<KdbxFile?> open(Database db) async => file;

  @override
  bool current(Map<Database, KdbxFile> opened) => !file.isDirty;

  @override
  void release(KdbxFile file) {}

  @override
  bool canSave(KdbxFile file) => !refuse && !file.isDirty;
  bool refuse = false;

  /// Holds a save back until it completes.
  Future<void>? gate;

  /// Loads this version of the file before a new login is added to it.
  Uint8List? newer;

  Future<bool> _save() async {
    try {
      await file.saveTo((bytes) async {
        during?.call();
        await gate;
        if (rejectWrite) {
          throw StateError('rejected');
        }
        return bytes;
      });
      return true;
    } on StateError {
      return false;
    }
  }

  @override
  Future<bool> addWebsite(KdbxEntry entry, String origin) {
    entry.setString(KdbxKey('KP2A_URL_9'), PlainValue(origin));
    return _save();
  }

  @override
  Future<UndoWebsiteLink?> linkWebsite(WebsiteLink link) async {
    if (rejectWrite || !await addWebsite(link.entry, link.origin)) {
      return null;
    }
    return () {
      link.entry.setString(KdbxKey('KP2A_URL_9'), null);
      return _save();
    };
  }

  @override
  Future<KdbxEntry?> createLogin(
    KdbxFile file, {
    required String? clientVersion,
    required String origin,
    required String username,
    required String password,
    required bool Function() isNew,
  }) async {
    savedWithVersion = clientVersion;
    if (newer case final bytes?) {
      expect((await file.prepareRefresh(bytes)).apply(), isNotNull);
    }
    if (!isNew()) {
      return null;
    }
    final entry = add(file, username, url: origin, password: password);
    if (await _save()) {
      return entry;
    }
    // As KdbxBloc does, which kdbx_bloc_background_load_test.dart covers.
    file.deletePermanently(entry);
    file.markClean([entry, file.body.rootGroup]);
    return null;
  }

  @override
  bool canAddPasskey(KdbxFile file) => false;

  @override
  Future<(T?, NewPasskeyProblem?)> createPasskey<T extends Object>(
    KdbxFile file,
    NewPasskeyRequest request, {
    required Iterable<KdbxFile> within,
    required String createdAt,
    required bool Function() proceed,
    required Future<T> Function(Passkey passkey) respond,
  }) => throw UnimplementedError();
}

KdbxEntry add(
  KdbxFile file,
  String username, {
  String? url,
  String password = 'demo',
  StringValue? title,
}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup)
    ..setString(KdbxKeyCommon.USER_NAME, PlainValue(username))
    ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(password));
  if (url != null) {
    entry.setString(KdbxKeyCommon.URL, PlainValue(url));
  }
  if (title != null) {
    entry.setString(KdbxKeyCommon.TITLE, title);
  }
  file.body.rootGroup.addEntry(entry);
  return entry;
}

void main() {
  const origin = 'https://login.example.com';
  final loc = lookupAppLocalizations(const Locale('en'));
  late KdbxFile file;
  late _Files files;
  late Demo demo;
  late RecordingAnalytics analytics;
  late KdbxEntry match;
  late KdbxEntry shop;
  late KdbxEntry bare;
  late KdbxEntry related;
  late PreviewVisibility visible;
  late GlobalKey<NavigatorState> navigator;
  late List<String> calls;

  /// How the system answers the next checks. Without any, it agrees.
  late List<Completer<bool>> checks;
  late List<String> reasons;

  Future<Request> open(
    WidgetTester tester, {
    String site = origin,
    void Function()? prepare,
    Duration settle = const Duration(milliseconds: 500),
  }) async {
    calls = [];
    analytics = RecordingAnalytics();
    checks = [];
    reasons = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      demoChannel,
      (call) async => switch ((calls..add(call.method)).last) {
        'restore' => {
          'scope': 'personal',
          'app': 'paired',
          'frequency': 'never',
          'files': 'pin',
          'configured': 'true',
        },
        'authenticate' => await () async {
          reasons.add(call.arguments as String);
          return checks.isEmpty || await checks.removeAt(0).future;
        }(),
        'elapsed' => 0,
        'verify' => true,
        'seal' => (call.arguments as Map<Object?, Object?>)['reply'],
        _ => null,
      },
    );
    file = KdbxFormat().create(Database.personal.credentials, 'Test');
    match = add(file, 'match@example.com', url: '$origin/sign-in?user=secret');
    shop = add(
      file,
      'shop@example.com',
      url: 'https://user@shop.example.net/private?token=secret',
      title: PlainValue('Corner shop'),
    );
    bare = add(file, 'bare', title: PlainValue('Router'));
    related = add(
      file,
      'related@example.com',
      url: 'https://www.example.com',
      title: PlainValue('A related login'),
    );
    // Cannot be filled, so a request must never offer it.
    add(file, '{REF:U@I:abc}', title: PlainValue('Reference'));
    add(file, 'hidden', title: ProtectedValue.fromString('Protected title'));
    prepare?.call();
    await tester.runAsync(file.save);
    files = _Files(file);
    demo = Demo('run', 'https://pairing.example.com', files, configured: true);
    await demo.restore();
    expect(await demo.unlock(), isTrue);
    final request = Request(
      site,
      'both',
      demo.profile!.candidates(demo.databases),
    );
    final source = FileSourceLocal(
      FileSourceLocal.localFile('test.kdbx'),
      uuid: 'source',
    );
    final opened = KdbxOpenedFile(
      fileSource: source,
      openedFile: OpenedFile.fromFileSource(source, 'Test'),
      kdbxFile: file,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
    final bloc = MockKdbxBloc();
    when(bloc.fileForKdbxFile(any)).thenReturn(opened);
    when(bloc.openedFiles).thenReturn(OpenedKdbxFiles({source: opened}));
    when(bloc.offlineCopies).thenReturn(ValueNotifier({}));
    navigator = GlobalKey<NavigatorState>();
    visible = PreviewVisibility(false);
    addTearDown(visible.dispose);
    showRequests(demo, navigator, visible);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
          Provider<KdbxBloc>.value(value: bloc),
          Provider.value(value: bloc.openedFiles),
          Provider.value(value: AppData((b) => b.fetchWebsiteIcons = false)),
          ChangeNotifierProvider<AuthPassCloudBloc>.value(value: _Cloud()),
          Provider<Analytics>.value(value: _Analytics()),
          Provider.value(value: CommonFields(loc)),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Text('Vault'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    demo.pending = request;
    await tester.pump();
    await tester.pump(settle);
    addTearDown(() {
      demo.dispose();
      file.dispose();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        demoChannel,
        null,
      );
    });
    return request;
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.pumpAndSettle();
  }

  List<String?> rows(WidgetTester tester) => [
    for (final tile in tester.widgetList<PasswordEntryTile>(
      find.byType(PasswordEntryTile),
    )) ...[
      tile.vm.entry.getString(KdbxKeyCommon.USER_NAME)?.getText(),
    ],
  ];

  Future<void> enter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  KdbxEntry? highlighted(WidgetTester tester) => tester
      .widget<PasswordListContent>(find.byType(PasswordListContent))
      .selectedEntry;

  /// Lets a real save and the widgets take turns until [ready].
  Future<void> settle(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(ready(), isTrue);
    await tester.pump();
  }

  testWidgets('a match fills directly and hides other logins', (tester) async {
    final request = await open(tester);
    expect(find.text(origin), findsOneWidget);
    expect(find.text(loc.chromeNoLogins), findsNothing);
    // The exact host comes first, whatever the titles are.
    expect(rows(tester), ['match@example.com', 'related@example.com']);
    // Copying a password would go around the confirmation in AuthPass.
    expect(find.byType(Dismissible), findsNothing);
    expect(find.byIcon(AppIcons.copy), findsNothing);
    // Nothing is highlighted yet, so a stray Return picks nothing.
    await enter(tester);
    expect(request.choice.isCompleted, isFalse);
    await tester.tap(find.text('match@example.com'));
    expect(await request.choice.future, same(match));
    expect(request.elsewhere, isNull);
    expect(demo.allows(demo.profile!, match), isTrue);
    expect(demo.allows(demo.profile!, shop), isFalse);
  });

  testWidgets('the arrow keys and Return pick a login', (tester) async {
    final request = await open(tester);
    expect(highlighted(tester), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(highlighted(tester), same(match));
    // The list ends here instead of starting over.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(highlighted(tester), same(match));
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(highlighted(tester), same(related));
    expect(request.choice.isCompleted, isFalse);
    // The same confirmation as after a click.
    await enter(tester);
    expect(request.choice.isCompleted, isFalse);
    await tester.tap(find.text(loc.chromeOnce));
    expect(await request.choice.future, same(related));
  });

  testWidgets('Return picks the first search result', (tester) async {
    await open(tester);
    await search(tester, 'corner');
    expect(highlighted(tester), same(shop));
    await enter(tester);
    expect(find.text('shop.example.net'), findsOneWidget);
  });

  testWidgets('Return waits for the result of the key before it', (
    tester,
  ) async {
    final request = await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(highlighted(tester), same(match));
    // No frame between typing and Return.
    tester.testTextInput.enterText('corner');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(request.choice.isCompleted, isFalse);
    expect(find.text('shop.example.net'), findsOneWidget);
  });

  testWidgets('the arrow keys find a highlighted login far away', (
    tester,
  ) async {
    final request = await open(
      tester,
      prepare: () {
        for (var i = 100; i < 400; i++) {
          add(file, 'user$i', title: PlainValue('Login $i'));
        }
        add(file, 'last', url: origin, title: PlainValue('Zebra'));
        add(file, 'very last', title: PlainValue('Zoo'));
      },
    );
    final row = find.byWidgetPredicate(
      (it) => it is PasswordEntryTile && it.vm.entry == highlighted(tester),
    );
    while (highlighted(tester)?.label != 'Zebra') {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(loc.chromeSearch));
    await tester.pumpAndSettle();
    expect(row.hitTestable(), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(highlighted(tester)?.label, 'Zoo');
    expect(row.hitTestable(), findsOneWidget);
    // Return leads back to it before it picks anything.
    await tester.fling(find.byType(ListView), const Offset(0, 9000), 9000);
    await tester.pumpAndSettle();
    expect(row.hitTestable(), findsNothing);
    await enter(tester);
    expect(row.hitTestable(), findsOneWidget);
    expect(request.choice.isCompleted, isFalse);
  });

  testWidgets('Return never picks a login that is out of view', (
    tester,
  ) async {
    final request = await open(
      tester,
      prepare: () {
        for (var i = 10; i < 60; i++) {
          add(file, 'user$i', url: origin, title: PlainValue('Login $i'));
        }
      },
    );
    for (var i = 0; i < 30; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    // Moving through the list keeps the highlighted login in view.
    final row = find.byWidgetPredicate(
      (it) => it is PasswordEntryTile && it.vm.entry == highlighted(tester),
    );
    expect(row.hitTestable(), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 5000));
    await tester.pumpAndSettle();
    expect(row.hitTestable(), findsNothing);
    await enter(tester);
    expect(request.choice.isCompleted, isFalse);
  });

  testWidgets('the end of a double-click in Chrome picks nothing', (
    tester,
  ) async {
    final request = await open(tester, settle: Duration.zero);
    await tester.tap(find.text('match@example.com'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('match@example.com').hitTestable(), findsOneWidget);
    await tester.tap(find.text('match@example.com'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(request.choice.isCompleted, isFalse);
    await tester.tap(find.text('match@example.com'));
    expect(await request.choice.future, same(match));
  });

  testWidgets('the system-wide shortcut searches the open request', (
    tester,
  ) async {
    await open(tester);
    bool typing() => tester
        .widget<TextField>(find.byType(TextField))
        .focusNode!
        .hasPrimaryFocus;
    primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(typing(), isFalse);
    KeyboardHandler.searchInstead!();
    await tester.pumpAndSettle();
    expect(typing(), isTrue);
    demo.pending = null;
    await tester.pumpAndSettle();
    expect(KeyboardHandler.searchInstead, isNull);
  });

  testWidgets('without a match all allowed logins are listed', (tester) async {
    await open(tester, site: 'https://unknown.example.org');
    expect(find.text(loc.chromeNoLogins), findsOneWidget);
    expect(rows(tester), hasLength(5));
    expect(find.text('Reference'), findsNothing);
    // Nothing leads away from the request.
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byType(PopupMenuButton<VoidCallback>), findsNothing);
    expect(find.byIcon(AppIcons.menu), findsNothing);
    for (final query in ['CORNER', 'shop@', 'example.net', 'shop corner']) {
      await search(tester, query);
      expect(rows(tester), ['shop@example.com'], reason: query);
    }
    expect(find.textContaining('secret'), findsNothing);
    for (final query in ['demo', 'Reference']) {
      await search(tester, query);
      expect(rows(tester), isEmpty, reason: query);
      expect(find.text(loc.autofillSearchEmpty), findsOneWidget);
    }
    await search(tester, '');
    expect(rows(tester), hasLength(5));
  });

  testWidgets('a person can type at once, also after going back', (
    tester,
  ) async {
    await open(tester);
    bool typing() => tester
        .widget<TextField>(find.byType(TextField))
        .focusNode!
        .hasPrimaryFocus;
    expect(typing(), isTrue);
    await tester.tap(find.text('A related login'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text(loc.chromeBackToLogins));
    await tester.pumpAndSettle();
    expect(typing(), isTrue);
  });

  testWidgets('copies of a login are all listed', (tester) async {
    await open(
      tester,
      prepare: () => add(
        file,
        'copy@example.com',
        url: origin,
        title: PlainValue('Router'),
      ).forceSetUuid(bare.uuid),
    );
    expect(rows(tester), contains('copy@example.com'));
    await search(tester, 'router');
    expect(rows(tester), unorderedEquals(['bare', 'copy@example.com']));
  });

  testWidgets('a person can look beyond the matches and return', (
    tester,
  ) async {
    await open(tester);
    expect(find.byIcon(AppIcons.back), findsNothing);
    await tester.tap(find.text(loc.chromeSearch));
    await tester.pumpAndSettle();
    expect(rows(tester), hasLength(5));
    expect(find.text(loc.chromeSearch), findsNothing);
    await search(tester, 'router');
    expect(rows(tester), ['bare']);
    await tester.tap(find.byIcon(AppIcons.back));
    await tester.pumpAndSettle();
    expect(rows(tester), ['match@example.com', 'related@example.com']);
    // Escape does the same.
    await search(tester, 'router');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(rows(tester), ['match@example.com', 'related@example.com']);
  });

  testWidgets('a login of the same domain needs a confirmation', (
    tester,
  ) async {
    final request = await open(tester);
    await tester.tap(find.text('A related login'));
    await tester.pumpAndSettle();
    expect(request.choice.isCompleted, isFalse);
    expect(
      find.text(
        loc.chromeConfirmRelated('related@example.com', 'www.example.com'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text(loc.chromeOnce));
    expect(await request.choice.future, same(related));
    expect(request.elsewhere, isNull);
    expect(request.remember, isNull);
  });

  testWidgets('a login of the same domain can remember the website', (
    tester,
  ) async {
    final request = await open(tester);
    await tester.tap(find.text('A related login'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.chromeRememberSite));
    await tester.pump();
    await tester.tap(find.text(loc.chromeFillRemember));
    expect(await request.choice.future, same(related));
    expect(request.elsewhere, isNull);
    expect(request.remember, same(related));
  });

  testWidgets('a file that cannot be saved remembers no website', (
    tester,
  ) async {
    await open(tester);
    files.refuse = true;
    await tester.tap(find.text('A related login'));
    await tester.pumpAndSettle();
    expect(find.text(loc.chromeOnce), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('a request opens over the vault and gives it back', (
    tester,
  ) async {
    final request = await open(tester);
    expect(find.byType(Chooser), findsOneWidget);
    expect(find.text('Vault'), findsNothing);
    // Another version of the vault would end the request.
    expect(demo.isAnswering, isTrue);
    await tester.tap(find.text(loc.cancel));
    expect(await request.choice.future, isNull);
    demo.pending = null;
    expect(demo.isAnswering, isFalse);
    expect(visible.restore(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(Chooser), findsNothing);
    expect(find.text('Vault'), findsOneWidget);
    // Someone who had the Chrome settings open gets those back.
    visible.value = true;
    demo.pending = Request(origin, 'both', request.entries);
    expect(visible.value, isFalse);
    demo.pending = null;
    expect(visible.restore(), isTrue);
    expect(visible.value, isTrue);
    // Someone who opened them during the request stays there.
    visible.value = false;
    demo.pending = Request(origin, 'both', request.entries);
    visible.toggle();
    demo.pending = null;
    expect(visible.restore(), isFalse);
    expect(visible.value, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('closing the screen in another way cancels the request', (
    tester,
  ) async {
    final request = await open(tester);
    // As locking all files does.
    unawaited(
      navigator.currentState!.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const Text('Locked')),
        (_) => false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Locked'), findsOneWidget);
    expect(request.cancelled, isTrue);
    expect(await request.choice.future, isNull);
    demo.pending = null;
    // AuthPass must not hide while somebody is using it.
    expect(visible.restore(), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('Locked'), findsOneWidget);
  });

  testWidgets('another site needs confirmation of both addresses', (
    tester,
  ) async {
    final request = await open(tester);
    final session = demo.profile!;
    await search(tester, 'corner');
    await tester.tap(find.text('Corner shop'));
    await tester.pump();
    expect(request.choice.isCompleted, isFalse);
    expect(demo.allows(session, shop), isFalse);
    // Both addresses look the same way, so they are easy to compare.
    expect(find.text('shop.example.net'), findsOneWidget);
    expect(find.text('login.example.com'), findsOneWidget);
    // A URL containing user info cannot be used for a lasting link.
    expect(find.text(loc.browserLinkWebsite), findsNothing);
    expect(find.text(loc.chromeOnce), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    await tester.tap(find.text(loc.chromeBackToLogins));
    await tester.pump();
    // The search is still there.
    expect(rows(tester), ['shop@example.com']);
    await search(tester, 'router');
    await tester.tap(find.text('Router'));
    await tester.pump();
    expect(find.text(loc.chromeNoWebsite), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text(loc.chromeFillRemember));
    expect(await request.choice.future, same(bare));
    expect(request.elsewhere, same(bare));
    expect(request.remember, same(bare));
    expect(demo.allows(session, bare), isTrue);
    expect(demo.allows(session, shop), isFalse);
    // The confirmation belongs to this request alone.
    demo.pending = Request(origin, 'both', request.entries);
    expect(demo.allows(session, bare), isFalse);
  });

  testWidgets('a new login is saved, then filled in the same session', (
    tester,
  ) async {
    final request = await open(tester, site: 'https://unknown.example.org');
    await tester.tap(find.text(loc.chromeNewLogin));
    await tester.pump();
    await tester.tap(find.text(loc.chromeBackToLogins));
    await tester.pump();
    expect(rows(tester), hasLength(5));
    await tester.tap(find.text(loc.chromeNewLogin));
    await tester.pump();
    final save = find.widgetWithText(FilledButton, loc.chromeSaveFill);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('new-username')),
      '{REF:U@I:abc}',
    );
    await tester.tap(find.byTooltip(loc.generatePassword));
    await tester.pump();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('new-username')),
      ' me@example.org ',
    );
    await tester.pump();
    files.during = () {
      // Nothing may be released while the file is being saved.
      expect(demo.checkFiles(), isFalse);
      expect(demo.locked, isFalse);
    };
    await tester.tap(save);
    await settle(tester, () => request.choice.isCompleted);
    final entry = (await request.choice.future)!;
    expect(
      entry.getString(KdbxKeyCommon.USER_NAME)?.getText(),
      'me@example.org',
    );
    expect(samplePasswordForFill(entry), hasLength(20));
    expect(demo.locked, isFalse);
    expect(demo.allows(demo.profile!, entry), isTrue);
  });

  testWidgets('a failed save fills nothing and says so', (tester) async {
    final request = await open(tester, site: 'https://unknown.example.org');
    files.rejectWrite = true;
    await tester.tap(find.text(loc.chromeNewLogin));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('new-username')), 'me');
    await tester.enterText(find.byKey(const ValueKey('new-password')), 'pw');
    await tester.pump();
    final gate = Completer<void>();
    files.gate = gate.future;
    await tester.tap(find.text(loc.chromeSaveFill));
    await settle(tester, () => demo.writing);
    // The login can still end up saved, so this must not look cancellable.
    final cancel = find.widgetWithText(TextButton, loc.cancel);
    expect(tester.widget<TextButton>(cancel).onPressed, isNull);
    gate.complete();
    await settle(tester, () => !demo.writing);
    expect(request.choice.isCompleted, isFalse);
    expect(find.text(loc.chromeSaveFailed), findsOneWidget);
    // Nothing is lost: the same form can be saved again.
    expect(demo.locked, isFalse);
    expect(tester.widget<TextButton>(cancel).onPressed, isNotNull);
    files.rejectWrite = false;
    await tester.tap(find.text(loc.chromeSaveFill));
    await settle(tester, () => request.choice.isCompleted);
    expect(find.text(loc.chromeSaveFailed), findsNothing);
    final entry = (await request.choice.future)!;
    expect(entry.getString(KdbxKeyCommon.USER_NAME)?.getText(), 'me');
  });

  testWidgets('a refused save says so until a request showed it', (
    tester,
  ) async {
    final request = await open(tester, site: 'https://unknown.example.org');
    files.refuse = true;
    expect(
      await demo.createLogin(
        request,
        Database.personal,
        username: 'me',
        password: 'pw',
      ),
      isNull,
    );
    await tester.pump();
    expect(find.text(loc.chromeSaveFailed), findsOneWidget);
    demo.pending = null;
    expect(demo.saveFailed, isFalse);
    // After a fill no window is open. Keep it for the next request.
    await demo.rememberSite(bare, origin);
    expect(demo.saveFailed, isTrue);
    demo.pending = request;
    expect(demo.saveFailed, isTrue);
    demo.pending = null;
    expect(demo.saveFailed, isFalse);
  });

  testWidgets('remembering keeps the session, a foreign edit ends it', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;
    await tester.runAsync(() => demo.rememberSite(bare, origin));
    await tester.pump();
    expect(demo.saveFailed, isFalse);
    expect(demo.locked, isFalse);
    expect(savedSites(bare), ['login.example.com']);
    // An edit made during our save is still unsaved afterwards.
    files.during = () =>
        shop.setString(KdbxKeyCommon.TITLE, PlainValue('Edited'));
    await tester.runAsync(() => demo.rememberSite(bare, 'https://a.example'));
    expect(demo.saveFailed, isFalse);
    expect(file.isDirty, isTrue);
    expect(demo.locked, isTrue);
  });

  testWidgets('a save which loads a newer file ends the session', (
    tester,
  ) async {
    await open(tester);
    final request = Request('https://unknown.example.org', 'both', []);
    final created = await tester.runAsync(() async {
      files.newer = await file.save();
      // That already ended the session.
      for (var i = 0; i < 500 && !demo.locked; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(await demo.unlock(), isTrue);
      demo.pending = request;
      return demo.createLogin(
        request,
        Database.personal,
        username: 'me',
        password: 'pw',
      );
    });
    // It is saved, but only filled after another approval.
    expect(created, isNull);
    expect(demo.saveFailed, isFalse);
    expect(file.isDirty, isFalse);
    expect(
      file.body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.USER_NAME)?.getText(),
      ),
      contains('me'),
    );
    expect(demo.locked, isTrue);
    expect(request.cancelled, isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(Chooser), findsNothing);
  });

  testWidgets('a background refresh withdraws an approval', (tester) async {
    final request = await open(tester);
    final session = demo.profile!;
    request.chooseElsewhere(shop, remember: false);
    expect(demo.allows(session, shop), isTrue);
    // A refresh replaces contents in place, announces it and stays clean.
    file.markClean([]);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(Chooser), findsNothing);
    expect(file.isDirty, isFalse);
    expect(request.cancelled, isTrue);
    expect(demo.locked, isTrue);
    expect(demo.allows(session, shop), isFalse);
  });

  var count = 0;
  Future<Map<String, dynamic>?> ask(
    String step, {
    String? nonce,
    String? previous,
    String? version,
    String? site,
    List<String>? above,
    Object? options,
    Future<void>? leave,
  }) async {
    final input = StreamController<List<int>>();
    unawaited(leave?.then((_) => input.close()));
    Map<String, dynamic>? answer;
    final body = jsonEncode({
      'run': 'run',
      'app': 'paired',
      'origin': site ?? demo.origin,
      'step': step,
      'nonce': nonce ?? '${count++}'.padLeft(36, '0'),
      'version': ?version,
      'above': ?above,
      if (options != null) ...{'options': jsonEncode(options)},
      if (previous != null) ...{'options': previous},
    });
    input.add(Frame.encode({'body': body, 'signature': 'valid'}));
    await handle(
      DemoConnection(
        input.stream,
        () async => true,
        () => true,
        (bytes) async {
          final reply = jsonDecode(utf8.decode(bytes.sublist(4)));
          final sealed = (reply as Map<String, dynamic>)['sealed'] as String;
          answer = jsonDecode(sealed) as Map<String, dynamic>;
        },
        () {},
      ),
      demo,
      visible,
      analytics: analytics,
    );
    await input.close();
    return answer;
  }

  const second = 'https://accounts.example.net:8443';

  Future<void> compare(WidgetTester tester) async {
    await search(tester, 'match@');
    await tester.tap(find.text('match@example.com'));
    await tester.pumpAndSettle();
    expect(find.text(loc.chromeOnce), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
  }

  Future<void> scrollToLinkActions(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text(loc.browserLinkFill),
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('review shows both origins and Back keeps Fill once separate', (
    tester,
  ) async {
    final request = await open(tester, site: second);
    await compare(tester);
    await tester.tap(find.text(loc.browserLinkWebsite));
    await tester.pumpAndSettle();
    expect(find.text(origin), findsOneWidget);
    expect(find.text(second), findsNWidgets(2));
    expect(find.textContaining('secret'), findsNothing);
    expect(find.text(loc.browserLinkWarning), findsOneWidget);
    expect(find.text(loc.browserLinkEffect), findsOneWidget);
    expect(request.choice.isCompleted, isFalse);
    await scrollToLinkActions(tester);
    await tester.tap(find.text(loc.chromeBackToLogins));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.chromeOnce));
    expect(await request.choice.future, same(match));
    expect(request.remember, isNull);
    expect(request.link, isNull);
  });

  testWidgets('review cleans the displayed name without editing the login', (
    tester,
  ) async {
    const raw = 'match@\n\u202eexample.com';
    await open(
      tester,
      site: second,
      prepare: () {
        match.setString(KdbxKeyCommon.USER_NAME, PlainValue(raw));
      },
    );
    await search(tester, 'match@');
    await enter(tester);
    expect(find.text(loc.chromeElsewhere('match@example.com')), findsOneWidget);
    await tester.tap(find.text(loc.browserLinkWebsite));
    await tester.pumpAndSettle();
    expect(find.textContaining('match@example.com'), findsOneWidget);
    expect(find.textContaining(raw), findsNothing);
    expect(match.getString(KdbxKeyCommon.USER_NAME)?.getText(), raw);
  });

  testWidgets('no link in a read-only vault or an embedded sign-in', (
    tester,
  ) async {
    await open(tester, site: second);
    files.refuse = true;
    await compare(tester);
    expect(find.text(loc.browserLinkUnavailable), findsOneWidget);
    expect(find.text(loc.browserLinkWebsite), findsNothing);
    files.refuse = false;
    for (final top in [second, 'https://www.example.net']) {
      demo.pending = Request(second, 'both', demo.pending!.entries, top: top);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await compare(tester);
      expect(find.text(loc.browserLinkEmbedded), findsOneWidget);
      expect(find.text(loc.browserLinkWebsite), findsNothing);
      demo.pending!.chooseAndLink(WebsiteLink.review(match, second)!);
      expect(demo.pending!.choice.isCompleted, isFalse);
    }
  });

  testWidgets('linking and undo each require a fresh device check', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;
    await tester.pumpAndSettle();
    Future<Map<String, dynamic>?> attempt(
      bool approve, {
      String site = second,
    }) async {
      reasons.clear();
      checks = [Completer<bool>()..complete(approve)];
      var finished = false;
      final answer = ask('both', site: site).whenComplete(() {
        finished = true;
      });
      await settle(tester, () => demo.pending != null);
      await tester.pump(const Duration(milliseconds: 500));
      await compare(tester);
      await tester.tap(find.text(loc.browserLinkWebsite));
      await tester.pumpAndSettle();
      expect(reasons, isEmpty);
      await scrollToLinkActions(tester);
      await tester.tap(find.text(loc.browserLinkFill));
      // The chooser closes before the vault has finished saving.
      await settle(tester, () => finished);
      expect(reasons, [loc.chromeRememberReason(site)]);
      return answer;
    }

    expect(await attempt(false), isNull);
    expect(savedSites(match), ['login.example.com']);
    expect(demo.linked, isNull);
    files.rejectWrite = true;
    expect(await attempt(true), isNotNull);
    expect(demo.saveFailed, isTrue);
    expect(demo.linked, isNull);
    expect(savedSites(match), ['login.example.com']);
    files.rejectWrite = false;
    expect(await attempt(true), {
      'username': 'match@example.com',
      'password': 'demo',
    });
    final linked = demo.linked!;
    expect(visible.value, isTrue);
    // A later failed link must leave Undo available for the one that worked.
    files.rejectWrite = true;
    expect(await attempt(true, site: 'https://other.example.org'), isNotNull);
    expect(demo.saveFailed, isTrue);
    expect(demo.linked, same(linked));
    files.rejectWrite = false;
    expect(savedSites(match), [
      'login.example.com',
      'accounts.example.net:8443',
    ]);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: demo,
              builder: (_, _) => Setup(
                demo,
                visible: visible,
                openDatabase: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(loc.browserLinked(second, origin)), findsOneWidget);
    checks = [Completer<bool>()..complete(false)];
    await tester.tap(find.text(loc.browserUndoLink));
    await tester.pumpAndSettle();
    expect(demo.linked, same(linked));
    await tester.tap(find.text(loc.browserUndoLink));
    await settle(tester, () => demo.linked == null);
    expect(find.text(loc.browserUndoLink), findsNothing);
    expect(reasons.skip(1), List.filled(2, loc.browserUndoLinkReason(second)));
    expect(demo.linked, isNull);
    expect(savedSites(match), ['login.example.com']);
  });

  testWidgets('leaving during verification drops the fill and link', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;
    await tester.pumpAndSettle();
    final check = Completer<bool>();
    final leave = Completer<void>();
    checks = [check];
    var finished = false;
    final answer = ask('both', site: second, leave: leave.future).whenComplete(
      () {
        finished = true;
      },
    );
    await settle(tester, () => demo.pending != null);
    final request = demo.pending!;
    request.chooseAndLink(WebsiteLink.review(match, second)!);
    await settle(tester, () => demo.profile!.presence.checking);
    leave.complete();
    await settle(tester, () => request.cancelled);
    check.complete(true);
    await settle(tester, () => finished);
    expect(await answer, isNull);
    expect(savedSites(match), ['login.example.com']);
    expect(demo.linked, isNull);
  });

  testWidgets('a username receipt is scoped to the unchanged entry', (
    tester,
  ) async {
    await open(tester);
    final start = clock.now().toUtc();
    final first = LoginChoice(origin, 'nonce', match);
    expect(first.match(origin, 'nonce', [match]), same(match));
    expect(first.match('$origin:8443', 'nonce', [match]), isNull);
    expect(first.match(origin, 'another', [match]), isNull);
    expect(first.match(origin, 'nonce', []), isNull);
    withClock(Clock.fixed(start.add(const Duration(minutes: 6))), () {
      expect(first.match(origin, 'nonce', [match]), isNull);
    });
    match.times.lastModificationTime.set(start.add(const Duration(seconds: 1)));
    expect(first.match(origin, 'nonce', [match]), isNull);
    demo.profile!.previous = first;
    demo.lock();
    expect(demo.profile?.previous, isNull);
    await tester.pumpAndSettle();
  });

  testWidgets(
    'a username receipt offers the same login once with a fresh click',
    (tester) async {
      await open(
        tester,
        prepare: () {
          match.setString(KdbxKeyCommon.TITLE, PlainValue('Example account'));
          match.setString(KdbxKeyCommon.URL, PlainValue(origin));
        },
      );
      demo.pending = null;
      await tester.pumpAndSettle();
      const nonce = '11111111-2222-4333-8444-555555555555';
      Map<String, dynamic>? reply;
      Future<void> start(String step) async {
        reply = null;
        unawaited(
          ask(
            step,
            site: origin,
            nonce: step == 'username' ? nonce : null,
            previous: step == 'password' ? nonce : null,
          ).then((value) => reply = value),
        );
        await settle(tester, () => demo.pending != null);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(reply, isNull);
      }

      await start('username');
      demo.pending!.choose(match);
      await settle(tester, () => reply != null);
      expect(reply, {'username': 'match@example.com'});
      await start('password');
      expect(demo.pending!.continuation, same(match));
      await tester.ensureVisible(find.text(loc.chromeContinueLogin));
      await tester.tap(find.text(loc.chromeContinueLogin));
      await settle(tester, () => reply != null);
      expect(reply, {'password': 'demo'});
      await start('password');
      expect(find.text(loc.chromeContinueLogin), findsNothing);
      demo.cancel(demo.pending!);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('an embedded page is matched by its own address', (tester) async {
    await open(tester);
    Map<String, dynamic>? answer;
    Future<Request> request(List<String> above) async {
      demo.pending = null;
      await tester.pumpAndSettle();
      answer = null;
      unawaited(
        ask(
          'both',
          site: origin,
          above: above,
          version: '0.8.1',
        ).then((it) => answer = it),
      );
      await settle(tester, () => demo.pending != null);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      return demo.pending!;
    }

    // The login saved for the page around it still counts as another host.
    const top = 'https://www.example.com';
    await request(['https://middle.example.com', top]);
    expect(find.text(origin), findsOneWidget);
    expect(find.text(loc.chromeFillEmbedded(top)), findsOneWidget);
    expect(rows(tester), ['match@example.com', 'related@example.com']);
    await tester.tap(find.text('match@example.com'));
    await settle(tester, () => answer != null);
    expect(answer!['username'], 'match@example.com');
    expect(analytics.answers, [
      (IntegrationAction.chromeFill, IntegrationResult.submitted),
    ]);
    expect(analytics.versions, ['0.8.1']);

    // Chrome shows the address of the page around it, so name the receiver.
    final host = Uri.parse(origin).host;
    final receiver = find.textContaining('$host will get it');
    final related = await request([top]);
    await tester.tap(find.text('related@example.com'));
    await tester.pumpAndSettle();
    expect(receiver, findsOneWidget);
    // Otherwise this question would not come again.
    expect(find.byType(Checkbox), findsNothing);
    expect(answer, isNull);
    demo.cancel(related);
    await settle(tester, () => answer != null);

    final same = await request([origin]);
    expect(find.text(origin), findsOneWidget);
    expect(find.text(loc.chromeFillEmbedded(origin)), findsNothing);
    await tester.tap(find.text('related@example.com'));
    await tester.pumpAndSettle();
    expect(receiver, findsNothing);
    expect(find.byType(Checkbox), findsOneWidget);
    demo.cancel(same);
    await settle(tester, () => answer != null);
  });

  testWidgets('an unanswered request closes after five minutes', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;
    await tester.pumpAndSettle();
    var finished = false;
    Map<String, dynamic>? answer;
    unawaited(
      ask('both', site: origin).then((it) {
        answer = it;
        finished = true;
      }),
    );
    await settle(tester, () => demo.pending != null);
    await tester.pumpAndSettle();
    expect(find.byType(Chooser), findsOneWidget);
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(Chooser), findsNothing);
    expect(find.text('Vault'), findsOneWidget);
    await settle(tester, () => finished);
    expect(answer, isNull);
  });

  group('a one-time code', () {
    // The public test secret of RFC 6238.
    const uri = 'otpauth://totp/sample?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    late DateTime now;
    late KdbxEntry token;
    late bool finished;
    Map<String, dynamic>? answer;

    /// Asks for a code at this second, which is all that the test changes.
    Future<Request> request(
      WidgetTester tester, {
      required int second,
      bool offered = true,
    }) async {
      now = DateTime.fromMillisecondsSinceEpoch(second * 1000);
      await open(
        tester,
        prepare: () {
          if (offered) {
            match.setString(KdbxKey('otp'), ProtectedValue.fromString(uri));
            token = KdbxEntry.create(file, file.body.rootGroup)
              ..setString(KdbxKeyCommon.TITLE, PlainValue('Code only'))
              ..setString(KdbxKeyCommon.URL, PlainValue('https://a.example'))
              ..setString(
                KdbxKey('otp'),
                ProtectedValue.fromString('$uri&digits=8'),
              );
            file.body.rootGroup.addEntry(token);
          }
          related.setString(
            KdbxKey('otp'),
            ProtectedValue.fromString('$uri&digits=5'),
          );
        },
      );
      demo.pending = null;
      await tester.pumpAndSettle();
      finished = false;
      answer = null;
      unawaited(
        withClock(Clock(() => now), () => ask('code', site: origin)).then((it) {
          answer = it;
          finished = true;
        }),
      );
      await settle(tester, () => demo.pending != null);
      // The chooser ignores a click that comes too early.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      return demo.pending!;
    }

    testWidgets('fills only the current code of the chosen login', (
      tester,
    ) async {
      final pending = await request(tester, second: 30);
      expect(find.text(loc.chromeFillCode), findsOneWidget);
      expect(find.text(loc.chromeNewLogin), findsNothing);
      expect(pending.entries, [match, token]);
      expect(rows(tester), ['match@example.com']);
      await tester.tap(find.text('match@example.com'));
      await settle(tester, () => finished);
      expect(answer, {'code': '287082'});
      expect(pending.waiting, isFalse);
    });

    testWidgets('waits for the next code instead of an expiring one', (
      tester,
    ) async {
      final pending = await request(tester, second: 58);
      pending.choose(match);
      await settle(tester, () => pending.waiting);
      expect(find.text(loc.chromeNextCode), findsOneWidget);
      // A timer that fires early must not send the old code either.
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 2));
      await settle(tester, () => true);
      expect(finished, isFalse);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester, () => finished);
      expect(answer, {'code': '359152'});
    });

    for (final MapEntry(key: name, value: stop) in {
      'Cancel': () => demo.cancel(demo.pending!),
      'a lock': () => demo.lock(),
      'an edit': () => match.setString(
        KdbxKeyCommon.TITLE,
        PlainValue('Changed'),
      ),
    }.entries) {
      testWidgets('$name while waiting fills nothing', (tester) async {
        final pending = await request(tester, second: 58);
        pending.choose(match);
        await settle(tester, () => pending.waiting);
        stop();
        now = now.add(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        await settle(tester, () => finished);
        expect(answer, isNull);
        await tester.pumpAndSettle();
        expect(find.byType(Chooser), findsNothing);
      });
    }

    testWidgets('of another website needs the usual confirmation', (
      tester,
    ) async {
      final pending = await request(tester, second: 30);
      await search(tester, 'Code only');
      await enter(tester);
      expect(find.text('a.example'), findsOneWidget);
      expect(pending.choice.isCompleted, isFalse);
      await tester.tap(find.text(loc.chromeOnce));
      await settle(tester, () => finished);
      expect(answer, {'code': '94287082'});
    });

    testWidgets('is never offered for logins without one', (tester) async {
      final pending = await request(tester, second: 30, offered: false);
      expect(pending.entries, isEmpty);
      expect(find.text(loc.chromeNoCodes), findsOneWidget);
      demo.cancel(pending);
      await settle(tester, () => finished);
      // Cancelling before a choice answers, but with nothing in it.
      expect(answer, isEmpty);
    });
  });

  group('a new password', () {
    const site = 'https://unknown.example.org';
    const username = ValueKey('new-username');
    const password = ValueKey('new-password');
    final save = find.widgetWithText(FilledButton, loc.chromeSaveFill);
    late Map<String, dynamic>? answer;
    late bool finished;
    late Completer<void> leave;

    /// Asks as the extension does for a form described by [options].
    Future<void> request(
      WidgetTester tester,
      Object options, {
      String origin = site,
      void Function()? prepare,
      Frequency frequency = Frequency.never,
    }) async {
      await open(tester, prepare: prepare);
      demo.pending = null;
      await tester.pumpAndSettle();
      expect(await demo.profile!.presence.change(frequency), isTrue);
      reasons.clear();
      answer = null;
      finished = false;
      leave = Completer<void>();
      unawaited(
        ask(
          'new-login',
          site: origin,
          options: options,
          leave: leave.future,
        ).then((it) {
          answer = it;
          finished = true;
        }),
      );
      await settle(tester, () => finished || demo.pending != null);
      // The chooser ignores a click that comes too early.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }

    String text(WidgetTester tester, Key key) =>
        tester.widget<TextField>(find.byKey(key)).controller!.text;

    bool canSave(WidgetTester tester) =>
        tester.widget<FilledButton>(save).onPressed != null;

    Iterable<KdbxEntry> saved(String name) =>
        file.body.rootGroup.getAllEntries().where(
          (entry) =>
              entry.getString(KdbxKeyCommon.USER_NAME)?.getText() == name,
        );

    testWidgets('opens the form for a new login, without any saved one', (
      tester,
    ) async {
      await request(tester, {'username': ''}, origin: origin);
      expect(find.text(loc.chromeNewLoginFor), findsOneWidget);
      expect(find.byType(PasswordEntryTile, skipOffstage: false), findsNothing);
      expect(find.text(loc.chromeBackToLogins), findsNothing);
      expect(find.text(loc.chromeNewLoginFromPage), findsNothing);
      expect(demo.pending!.entries, isEmpty);
      // Not even the login that matches the website.
      expect(demo.allows(demo.profile!, match), isFalse);
      expect(canSave(tester), isFalse);
      final generated = text(tester, password);
      expect(generated, hasLength(20));
      expect(
        tester.widget<TextField>(find.byKey(password)).obscureText,
        isTrue,
      );

      await tester.enterText(find.byKey(username), 'me@example.org');
      await tester.pump();
      await tester.tap(save);
      await settle(tester, () => finished);
      expect(answer, {'username': 'me@example.org', 'password': generated});
      expect(samplePasswordForFill(saved('me@example.org').single), generated);
      expect(file.isDirty, isFalse);
      // It asks although the person chose never to be asked, and only once.
      expect(reasons, [loc.chromeSaveReason(origin)]);
    });

    testWidgets('asks once, also if every fill has to be confirmed', (
      tester,
    ) async {
      await request(tester, {'username': ''}, frequency: Frequency.every);
      await tester.enterText(find.byKey(username), 'me');
      await tester.pump();
      await tester.tap(save);
      await settle(tester, () => finished);
      expect(answer, containsPair('username', 'me'));
      expect(reasons, [loc.chromeSaveReason(site)]);
    });

    testWidgets('keeps the username that the page has', (tester) async {
      await request(tester, {'username': 'me@example.org'});
      expect(text(tester, username), 'me@example.org');
      expect(
        tester.widget<TextField>(find.byKey(username)).readOnly,
        isTrue,
      );
      expect(find.text(loc.chromeNewLoginFromPage), findsOneWidget);
      final generated = text(tester, password);
      await tester.tap(save);
      await settle(tester, () => finished);
      // The page has the username already.
      expect(answer, {'password': generated});
      expect(saved('me@example.org'), hasLength(1));
    });

    testWidgets('has the username exactly as the website does', (tester) async {
      await request(tester, {'username': ' me '});
      await tester.tap(save);
      await settle(tester, () => finished);
      expect(answer!.keys, ['password']);
      expect(saved(' me '), hasLength(1));
      expect(saved('me'), isEmpty);
    });

    testWidgets('is never shorter than the website takes', (tester) async {
      await request(tester, {'username': 'me', 'minLength': 24});
      expect(text(tester, password), hasLength(24));
      expect(canSave(tester), isTrue);
      await tester.enterText(find.byKey(password), 'a' * 23);
      await tester.pump();
      expect(find.text(loc.chromeNewLoginTooShort(24)), findsOneWidget);
      expect(canSave(tester), isFalse);
      demo.cancel(demo.pending!);
      await settle(tester, () => finished);
    });

    testWidgets('can belong to a form without a username', (tester) async {
      await request(tester, <String, Object?>{});
      await tester.enterText(find.byKey(username), 'me');
      await tester.pump();
      await tester.tap(save);
      await settle(tester, () => finished);
      expect(answer!.keys, ['password']);
      expect(saved('me'), hasLength(1));
    });

    testWidgets('is never longer than the website takes', (tester) async {
      await request(tester, {'username': 'me', 'maxLength': 12});
      expect(text(tester, password), hasLength(12));
      expect(canSave(tester), isTrue);
      await tester.enterText(find.byKey(password), 'a' * 13);
      await tester.pump();
      expect(find.text(loc.chromeNewLoginTooLong(12)), findsOneWidget);
      expect(canSave(tester), isFalse);
      // Return does the same as the button.
      await enter(tester);
      expect(
        await demo.createLogin(
          demo.pending!,
          Database.personal,
          username: 'me',
          password: 'a' * 13,
        ),
        isNull,
      );
      expect(reasons, isEmpty);
      expect(saved('me'), isEmpty);
      await tester.tap(find.byTooltip(loc.generatePassword));
      await tester.pump();
      expect(text(tester, password), hasLength(12));
      expect(canSave(tester), isTrue);
      demo.cancel(demo.pending!);
      await settle(tester, () => finished);
      expect(answer, isEmpty);
    });

    testWidgets('is not saved for a login that exists', (tester) async {
      await request(tester, {
        'username': 'match@example.com',
      }, origin: origin);
      expect(find.text(loc.chromeNewLoginExists), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'login.example.com'), findsOne);
      expect(canSave(tester), isFalse);
      expect(
        await demo.createLogin(
          demo.pending!,
          Database.personal,
          username: 'match@example.com',
          password: 'pw',
        ),
        isNull,
      );
      expect(reasons, isEmpty);
      expect(saved('match@example.com'), hasLength(1));
      leave.complete();
      await settle(tester, () => finished);
      expect(answer, isNull);
    });

    testWidgets('names an existing login only while its username is typed', (
      tester,
    ) async {
      await request(
        tester,
        {'username': ''},
        origin: origin,
        prepare: () => add(
          file,
          'secret@example.com',
          url: origin,
          title: ProtectedValue.fromString('Hidden title'),
        ),
      );
      await tester.enterText(find.byKey(username), 'secret@example.com');
      await tester.pump();
      expect(find.text(loc.chromeNewLoginExists), findsOneWidget);
      expect(find.text('Hidden title'), findsNothing);
      // The same person can have another login there.
      await tester.enterText(find.byKey(username), 'secret2@example.com');
      await tester.pump();
      expect(find.text(loc.chromeNewLoginExists), findsNothing);
      expect(canSave(tester), isTrue);
      // Another website of the same company is another login.
      await tester.enterText(find.byKey(username), 'related@example.com');
      await tester.pump();
      expect(canSave(tester), isTrue);
      demo.cancel(demo.pending!);
      await settle(tester, () => finished);
    });

    testWidgets('is not saved without the person, who can try again', (
      tester,
    ) async {
      await request(tester, {'username': ''});
      await tester.enterText(find.byKey(username), 'me');
      await tester.pump();
      final generated = text(tester, password);
      final check = Completer<bool>();
      checks = [check];
      await tester.tap(save);
      await settle(tester, () => reasons.isNotEmpty);
      await tester.pump();
      expect(demo.writing, isFalse);
      expect(tester.widget<TextField>(find.byKey(username)).readOnly, isTrue);
      expect(tester.widget<TextField>(find.byKey(password)).readOnly, isTrue);
      final generate = find.widgetWithIcon(IconButton, AppIcons.generate);
      expect(tester.widget<IconButton>(generate).onPressed, isNull);
      final cancel = find.widgetWithText(TextButton, loc.cancel);
      expect(tester.widget<TextButton>(cancel).onPressed, isNotNull);
      check.complete(false);
      await settle(tester, () => canSave(tester));
      expect(find.text(loc.chromeFailed), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(username)).readOnly, isFalse);
      expect(tester.widget<TextField>(find.byKey(password)).readOnly, isFalse);
      expect(tester.widget<IconButton>(generate).onPressed, isNotNull);
      expect(saved('me'), isEmpty);
      expect(file.isDirty, isFalse);
      expect(text(tester, password), generated);
      await tester.tap(save);
      await settle(tester, () => finished);
      expect(answer, {'username': 'me', 'password': generated});
      expect(reasons, hasLength(2));
    });

    testWidgets('is not saved if the website goes away before', (tester) async {
      await request(tester, {'username': 'me'});
      final check = Completer<bool>();
      checks = [check];
      await tester.tap(save);
      await settle(tester, () => reasons.isNotEmpty);
      leave.complete();
      await settle(tester, () => finished);
      check.complete(true);
      await tester.pumpAndSettle();
      expect(answer, isNull);
      expect(saved('me'), isEmpty);
      expect(demo.savedOnly, isFalse);
      expect(visible.value, isFalse);
    });

    testWidgets('that the website did not get is mentioned', (tester) async {
      await request(tester, {'username': 'me'});
      final gate = Completer<void>();
      files.gate = gate.future;
      await tester.tap(save);
      await settle(tester, () => demo.writing);
      leave.complete();
      await settle(tester, () => finished);
      expect(answer, isNull);
      expect(demo.savedForForm, isFalse);

      /// Goes back to Chrome and asks for a login there.
      Future<void> login({required bool whileSaving}) async {
        tester.binding.handleAppLifecycleStateChanged(.inactive);
        var over = false;
        unawaited(ask('both', site: origin).then((_) => over = true));
        if (whileSaving) {
          await tester.pump(const Duration(milliseconds: 20));
          expect(demo.pending, isNull);
          gate.complete();
        }
        await settle(tester, () => demo.pending != null);
        expect(visible.value, isFalse);
        demo.cancel(demo.pending!);
        await settle(tester, () => over);
      }

      await login(whileSaving: true);
      expect(saved('me'), hasLength(1));
      expect(demo.locked, isFalse);
      // Nobody has seen the message yet, so another request keeps it.
      expect(demo.savedForForm, isTrue);
      expect(visible.value, isTrue);
      await login(whileSaving: false);
      expect(demo.savedForForm, isTrue);
      expect(visible.value, isTrue);
      tester.binding.handleAppLifecycleStateChanged(.resumed);
      await tester.pump();
      expect(demo.savedForForm, isTrue);
      await login(whileSaving: false);
      expect(demo.savedForForm, isFalse);
      expect(visible.value, isFalse);
      tester.binding.handleAppLifecycleStateChanged(.resumed);
    });

    testWidgets('shows the notice if Chrome locks during a save', (
      tester,
    ) async {
      await request(tester, {'username': 'me'});
      final gate = Completer<void>();
      files.gate = gate.future;
      await tester.tap(save);
      await settle(tester, () => demo.writing);
      demo.lock();
      await settle(tester, () => finished);
      expect(answer, isNull);
      expect(demo.savedForForm, isFalse);
      gate.complete();
      await settle(tester, () => !demo.writing);
      expect(saved('me'), hasLength(1));
      expect(demo.savedForForm, isTrue);
      expect(visible.value, isTrue);
    });

    testWidgets('that ended the session with its save is mentioned', (
      tester,
    ) async {
      await open(tester);
      demo.pending = null;
      await tester.runAsync(() async {
        Future<void> until(bool Function() ready) async {
          for (var i = 0; i < 500 && !ready(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 2));
          }
          expect(ready(), isTrue);
        }

        files.newer = await file.save();
        // That already ended the session.
        await until(() => demo.locked);
        expect(await demo.unlock(), isTrue);
        final answer = ask(
          'new-login',
          site: site,
          options: {'username': ''},
          version: '0.8.1',
        );
        await until(() => demo.pending != null);
        await demo.createLogin(
          demo.pending!,
          Database.personal,
          username: 'me',
          password: 'pw',
        );
        expect(await answer, isNull);
        expect(files.savedWithVersion, '0.8.1');
        expect(demo.locked, isTrue);
        expect(demo.savedForForm, isTrue);
        // That would say to ask again.
        expect(demo.savedOnly, isFalse);
        expect(visible.value, isTrue);
        expect(calls, isNot(contains('dismiss')));
      });
    });

    testWidgets('keeps the search shortcut away from the vault behind it', (
      tester,
    ) async {
      await request(tester, {'username': ''});
      expect(KeyboardHandler.searchInstead, isNotNull);
      final focus = FocusManager.instance.primaryFocus;
      KeyboardHandler.searchInstead!();
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, same(focus));
      demo.cancel(demo.pending!);
      await settle(tester, () => finished);
      await tester.pumpAndSettle();
      expect(KeyboardHandler.searchInstead, isNull);
    });

    testWidgets('needs a vault that can be saved', (tester) async {
      await open(tester);
      demo.pending = null;
      await tester.pumpAndSettle();
      files.refuse = true;
      final request = Request(
        site,
        NewLoginForm.step,
        const [],
        form: NewLoginForm.parse('{}'),
      );
      demo.pending = request;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(loc.chromeNewLoginNoVault), findsOneWidget);
      expect(save, findsNothing);
    });

    testWidgets('is dropped if its description makes no sense', (tester) async {
      await request(tester, {'username': 'two\nlines'});
      expect(finished, isTrue);
      expect(answer, isNull);
      expect(demo.pending, isNull);
    });
  });

  testWidgets('remembering a website always asks, and only once', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;
    await tester.runAsync(() async {
      Future<Map<String, dynamic>?> choose({required bool confirmed}) async {
        reasons.clear();
        checks = [Completer<bool>()..complete(confirmed)];
        final answer = ask('both', site: origin);
        for (var i = 0; i < 500 && demo.pending == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
        demo.pending!.chooseElsewhere(bare, remember: true);
        final result = await answer;
        // Without this, nothing asks although the person chose Never.
        expect(reasons, [loc.chromeRememberReason(origin)]);
        return result;
      }

      expect(await choose(confirmed: false), isNull);
      expect(savedSites(bare), isEmpty);
      expect(await choose(confirmed: true), {
        'username': 'bare',
        'password': 'demo',
      });
      expect(savedSites(bare), ['login.example.com']);
    });
  });

  testWidgets('Chrome gets answers while a website is being remembered', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;

    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 500 && !ready(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(ready(), isTrue);
    }

    await tester.runAsync(() async {
      // Created here, so that completing it does not wait for a pump.
      final gate = Completer<void>();
      files.gate = gate.future;
      final first = ask('both', site: origin);
      await until(() => demo.pending != null);
      demo.pending!.chooseElsewhere(bare, remember: true);
      await until(() => demo.writing);
      expect(demo.pending, isNull);
      // Chrome is in front again before the save ends.
      await until(() => calls.contains('dismiss'));
      calls.clear();
      expect(await ask('status'), {
        'paired': true,
        'locked': false,
        'codes': true,
        'frames': true,
        'newLogin': true,
        'splitLogin': true,
        'extensionVersion': true,
      });
      // The next step waits for the save instead of being dropped.
      final second = ask('both', site: origin);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(demo.pending, isNull);
      gate.complete();
      expect(await first, {'username': 'bare', 'password': 'demo'});
      await until(() => demo.pending != null);
      expect(demo.locked, isFalse);
      // The remembered website now matches without another confirmation.
      // Someone who left for the Chrome settings keeps AuthPass open.
      visible.toggle();
      demo.pending!.choose(bare);
      expect(await second, {'username': 'bare', 'password': 'demo'});
      expect(file.isDirty, isFalse);
      expect(calls, isNot(contains('dismiss')));
      expect(visible.value, isTrue);

      // A locked session asks in the settings, then gives back the vault.
      visible.value = false;
      demo.lock();
      final check = Completer<bool>();
      checks = [check];
      final third = ask('both', site: origin);
      await until(() => demo.requestedUnlock);
      expect(visible.value, isTrue);
      check.complete(true);
      await until(() => demo.pending != null);
      expect(visible.value, isFalse);
      demo.pending!.choose(bare);
      expect(await third, {'username': 'bare', 'password': 'demo'});
      await until(() => calls.contains('dismiss'));
      expect(visible.value, isFalse);
    });
  });

  testWidgets('a click in Chrome asks to unlock without another click', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;
    demo.lock();
    await tester.pumpAndSettle();
    calls.clear();
    reasons.clear();
    final first = Completer<bool>();
    checks = [first];

    Map<String, dynamic>? answer;
    var finished = false;
    unawaited(
      ask('both', site: origin).then((value) {
        answer = value;
        finished = true;
      }),
    );
    await settle(tester, () => reasons.isNotEmpty);
    // It names the website that asks.
    expect(reasons, [loc.chromeUnlockForReason(origin)]);
    expect(demo.requestedUnlock, isTrue);
    expect(demo.pending, isNull);

    // Whoever declines can still go on with the button. It asks only once by
    // itself.
    first.complete(false);
    await settle(tester, () => !demo.profile!.presence.checking);
    await tester.pumpAndSettle();
    expect(demo.requestedUnlock, isTrue);
    expect(finished, isFalse);
    expect(reasons, hasLength(1));
    unawaited(demo.unlock());
    await settle(tester, () => demo.pending != null);
    expect(reasons, [
      for (var i = 0; i < 2; i++) ...[
        loc.chromeUnlockForReason(origin),
      ],
    ]);
    demo.pending!.choose(match);
    await settle(tester, () => finished);
    expect(answer, {'username': 'match@example.com', 'password': 'demo'});
  });

  /// Requests a login while access is locked.
  Future<({bool Function() finished, void Function() leave})> requestLocked(
    WidgetTester tester,
  ) async {
    var finished = false;
    final leave = Completer<void>();
    unawaited(
      ask('both', site: origin, leave: leave.future).then((_) {
        finished = true;
      }),
    );
    await settle(
      tester,
      () => demo.requestedUnlock || demo.pending != null || finished,
    );
    return (finished: () => finished, leave: leave.complete);
  }

  testWidgets('AuthPass asks by itself only once in a while', (tester) async {
    await open(tester);
    demo.pending = null;
    demo.lock();
    reasons.clear();
    var now = DateTime(2026);
    await withClock(Clock(() => now), () async {
      // Whoever leaves the website takes the question along.
      final question = Completer<bool>();
      checks = [question];
      var request = await requestLocked(tester);
      await settle(tester, () => reasons.isNotEmpty);
      request.leave();
      await settle(tester, request.finished);
      expect(calls, contains('cancelAuthentication'));
      expect(demo.locked, isTrue);
      expect(reasons, hasLength(1));

      // The next click only opens the page with the button, even if the system
      // takes its time to end the question.
      now = now.add(const Duration(seconds: 29));
      request = await requestLocked(tester);
      await tester.pumpAndSettle();
      expect(reasons, hasLength(1));
      request.leave();
      await settle(tester, request.finished);
      question.complete(false);
      await tester.pumpAndSettle();

      now = now.add(const Duration(seconds: 30));
      checks = [];
      request = await requestLocked(tester);
      await settle(tester, () => demo.pending != null);
      expect(reasons, hasLength(2));
      demo.cancel(demo.pending!);
      await settle(tester, request.finished);

      // An approval ends the wait.
      demo.lock();
      request = await requestLocked(tester);
      await settle(tester, () => demo.pending != null);
      expect(reasons, hasLength(3));
      demo.cancel(demo.pending!);
      await settle(tester, request.finished);
    });
  });

  testWidgets('a request that is over never asks', (tester) async {
    await open(tester);
    demo.pending = null;
    demo.lock();
    reasons.clear();
    final over = demo.requestUnlock(origin);
    demo.lock();
    expect(await over, isFalse);
    await demo.unlockFor(over);
    expect(reasons, isEmpty);

    // Nor for the one that follows it.
    final next = demo.requestUnlock(origin);
    await demo.unlockFor(over);
    expect(reasons, isEmpty);
    await demo.unlockFor(next);
    expect(await next, isTrue);
    expect(reasons, [loc.chromeUnlockForReason(origin)]);
  });

  testWidgets('a website is saved for a login of the same domain', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;
    await tester.runAsync(() async {
      final answer = ask('both', site: origin);
      for (var i = 0; i < 500 && demo.pending == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      demo.pending!.choose(related, remember: true);
      expect(await answer, {
        'username': 'related@example.com',
        'password': 'demo',
      });
      expect(related.getString(KdbxKey('KP2A_URL_9'))?.getText(), origin);
      expect(file.isDirty, isFalse);
    });
  });

  for (final saved in [true, false]) {
    testWidgets(
      'the settings tell that a new login was ${saved ? '' : 'not '}saved when '
      'saving it ends the session',
      (tester) async {
        await open(tester);
        demo.pending = null;
        await tester.runAsync(() async {
          Future<void> until(bool Function() ready) async {
            for (var i = 0; i < 500 && !ready(); i++) {
              await Future<void>.delayed(const Duration(milliseconds: 2));
            }
            expect(ready(), isTrue);
          }

          files.newer = await file.save();
          // That already ended the session.
          await until(() => demo.locked);
          expect(await demo.unlock(), isTrue);
          files.rejectWrite = !saved;
          final answer = ask('both', site: 'https://unknown.example.org');
          await until(() => demo.pending != null);
          expect(visible.value, isFalse);
          await demo.createLogin(
            demo.pending!,
            Database.personal,
            username: 'me',
            password: 'pw',
          );
          expect(await answer, isNull);
          expect(demo.locked, isTrue);
          expect(demo.pending, isNull);
          expect(demo.savedOnly, saved);
          expect(demo.saveFailed, !saved);
          // AuthPass stays in front with the settings, which show it.
          expect(visible.value, isTrue);
          expect(calls, isNot(contains('dismiss')));

          // The next request takes it away and gives back the vault.
          final check = Completer<bool>();
          checks = [check];
          final next = ask('both', site: origin);
          await until(() => demo.requestedUnlock);
          expect(visible.value, isTrue);
          check.complete(true);
          await until(() => demo.pending != null);
          expect(demo.savedOnly, isFalse);
          expect(demo.saveFailed, isFalse);
          demo.pending!.choose(match);
          expect(await next, {
            'username': 'match@example.com',
            'password': 'demo',
          });
          await until(() => calls.contains('dismiss'));
          expect(visible.value, isFalse);

          // Locking without a save still goes back to Chrome. Settings which
          // the person opened again stay open.
          calls.clear();
          visible.tell();
          visible.toggle();
          visible.toggle();
          final last = ask('both', site: origin);
          await until(() => demo.pending != null);
          expect(visible.value, isFalse);
          demo.lock();
          expect(await last, isNull);
          await until(() => calls.contains('dismiss'));
          expect(visible.value, isTrue);
        });
      },
    );
  }

  testWidgets('a message keeps settings open which already were', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;
    visible.restore();
    await tester.runAsync(() async {
      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 500 && !ready(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
        expect(ready(), isTrue);
      }

      visible
        ..value = true
        ..tell();
      final answer = ask('both', site: origin);
      await until(() => demo.pending != null);
      expect(visible.value, isFalse);
      demo.pending!.choose(match);
      expect(await answer, isNotNull);
      await until(() => calls.contains('dismiss'));
      expect(visible.value, isTrue);
    });
  });

  test('labels only ever show the saved host', () {
    for (final MapEntry(key: url, value: label) in {
      'login.example.com/?next=https://x.example&t=secret': 'login.example.com',
      'https://user:pw@login.example.com:8443/a': 'login.example.com:8443',
      'HTTP://login.example.com': 'login.example.com',
      'https://münchen.example': 'münchen.example',
      'http://nas_1': 'nas_1',
      'androidapp://com.example': null,
      'token=abc&x=1': null,
      'my secret note.': null,
      'hunter2': null,
      '{REF:A@I:abc}': null,
    }.entries) {
      expect(siteLabel(url), label, reason: url);
    }
  });
}
