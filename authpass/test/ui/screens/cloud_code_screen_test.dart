import 'dart:async';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/bloc/cloud_code.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/cloud/cloud_link_screen.dart';
import 'package:authpass/ui/widgets/code_field.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/cloud_account_util.dart';
import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

const _email = 'alex@example.com';
const _right = '482913';

/// The account at a server which sends codes.
class _Account extends FakeMailCloud {
  _Account() : super(available: true);

  @override
  TokenStatus tokenStatus = TokenStatus.none;

  @override
  Object? signInMarker;

  int codeLength = 6;
  int sent = 0;
  int triesLeft = 5;
  final tried = <String>[];
  Object? error;

  /// The next answers wait for this.
  Future<void>? delay;
  CloudSignInLinkState linkState = CloudSignInLinkState.waiting;
  int _codes = 0;

  @override
  String? get pendingEmail => waitingCode?.email;

  @override
  DateTime? get tokenCreatedAt => waitingCode?.sentAt;

  /// Like the server, it only sends a code again which still counts.
  void wait() {
    final now = clock.now();
    if (waitingCode?.hasRunOut ?? true) {
      _codes++;
    }
    waitingCode = WaitingCloudCode(
      secret: 'secret',
      linkId: 'link-id-$_codes',
      length: codeLength,
      sentAt: now,
      expiresAt: now.add(const Duration(minutes: 10)),
      email: _email,
    );
    tokenStatus = TokenStatus.created;
  }

  @override
  Future<void> authenticate(String email) async {
    if (error case final error?) {
      throw error;
    }
    sent++;
    wait();
    notifyListeners();
  }

  @override
  Future<DeletedCloudAccount?> signInWithCode(String code) async {
    tried.add(code);
    await delay;
    if (error case final error?) {
      throw error;
    }
    if (code != _right) {
      triesLeft--;
      final hasEnded = triesLeft == 0;
      if (hasEnded) {
        waitingCode = waitingCode?.ended();
      }
      throw CloudCodeRefusedException(
        hasEnded ? CloudCodeRefusal.ended : CloudCodeRefusal.wrong,
        triesLeft: triesLeft,
      );
    }
    waitingCode = null;
    if (deleted == null) {
      _signIn();
    } else {
      tokenStatus = TokenStatus.none;
      notifyListeners();
    }
    return deleted;
  }

  void _signIn() {
    tokenStatus = TokenStatus.confirmed;
    signInMarker = Object();
    notifyListeners();
  }

  /// Somebody signs in to this account, which was deleted.
  DeletedCloudAccount? deleted;

  /// What somebody decided about it.
  final decided = <String>[];

  @override
  Future<void> takeBack(DeletedCloudAccount account) async {
    if (error case final error?) {
      throw error;
    }
    decided.add('back');
    _signIn();
  }

  @override
  Future<void> eraseDeleted(DeletedCloudAccount account) async {
    if (error case final error?) {
      throw error;
    }
    decided.add('erased');
  }

  @override
  Future<CloudSignInLinkState> stateOfLink(CloudSignInLink link) async =>
      linkState;

  @override
  Future<String?> loadLastEmail() async => _email;

  @override
  Future<bool> checkConfirmed() async => fail('Only a code signs in');

  @override
  Future<void> cancelSignIn() async {
    waitingCode = null;
    tokenStatus = TokenStatus.none;
    notifyListeners();
  }
}

