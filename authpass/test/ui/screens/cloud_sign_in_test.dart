import 'dart:async';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

/// The account: somebody has to open the link in their email.
class _Account extends FakeMailCloud {
  _Account() : super(available: true);

  @override
  TokenStatus tokenStatus = TokenStatus.none;

  @override
  DateTime? tokenCreatedAt;

  final sentTo = <String>[];
  bool linkWasOpened = false;
  int checks = 0;
  Object? error;

  /// The next answers wait for this.
  Future<void>? delay;

  @override
  Future<void> authenticate(String email) async {
    await delay;
    if (error case final error?) {
      throw error;
    }
    sentTo.add(email);
    // Whoever is signed in stays so.
    if (tokenStatus != TokenStatus.confirmed) {
      tokenStatus = TokenStatus.created;
    }
    tokenCreatedAt = clock.now();
    notifyListeners();
  }

  @override
  Future<bool> checkConfirmed() async {
    checks++;
    await delay;
    if (error case final error?) {
      throw error;
    }
    if (linkWasOpened) {
      confirm();
    }
    return linkWasOpened;
  }

  @override
  Object? signInMarker;

  void confirm() {
    tokenStatus = TokenStatus.confirmed;
    signInMarker = Object();
    notifyListeners();
  }

  @override
  Future<void> cancelSignIn() async {
    tokenStatus = TokenStatus.none;
    notifyListeners();
  }
}

