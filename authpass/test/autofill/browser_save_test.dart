import 'dart:convert';

import 'package:authpass/autofill/login_writer.dart';
import 'package:authpass/browser/chooser.dart';
import 'package:authpass/browser/open_files.dart';
import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/typed_login.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';

void main() {
  const site = 'https://shop.example.net:8443';
  const login = {'username': 'sam', 'password': 'synthetic', 'replace': true};
  late SaveChannel channel;
  setUp(() => channel = SaveChannel());

  testWidgets('save, update and undo each require their own verification', (
    tester,
  ) async {
    final harness = (await tester.runAsync(
      () async => UpgradeHarness.open(await createKdbx3Fixture()),
    ))!;
    final files = OpenFiles(harness.bloc);
    final vault = files.available.single;
    final demo = Demo('run', site, files, configured: true);
    final messenger = tester.binding.defaultBinaryMessenger;
    var approve = true;
    var checks = 0;
    messenger.setMockMethodCallHandler(demoChannel, (call) async {
      switch (call.method) {
        case 'restore':
          return {
            'scope': vault.name,
            'files': files.identity({vault}),
            'app': 'paired',
            'frequency': 'never',
            'configured': 'true',
          };
        case 'update':
          return true;
        case 'authenticate':
          checks++;
          return approve;
        case 'elapsed':
          return 0;
      }
      return null;
    });
    addTearDown(() {
      demo.dispose();
      messenger.setMockMethodCallHandler(demoChannel, null);
      harness.bloc.dispose();
    });
    await demo.restore();
    expect(await demo.unlock(), isTrue);
    expect(demo.canReceiveLogin, isTrue);
    checks = 0;
    final loc = lookupAppLocalizations(const Locale('en'));
    Future<Request> show(String password) async {
      final request = Request(
        site,
        SaveChannel.step,
        const [],
        typed: BrowserLogin(
          TypedLogin.browser(origin: site, username: 'sam', password: password),
          replace: false,
        ),
      );
      demo.pending = request;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Chooser(demo, request),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(site), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byType(TextFormField),
                matching: find.byType(EditableText),
              ),
            )
            .obscureText,
        isTrue,
      );
      return request;
    }

    Future<void> click(String label) async {
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 5));
        if (!demo.writing &&
            find.text(loc.saveLoginSaving).evaluate().isEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pumpAndSettle();
    }

    String? stored() => harness.file.body.rootGroup
        .getAllEntries()
        .where((e) => e.getString(KdbxKeyCommon.URL)?.getText() == site)
        .singleOrNull
        ?.getString(KdbxKeyCommon.PASSWORD)
        ?.getText();

    final first = await show('synthetic');
    approve = false;
    await click(loc.saveLoginStore);
    expect(stored(), isNull);
    expect(find.text(loc.saveLoginStore), findsOneWidget);
    approve = true;
    await click(loc.saveLoginStore);
    expect(first.saved, isTrue);
    expect(stored(), 'synthetic');
    await click(loc.close);
    expect(await first.choice.future, isNull);
    final next = await show('replacement');
    expect(find.text(loc.saveLoginStore), findsNothing);
    await click(loc.saveLoginUpdate);
    expect(next.saved, isTrue);
    expect(stored(), 'replacement');
    await click(loc.undoButtonLabel);
    expect(stored(), 'synthetic');
    expect(next.saved, isFalse);
    expect(checks, 4);
    demo.pending = null;
    await tester.pumpWidget(const SizedBox());
    demo.lock();
  });

  Future<String> seal(Map<String, Object> values) async {
    final key = SecretKey(base64Decode(await channel.offer()));
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(jsonEncode(values)),
      secretKey: key,
      aad: utf8.encode(site),
    );
    return base64Encode(box.concatenation());
  }

  test('only one save on the original origin, including the port', () async {
    final first = await seal(login);
    final opened = await channel.open(site, first);
    expect(opened?.login.username, 'sam');
    expect(opened?.replace, isTrue);
    expect(await channel.open(site, first), isNull);
    final second = await seal(login);
    expect(await channel.open('https://shop.example.net', second), isNull);
    expect(await channel.open(site, second), isNull);
    final third = await seal(login);
    await channel.offer();
    expect(await channel.open(site, third), isNull);
  });

  test(
    'reject malformed forms and never replace fields on password changes',
    () async {
      for (final change in [
        {'password': ''},
        {'username': ''},
        {'username': 'sam\u202e'},
        {'username': '{rEf:U@T:example}'},
        {'password': 'prefix{ReF:P@T:example}'},
        {'current': 'prior'},
        {'extra': true},
        {'password': 'x' * 1025},
      ]) {
        expect(
          await channel.open(site, await seal({...login, ...change})),
          isNull,
        );
      }
      final change = await seal({
        ...login,
        'username': '',
        'current': 'prior',
        'replace': false,
      });
      expect((await channel.open(site, change))?.login.change, isTrue);
    },
  );
}