void main() {
  final loc = AppLocalizationsEn();
  const link = CloudSignInLink(id: 'link-id-1', code: _right);

  late _Account account;
  late DateTime now;
  late List<bool?> results;
  late Set<CloudStorageProvider> storages;

  setUp(() {
    account = _Account();
    now = DateTime(2026, 5, 4, 15);
    results = [];
    storages = {};
  });

  Future<void> show(
    WidgetTester tester,
    Route<Object?> Function() route, {
    Size size = const Size(400, 900),
    double textScale = 1,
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
      storages: storages,
      textScaler: TextScaler.linear(textScale),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final result = await Navigator.of(context).push(route());
            results.add(result as bool?);
          },
          child: const Text('Start'),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> pass(WidgetTester tester, Duration duration) async {
    now = now.add(duration);
    await tester.pump(duration);
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Up to the page with the field for the code.
  Future<void> send(WidgetTester tester, {double textScale = 1}) async {
    await show(tester, AuthPassCloudAuthScreen.route, textScale: textScale);
    await tester.enterText(find.byType(TextFormField), _email);
    await tester.ensureVisible(find.text(loc.cloudEmailSend));
    await tester.tap(find.text(loc.cloudEmailSend));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(loc.cloudCodeTitle), findsOneWidget);
  }

  Finder field() => find.descendant(
    of: find.byType(CodeField),
    matching: find.byType(EditableText),
  );

  Future<void> type(WidgetTester tester, String code) async {
    await tester.enterText(field(), code);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  void testAt(
    String description,
    Future<void> Function(WidgetTester) body,
  ) => testWidgets(
    description,
    (tester) => withClock(Clock(() => now), () => body(tester)),
  );

  group('the field', () {
    for (final (length, typed, code) in [
      (6, '482 913', '482913'),
      (6, 'Your code: 482 913\nIt works for 10 minutes.', '482913'),
      (6, '4829', '4829'),
      (6, '48a2', '482'),
      (6, '48291345', '482913'),
      (10, '482 913 4567', '4829134567'),
    ]) {
      test('takes $code from "$typed"', () {
        final value = CodeInputFormatter(length).formatEditUpdate(
          TextEditingValue.empty,
          TextEditingValue(text: typed),
        );
        expect(value.text, code);
      });
    }
  });

  testAt('signs in with the last digit', (tester) async {
    await send(tester);
    expect(find.textContaining(loc.cloudCodeLead(_email)), findsOneWidget);
    expect(tester.widget<EditableText>(field()).focusNode.hasFocus, isTrue);
    expect(tester.widget<EditableText>(field()).autofillHints, [
      AutofillHints.oneTimeCode,
    ]);
    await type(tester, '48291');
    expect(account.tried, isEmpty);
    await type(tester, _right);
    await tester.pumpAndSettle();
    expect(account.tried, [_right]);
    expect(results, [true]);
    expect(find.byType(SetupScaffold), findsNothing);
  });

  testAt('says where the link works', (tester) async {
    await send(tester);
    final device = AuthPassPlatform.isMacOS ? 'mac' : thisDevice;
    expect(find.textContaining(loc.cloudCodeHow(device)), findsOneWidget);
  });

  testAt('a wrong code can be corrected', (tester) async {
    await send(tester);
    await type(tester, '482931');
    expect(find.text(loc.cloudCodeWrong(4)), findsOneWidget);
    final editable = tester.widget<EditableText>(field());
    expect(
      editable.controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 6),
    );
    // Done on the keyboard doesn't use up another try.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await pass(tester, const Duration(seconds: 33));
    expect(find.text(loc.cloudCodeNothing), findsNothing);
    expect(find.text(loc.cloudLinkAgain), findsOneWidget);
    expect(account.tried, ['482931']);
    await type(tester, '4');
    expect(find.text(loc.cloudCodeWrong(4)), findsNothing);
    await type(tester, _right);
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('after five wrong ones there has to be a new one', (tester) async {
    await send(tester);
    for (final code in ['000001', '000002', '000003', '000004', '000005']) {
      await type(tester, code);
    }
    expect(find.text(loc.cloudCodeEnded), findsOneWidget);
    expect(find.byType(CodeField), findsNothing);
    account.triesLeft = 5;
    await tester.tap(find.text(loc.cloudLinkNewEmail));
    await tester.pump(const Duration(milliseconds: 500));
    expect(account.sent, 2);
    expect(find.text(loc.cloudCodeEnded), findsNothing);
    expect(find.text(loc.cloudCodeSentNew), findsOneWidget);
    expect(find.text(loc.cloudCodeSentAgain), findsNothing);
    expect(tester.widget<EditableText>(field()).controller.text, isEmpty);
    await type(tester, _right);
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('says that the time is over', (tester) async {
    await send(tester);
    await pass(tester, const Duration(minutes: 10));
    expect(find.text(loc.cloudCodeRanOut), findsOneWidget);
    expect(find.byType(CodeField), findsNothing);
    expect(find.text(loc.cloudCodeLead(_email)), findsOneWidget);
    expect(find.text(loc.cloudLinkNewEmail), findsOneWidget);
  });

  testAt('keeps the code without a connection', (tester) async {
    await send(tester);
    account.error = TimeoutException('synthetic');
    await type(tester, _right);
    expect(find.text(loc.cloudCodeFailed), findsOneWidget);
    expect(tester.widget<EditableText>(field()).controller.text, _right);
    account.error = null;
    await tester.tap(find.text(loc.placeTryAgain));
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('sends the same code once more', (tester) async {
    await send(tester);
    expect(find.text(loc.cloudLinkAgain), findsNothing);
    await pass(tester, const Duration(seconds: 33));
    expect(find.text(loc.cloudCodeNothing), findsOneWidget);
    await tester.tap(find.text(loc.cloudLinkAgain));
    await tester.pump(const Duration(milliseconds: 500));
    expect(account.sent, 2);
    expect(find.text(loc.cloudCodeSentAgain), findsOneWidget);

    await pass(tester, const Duration(seconds: 33));
    account.error = const EmailRefusedException(EmailRefusal.tooMany);
    await tester.tap(find.text(loc.cloudLinkAgain));
    await tester.pump(const Duration(milliseconds: 500));
    // The code from before still works.
    expect(find.textContaining(loc.cloudTooManyTitle), findsOneWidget);
    account.error = null;
    await type(tester, _right);
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('goes on with an email which was sent before', (tester) async {
    account.wait();
    now = now.add(const Duration(minutes: 5));
    await show(tester, AuthPassCloudAuthScreen.route);
    expect(find.textContaining(loc.cloudCodeLead(_email)), findsOneWidget);
    await type(tester, _right);
    await tester.pumpAndSettle();
    expect(account.sent, 0);
    expect(results, [true]);
  });

  testAt('takes another address', (tester) async {
    await send(tester);
    await tester.tap(find.text(loc.cloudLinkOther));
    await tester.pump(const Duration(milliseconds: 500));
    expect(account.waitingCode, isNull);
    expect(find.text(_email), findsOneWidget);
    expect(find.text(loc.cloudEmailSend), findsOneWidget);
  });

  testAt('takes only the link of its own email', (tester) async {
    await send(tester);
    expect(
      account.handOver(const CloudSignInLink(id: 'link-id-2', code: _right)),
      isFalse,
    );
    expect(account.handOver(link), isTrue);
    await tester.pumpAndSettle();
    expect(account.tried, [_right]);
    expect(results, [true]);
    expect(account.handOver(link), isFalse);
  });

  testAt('a link counts even after a wrong code', (tester) async {
    await send(tester);
    await type(tester, '482931');
    expect(account.handOver(link), isTrue);
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('a link counts while a wrong code is being checked', (tester) async {
    await send(tester);
    final gate = Completer<void>();
    account.delay = gate.future;
    await type(tester, '482931');
    expect(account.handOver(link), isTrue);
    expect(account.tried, ['482931']);
    gate.complete();
    await tester.pumpAndSettle();
    expect(account.tried, ['482931', _right]);
    expect(results, [true]);
  });

  testAt('an answer after changing the address does not count', (tester) async {
    await send(tester);
    final gate = Completer<void>();
    account.delay = gate.future;
    await type(tester, '482931');
    await account.cancelSignIn();
    await account.authenticate(_email);
    await tester.pump();
    gate.complete();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(loc.cloudCodeTitle), findsOneWidget);
    expect(find.textContaining('not the code'), findsNothing);
    account.delay = null;
    await type(tester, _right);
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testAt('helps whoever has no email', (tester) async {
    await send(tester);
    await tester.tap(find.text(loc.cloudCodeNoEmail));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(loc.cloudNoEmailTitle), findsOneWidget);
    await tester.tap(find.byType(SetupButton).last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(loc.cloudCodeTitle), findsOneWidget);
  });

  testAt('ten digits and large text have enough room', (tester) async {
    account.codeLength = 10;
    await send(tester, textScale: 2);
    await type(tester, '482913456');
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(CodeField)).width,
      lessThanOrEqualTo(400),
    );
  });

  group('a deleted account', () {
    setUp(
      () => account.deleted = DeletedCloudAccount(
        key: 'synthetic',
        signedInAt: DateTime(2026, 5, 4),
        email: _email,
        erasedAt: DateTime(2026, 5, 11, 15),
        vaults: 2,
        mailAddresses: 1,
      ),
    );

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text).last);
      await tester.tap(find.text(text).last);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testAt('comes back when somebody wants it', (tester) async {
      await send(tester);
      await type(tester, _right);
      expect(find.text(loc.cloudBackTitle), findsOneWidget);
      expect(find.textContaining('May 11'), findsOneWidget);
      expect(find.text('2 vaults'), findsOneWidget);
      expect(find.text('1 mail address'), findsOneWidget);
      expect(account.tokenStatus, TokenStatus.none);

      account.error = StateError('synthetic');
      await tap(tester, loc.cloudBackTake);
      expect(find.text(loc.cloudAddressFailed), findsOneWidget);
      expect(results, isEmpty);

      account.error = null;
      await tap(tester, loc.cloudBackTake);
      expect(account.decided, ['back']);
      expect(results, [true]);
    });

    testAt('stays deleted when somebody leaves', (tester) async {
      await send(tester);
      await type(tester, _right);
      await tap(tester, loc.cloudBackLeave);
      expect(account.decided, isEmpty);
      expect(account.tokenStatus, TokenStatus.none);
      expect(results, [false]);
    });

    testAt('can be erased, and starts again', (tester) async {
      await send(tester);
      await type(tester, _right);
      await tap(tester, loc.cloudBackErase);
      expect(find.text(loc.cloudBackEraseTitle), findsOneWidget);
      await tap(tester, 'Cancel');
      expect(account.decided, isEmpty);

      await tap(tester, loc.cloudBackErase);
      await tap(tester, loc.cloudBackErase);
      expect(account.decided, ['erased']);
      expect(find.text(loc.cloudBackErased), findsOneWidget);
      await tap(tester, loc.cloudBackStart);
      expect(find.text(loc.cloudEmailSend), findsOneWidget);
    });

    testAt('says if it is gone meanwhile', (tester) async {
      await send(tester);
      await type(tester, _right);
      account.error = const CloudAccountGoneException();
      await tap(tester, loc.cloudBackTake);
      expect(find.text(loc.cloudBackGone), findsOneWidget);
    });

    testAt('comes back with a link', (tester) async {
      account.wait();
      await show(tester, () => CloudLinkScreen.route(link));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(loc.cloudLinkSignedIn), findsNothing);
      await tap(tester, loc.cloudBackTake);
      expect(account.decided, ['back']);
      expect(find.text(loc.cloudLinkSignedIn), findsOneWidget);
    });
  });

  group('other devices', () {
    late FakeCloudVaults cloud;

    setUp(() {
      cloud = FakeCloudVaults(account)
        ..devices = [
          FakeCloudVaults.device(
            UserDeviceSystem.macos,
            isCurrent: true,
            withCode: true,
          ),
          FakeCloudVaults.device(
            UserDeviceSystem.ios,
            lastUsedAt: DateTime(2026, 5, 4),
          ),
          FakeCloudVaults.device(
            UserDeviceSystem.unknown,
            signedInAt: DateTime(2026, 3),
          ),
        ];
      storages = {cloud};
    });

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testAt('are shown after the first code', (tester) async {
      await send(tester);
      await type(tester, _right);
      expect(find.text(loc.cloudDevicesAsk), findsOneWidget);
      expect(find.text('iPhone or iPad'), findsOneWidget);
      expect(find.text('1 older sign-in'), findsOneWidget);
      expect(find.text('Mac'), findsNothing);
      expect(results, isEmpty);
      await tap(tester, loc.cloudDevicesAskYes);
      expect(results, [true]);
      expect(cloud.devices, hasLength(3));
    });

    testAt('can be signed out', (tester) async {
      await send(tester);
      await type(tester, _right);
      cloud.devicesError = StateError('synthetic');
      await tap(tester, loc.cloudDevicesSignOutOthers);
      expect(find.text(loc.cloudDevicesSignOutFailed), findsOneWidget);
      expect(results, isEmpty);

      cloud.devicesError = null;
      await tap(tester, loc.cloudDevicesSignOutOthers);
      expect(cloud.devices.single.isCurrent, isTrue);
      expect(results, [true]);
    });

    testAt('going back is an answer, too', (tester) async {
      await send(tester);
      await type(tester, _right);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(results, [true]);
      expect(account.tokenStatus, TokenStatus.confirmed);
    });

    testAt('going back while they load still signs in', (tester) async {
      final delay = Completer<void>();
      cloud.delay = delay.future;
      await send(tester);
      await type(tester, _right);
      expect(results, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(results, [true]);
      delay.complete();
      await tester.pump(const Duration(seconds: 1));
      expect(results, [true]);
      expect(find.text(loc.cloudDevicesAsk), findsNothing);
    });

    testAt('are no question if the list takes too long', (tester) async {
      cloud.delay = Completer<void>().future;
      await send(tester);
      await type(tester, _right);
      expect(results, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
      expect(results, [true]);
    });

    testAt('without a connection they can be signed out later', (tester) async {
      await send(tester);
      await type(tester, _right);
      cloud.devicesError = StorageUnreachableException(
        'Synthetic',
        'synthetic',
      );
      await tap(tester, loc.cloudDevicesSignOutOthers);
      expect(find.text(loc.noConnectionTitle), findsOneWidget);
      expect(results, isEmpty);
    });

    testAt('are shown after a link', (tester) async {
      account.wait();
      await show(tester, () => CloudLinkScreen.route(link));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(loc.cloudDevicesAsk), findsOneWidget);
      await tap(tester, loc.cloudDevicesAskYes);
      expect(find.text(loc.cloudLinkSignedIn), findsOneWidget);
    });

    for (final (description, change) in <(String, void Function())>[
      ('there are no others', () => cloud.devices.length = 1),
      (
        'another one signed in with a code already',
        () => cloud.devices[1] = FakeCloudVaults.device(
          UserDeviceSystem.ios,
          withCode: true,
        ),
      ),
      ('nobody can list them', () => cloud.listDevicesError = 'synthetic'),
    ]) {
      testAt('are no question if $description', (tester) async {
        change();
        await send(tester);
        await type(tester, _right);
        expect(find.text(loc.cloudDevicesAsk), findsNothing);
        expect(results, [true]);
      });
    }
  });

  group('a link without a page', () {
    Future<void> open(WidgetTester tester) async {
      await show(tester, () => CloudLinkScreen.route(link));
      await tester.pump(const Duration(milliseconds: 500));
    }

    testAt('signs in', (tester) async {
      account.wait();
      await open(tester);
      expect(account.tried, [_right]);
      expect(find.text(loc.cloudLinkSignedIn), findsOneWidget);
      expect(find.text(loc.cloudLinkSignedInAs(_email)), findsOneWidget);
      // A vault is open.
      expect(find.text(loc.cloudLinkOpenVault), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(SetupScaffold), findsNothing);
    });

    for (final (state, title) in [
      (CloudSignInLinkState.used, loc.cloudLinkUsed),
      (CloudSignInLinkState.older, loc.cloudLinkOlderTitle),
    ]) {
      testAt('says that it is ${state.name}', (tester) async {
        account.linkState = state;
        await open(tester);
        expect(find.text(title), findsOneWidget);
        expect(account.tried, isEmpty);
      });
    }

    testAt('shows the code for another device', (tester) async {
      account.linkState = CloudSignInLinkState.unknown;
      await open(tester);
      expect(find.text(loc.cloudLinkUnknownTitle(thisDevice)), findsOneWidget);
      expect(find.text('482 913'), findsOneWidget);
      expect(find.text(loc.cloudLinkUnknownWarning), findsOneWidget);
      expect(account.tried, isEmpty);
    });

    testAt('leads to a new email once it does not count', (tester) async {
      account
        ..wait()
        ..error = const CloudCodeRefusedException(CloudCodeRefusal.expired);
      await open(tester);
      expect(find.text(loc.cloudLinkEndedTitle), findsOneWidget);
      account.waitingCode = null;
      await tester.tap(find.text(loc.cloudLinkNewEmail));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(loc.cloudEmailSend), findsOneWidget);
    });

    testAt('can be tapped twice', (tester) async {
      account.wait();
      final answer = Completer<void>();
      account.delay = answer.future;
      await open(tester);
      // The other one was faster.
      account
        ..error = const CloudCodeRefusedException(CloudCodeRefusal.ended)
        ..linkState = CloudSignInLinkState.used;
      answer.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(loc.cloudLinkUsed), findsOneWidget);
    });

    testAt('can be tried again', (tester) async {
      account
        ..wait()
        ..error = TimeoutException('synthetic');
      await open(tester);
      expect(find.text(loc.cloudLinkFailedTitle), findsOneWidget);
      account.error = null;
      await tester.tap(find.text(loc.placeTryAgain));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(loc.cloudLinkSignedIn), findsOneWidget);
    });
  });
}