void main() {
  final loc = AppLocalizationsEn();
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  const ok = 'OK';
  final start = DateTime(2026, 5, 4, 15);

  late _Account account;
  late DateTime now;
  late List<bool?> results;

  setUp(() {
    account = _Account();
    now = start;
    results = [];
  });

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    bool replaces = false,
    String? email,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(
      () async => UpgradeHarness.open(await createKdbx3Fixture()),
    ))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      cloud: account,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(
            await Navigator.of(
              context,
            ).push<bool?>(
              AuthPassCloudAuthScreen.route(replaces: replaces, email: email),
            ),
          ),
          child: const Text('Sign in'),
        ),
      ),
    );
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// The circle turns for ever, so nothing settles.
  Future<void> pass(WidgetTester tester, Duration duration) async {
    now = now.add(duration);
    await tester.pump(duration);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> send(WidgetTester tester, String email) async {
    await tester.enterText(find.byType(TextFormField), email);
    await tester.tap(find.text(loc.cloudEmailSend));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  void testAt(String description, Future<void> Function(WidgetTester) body) =>
      testWidgets(
        description,
        (tester) => withClock(Clock(() => now), () => body(tester)),
      );

  testAt('has the address from the last time', (tester) async {
    account.lastEmail = 'alex@example.com';
    await show(tester);
    await tester.tap(find.text(loc.cloudEmailSend));
    await tester.pump();
    expect(account.sentTo, ['alex@example.com']);
  });

  testAt('typing replaces the address from the last time', (tester) async {
    account.lastEmail = 'alex@example.com';
    await show(tester);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(
      field.controller.selection.textInside(field.controller.text),
      'alex@example.com',
    );
    await send(tester, 'sam@example.com');
    expect(account.sentTo, ['sam@example.com']);
  });

  testAt('closes once the link was opened', (tester) async {
    await show(tester);
    await send(tester, ' alex@example.com ');
    expect(account.sentTo, ['alex@example.com']);
    expect(find.text(loc.cloudLinkTitle), findsOneWidget);
    expect(find.text(loc.cloudLinkLead('alex@example.com')), findsOneWidget);
    await pass(tester, const Duration(seconds: 3));
    expect(results, isEmpty);

    account.linkWasOpened = true;
    await pass(tester, const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(results, [true]);
    expect(find.byType(SetupScaffold), findsNothing);
  });

  testAt('goes on checking after a failure', (tester) async {
    await show(tester);
    await send(tester, 'alex@example.com');
    account.error = TimeoutException('synthetic');
    await pass(tester, const Duration(seconds: 3));
    await pass(tester, const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
    final checks = account.checks;
    account
      ..error = null
      ..linkWasOpened = true;
    await pass(tester, const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(account.checks, checks + 1);
    expect(results, [true]);
  });

  testAt('goes on after a check which never ends', (tester) async {
    await show(tester);
    await send(tester, 'alex@example.com');
    await pass(tester, const Duration(seconds: 1));
    account.delay = Completer<void>().future;
    await pass(tester, const Duration(seconds: 3));
    account
      ..delay = null
      ..linkWasOpened = true;
    await pass(tester, const Duration(seconds: 10));
    await pass(tester, const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('closes only its own page if somebody goes back meanwhile', (
    tester,
  ) async {
    await show(tester);
    await send(tester, 'alex@example.com');
    await pass(tester, const Duration(seconds: 1));
    final answer = Completer<void>();
    account
      ..delay = answer.future
      ..linkWasOpened = true;
    await pass(tester, const Duration(seconds: 3));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byType(SetupScaffold), findsOneWidget);
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.byType(SetupScaffold), findsNothing);
    expect(results, [null]);
  });

  testAt('closes itself below a message', (tester) async {
    await show(tester);
    await send(tester, 'alex@example.com');
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(SetupScaffold)),
        builder: (_) => const AlertDialog(content: Text('Synthetic')),
      ),
    );
    await pass(tester, const Duration(seconds: 1));
    account.linkWasOpened = true;
    await pass(tester, const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(results, [true]);
    expect(find.text('Synthetic'), findsOneWidget);
    expect(find.byType(SetupScaffold), findsNothing);
  });

  testAt('waits for the address which got the link', (tester) async {
    await show(tester);
    final answer = Completer<void>();
    account.delay = answer.future;
    await send(tester, 'alex@example.com');
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).readOnly,
      isTrue,
    );
    answer.complete();
    await tester.pump();
    await pass(tester, const Duration(seconds: 1));
    expect(find.text(loc.cloudLinkLead('alex@example.com')), findsOneWidget);
  });

  testAt('says that the link has run out, and sends a new one', (tester) async {
    await show(tester);
    await send(tester, 'alex@example.com');
    now = now.add(const Duration(hours: 1));
    await pass(tester, const Duration(seconds: 3));
    expect(find.text(loc.cloudLinkRanOut), findsOneWidget);
    expect(find.text(loc.cloudLinkWaiting), findsNothing);
    final checks = account.checks;
    await pass(tester, const Duration(seconds: 3));
    await pass(tester, const Duration(seconds: 3));
    expect(account.checks, checks);

    await tester.tap(find.text(loc.cloudLinkAgain));
    await pass(tester, const Duration(milliseconds: 1));
    expect(find.text(loc.cloudLinkWaiting), findsOneWidget);
    account.linkWasOpened = true;
    await pass(tester, const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('sends it again after a while', (tester) async {
    await show(tester);
    await send(tester, 'alex@example.com');
    expect(find.text(loc.cloudLinkAgain), findsNothing);
    await pass(tester, const Duration(seconds: 33));
    expect(find.text(loc.cloudLinkSpam), findsOneWidget);
    await tester.tap(find.text(loc.cloudLinkAgain));
    await pass(tester, const Duration(milliseconds: 1));
    expect(account.sentTo, hasLength(2));
    expect(find.text(loc.cloudLinkSentAgain), findsOneWidget);
  });

  testAt('takes another address', (tester) async {
    await show(tester);
    await send(tester, 'alex@example.com');
    await tester.tap(find.text(loc.cloudLinkOther));
    await tester.pump(const Duration(milliseconds: 500));
    expect(account.tokenStatus, TokenStatus.none);
    // To correct it.
    expect(find.text('alex@example.com'), findsOneWidget);
    await send(tester, 'alex@example.org');
    expect(account.sentTo.last, 'alex@example.org');
  });

  testAt('asks about a typo', (tester) async {
    await show(tester);
    await send(tester, 'alex@gmial.com');
    expect(account.sentTo, isEmpty);
    expect(find.text(loc.cloudEmailSuggest('alex@gmail.com')), findsOneWidget);
    await tester.tap(find.text(loc.cloudEmailSuggestYes));
    await tester.pump(const Duration(milliseconds: 500));
    expect(account.sentTo, ['alex@gmail.com']);
    expect(find.text(loc.cloudLinkLead('alex@gmail.com')), findsOneWidget);
  });

  testAt('believes that it is no typo, and asks once', (tester) async {
    await show(tester);
    await send(tester, 'alex@gmial.com');
    account.error = TimeoutException('synthetic');
    await tester.tap(find.text(loc.cloudEmailSuggestNo));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(loc.cloudEmailFailed), findsOneWidget);
    account.error = null;
    await tester.tap(find.text(loc.cloudEmailSend));
    await tester.pump(const Duration(milliseconds: 500));
    expect(account.sentTo, ['alex@gmial.com']);
  });

  testAt('forgets the question if the address changes', (tester) async {
    await show(tester);
    await send(tester, 'alex@gmial.com');
    await tester.enterText(find.byType(TextFormField), 'alex@example.com');
    await tester.pump();
    expect(find.text(loc.cloudEmailSuggestYes), findsNothing);
    expect(find.text(loc.cloudEmailSend), findsOneWidget);
  });

  for (final (nextAt, day, time) in [
    (DateTime(2026, 5, 4, 18), 'today', '6:00 PM'),
    (DateTime(2026, 5, 5, 9), 'tomorrow', '9:00 AM'),
    (null, 'other', ''),
  ]) {
    testAt('says when it goes on after too many emails ($day)', (tester) async {
      await show(tester);
      account.error = EmailRefusedException(
        EmailRefusal.tooMany,
        nextAt: nextAt?.toUtc(),
      );
      await send(tester, 'alex@example.com');
      expect(find.text(loc.cloudTooManyTitle), findsOneWidget);
      expect(
        find.textContaining(loc.cloudTooManyAgain(day, time)),
        findsOneWidget,
      );
      await tester.tap(find.text(ok));
      await tester.pumpAndSettle();
      expect(results, [false]);
    });
  }

  testAt('keeps waiting if there were too many for another one', (
    tester,
  ) async {
    await show(tester);
    await send(tester, 'alex@example.com');
    await pass(tester, const Duration(seconds: 33));
    account.error = const EmailRefusedException(EmailRefusal.tooMany);
    await tester.tap(find.text(loc.cloudLinkAgain));
    await pass(tester, const Duration(milliseconds: 1));
    expect(find.text(loc.cloudLinkTitle), findsOneWidget);
    expect(find.textContaining(loc.cloudTooManyTitle), findsOneWidget);
    account
      ..error = null
      ..linkWasOpened = true;
    await pass(tester, const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('has a sentence for each refusal', (tester) async {
    await show(tester);
    for (final (reason, text) in [
      (EmailRefusal.notWanted, loc.cloudEmailNotWanted),
      (EmailRefusal.invalid, loc.authPassCloudAuthEmailInvalid),
    ]) {
      account.error = EmailRefusedException(reason);
      await send(tester, 'alex-${reason.name}@example.com');
      expect(find.text(text), findsOneWidget);
    }
    await tester.enterText(find.byType(TextFormField), 'alex@example.com');
    await tester.pump();
    expect(find.text(loc.authPassCloudAuthEmailInvalid), findsNothing);
  });

  testAt('goes on with a link which was sent before', (tester) async {
    account
      ..tokenStatus = TokenStatus.created
      ..tokenCreatedAt = start.subtract(const Duration(minutes: 5));
    await show(tester);
    expect(find.text(loc.cloudLinkTitle), findsOneWidget);
    expect(find.text(loc.cloudLinkLeadAgain), findsOneWidget);
    // It would have to know the address.
    expect(find.text(loc.cloudLinkAgain), findsNothing);
    expect(find.text(loc.cloudLinkOther), findsOneWidget);
  });

  testAt('starts anew if the last link has run out', (tester) async {
    account
      ..tokenStatus = TokenStatus.created
      ..tokenCreatedAt = start.subtract(const Duration(hours: 2));
    await show(tester);
    expect(find.text(loc.cloudEmailTitle), findsOneWidget);
    expect(results, isEmpty);
  });

  testAt('finds out that the last link was opened in time', (tester) async {
    account
      ..tokenStatus = TokenStatus.created
      ..tokenCreatedAt = start.subtract(const Duration(hours: 2))
      ..linkWasOpened = true;
    await show(tester);
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('closes if somebody signed in elsewhere', (tester) async {
    await show(tester);
    account.confirm();
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('waits for another account if somebody is signed in', (tester) async {
    account.confirm();
    await show(tester, replaces: true, email: 'sam@example.org');
    expect(find.widgetWithText(TextFormField, 'sam@example.org'), findsOne);
    await tester.tap(find.text(loc.cloudEmailSend));
    await pass(tester, const Duration(seconds: 4));
    expect(account.sentTo, ['sam@example.org']);
    expect(find.text(loc.cloudLinkTitle), findsOneWidget);
    // Something else about the account from before.
    account.notifyListeners();
    await pass(tester, const Duration(seconds: 4));
    expect(results, isEmpty);

    account.linkWasOpened = true;
    await pass(tester, const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('leads to the privacy policy', (tester) async {
    final opened = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(launcher, (call) async {
          if (call.method == 'launch') {
            opened.add((call.arguments as Map)['url'] as String);
          }
          return true;
        });
    await show(tester, size: const Size(1200, 800));
    await tester.tap(find.text(loc.cloudEmailPrivacy));
    await tester.pump();
    expect(opened.single, contains('/legal/privacy-policy/'));
  });
}
