import 'dart:async';
import 'dart:convert';

import 'package:authpass/browser/chooser.dart';
import 'package:authpass/browser/frame.dart';
import 'package:authpass/browser/main.dart'
    show DemoConnection, PreviewVisibility, handle;
import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/sample_files.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

/// One open database that saves in memory.
class _Files implements ChromeFiles {
  _Files(this.file);

  final KdbxFile file;
  bool rejectWrite = false;

  /// Runs while a save is in progress.
  void Function()? during;

  @override
  List<Database> get available => const [Database.personal];

  @override
  Database resolve(String name) => Database.personal;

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
  Future<KdbxEntry?> createLogin(
    KdbxFile file, {
    required String origin,
    required String username,
    required String password,
  }) async {
    final entry = add(file, username, url: origin, password: password);
    if (await _save()) {
      return entry;
    }
    // As KdbxBloc does, which kdbx_bloc_background_load_test.dart covers.
    file.deletePermanently(entry);
    file.markClean([entry, file.body.rootGroup]);
    return null;
  }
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
  late KdbxEntry match;
  late KdbxEntry shop;
  late KdbxEntry bare;

  Future<Request> open(WidgetTester tester, {String site = origin}) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      demoChannel,
      (call) async => switch (call.method) {
        'restore' => {
          'scope': 'personal',
          'app': 'paired',
          'frequency': 'never',
          'files': 'pin',
          'configured': 'true',
        },
        'authenticate' => true,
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
    add(file, 'hidden', title: ProtectedValue.fromString('Protected title'));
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
    demo.pending = request;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ListenableBuilder(
          listenable: demo,
          builder: (_, _) => Scaffold(body: Chooser(demo, request)),
        ),
      ),
    );
    await tester.pump();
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
    await tester.pump();
  }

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
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(ListTile), findsOneWidget);
    await tester.tap(find.text('match@example.com'));
    expect(await request.choice.future, same(match));
    expect(request.elsewhere, isNull);
    expect(demo.allows(demo.profile!, match), isTrue);
    expect(demo.allows(demo.profile!, shop), isFalse);
  });

  testWidgets('search finds visible fields only', (tester) async {
    await open(tester, site: 'https://unknown.example.org');
    expect(find.text(loc.chromeNoLogins), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    for (final query in ['CORNER', 'shop@', 'example.net', 'shop corner']) {
      await search(tester, query);
      expect(find.text('Corner shop'), findsOneWidget, reason: query);
    }
    expect(find.textContaining('secret'), findsNothing);
    for (final query in ['token', 'private', 'user@', 'Protected', 'demo']) {
      await search(tester, query);
      expect(find.byType(ListTile), findsNothing, reason: query);
      expect(find.text(loc.autofillSearchEmpty), findsOneWidget);
    }
  });

  testWidgets('another site needs confirmation of both addresses', (
    tester,
  ) async {
    final request = await open(tester);
    final session = demo.profile!;
    await tester.tap(find.text(loc.chromeSearch));
    await tester.pump();
    await search(tester, 'corner');
    await tester.tap(find.text('Corner shop'));
    await tester.pump();
    expect(request.choice.isCompleted, isFalse);
    expect(demo.allows(session, shop), isFalse);
    expect(find.text('shop.example.net'), findsOneWidget);
    expect(find.text(origin), findsWidgets);
    await tester.tap(find.text(loc.chromeBackToLogins));
    await tester.pump();
    await search(tester, 'router');
    await tester.tap(find.text('Router'));
    await tester.pump();
    expect(find.text(loc.chromeNoWebsite), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text(loc.chromeFillRemember));
    expect(await request.choice.future, same(bare));
    expect(request.elsewhere, same(bare));
    expect(request.remember, isTrue);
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
    expect(find.text(loc.chromeSearchHint), findsOneWidget);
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

  testWidgets('a background refresh withdraws an approval', (tester) async {
    final request = await open(tester);
    final session = demo.profile!;
    request.chooseElsewhere(shop, remember: false);
    expect(demo.allows(session, shop), isTrue);
    // A refresh replaces contents in place, announces it and stays clean.
    file.markClean([]);
    await tester.pump();
    expect(file.isDirty, isFalse);
    expect(request.cancelled, isTrue);
    expect(demo.locked, isTrue);
    expect(demo.allows(session, shop), isFalse);
  });

  testWidgets('Chrome gets answers while a website is being remembered', (
    tester,
  ) async {
    await open(tester);
    demo.pending = null;
    var count = 0;
    Future<Map<String, dynamic>?> ask(String step, {String? site}) async {
      final input = StreamController<List<int>>();
      Map<String, dynamic>? answer;
      final body = jsonEncode({
        'run': 'run',
        'app': 'paired',
        'origin': site ?? demo.origin,
        'step': step,
        'nonce': '${count++}'.padLeft(36, '0'),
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
        PreviewVisibility(false),
      );
      await input.close();
      return answer;
    }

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
      expect(await ask('status'), {'paired': true, 'locked': false});
      // The next step waits for the save instead of being dropped.
      final second = ask('both', site: origin);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(demo.pending, isNull);
      gate.complete();
      expect(await first, {'username': 'bare', 'password': 'demo'});
      await until(() => demo.pending != null);
      expect(demo.locked, isFalse);
      // The remembered website now matches without another confirmation.
      demo.pending!.choose(bare);
      expect(await second, {'username': 'bare', 'password': 'demo'});
      expect(file.isDirty, isFalse);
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
