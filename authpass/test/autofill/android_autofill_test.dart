import 'dart:convert';

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/groups/selection_bar.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/android_autofill_settings.dart';
import 'package:authpass/ui/widgets/android_timeouts.dart';
import 'package:authpass/ui/widgets/android_vault_lock.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/passphrase_card.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/utils/passphrase.dart';
import 'package:authpass_totp/fillable_code.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:xml/xml.dart';

import '../util/test_util.dart';
import '../util/test_util.mocks.dart';

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Analytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _Events();

  final outcomes = <AutofillOutcome>[];

  @override
  void trackAutofillOutcome(AutofillOutcome outcome) => outcomes.add(outcome);
}

class _PromptSource extends Fake implements FileSource {
  @override
  String get displayName => 'Second vault';

  @override
  String get uuid => 'second';

  @override
  String location(AppLocalizations loc) => 'This device';

  @override
  String? saveNotice(AppLocalizations loc) => null;

  @override
  Future<void> contentPreCache() async {}
}

class _NoBiometrics extends Fake implements QuickUnlockStorage {
  @override
  Future<bool> supportsBiometricKeyStore() async => false;
}

class _DraftBloc extends Fake implements KdbxBloc {
  _DraftBloc(this.openedFiles, {this.preserveOnLock = true});

  @override
  final QuickUnlockStorage quickUnlockStorage = _NoBiometrics();

  @override
  final OpenedKdbxFiles openedFiles;

  @override
  List<KdbxFile> get openedFilesKdbx =>
      openedFiles.values.map((vault) => vault.kdbxFile).toList();

  @override
  final bool preserveOnLock;

  /// Whether AuthPass must not load changes from elsewhere now.
  bool Function()? holdsChanges;

  @override
  VoidCallback holdChangesWhile(bool Function() isBusy) {
    holdsChanges = isBusy;
    return () => holdsChanges = null;
  }

  int cancellations = 0;

  @override
  void cancelPendingUnlocks() {
    cancellations++;
  }

  @override
  bool verifyForResume(KdbxFile file, String password, Uint8List? keyFile) =>
      password == 'synthetic';
}

class _AppData extends Fake implements AppDataBloc {}

final _usedBefore = AppData(
  (b) => b.previousFiles.add(
    OpenedFile(
      (b) => b
        ..uuid = 'synthetic'
        ..sourceType = OpenedFilesSourceType.Local
        ..sourcePath = '/synthetic.kdbx'
        ..name = 'Synthetic'
        ..lastOpenedAt = DateTime.utc(2026),
    ),
  ),
);

class _DraftDeps extends Fake implements Deps {
  _DraftDeps(this.kdbxBloc);

  @override
  final KdbxBloc kdbxBloc;

  @override
  final Analytics analytics = _Analytics();
}

class _Cloud extends Fake with ChangeNotifier implements AuthPassCloudBloc {
  @override
  final BehaviorSubject<CloudStatus?> cloudStatus =
      BehaviorSubject<CloudStatus?>();
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const identity = MethodChannel('app.authpass/autofill');
  const service = MethodChannel('codeux.design/autofill_service');
  const site = {'scheme': 'https', 'domain': 'login.example.com'};
  final loginKey = Uint8List(32);
  final permitKey = Uint8List(32)..first = 7;
  final sent = <MethodCall>[];
  late _Analytics analytics;
  late KdbxFile file;

  String permit(KdbxEntry entry) =>
      '${entry.uuid.uuid.substring(0, 2)}:'
      '${autofillLoginHash(entry, permitKey)}';

  /// What the native side knows about the app which is asking.
  Map<String, Object> permission({
    List<KdbxEntry> allowed = const [],
    List<KdbxEntry>? unasked,
    bool changed = false,
    bool offered = true,
  }) => {
    'key': permitKey,
    'offered': offered,
    'allowed': allowed.map(permit).toList(),
    'unasked': (unasked ?? allowed).map(permit).toList(),
    'changed': changed,
  };

  void request({
    String? package = 'com.android.chrome',
    bool trusted = true,
    bool covered = true,
    List<Map<String, String?>> claims = const [site],
    bool? popupUsername,
    bool usernameOnly = false,
    String? account,
    bool forCode = false,
    KdbxEntry? tapped,
    bool? old,
    String? appName,
    Map<String, String?>? page,
    Map<String, Object>? permission,
    bool accepted = true,
  }) {
    messenger.setMockMethodCallHandler(identity, (call) async {
      if (popupUsername != null && call.method == 'fill') {
        sent.add(call);
        return accepted;
      }
      expect(call.method, 'getRequest');
      return {
        'appName': appName,
        'page': page,
        'permission': permission,
        if (popupUsername != null) ...{
          'popupPicker': true,
          'username': popupUsername,
          'usernameOnly': usernameOnly,
          'account': ?account,
          'code': forCode,
          'loginKey': loginKey,
        },
        'old': old ?? tapped != null,
        if (tapped != null) ...{
          'login': autofillLoginHash(tapped, loginKey),
        },
        'requester': package,
        'trustedBrowser': trusted,
        'webTargetsCovered': covered,
        'webDomains': claims,
      };
    });
  }

  setUp(() {
    file = TestUtil().createFile();
    sent.clear();
    analytics = _Analytics();
    messenger.setMockMethodCallHandler(service, (call) async {
      expect(call.method, 'resultWithDataset');
      sent.add(call);
      return true;
    });
  });

  KdbxEntry add(String name, [String? url]) {
    final root = file.body.rootGroup;
    final entry = KdbxEntry.create(file, root)
      ..setString(KdbxKeyCommon.TITLE, PlainValue(name))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('synthetic'))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('dummy'));
    if (url != null) {
      entry.setString(KdbxKeyCommon.URL, PlainValue(url));
    }
    root.addEntry(entry);
    return entry;
  }

  /// Has a one-time code (TOTP), and nothing else that could be filled.
  KdbxEntry addToken(String name, [String? url]) => add(name, url)
    ..removeString(KdbxKeyCommon.PASSWORD)
    ..removeString(KdbxKeyCommon.USER_NAME)
    ..setString(
      KdbxKey('otp'),
      // The public test secret of RFC 6238.
      ProtectedValue.fromString(
        'otpauth://totp/a?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ',
      ),
    );

  /// What a fill has to contain since [start], as time goes on in a test. Both
  /// times are from the clock that the fill uses: a widget test has its own,
  /// which runs ahead of the real one with every pump.
  Matcher currentCode(KdbxEntry entry, DateTime start, [String? allowed]) =>
      anyOf([
        for (final time in [start, clock.now()]) ...[
          equals({
            'code': codeForFill(entry, time)!,
            'allowed': ?allowed,
          }),
        ],
      ]);

  KdbxOpenedFile vault({bool enabled = true, KdbxFile? copy}) {
    return KdbxOpenedFile(
      fileSource: FileSourceUrl(
        Uri.parse('https://vault.example/'),
        uuid: AppDataBloc.createUuid(),
      ),
      openedFile: OpenedFile(
        (b) => b
          ..lastOpenedAt = DateTime.utc(2025)
          ..autofillEnabled = enabled
          ..uuid = AppDataBloc.createUuid()
          ..sourceType = OpenedFilesSourceType.Url
          ..sourcePath = 'fixture'
          ..name = 'fixture',
      ),
      kdbxFile: copy ?? file,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
  }

  group('live Android popup', () {
    const channel = MethodChannel('app.authpass/popup/v1');
    const link = 'androidapp://app.fixture.login';
    late BehaviorSubject<OpenedKdbxFiles> files;
    late AndroidPopupSession session;
    late MockKdbxBloc bloc;

    setUp(() {
      final opened = vault();
      files = BehaviorSubject.seeded(
        OpenedKdbxFiles({opened.fileSource: opened}),
      );
      bloc = MockKdbxBloc();
      when(bloc.canAddAutofillLink(file)).thenReturn(false);
      when(bloc.openedFilesChanged).thenAnswer((_) => files);
      when(bloc.openedFiles).thenAnswer((_) => files.value);
      when(bloc.fileForKdbxFile(any)).thenReturn(opened);
      session = AndroidPopupSession(bloc)..localizations = AppLocalizationsEn();
    });

    tearDown(() async {
      session.dispose();
      await files.close();
    });

    Future<Object?> invoke(String method, Map<String, Object> args) async {
      final response = await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall(method, {
            if (method == 'matches') ...{'loginKey': loginKey},
            ...args,
          }),
        ),
        null,
      );
      return response == null ? null : channel.codec.decodeEnvelope(response);
    }

    Future<Object?> menu(
      int id, {
      bool username = true,
      bool code = false,
      Map<String, Object>? permission,
    }) => invoke('matches', {
      'id': id,
      'previews': true,
      'username': username,
      'code': code,
      'requester': 'app.fixture.login',
      'webDomains': <Object>[],
      'appName': 'Fixture',
      'permission': ?permission,
    });

    Future<Object?> siteMenu(
      int id, [
      Object? website,
      String? page,
      String pageScheme = 'https',
    ]) => invoke('matches', {
      'id': id,
      'previews': true,
      'requester': 'com.android.chrome',
      'webDomains': [website ?? site],
      if (page != null) ...{
        'page': {'scheme': pageScheme, 'domain': page},
      },
      'trustedBrowser': true,
      'webTargetsCovered': true,
    });

    Future<Object?> choose(int id, int index) =>
        invoke('resolve', {'id': id, 'index': index});

    test('a refresh invalidates rows without renewing access', () async {
      final events = <Object?>[];
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      messenger.setMockMethodCallHandler(channel, (call) async {
        events.add(call.method == 'open' ? call.arguments : call.method);
        return null;
      });
      final open = files.value;
      files.add(OpenedKdbxFiles({}));
      await Future<void>.delayed(Duration.zero);
      events.clear();
      files.add(open);
      files.add(open);
      files.add(OpenedKdbxFiles({}));
      files.add(open);
      await Future<void>.delayed(Duration.zero);
      expect(events, [
        'invalidate',
        true,
        'invalidate',
        'invalidate',
        false,
        'invalidate',
        true,
      ]);
    });

    Future<Map<Object?, Object?>?> search(
      int id,
      int revision,
      String query,
    ) async {
      return await invoke('search', {
            'id': id,
            'revision': revision,
            'query': query,
          })
          as Map<Object?, Object?>?;
    }

    Future<Object?> share(
      int id,
      int revision, {
      int index = 0,
      bool confirmed = true,
      bool remember = false,
    }) => invoke('resolveSearch', {
      'id': id,
      'revision': revision,
      'index': index,
      'confirmed': confirmed,
      'remember': remember,
    });

    Future<Object?> remember(int id) => invoke('remember', {'id': id});

    testWidgets('auto-lock retires search and match handles before painting', (
      tester,
    ) async {
      session.dispose();
      int? token;
      session = AndroidPopupSession(
        bloc,
        onLock: (value, forFilePicker) async {
          expect(forFilePicker, isFalse);
          token = value;
          expect(await choose(1, 0), isNull);
          expect(await share(1, 1), isNull);
        },
      )..localizations = AppLocalizationsEn();
      add('Alpha', link);
      await tester.pump();
      final matches = await menu(1) as Map<Object?, Object?>;
      expect(matches['labels'], isNotEmpty);
      expect((await search(1, 1, 'Alpha'))!['rows'], hasLength(1));
      final response = await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('autoLock', 7)),
        null,
      );
      expect(channel.codec.decodeEnvelope(response!), isTrue);
      expect(token, 7);
    });

    Future<GlobalKey<AndroidVaultLockState>> hostLock(
      WidgetTester tester,
      _DraftBloc draft,
      Widget home,
    ) async {
      final lock = GlobalKey<AndroidVaultLockState>();
      final navigator = GlobalKey<NavigatorState>();
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      messenger.setMockMethodCallHandler(channel, (call) async {
        return call.method == 'resumeDrafts' && call.arguments == 1;
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<KdbxBloc>.value(value: draft),
            Provider<Deps>.value(value: _DraftDeps(draft)),
            // For creating a vault. This isn't the first one.
            Provider<Analytics>.value(value: _Analytics()),
            Provider<AppDataBloc>.value(value: _AppData()),
            Provider<AppData>.value(value: _usedBefore),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            navigatorKey: navigator,
            builder: (_, child) => AndroidVaultLock(
              key: lock,
              navigatorKey: navigator,
              child: child!,
            ),
            home: home,
          ),
        ),
      );
      return lock;
    }

    testWidgets('locking the first prompt resets text and reveal mode', (
      tester,
    ) async {
      final empty = _DraftBloc(OpenedKdbxFiles({}), preserveOnLock: false);
      final lock = await hostLock(
        tester,
        empty,
        CredentialsScreen(kdbxFilePath: _PromptSource()),
      );
      final field = find.byType(EditableText);
      await tester.enterText(field, 'synthetic');
      await tester.tap(find.byTooltip(AppLocalizationsEn().passwordPlainText));
      await tester.pump();
      expect(tester.widget<EditableText>(field).obscureText, isFalse);
      final locked = lock.currentState!.lock(1);
      await tester.pumpAndSettle();
      await locked;
      expect(empty.cancellations, 1);
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
      expect(tester.widget<EditableText>(field).obscureText, isTrue);
    });

    testWidgets('locking clears a revealed password before creation', (
      tester,
    ) async {
      final lock = await hostLock(
        tester,
        _DraftBloc(OpenedKdbxFiles({}), preserveOnLock: false),
        const CreateFile(),
      );
      final loc = AppLocalizationsEn();
      await tester.ensureVisible(find.text(loc.passphraseOwn));
      await tester.tap(find.text(loc.passphraseOwn));
      await tester.pumpAndSettle();
      final fields = find.byType(EditableText);
      final password = fields.first;
      final strength = find.byType(PasswordStrengthDisplay);
      await tester.enterText(password, 'synthetic');
      await tester.enterText(fields.last, 'synthetic');
      await tester.tap(find.byTooltip(AppLocalizationsEn().passwordPlainText));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(password).obscureText, isFalse);
      expect(
        tester.widget<PasswordStrengthDisplay>(strength).strength,
        isNotNull,
      );
      final locked = lock.currentState!.lock(1);
      await tester.pumpAndSettle();
      await locked;
      expect(tester.widget<EditableText>(password).controller.text, isEmpty);
      expect(tester.widget<EditableText>(password).obscureText, isTrue);
      expect(tester.widget<EditableText>(fields.last).controller.text, isEmpty);
      expect(tester.widget<PasswordStrengthDisplay>(strength).strength, isNull);
    });

    testWidgets('locking keeps the words which somebody writes down', (
      tester,
    ) async {
      final lock = await hostLock(
        tester,
        _DraftBloc(OpenedKdbxFiles({}), preserveOnLock: false),
        const CreateFile(),
      );
      Passphrase passphrase() =>
          tester.widget<PassphraseCard>(find.byType(PassphraseCard)).passphrase;
      final drawn = passphrase();
      final locked = lock.currentState!.lock(1);
      await tester.pumpAndSettle();
      await locked;
      expect(passphrase(), same(drawn));
    });

    testWidgets('draft authentication hides current and late snackbars', (
      tester,
    ) async {
      final lock = await hostLock(
        tester,
        _DraftBloc(files.value),
        const Scaffold(body: Text('Editor')),
      );
      final messages = ScaffoldMessenger.of(
        tester.element(find.text('Editor')),
      );
      messages.showSnackBar(
        SnackBar(
          content: const Text('Private group'),
          action: SnackBarAction(label: 'Undo move', onPressed: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Private group'), findsOneWidget);
      final locked = lock.currentState!.lock(1);
      await tester.pumpAndSettle();
      await locked;
      expect(find.text('Private group'), findsNothing);
      expect(find.text('Undo move'), findsNothing);
      messages.removeCurrentSnackBar();
      messages.showSnackBar(const SnackBar(content: Text('Late message')));
      await tester.pumpAndSettle();
      expect(find.text('Late message'), findsNothing);
    });

    testWidgets('key picker protects a clean vault and resumes the prompt', (
      tester,
    ) async {
      final clean = _DraftBloc(files.value, preserveOnLock: false);
      final lock = await hostLock(
        tester,
        clean,
        CredentialsScreen(kdbxFilePath: _PromptSource()),
      );
      final field = find.byType(EditableText);
      final credentials = tester.element(field).read<AndroidCredentialLock>();
      final epoch = credentials.pickerEpoch;
      await tester.enterText(field, 'discard');
      final locked = lock.currentState!.lock(1, forFilePicker: true);
      await tester.pumpAndSettle();
      await locked;
      expect(credentials.pickerEpoch, epoch);
      bool? allowed;
      final selection = credentials.canUseSelection(epoch).then((value) {
        allowed = value;
      });
      expect(find.text('Second vault'), findsNothing);
      await tester.enterText(field, 'wrong');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(allowed, isNull);
      expect(find.text('Second vault'), findsNothing);
      await tester.enterText(field, 'synthetic');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      await selection;
      expect(allowed, isTrue);
      expect(find.text('Second vault'), findsOneWidget);
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
      final next = lock.currentState!.lock(2, forFilePicker: true);
      await tester.pumpAndSettle();
      await next;
      final interrupted = credentials.canUseSelection(epoch);
      final screenOff = lock.currentState!.lock(3);
      await tester.pumpAndSettle();
      await screenOff;
      expect(await interrupted, isFalse);
      expect(credentials.pickerEpoch, isNot(epoch));
      expect(find.text('Second vault'), findsNothing);
    });

    testWidgets('Back still goes to Flutter after resuming a draft', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var handlesBack = false;
      const platform = SystemChannels.platform;
      messenger.setMockMethodCallHandler(platform, (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          handlesBack = call.arguments as bool;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(platform, null));
      final lock = await hostLock(
        tester,
        _DraftBloc(files.value),
        const PopScope(canPop: false, child: Scaffold(body: Text('Editor'))),
      );
      await tester.pumpAndSettle();
      expect(handlesBack, isTrue);
      final locked = lock.currentState!.lock(1);
      await tester.pumpAndSettle();
      await locked;
      await tester.enterText(find.byType(TextFormField), 'synthetic');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(find.text('Editor'), findsOneWidget);
      expect(handlesBack, isTrue);
    });

    testWidgets('a merge dialog can open after resuming a draft', (
      tester,
    ) async {
      final bloc = _DraftBloc(files.value);
      final lock = await hostLock(
        tester,
        bloc,
        const Scaffold(body: Text('Editor')),
      );
      expect(bloc.holdsChanges!(), isFalse);
      final navigator = lock.currentState!.widget.navigatorKey;
      final locked = lock.currentState!.lock(1);
      await tester.pumpAndSettle();
      await locked;
      expect(find.text('Editor'), findsNothing);
      // The vaults are still open, but nobody unlocked them.
      expect(bloc.holdsChanges!(), isTrue);
      await tester.enterText(find.byType(TextFormField), 'synthetic');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(find.text('Editor'), findsOneWidget);
      expect(bloc.holdsChanges!(), isFalse);
      final dialog = showDialog<void>(
        context: navigator.currentState!.overlay!.context,
        builder: (_) => const AlertDialog(title: Text('Merged')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Merged'), findsOneWidget);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      await dialog;
    });

    testWidgets('setup checks the actual provider and saves preview consent', (
      tester,
    ) async {
      const service = MethodChannel('codeux.design/autofill_service');
      var previews = false;
      var inline = false;
      bool? offerSave;
      var refuse = true;
      var enabled = false;
      final allowed = ['app.fixture.login', 'app.fixture.gone'];
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(service, null);
        await AndroidPopupSession.initialize();
      });
      messenger.setMockMethodCallHandler(service, (call) async {
        if (call.method == 'requestSetAutofillService') {
          // A successful Settings result is not proof of provider selection.
          return true;
        }
        return enabled;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'session') {
          return 'launcher';
        }
        if (call.method == 'setPreviews') {
          previews = call.arguments as bool;
          return true;
        }
        if (call.method == 'setInline') {
          // Android refuses while AuthPass is locked.
          if (refuse) {
            return false;
          }
          inline = call.arguments as bool;
          return true;
        }
        if (call.method == 'offerSave') {
          return offerSave;
        }
        if (call.method == 'setOfferSave') {
          if (refuse) {
            return false;
          }
          offerSave = call.arguments as bool;
          return true;
        }
        if (call.method == 'allowedApps') {
          return [
            for (final app in allowed) ...[
              {
                'package': app,
                'name': app == 'app.fixture.login' ? 'Fixture' : null,
              },
            ],
          ];
        }
        if (call.method == 'removeAllowedApp') {
          return !refuse && allowed.remove(call.arguments);
        }
        return call.method == 'inline' ? inline : previews;
      });
      await AndroidPopupSession.initialize();
      final loc = AppLocalizationsEn();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(
            body: SingleChildScrollView(child: AndroidAutofillSettings()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(loc.androidAutofillOff), findsOneWidget);
      expect(find.text(loc.androidAutofillBrowserUnknown), findsOneWidget);
      await tester.tap(find.text(loc.androidAutofillTitle));
      await tester.pumpAndSettle();
      expect(find.text(loc.androidAutofillOff), findsOneWidget);
      enabled = true;
      await tester.tap(find.text(loc.androidAutofillBrowserUnknown));
      await tester.pumpAndSettle();
      expect(find.text(loc.androidAutofillOn), findsOneWidget);
      expect(previews, isFalse);
      await tester.tap(find.text(loc.androidAutofillPreviews));
      await tester.pumpAndSettle();
      expect(previews, isTrue);

      expect(find.text(loc.autofillAllowedApps), findsOneWidget);
      expect(find.text('app.fixture.login'), findsOneWidget);
      // Android doesn't know the name of an app which is gone.
      expect(find.text('app.fixture.gone'), findsOneWidget);
      final remove = find.byTooltip(loc.autofillAllowedAppRemove('Fixture'));
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.text(loc.autofillAllowedAppFailed), findsOneWidget);
      expect(remove, findsOneWidget);
      ScaffoldMessenger.of(tester.element(remove)).clearSnackBars();
      await tester.pumpAndSettle();
      refuse = false;
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(allowed, ['app.fixture.gone']);
      expect(find.text('Fixture'), findsNothing);
      final gone = find.byIcon(AppIcons.remove);
      await tester.ensureVisible(gone);
      await tester.tap(gone);
      await tester.pumpAndSettle();
      expect(find.text(loc.autofillAllowedApps), findsNothing);
      refuse = true;

      final keyboard = find.widgetWithText(
        SwitchListTile,
        loc.androidAutofillInline,
      );
      bool shown() => tester.widget<SwitchListTile>(keyboard).value;
      expect(shown(), isFalse);
      await tester.ensureVisible(keyboard);
      await tester.tap(keyboard);
      await tester.pumpAndSettle();
      expect(find.text(loc.androidAutofillInlineFailed), findsOneWidget);
      expect(shown(), isFalse);
      refuse = false;
      ScaffoldMessenger.of(tester.element(keyboard)).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(keyboard);
      await tester.pumpAndSettle();
      expect(inline, isTrue);
      expect(shown(), isTrue);

      final save = find.widgetWithText(SwitchListTile, loc.androidOfferSave);
      bool offers() => tester.widget<SwitchListTile>(save).value;
      expect(offers(), isFalse);
      refuse = true;
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text(loc.androidOfferSaveFailed), findsOneWidget);
      expect(offers(), isFalse);
      refuse = false;
      ScaffoldMessenger.of(tester.element(save)).clearSnackBars();
      await tester.pumpAndSettle();
      for (final on in [true, false]) {
        await tester.tap(save);
        await tester.pumpAndSettle();
        // Off is a choice too.
        expect(offerSave, on);
        expect(offers(), on);
      }
    });

    testWidgets('passkeys turn on by choosing AuthPass again', (tester) async {
      const service = MethodChannel('codeux.design/autofill_service');
      final calls = <String>[];
      var autofill = true;
      var passkeys = false;
      var chooses = false;
      var choosesPasskeys = true;
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(service, null);
        await AndroidPopupSession.initialize();
      });
      messenger.setMockMethodCallHandler(service, (call) async {
        switch (call.method) {
          case 'disableAutofillServices':
            calls.add('disable');
            autofill = false;
          case 'requestSetAutofillService':
            calls.add('request');
            autofill = chooses;
            passkeys = chooses && choosesPasskeys;
            return chooses;
          case 'getBrowserAutofillStatus':
            return <Object>[];
        }
        return autofill;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'session':
            return 'launcher';
          case 'passkeyStatus':
            return passkeys;
          case 'passkeySettings':
            calls.add('settings');
            return true;
          case 'allowedApps':
            return <Object>[];
        }
        return false;
      });
      await AndroidPopupSession.initialize();
      final loc = AppLocalizationsEn();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(
            body: SingleChildScrollView(child: AndroidAutofillSettings()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.widgetWithText(SwitchListTile, loc.passkeys);
      bool shown() => tester.widget<SwitchListTile>(row).value;
      Future<void> tapRow() async {
        await tester.tap(row);
        await tester.pumpAndSettle();
      }

      expect(shown(), isFalse);

      // Nothing happens to AutoFill before somebody agrees.
      await tapRow();
      expect(find.text(loc.androidPasskeysChooseBody), findsOneWidget);
      Navigator.of(tester.element(row)).pop();
      await tester.pumpAndSettle();
      expect(calls, isEmpty);

      await tapRow();
      await tester.tap(find.text(loc.androidPasskeysChooseContinue));
      await tester.pumpAndSettle();
      expect(calls, ['disable', 'request']);
      expect(find.text(loc.androidPasskeysNotChosen), findsOneWidget);
      expect(find.text(loc.androidAutofillOff), findsOneWidget);
      expect(shown(), isFalse);

      // Then the page of Android has a switch for AuthPass.
      calls.clear();
      await tapRow();
      expect(calls, ['settings']);

      // Not every Android may turn on both.
      calls.clear();
      autofill = chooses = true;
      choosesPasskeys = false;
      await tapRow();
      await tester.tap(find.text(loc.androidPasskeysChooseContinue));
      await tester.pumpAndSettle();
      expect(find.text(loc.androidPasskeysStillOff), findsOneWidget);
      expect(shown(), isFalse);

      calls.clear();
      choosesPasskeys = true;
      await tapRow();
      await tester.tap(find.text(loc.androidPasskeysChooseContinue));
      await tester.pumpAndSettle();
      expect(calls, ['disable', 'request']);
      expect(find.text(loc.androidAutofillOn), findsOneWidget);
      expect(shown(), isTrue);

      calls.clear();
      await tapRow();
      expect(calls, ['settings']);
    });

    testWidgets('only user input signals activity without sending text', (
      tester,
    ) async {
      final edits = <Object?>[];
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await AndroidPopupSession.initialize();
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'session') {
          return 'launcher';
        }
        if (call.method == 'userEdit') {
          edits.add(call.arguments);
        }
        return null;
      });
      await AndroidPopupSession.initialize();
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: PasswordInputField(labelText: 'Test', controller: controller),
          ),
        ),
      );
      controller.text = 'automatic';
      await tester.pump();
      expect(edits, isEmpty);
      await tester.enterText(find.byType(TextFormField), 'typed');
      await tester.pump();
      expect(edits, [null]);
    });

    testWidgets('Never and Ask every time are independent', (tester) async {
      final writes = <Object?>[];
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'timeouts') {
          return {
            'idle': 300,
            'reuse': -1,
            'idleOptions': [0, 60, 300, 900, 1800, -1],
            'reuseOptions': [0, 30, 60, 300, -1],
          };
        }
        if (call.method == 'setTimeouts') {
          writes.add(call.arguments);
          return true;
        }
        return null;
      });
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: AndroidTimeouts()),
        ),
      );
      await tester.pumpAndSettle();
      for (final (label, choice) in [
        ('5 minutes', 'Never'),
        ('Until AuthPass locks', 'Ask every time'),
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(choice));
        await tester.pumpAndSettle();
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
      }
      expect(writes, [
        {'idle': -1, 'reuse': -1},
        {'idle': -1, 'reuse': 0},
      ]);
      expect(find.text('Never'), findsOneWidget);
      expect(find.text('Ask every time'), findsOneWidget);
    });

    testWidgets('reused picker matches and searches without vault writes', (
      tester,
    ) async {
      session.dispose();
      session = AndroidPopupSession(bloc, readOnly: true)
        ..localizations = AppLocalizationsEn();
      when(bloc.canAddAutofillLink(file)).thenReturn(true);
      add('Existing', link);
      add('Other');
      await tester.pump();
      final matches = await menu(1) as Map<Object?, Object?>;
      expect(matches['labels'], ['Existing · s•••']);
      expect(await choose(1, 0), isNotNull);
      await menu(2);
      expect(await choose(1, 0), isNull);
      expect((await search(2, 1, 'other'))!['rows'], [
        {'label': 'Other', 'user': 'synthetic', 'saved': ''},
      ]);
      expect(await share(2, 1, remember: true), isNotNull);
      expect(await remember(2), isFalse);
      verifyNever(bloc.addAutofillLink(any, any));
      // An app can be allowed, because that needs no write to the vault.
      final other = file.body.rootGroup.entries.last;
      await menu(3, permission: permission());
      expect((await search(3, 1, 'other'))!['rows'], [
        {
          'label': 'Other',
          'user': 'synthetic',
          'saved': '',
          'permit': permit(other),
        },
      ]);
      await siteMenu(4);
      expect((await search(4, 1, 'other'))!['rows'], [
        {'label': 'Other', 'user': 'synthetic', 'saved': ''},
      ]);
    });

    testWidgets(
      'the username step withholds the password and binds the account',
      (
        tester,
      ) async {
        final entry = add('Account', link);
        await tester.pump();
        await invoke('matches', {
          'id': 1,
          'previews': true,
          'username': true,
          'usernameOnly': true,
          'requester': 'app.fixture.login',
          'webDomains': <Object>[],
        });
        final values = await choose(1, 0) as Map<Object?, Object?>;
        expect(values.keys, unorderedEquals(['username', 'account', 'login']));
        expect(values['username'], 'synthetic');
        Future<Object?> next(int id) async {
          await menu(id, username: false);
          return invoke('find', {
            'id': id,
            'revision': 1,
            'loginKey': loginKey,
            'login': values['login']! as String,
            'account': values['account']! as String,
          });
        }

        expect((await next(2) as Map<Object?, Object?>)['rows'], isNotEmpty);
        entry.setString(
          KdbxKeyCommon.URL,
          PlainValue('https://changed.example'),
        );
        await tester.pump();
        expect(await next(3), {'rows': <Object>[]});
        entry.setString(KdbxKeyCommon.URL, PlainValue(link));
        entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('different'));
        await tester.pump();
        expect(await next(4), {'rows': <Object>[]});
      },
    );

    testWidgets('an old row finds its login again, with its new password', (
      tester,
    ) async {
      final entry = add('Account', link);
      await tester.pump();
      final matches = await menu(1) as Map<Object?, Object?>;
      final login = (matches['logins'] as List<Object?>).single as String;
      // Any change ends the request, as the timeout does.
      entry
        ..setString(KdbxKeyCommon.TITLE, PlainValue('Renamed'))
        ..setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString('changed'),
        );
      await tester.pump();
      expect(await choose(1, 0), isNull);

      Future<Object?> find(int id, {String? hash}) => invoke('find', {
        'id': id,
        'revision': 1,
        'login': hash ?? login,
        'loginKey': loginKey,
      });
      expect(await find(1), isNull);
      await menu(2);
      expect(await find(2, hash: 'unknown'), {'rows': <Object>[]});
      await menu(3);
      expect(await find(3), {
        'rows': [
          {'label': 'Renamed', 'user': 'synthetic', 'saved': link},
        ],
      });
      expect(await share(3, 1, confirmed: false), isNull);
      expect(await share(3, 1), {
        'username': 'synthetic',
        'password': 'changed',
      });

      entry.setString(
        KdbxKeyCommon.URL,
        PlainValue('androidapp://app.fixture.other'),
      );
      await tester.pump();
      await menu(4);
      expect(await find(4), {'rows': <Object>[]});
    });

    testWidgets('an old row chooses nothing from two copies of a vault', (
      tester,
    ) async {
      final login = autofillLoginHash(add('Account', link), loginKey);
      final copy = await tester.runAsync(
        () async => file.kdbxFormat.read(await file.save(), file.credentials),
      );
      Future<Object?> find(int id) async {
        await menu(id);
        return invoke('find', {
          'id': id,
          'revision': 1,
          'login': login,
          'loginKey': loginKey,
        });
      }

      await tester.pump();
      final copied = copy!.body.rootGroup.entries.single;
      expect(autofillLoginHash(copied, loginKey), login);
      expect(((await find(1))! as Map)['rows'], hasLength(1));
      final opened = [vault(), vault(copy: copy)];
      files.add(
        OpenedKdbxFiles({
          for (final file in opened) ...{file.fileSource: file},
        }),
      );
      await tester.pump();
      expect(await find(2), {'rows': <Object>[]});
    });

    testWidgets('a search replaces the login of an old row', (tester) async {
      final entry = add('Account', link);
      add('Other');
      await tester.pump();
      await menu(1);
      expect(
        await invoke('find', {
          'id': 1,
          'revision': 1,
          'login': autofillLoginHash(entry, loginKey),
          'loginKey': loginKey,
        }),
        isNotNull,
      );
      expect((await search(1, 2, 'Other'))!['rows'], hasLength(1));
      expect(await share(1, 1), isNull);
      expect(await share(1, 2), isNotNull);
    });

    testWidgets('only commit the opted-in manual choice once', (tester) async {
      final entry = add('Solo');
      add('Existing', link);
      when(bloc.canAddAutofillLink(file)).thenReturn(true);
      when(bloc.addAutofillLink(entry, link)).thenAnswer((_) async => true);
      await tester.pump();
      await menu(1);
      expect((await search(1, 1, 'existing'))!['rows'], [
        {'label': 'Existing', 'user': 'synthetic', 'saved': link},
      ]);
      expect((await search(1, 2, 'solo'))!['rows'], [
        {
          'label': 'Solo',
          'user': 'synthetic',
          'saved': '',
          'canRemember': true,
        },
      ]);
      expect(await share(1, 2), isNotNull);
      expect(await remember(1), isFalse);
      await menu(2);
      await search(2, 1, 'solo');
      expect(await share(2, 1, confirmed: false, remember: true), isNull);
      expect(await remember(2), isFalse);
      expect(await share(2, 1, remember: true), isNotNull);
      verifyNever(bloc.addAutofillLink(any, any));
      expect(await remember(1), isFalse);
      expect(await remember(2), isTrue);
      expect(await remember(2), isFalse);
      verify(bloc.addAutofillLink(entry, link)).called(1);
    });

    testWidgets('cancel and deletion retire a pending app link', (
      tester,
    ) async {
      final entry = add('Solo');
      when(bloc.canAddAutofillLink(file)).thenReturn(true);
      await tester.pump();
      await menu(1);
      await search(1, 1, 'solo');
      expect(await share(1, 1, remember: true), isNotNull);
      await invoke('cancel', {'id': 1});
      expect(await remember(1), isFalse);
      await menu(2);
      await search(2, 1, 'solo');
      expect(await share(2, 1, remember: true), isNotNull);
      file.deletePermanently(entry);
      expect(await remember(2), isFalse);
      verifyNever(bloc.addAutofillLink(any, any));
    });

    testWidgets('no match offers search, never previews unrelated logins', (
      tester,
    ) async {
      add('Private', 'https://user:pass@other.example/private?token=hidden');
      await tester.pump();
      expect(await search(1, 1, 'priv'), isNull);
      final preview = await menu(1) as Map<Object?, Object?>;
      expect(preview['labels'], isEmpty);
      expect(preview['search'], 'Search AuthPass');
      expect(preview.toString(), isNot(contains('Private')));
      expect((await search(1, 1, ' '))!['rows'], isEmpty);
      expect((await search(1, 2, 'dummy'))!['rows'], isEmpty);
      final result = await search(1, 3, ' SYNTHE ');
      expect(result!['rows'], [
        {
          'label': 'Private',
          'user': 'synthetic',
          'saved': 'https://other.example',
        },
      ]);
      expect(await choose(1, 0), isNull);
      expect(await share(1, 3, confirmed: false), isNull);
      expect(await share(1, 3), {'username': 'synthetic', 'password': 'dummy'});
      expect(await share(1, 3), isNull);
    });

    testWidgets('search never exposes protected URL fields', (tester) async {
      add('Private')
        ..setString(
          KdbxKeyCommon.URL,
          ProtectedValue.fromString('https://hidden.example'),
        )
        ..setString(
          KdbxKey('KP2A_URL_1'),
          ProtectedValue.fromString('androidapp://app.hidden.login'),
        )
        ..setString(
          KdbxKey('kp2a_url_2'),
          PlainValue('https://public.example'),
        );
      await tester.pump();
      await menu(1);
      final result = await search(1, 1, 'priv');
      expect(result!['rows'], [
        {
          'label': 'Private',
          'user': 'synthetic',
          'saved': 'https://public.example',
        },
      ]);
    });

    testWidgets('search is isolated from previews and rejects old results', (
      tester,
    ) async {
      add('Alpha', link);
      final other = add('Other', 'https://elsewhere.example');
      await tester.pump();
      await menu(1);
      await search(1, 1, 'alpha');
      await search(1, 2, 'OTHER');
      expect(await search(1, 1, 'alpha'), isNull);
      expect(await share(1, 1), isNull);
      expect(await choose(1, 0), isNotNull);
      await menu(2);
      expect(await share(1, 2), isNull);
      await search(2, 1, 'other');
      other.setString(KdbxKeyCommon.URL, PlainValue('https://changed.example'));
      expect(await share(2, 1), isNull);
      await tester.pump();
      await menu(3);
      await search(3, 1, 'other');
      files.add(OpenedKdbxFiles({}));
      expect(await share(3, 1), isNull);
    });

    testWidgets('cancel forgets search rows and preserves a live retry', (
      tester,
    ) async {
      add('Alpha', link);
      await tester.pump();
      await menu(1);
      await search(1, 1, 'alpha');
      await invoke('cancel', {'id': 1, 'revision': 1});
      expect(await share(1, 1), isNull);
      expect(await search(1, 1, 'alpha'), isNull);
      expect((await search(1, 2, 'alpha'))!['rows'], hasLength(1));
      await invoke('cancel', {'id': 1});
      expect(await share(1, 2), isNull);
      expect(await choose(1, 0), isNull);
      expect(await search(1, 3, 'alpha'), isNull);
    });

    testWidgets('manual HTTPS choices still require explicit confirmation', (
      tester,
    ) async {
      final entry = add('Other', 'androidapp://app.fixture.other');
      when(bloc.canAddAutofillLink(file)).thenReturn(true);
      when(bloc.addAutofillWebsite(any, any)).thenAnswer((_) async => true);
      await tester.pump();
      final matches = await siteMenu(1) as Map<Object?, Object?>;
      final loc = AppLocalizationsEn();
      expect(matches['always'], 'Always allow on login.example.com');
      expect(matches['alwaysHint'], loc.autofillAlwaysWebsiteHint);
      final result = await search(1, 1, 'other');
      expect(result!['rows'], [
        {
          'label': 'Other',
          'user': 'synthetic',
          'saved': 'androidapp://app.fixture.other',
          'canRemember': true,
        },
      ]);
      expect(await share(1, 1, confirmed: false, remember: true), isNull);
      expect(await remember(1), isFalse);
      expect(await share(1, 1, remember: true), {'password': 'dummy'});
      expect(await remember(1), isTrue);
      verify(
        bloc.addAutofillWebsite(entry, 'https://login.example.com'),
      ).called(1);
      verifyNever(bloc.addAutofillLink(any, any));
    });

    // AutoFill rule: embedded-forms
    testWidgets('an embedded form is suggested once its address is saved', (
      tester,
    ) async {
      const page = 'www.example.com';
      final entry = add('Shop', 'https://$page');
      when(bloc.canAddAutofillLink(file)).thenReturn(true);
      when(bloc.addAutofillWebsite(any, any)).thenAnswer((_) async => true);
      await tester.pump();
      final first = await siteMenu(1, null, page) as Map<Object?, Object?>;
      // Being saved for the page around the form isn't enough.
      expect(first['labels'], isEmpty);
      expect(first['target'], 'https://login.example.com');
      expect(first['embedded'], 'Embedded in https://$page');
      expect(first['always'], 'Always allow on login.example.com');
      final rows = (await search(1, 1, 'shop'))!['rows']! as List;
      expect(rows, [
        {
          'label': 'Shop',
          'user': 'synthetic',
          'saved': 'https://$page',
          'canRemember': true,
        },
      ]);
      expect(await share(1, 1, confirmed: false), isNull);
      expect(await share(1, 1, remember: true), isNotNull);
      expect(await remember(1), isTrue);
      verify(
        bloc.addAutofillWebsite(entry, 'https://login.example.com'),
      ).called(1);

      entry.setString(
        KdbxKey('KP2A_URL'),
        PlainValue('https://login.example.com'),
      );
      await tester.pump();
      final next = await siteMenu(2, null, page) as Map<Object?, Object?>;
      expect(next['labels'], ['Shop · s•••']);
      expect(await choose(2, 0), isNotNull);
      final top = await siteMenu(3) as Map<Object?, Object?>;
      expect(top, isNot(contains('embedded')));
    });

    // AutoFill rule: embedded-forms
    testWidgets('a form embedded from another website gets nothing', (
      tester,
    ) async {
      add('Exact', 'https://login.example.com');
      await tester.pump();
      const refused = {'refused': true};
      Map<String, String> https(String host) => {
        'scheme': 'https',
        'domain': host,
      };
      var id = 0;
      Future<Object?> answer(
        String host,
        String page, [
        String scheme = 'https',
      ]) => siteMenu(++id, https(host), page, scheme);

      expect(await answer('login.example.com', 'www.example.org'), refused);
      // Customers of a shared host, and a suffix that is no website.
      expect(await answer('a.github.io', 'b.github.io'), refused);
      expect(await answer('one.co.uk', 'two.co.uk'), refused);
      expect(
        await answer('login.example.com', 'www.example.com', 'http'),
        refused,
      );
      expect(await answer('login.example.com', 'not a host'), refused);
      expect(await search(id, 1, 'exact'), isNull);
      expect(
        await siteMenu(++id, {
          'scheme': 'http',
          'domain': 'login.example.com',
        }, 'www.example.com'),
        refused,
      );
      expect(
        await answer('login.example.com', 'example.com'),
        isNot(refused),
      );
    });

    testWidgets('a website is never offered for a login of another domain', (
      tester,
    ) async {
      when(bloc.canAddAutofillLink(file)).thenReturn(true);
      Future<bool> offered(int id, List<String> urls) async {
        final entry = add('Account $id');
        for (final (index, url) in urls.indexed) {
          entry.setString(KdbxKey('KP2A_URL_$index'), PlainValue(url));
        }
        await tester.pump();
        await siteMenu(id);
        final rows = (await search(id, 1, 'account $id'))!['rows']! as List;
        return (rows.single as Map)['canRemember'] == true;
      }

      expect(await offered(1, []), isTrue);
      expect(await offered(2, ['https://www.example.com/path']), isTrue);
      expect(await offered(3, ['http://example.com:8080']), isTrue);
      expect(await offered(4, ['https://example.org']), isFalse);
      // One look at the first website is not enough.
      expect(
        await offered(5, ['https://example.com', 'https://example.org']),
        isFalse,
      );
      expect(await offered(6, ['login.example.com.evil.test']), isFalse);
      // Nobody can tell what this stands for.
      expect(await offered(7, ['{REF:A@I:00}']), isFalse);
      final hidden = add('Hidden')
        ..setString(
          KdbxKeyCommon.URL,
          ProtectedValue.fromString('https://example.org'),
        );
      await tester.pump();
      await siteMenu(8);
      expect((await search(8, 1, 'hidden'))!['rows'], [
        {'label': 'Hidden', 'user': 'synthetic', 'saved': ''},
      ]);
      expect(hidden.autofillUrls, hasLength(1));
    });

    testWidgets('a website which the vault would refuse is not offered', (
      tester,
    ) async {
      when(bloc.canAddAutofillLink(file)).thenReturn(true);
      add('Account');
      await tester.pump();
      for (final (index, (host, offered)) in const [
        ('login.example.com', true),
        ('xn--bcher-kva.example', false),
        ('192.168.1.1', false),
      ].indexed) {
        await siteMenu(index, {'scheme': 'https', 'domain': host});
        final rows = (await search(index, 1, 'account'))!['rows']! as List;
        expect((rows.single as Map)['canRemember'] == true, offered);
      }
    });

    testWidgets('the search fills a verified website without a question', (
      tester,
    ) async {
      add('Exact', 'https://login.example.com/path');
      add('Related', 'https://www.example.com');
      await tester.pump();
      await siteMenu(1);
      expect((await search(1, 1, 'exact'))!['rows'], [
        {
          'label': 'Exact',
          'user': 'synthetic',
          'saved': 'https://login.example.com',
          'verified': true,
          'addresses': ['https://login.example.com'],
        },
      ]);
      expect(await share(1, 1, confirmed: false), {'password': 'dummy'});
      await siteMenu(2);
      await search(2, 1, 'related');
      expect(await share(2, 1, confirmed: false), isNull);
      expect(await share(2, 1), {'password': 'dummy'});
    });

    testWidgets('the native side gets every address to check a website', (
      tester,
    ) async {
      final entry = add('Account', 'https://login.example.com/path');
      // The window shows only the first three.
      for (final (index, host) in const ['a', 'b', 'c'].indexed) {
        entry.setString(
          KdbxKey('KP2A_URL_$index'),
          PlainValue('https://$host.example.com'),
        );
      }
      entry
        ..setString(KdbxKeyCommon.URL, PlainValue('https://d.example.com'))
        ..setString(
          KdbxKey('KP2A_URL_3'),
          PlainValue('https://login.example.com/path'),
        );
      await tester.pump();
      final matches =
          await invoke('matches', {
                'id': 1,
                'previews': true,
                'requester': 'com.android.chrome',
                'webDomains': [site],
                'trustedBrowser': true,
                'webTargetsCovered': true,
              })
              as Map<Object?, Object?>;
      expect(matches['labels'], ['Account · s•••']);
      final addresses = (matches['addresses']! as List).single as List;
      expect(addresses, hasLength(5));
      expect(addresses, contains('https://login.example.com'));
      final row = ((await search(1, 1, 'account'))!['rows']! as List).single;
      row as Map;
      expect(row['saved'], isNot(contains('login.example.com')));
      expect(row['verified'], isTrue);
      expect(row['addresses'], addresses);

      final app = await menu(2) as Map<Object?, Object?>;
      expect(app['addresses'], isEmpty);
    });

    testWidgets('an allowed login matches its app without a link', (
      tester,
    ) async {
      final entry = add('Allowed');
      add('Other');
      await tester.pump();
      final allowed = permission(allowed: [entry]);
      final matches =
          await menu(1, permission: allowed) as Map<Object?, Object?>;
      expect(matches['labels'], ['Allowed · s•••']);
      expect(matches['permits'], [permit(entry)]);
      expect(matches['always'], 'Always allow in Fixture');
      expect(await choose(1, 0), isNotNull);

      await menu(2, permission: allowed);
      expect((await search(2, 1, 'allowed'))!['rows'], [
        {
          'label': 'Allowed',
          'user': 'synthetic',
          'saved': '',
          'permit': permit(entry),
        },
      ]);
      expect(await share(2, 1, confirmed: false), isNotNull);
      await menu(3, permission: allowed);
      await search(3, 1, 'other');
      expect(await share(3, 1, confirmed: false), isNull);
      expect(await share(3, 1), isNotNull);

      // An old suggestion still finds it, and none does once it is removed.
      Future<Object?> find(int id) => invoke('find', {
        'id': id,
        'revision': 1,
        'login': autofillLoginHash(entry, loginKey),
        'loginKey': loginKey,
      });
      await menu(4, permission: allowed);
      expect(((await find(4))! as Map)['rows'], hasLength(1));
      final removed =
          await menu(5, permission: permission()) as Map<Object?, Object?>;
      expect(removed['labels'], isEmpty);
      expect(await find(5), {'rows': <Object>[]});
    });

    testWidgets('a field for a code only gets the code of a login', (
      tester,
    ) async {
      final loc = AppLocalizationsEn();
      when(bloc.canAddAutofillLink(file)).thenReturn(true);
      final entry = addToken('Token', link);
      add('Password', link);
      addToken('Broken', link).setString(
        KdbxKey('otp'),
        ProtectedValue.fromString('otpauth://totp/a?secret=!'),
      );
      await tester.pump();
      final matches =
          await menu(1, username: false, code: true) as Map<Object?, Object?>;
      expect(matches['labels'], ['Token']);
      expect(matches['title'], loc.autofillConfirmCodeTitle);
      expect(matches['warning'], loc.autofillCodeWarning);
      final start = clock.now();
      expect(await choose(1, 0), currentCode(entry, start));

      // The search doesn't offer to add the app to the login either.
      final other = addToken('Other');
      await tester.pump();
      await menu(2, username: false, code: true);
      expect((await search(2, 1, 'o'))!['rows'], [
        {'label': 'Other', 'saved': ''},
        {'label': 'Token', 'saved': link},
      ]);
      expect(await share(2, 1), currentCode(other, start));

      // The same login has nothing for a password.
      final login = await menu(3, username: false) as Map<Object?, Object?>;
      expect(login['labels'], ['Password · s•••']);
    });

    testWidgets('a code needs a login which was allowed a while ago', (
      tester,
    ) async {
      final entry = addToken('Token');
      await tester.pump();
      for (final (index, unasked) in [
        <KdbxEntry>[],
        [entry],
      ].indexed) {
        final id = index + 1;
        final matches =
            await menu(
                  id,
                  code: true,
                  permission: permission(
                    allowed: [entry],
                    unasked: unasked,
                    offered: false,
                  ),
                )
                as Map<Object?, Object?>;
        expect(matches['labels'], ['Token']);
        await search(id, 1, 'token');
        expect(
          await share(id, 1, confirmed: false),
          unasked.isEmpty ? isNull : isNotNull,
        );
      }
    });

    testWidgets('a login with a similar id or none is not allowed', (
      tester,
    ) async {
      final entry = add('Allowed');
      // Only logins which start like an allowed one are hashed.
      final id = entry.uuid.toBytes()..[15] ^= 1;
      final similar = add('Similar');
      similar.node.getElement('UUID')!.innerText = base64.encode(id);
      final damaged = add('Damaged');
      damaged.node.getElement('UUID')!.children.clear();
      expect(similar.uuid, isNot(entry.uuid));
      expect(permit(similar).split(':').first, permit(entry).split(':').first);
      expect(damaged.uuid.uuid, isEmpty);
      await tester.pump();
      for (final (id, allowed, labels) in [
        (1, [entry], ['Allowed · s•••']),
        (2, <KdbxEntry>[], <String>[]),
      ]) {
        final matches =
            await menu(id, permission: permission(allowed: allowed))
                as Map<Object?, Object?>;
        expect(matches['labels'], labels);
      }
    });

    testWidgets('logins without an id never share a permission', (
      tester,
    ) async {
      for (final (index, damage) in <void Function(XmlElement)>[
        (id) => id.children.clear(),
        (id) => id.remove(),
        (id) => id.innerText = KdbxUuid.NIL.uuid,
      ].indexed) {
        final entry = add('Damaged $index', link);
        damage(entry.node.getElement('UUID')!);
        final linked = add('Linked $index', link);
        // They are no duplicates for the vault, so AutoFill still uses it.
        expect(file.findDuplicateUuidObjects(), isEmpty);
        await tester.pump();
        final forged = {
          ...permission(allowed: [linked]),
          'allowed': [
            permit(linked),
            '--:${autofillLoginHash(entry, permitKey)}',
            'AA:${autofillLoginHash(entry, permitKey)}',
          ],
        };
        forged['unasked'] = forged['allowed']!;
        final matches =
            await menu(index, permission: forged) as Map<Object?, Object?>;
        expect(matches['labels'], [
          'Damaged $index · s•••',
          'Linked $index · s•••',
        ]);
        // The second one stays with its own login.
        expect(matches['permits'], [null, permit(linked)]);
        final result = await search(index, 1, 'damaged $index');
        expect(result!['rows'], [
          {'label': 'Damaged $index', 'user': 'synthetic', 'saved': link},
        ]);
        expect(await share(index, 1, confirmed: false), isNull);
        expect(await share(index, 1), isNotNull);
        for (final done in [entry, linked]) {
          done.removeString(KdbxKeyCommon.URL);
        }
      }
    });

    testWidgets('a browser never uses the permission of an app', (
      tester,
    ) async {
      final entry = add('Allowed');
      await tester.pump();
      final matches =
          await invoke('matches', {
                'id': 1,
                'previews': true,
                'requester': 'com.android.chrome',
                'webDomains': [site],
                'trustedBrowser': true,
                'webTargetsCovered': true,
                'permission': permission(allowed: [entry]),
              })
              as Map<Object?, Object?>;
      expect(matches['labels'], isEmpty);
      expect(matches['permits'], isEmpty);
      expect((await search(1, 1, 'allowed'))!['rows'], [
        {'label': 'Allowed', 'user': 'synthetic', 'saved': ''},
      ]);
      expect(await share(1, 1, confirmed: false), isNull);
    });

    testWidgets(
      'without explicit preview consent only private search can fill',
      (tester) async {
        add('Alpha', link);
        await tester.pump();
        await menu(1);
        for (final flag in [null, false]) {
          final response =
              await invoke('matches', {
                    'id': 2,
                    'username': true,
                    'requester': 'app.fixture.login',
                    'webDomains': <Object>[],
                    if (flag != null) ...{'previews': flag},
                  })
                  as Map<Object?, Object?>;
          expect(response['labels'], isEmpty);
          expect(response.toString(), isNot(contains('Alpha')));
          expect(await choose(1, 0), isNull);
          expect(await choose(2, 0), isNull);
          expect((await search(2, 1, 'alpha'))!['rows'], hasLength(1));
          expect(await share(2, 1), {
            'username': 'synthetic',
            'password': 'dummy',
          });
        }
      },
    );

    testWidgets('only masked matches, one redemption of the chosen row', (
      tester,
    ) async {
      add('Alpha', link);
      add('Elsewhere', 'androidapp://app.fixture.other');
      add('Incomplete', link).setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString(''),
      );
      add('Beta', link).setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('second-secret'),
      );
      await tester.pump();
      final preview = await menu(1) as Map<Object?, Object?>;
      expect(preview['labels'], ['Alpha · s•••', 'Beta · s•••']);
      expect(preview.toString(), isNot(contains('synthetic')));
      expect(preview.toString(), isNot(contains('dummy')));
      expect(preview.toString(), isNot(contains('second-secret')));
      await menu(2);
      expect(await choose(1, 0), isNull);
      expect(await choose(2, 1), {
        'username': 'synthetic',
        'password': 'second-secret',
      });
      expect(await choose(2, 1), isNull);
      await menu(3, username: false);
      expect(await choose(3, 0), {'password': 'dummy'});
    });

    testWidgets('two suggestions leave room for search and keep checking '
        'for ambiguous labels outside the menu', (tester) async {
      add('Alpha', link);
      add('Beta', link);
      add('Gamma', link);
      await tester.pump();
      final preview = await menu(1) as Map<Object?, Object?>;
      expect(preview['labels'], ['Alpha · s•••', 'Beta · s•••']);
      expect(preview['search'], isNotEmpty);
      expect(await choose(1, 2), isNull);
      await menu(2);
      final results = await search(2, 1, 'gamma');
      expect(results!['rows'], [
        {'label': 'Gamma', 'user': 'synthetic', 'saved': link},
      ]);
      add('Alpha', link);
      await tester.pump();
      // The other one isn't in the menu, but in the search.
      expect((await menu(3) as Map<Object?, Object?>)['labels'], [
        'Alpha · s••• (1)',
        'Beta · s•••',
      ]);
    });

    // AutoFill rule: names-in-suggestions
    test('suggestions never leave out a login because of its title', () async {
      for (final (index, (title, suggested)) in [
        ('shop.com\nmia@one.example\nmia.shop@two.example', 'shop.com'),
        ('\n shop@one.example', 's•••'),
        ('Mail of mia@one.example', 'Mail of m•••'),
        ('https://shop.example/login', 'shop.example login'),
        ('Mia @ work', 'Mia work'),
        ('Chat @miasmith', 'Chat m•••'),
        ('Synthetic at work', 'S••• at work'),
        ('Synthetics', 'Synthetics'),
        ('\u202eShop', 'Shop'),
        ('long ' * 12, '${'long ' * 9}lo…'),
        ('', '(no title)'),
      ].indexed) {
        final entry = add(title, link);
        await pumpEventQueue();
        final matches = await menu(index) as Map<Object?, Object?>;
        expect(matches['labels'], ['$suggested · s•••']);
        expect('$matches', isNot(contains('one.example')));
        expect(await choose(index, 0), isNotNull);
        file.deletePermanently(entry);
      }
    });

    // AutoFill rule: names-in-suggestions
    test('the search shows whole names and looks like AuthPass', () async {
      add('apple.com\nmia.apple@one.example', 'https://apple.example')
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue('mia@one.example'))
        ..setString(KdbxKey('Notes'), PlainValue('Café account'));
      add('Other', link);
      await pumpEventQueue();
      await menu(1);
      const row = {
        'label': 'apple.com\nmia.apple@one.example',
        'user': 'mia@one.example',
        'saved': 'https://apple.example',
      };
      for (final (index, query) in [
        'apple@',
        'mia@ apple.com',
        'cafe',
        'https://apple.example',
      ].indexed) {
        expect((await search(1, index + 1, query))!['rows'], [row]);
      }
      // The setting of the app counts here, too.
      session.searchFields = 'Title';
      expect((await search(1, 5, 'cafe'))!['rows'], isEmpty);
      // What the question shows after a tap on a suggestion.
      expect(await invoke('names', {'id': 1, 'index': 0}), {
        'label': 'Other',
        'user': 'synthetic',
      });
      expect(await invoke('names', {'id': 2, 'index': 0}), isNull);
      expect(await invoke('names', {'id': 1, 'index': 1}), isNull);
    });

    // AutoFill rule: names-in-suggestions
    test('a suggestion never names another website of the login', () async {
      add('Secret', 'https://intranet.example')
        ..setString(KdbxKeyCommon.TITLE, ProtectedValue.fromString('Secret'))
        ..setString(KdbxKey('KP2A_URL_1'), PlainValue(link));
      await pumpEventQueue();
      final matches = await menu(1) as Map<Object?, Object?>;
      expect(matches['labels'], ['(no title) · s•••']);
      expect('$matches', isNot(contains('intranet')));
      expect('$matches', isNot(contains('Secret')));
    });

    // AutoFill rule: protected-names
    test('a protected name is never shown', () async {
      add('Secret', 'https://shop.example')
        ..setString(KdbxKeyCommon.TITLE, ProtectedValue.fromString('Secret'))
        ..setString(KdbxKeyCommon.USER_NAME, ProtectedValue.fromString('mia'));
      await pumpEventQueue();
      await menu(1);
      expect((await search(1, 1, 'secret'))!['rows'], [
        {'label': 'shop.example', 'saved': 'https://shop.example'},
      ]);
    });

    group('rows that look the same', () {
      KdbxEntry login(String username, {String title = 'Shop', String? url}) =>
          add(title, url ?? link)
            ..setString(KdbxKeyCommon.USER_NAME, PlainValue(username))
            ..setString(
              KdbxKeyCommon.PASSWORD,
              ProtectedValue.fromString('of $username'),
            );

      var id = 0;

      Future<Map<Object?, Object?>> open() async {
        // A change of the vault closes the menu.
        await pumpEventQueue();
        return await menu(++id) as Map<Object?, Object?>;
      }

      Future<Object?> labels() async => (await open())['labels'];

      Future<List<Object?>> found(String query) async {
        await open();
        final rows = (await search(id, 1, query))!['rows']! as List<Object?>;
        return [
          for (final row in rows.cast<Map<Object?, Object?>>()) ...[
            '${row['label']} · ${row['user']}',
          ],
        ];
      }

      for (final (names, expected) in [
        (['anna', 'andy'], ['a••• (1)', 'a••• (2)']),
        (['anna', 'alex'], ['an•••', 'al•••']),
        (['anna', 'berta'], ['a•••', 'b•••']),
        // Never more than half of a name.
        (['ann', 'alex'], ['a•••', 'al•••']),
        (['ann', 'alf'], ['a••• (1)', 'a••• (2)']),
        // Nobody could see the difference.
        (['a\u200bnna', 'a\u200cnna'], ['a••• (1)', 'a••• (2)']),
        (['anna@one.example', 'anna@two.example'], ['a••• (1)', 'a••• (2)']),
        (['😀😀nna', '😀😁nna'], ['😀••• (1)', '😀••• (2)']),
      ]) {
        test('${names.join(', ')} can be told apart', () async {
          names.forEach(login);
          expect(await labels(), expected.map((text) => 'Shop · $text'));
          // The window of AuthPass shows all of it.
          expect(
            await found('shop'),
            unorderedEquals(names.map((name) => 'Shop · $name')),
          );
        });
      }

      test('only those that need it get a number', () async {
        ['anna', 'alex', 'andy', 'berta'].forEach(login);
        expect(await labels(), ['Shop · an••• (1)', 'Shop · al•••']);
      });

      test('get a number without a username to show', () async {
        login('an');
        login('bo');
        expect(await labels(), ['Shop (1)', 'Shop (2)']);
      });

      test('never get the text of another title', () async {
        login('an', title: 'Shop (1)');
        login('an');
        login('bo');
        expect(await labels(), ['Shop (1)', 'Shop (2)']);
      });

      test('get no number in the search if the address differs', () async {
        login('anna');
        login('anna', url: 'https://other.example');
        expect(await found('shop'), ['Shop · anna', 'Shop · anna']);
      });

      test('fill the login which was chosen', () async {
        login('anna');
        login('andy');
        for (final (index, name) in ['anna', 'andy'].indexed) {
          await open();
          expect(await choose(id, index), {
            'username': name,
            'password': 'of $name',
          });
          await open();
          final rows = (await search(id, 1, 'shop'))!['rows']! as List;
          final row = rows.indexWhere((row) => (row as Map)['user'] == name);
          expect(await share(id, 1, index: row), {
            'username': name,
            'password': 'of $name',
          });
        }
      });

      test('are found up to a limit', () async {
        for (var i = 0; i < 10; i++) {
          login('anna');
        }
        await open();
        expect((await search(id, 1, 'shop'))!['refine'], isFalse);
        login('anna');
        await open();
        final results = await search(id, 1, 'shop');
        expect(results!['refine'], isTrue);
        expect(results['rows'], hasLength(10));
      });
    });

    testWidgets('edit, close, exclusion and equal labels', (
      tester,
    ) async {
      final entry = add('Solo', link);
      await tester.pump();
      expect(await menu(1), isNotNull);
      entry.setString(KdbxKeyCommon.URL, PlainValue('https://example.org'));
      expect(await choose(1, 0), isNull);
      expect((await menu(2) as Map<Object?, Object?>)['labels'], isEmpty);
      entry.setString(KdbxKeyCommon.URL, PlainValue(link));
      expect(await menu(3), isNotNull);
      final open = files.value;
      files.add(OpenedKdbxFiles({}));
      expect(await choose(3, 0), isNull);
      expect(await menu(4), isNull);
      final excluded = vault(enabled: false);
      files.add(OpenedKdbxFiles({excluded.fileSource: excluded}));
      expect(await menu(5), isNull);
      files.add(open);
      final second = add('Solo', link);
      await tester.pump();
      const labels = ['Solo · s••• (1)', 'Solo · s••• (2)'];
      expect((await menu(6) as Map<Object?, Object?>)['labels'], labels);
      final results = await search(6, 1, 'solo');
      expect(results!['rows'], [
        for (final number in [1, 2]) ...[
          {'label': 'Solo ($number)', 'user': 'synthetic', 'saved': link},
        ],
      ]);
      expect(results['refine'], isFalse);
      // An edit still invalidates the row. Either login can be the first one.
      for (final login in [entry, second]) {
        login.setString(KdbxKeyCommon.TITLE, PlainValue('Renamed'));
      }
      expect(await share(6, 1), isNull);
    });

    testWidgets('requires exact covered HTTPS and a trusted browser', (
      tester,
    ) async {
      add('Related', 'https://other.example.com');
      add('Wrong port', 'https://login.example.com:8443');
      add('Exact', 'https://login.example.com/path');
      await tester.pump();
      final args = <String, Object>{
        'id': 1,
        'previews': true,
        'requester': 'com.android.chrome',
        'webDomains': [site],
        'trustedBrowser': true,
        'webTargetsCovered': true,
      };
      final preview = await invoke('matches', args) as Map<Object?, Object?>;
      expect(preview['labels'], ['Exact · s•••']);
      for (final flag in ['trustedBrowser', 'webTargetsCovered']) {
        expect(await invoke('matches', {...args, flag: false}), isNull);
      }
    });
  });

  Future<void> picker(
    WidgetTester tester, {
    bool enabled = true,
    AppNavigation? navigation,
  }) async {
    final bloc = MockKdbxBloc();
    final opened = vault(enabled: enabled);
    when(bloc.fileForKdbxFile(any)).thenReturn(opened);
    when(bloc.openedFilesWithSources).thenReturn([]);
    when(
      bloc.openedFiles,
    ).thenReturn(OpenedKdbxFiles({opened.fileSource: opened}));
    when(bloc.offlineCopies).thenReturn(ValueNotifier({}));
    final data = AppData((b) => b.fetchWebsiteIcons = false);
    final cloud = _Cloud();
    addTearDown(cloud.cloudStatus.close);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
          Provider<KdbxBloc>.value(value: bloc),
          Provider.value(value: data),
          ChangeNotifierProvider<AuthPassCloudBloc>.value(value: cloud),
          Provider<Analytics>.value(value: analytics),
          Provider.value(value: CommonFields(AppLocalizationsEn())),
          Provider.value(value: KeyboardShortcutEvents()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: StreamBuilder(
            stream: file.dirtyObjectsChanged,
            builder: (_, _) => PasswordListContent(
              appData: data,
              kdbxBloc: bloc,
              openedKdbxFiles: [file],
              isAutofillSelector: true,
              navigation: navigation,
              onEntrySelected: (_, type) =>
                  expect(type, EntrySelectionType.passiveHighlight),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> refreshWithout(WidgetTester tester, KdbxEntry entry) async {
    final refresh = await tester.runAsync(() async {
      final remote = await file.kdbxFormat.read(
        await file.save(),
        file.credentials,
      );
      remote.deletePermanently(
        remote.body.rootGroup.entries.singleWhere((e) => e.uuid == entry.uuid),
      );
      remote.body.deletedObjects.clear();
      return file.prepareRefresh(await remote.save());
    });
    expect(refresh!.apply(), contains(entry));
    await tester.pumpAndSettle();
  }

  test('only one eligible recent vault can skip the chooser', () {
    final first = vault().openedFile;
    final second = vault().openedFile;
    final disabled = vault(enabled: false).openedFile;
    OpenedFile? sole(List<OpenedFile> files) => AndroidPopupSession.soleVault(
      AppData((b) => b.previousFiles.addAll(files)),
    );
    expect(sole([]), isNull);
    expect(sole([disabled]), isNull);
    expect(sole([first, disabled]), same(first));
    expect(sole([first, second]), isNull);
  });

  void lockedRequest({bool username = true}) => request(
    package: 'app.example.reader',
    trusted: false,
    claims: [],
    popupUsername: username,
  );

  testWidgets('unfillable matches cannot hide a usable login after unlock', (
    tester,
  ) async {
    lockedRequest();
    const link = 'androidapp://app.example.reader';
    add('No password', link).removeString(KdbxKeyCommon.PASSWORD);
    add('No username', link).setString(KdbxKeyCommon.USER_NAME, PlainValue(''));
    add('Manual choice');
    await picker(tester);
    expect(find.text('Manual choice'), findsOneWidget);
    expect(find.byType(PasswordEntryTile), findsOneWidget);
  });

  testWidgets('the picker changes nothing in the vault', (tester) async {
    lockedRequest();
    add('Manual choice');
    final navigation = AppNavigation();
    addTearDown(navigation.dispose);
    await picker(tester, navigation: navigation);
    final row = find.byType(PasswordEntryTile);
    final changes = file.dirtyObjects.length;
    await tester.tap(row, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.longPress(row);
    await tester.pumpAndSettle();
    final loc = AppLocalizationsEn();
    expect(find.text(loc.moveToAction), findsNothing);
    expect(find.text(loc.trashAction), findsNothing);
    expect(find.byType(SelectionBar), findsNothing);
    expect(find.byTooltip(loc.selectionStop), findsNothing);
    expect(navigation.isSelecting, isFalse);
    expect(file.dirtyObjects, hasLength(changes));
  });

  testWidgets('unlock picker retries consent and sends only the password', (
    tester,
  ) async {
    lockedRequest(username: false);
    add(
      'Account',
      'androidapp://app.example.reader',
    ).removeString(KdbxKeyCommon.USER_NAME);
    await picker(tester);
    // Copying a password would go around the confirmation.
    expect(find.byIcon(AppIcons.copy), findsNothing);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(
      find.text(AppLocalizationsEn().autofillPasswordOnlyWarning),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent.single.method, 'fill');
    expect(sent.single.arguments, {'password': 'dummy'});
  });

  // AutoFill rule: embedded-forms
  testWidgets('the unlock picker names the page around an embedded form', (
    tester,
  ) async {
    request(
      popupUsername: true,
      page: const {'scheme': 'https', 'domain': 'www.example.com'},
    );
    add('Shop', 'https://www.example.com');
    await picker(tester);
    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();
    expect(find.text('https://login.example.com'), findsOneWidget);
    expect(
      find.text('Embedded in https://www.example.com'),
      findsOneWidget,
    );
    expect(sent, isEmpty);
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent.single.method, 'fill');
  });

  // AutoFill rule: embedded-forms
  testWidgets('the unlock picker refuses a form from another website', (
    tester,
  ) async {
    request(
      popupUsername: true,
      page: const {'scheme': 'https', 'domain': 'www.example.org'},
    );
    add('Exact', 'https://login.example.com');
    await picker(tester);
    final loc = AppLocalizationsEn();
    expect(
      find.textContaining(loc.autofillEmbeddedRefused, findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining(loc.autofillPrompt, findRichText: true),
      findsNothing,
    );
    await tester.tap(find.text('Exact'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(sent, isEmpty);
  });

  testWidgets('legacy picker also enforces exclusion before release', (
    tester,
  ) async {
    request();
    final entry = add('Excluded', 'https://login.example.com');
    await picker(tester, enabled: false);
    expect(find.byType(PasswordEntryTile), findsNothing);
    final context = tester.element(find.byType(PasswordListContent));
    final metadata = await AndroidAutofillRequest.load();
    expect(
      await metadata!.fill(
        context,
        entry,
        CommonFields(AppLocalizationsEn()),
        analytics.trackAutofillOutcome,
      ),
      isFalse,
    );
    expect(sent, isEmpty);
  });

  testWidgets('the legacy host only enables picker restrictions', (
    tester,
  ) async {
    const channel = MethodChannel('app.authpass/popup/v1');
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await AndroidPopupSession.initialize();
    });
    messenger.setMockMethodCallHandler(channel, (call) async => 'legacy');
    await AndroidPopupSession.initialize();
    expect(AndroidPopupSession.isAutofill, isTrue);
    expect(AndroidPopupSession.isPicker, isFalse);
    expect(AndroidPopupSession.isLauncher, isFalse);
  });

  testWidgets('unlock picker rejects an ineligible vault', (tester) async {
    lockedRequest();
    add('Account');
    await picker(tester, enabled: false);
    expect(find.byType(PasswordEntryTile), findsNothing);
    expect(find.text(AppLocalizationsEn().autofillSearchEmpty), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('unlock picker rechecks a deleted account after consent', (
    tester,
  ) async {
    lockedRequest();
    final entry = add('Account');
    add('Other');
    await picker(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    file.deletePermanently(entry);
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
  });

  testWidgets('verified exact site can fill the planned pair after unlock', (
    tester,
  ) async {
    request(popupUsername: true);
    add('Account', 'https://login.example.com');
    await picker(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(sent.single.method, 'fill');
    expect(sent.single.arguments, {
      'username': 'synthetic',
      'password': 'dummy',
    });
  });

  testWidgets('a username alone cannot start a password continuation', (
    tester,
  ) async {
    final entry = add('Account', 'https://login.example.com');
    entry.setString(KdbxKeyCommon.PASSWORD, PlainValue(''));
    const first = AndroidFillFields.usernameOnly;
    expect(AndroidAutofillRequest.canSuggest(entry, first), isFalse);
    expect(AndroidAutofillRequest.valuesFor(entry, first), isNull);
  });

  testWidgets('unlock on the first screen sends no password', (tester) async {
    request(popupUsername: true, usernameOnly: true);
    final entry = add('Account', 'https://login.example.com');
    await picker(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(sent.single.arguments, {
      'username': 'synthetic',
      'login': autofillLoginHash(entry, loginKey),
      'account': AndroidAutofillRequest.accountHash(
        entry,
        loginKey,
        'synthetic',
      ),
    });
  });

  testWidgets(
    'a linked second screen resumes after unlock without a username',
    (
      tester,
    ) async {
      final entry = add('Account', 'https://different.example.org');
      request(
        popupUsername: false,
        tapped: entry,
        old: false,
        account: AndroidAutofillRequest.accountHash(
          entry,
          loginKey,
          'synthetic',
        ),
      );
      await picker(tester);
      expect(sent.single.arguments, {
        'password': 'dummy',
        'continuation': true,
      });
    },
  );

  testWidgets('a changed destination cancels continuation after unlock', (
    tester,
  ) async {
    final entry = add('Account', 'https://login.example.com');
    final account = AndroidAutofillRequest.accountHash(
      entry,
      loginKey,
      'synthetic',
    );
    request(popupUsername: false, tapped: entry, old: false, account: account);
    entry.setString(KdbxKeyCommon.URL, PlainValue('https://changed.example'));
    await picker(tester);
    expect(sent, isEmpty);
    expect(find.text('Account'), findsOneWidget);
  });

  testWidgets('an old suggestion asks for its login after unlock', (
    tester,
  ) async {
    final loc = AppLocalizationsEn();
    add('Other', 'https://login.example.com');
    final entry = add('Account', 'https://login.example.com');
    request(popupUsername: true, tapped: entry);
    await picker(tester);
    // An exact website fills without a question only from a new suggestion.
    expect(sent, isEmpty);
    expect(find.text(loc.autofillOldWarning), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Account'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(find.byType(PasswordEntryTile), findsNWidgets(2));
    // The list behind it belongs to the same old suggestion.
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(find.text(loc.autofillOldWarning), findsOneWidget);
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent.single.method, 'fill');
  });

  testWidgets('an old suggestion of an app keeps the usual warning', (
    tester,
  ) async {
    const link = 'androidapp://app.example.reader';
    final entry = add('Account', link);
    request(
      package: 'app.example.reader',
      trusted: false,
      claims: [],
      popupUsername: true,
      tapped: entry,
    );
    await picker(tester);
    expect(find.text(AppLocalizationsEn().autofillWarning), findsOneWidget);
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent.single.arguments, {
      'username': 'synthetic',
      'password': 'dummy',
    });
  });

  void appRequest(Map<String, Object> permission, {KdbxEntry? tapped}) =>
      request(
        package: 'app.example.reader',
        trusted: false,
        claims: [],
        popupUsername: true,
        appName: 'Reader',
        permission: permission,
        tapped: tapped,
      );

  testWidgets('an allowed login fills after an unlock without a question', (
    tester,
  ) async {
    final entry = add('Account');
    add('Other');
    appRequest(permission(allowed: [entry]));
    await picker(tester);
    // It counts as a match, although nothing links it to the app.
    expect(find.byType(PasswordEntryTile), findsOneWidget);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(sent.single.arguments, {
      'username': 'synthetic',
      'password': 'dummy',
      // The native side checks the certificate again.
      'allowed': permit(entry),
    });
  });

  testWidgets('after an unlock, a field for a code gets only the code', (
    tester,
  ) async {
    final loc = AppLocalizationsEn();
    const link = 'androidapp://app.example.reader';
    final entry = addToken('Token', link);
    add('Password', link);
    void ask({List<KdbxEntry> allowed = const [], List<KdbxEntry>? unasked}) =>
        request(
          package: 'app.example.reader',
          trusted: false,
          claims: [],
          popupUsername: false,
          forCode: true,
          permission: permission(
            allowed: allowed,
            unasked: unasked,
            offered: false,
          ),
        );
    final start = clock.now();
    ask(allowed: [entry], unasked: []);
    await picker(tester);
    expect(find.byType(PasswordEntryTile), findsOneWidget);
    await tester.tap(find.text('Token'));
    await tester.pumpAndSettle();
    expect(find.text(loc.autofillConfirmCodeTitle), findsOneWidget);
    expect(find.text(loc.autofillCodeWarning), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(sent, isEmpty);
    await tester.tap(find.text(loc.autofillConfirmOnce));
    await tester.pumpAndSettle();
    expect(sent.single.arguments, currentCode(entry, start));

    sent.clear();
    ask(allowed: [entry]);
    await tester.pumpWidget(const SizedBox());
    await picker(tester);
    await tester.tap(find.text('Token'));
    await tester.pumpAndSettle();
    expect(sent.single.arguments, currentCode(entry, start, permit(entry)));
  });

  testWidgets('always allow is off, and only sent after sharing', (
    tester,
  ) async {
    final loc = AppLocalizationsEn();
    final entry = add('Account');
    appRequest(permission());
    await picker(tester);
    for (final accept in [false, true]) {
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      expect(find.text('Reader'), findsOneWidget);
      expect(find.text('app.example.reader'), findsOneWidget);
      final box = find.byType(CheckboxListTile);
      expect(tester.widget<CheckboxListTile>(box).value, isFalse);
      expect(find.text(loc.autofillConfirmOnce), findsOneWidget);
      await tester.ensureVisible(box);
      await tester.tap(find.text('Always allow in Reader'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(
        find.text(accept ? loc.autofillShareAlways : loc.cancel),
      );
      await tester.pumpAndSettle();
    }
    expect(sent.single.arguments, {
      'username': 'synthetic',
      'password': 'dummy',
      'always': permit(entry),
    });
  });

  testWidgets('an app with another certificate asks with a warning', (
    tester,
  ) async {
    add('Account', 'androidapp://app.example.reader');
    appRequest(permission(changed: true));
    await picker(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(
      find.text(AppLocalizationsEn().autofillChangedWarning),
      findsOneWidget,
    );
    expect(find.byType(CheckboxListTile), findsOneWidget);
    expect(sent, isEmpty);
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent.single.arguments, {
      'username': 'synthetic',
      'password': 'dummy',
    });
  });

  testWidgets('an old suggestion asks although its login is allowed', (
    tester,
  ) async {
    final entry = add('Account');
    appRequest(permission(allowed: [entry]), tapped: entry);
    await picker(tester);
    expect(sent, isEmpty);
    expect(find.text(AppLocalizationsEn().autofillOldWarning), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent.single.arguments, {
      'username': 'synthetic',
      'password': 'dummy',
    });
  });

  testWidgets('an old search asks after an unlock too', (tester) async {
    final entry = add('Account');
    request(
      package: 'app.example.reader',
      trusted: false,
      claims: [],
      popupUsername: true,
      permission: permission(allowed: [entry]),
      old: true,
    );
    await picker(tester);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.text(AppLocalizationsEn().autofillOldWarning), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('an app that cannot be recognized has no checkbox', (
    tester,
  ) async {
    add('Account');
    appRequest(permission(offered: false));
    await picker(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('a login without an id has no checkbox', (tester) async {
    add('Account').node.getElement('UUID')!.children.clear();
    appRequest(permission());
    await picker(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent.single.arguments, {
      'username': 'synthetic',
      'password': 'dummy',
    });
  });

  testWidgets('a website cannot be added after an unlock', (tester) async {
    add('Account');
    request(popupUsername: true, permission: permission());
    await picker(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('a fill refused by the native side is no submission', (
    tester,
  ) async {
    final entry = add('Account');
    request(
      package: 'app.example.reader',
      trusted: false,
      claims: [],
      popupUsername: true,
      permission: permission(allowed: [entry]),
      accepted: false,
    );
    await picker(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(analytics.outcomes, [AutofillOutcome.unavailable]);
  });

  testWidgets('an old suggestion without its login shows the list', (
    tester,
  ) async {
    final moved = add('Moved', 'https://other.example.com');
    request(popupUsername: true, tapped: moved);
    await picker(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Moved'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('an old suggestion never leaves an excluded vault', (
    tester,
  ) async {
    final entry = add('Account', 'https://login.example.com');
    request(popupUsername: true, tapped: entry);
    await picker(tester, enabled: false);
    expect(find.byType(AlertDialog), findsNothing);
    expect(sent, isEmpty);
  });

  testWidgets('an old suggestion ignores the recycle bin', (tester) async {
    final entry = add('Account', 'https://login.example.com');
    request(popupUsername: true, tapped: entry);
    file.deleteEntry(entry);
    await picker(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(sent, isEmpty);
  });

  testWidgets('an old suggestion fills nothing after an edit', (tester) async {
    final entry = add('Account', 'https://login.example.com');
    entry.times.lastModificationTime.set(DateTime.utc(2025));
    request(popupUsername: true, tapped: entry);
    await picker(tester);
    entry.setString(
      KdbxKeyCommon.PASSWORD,
      ProtectedValue.fromString('changed'),
    );
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
  });

  test('the hash of a login depends on the key and the login', () {
    final entry = add('Account');
    final hash = autofillLoginHash(entry, loginKey);
    expect(autofillLoginHash(entry, loginKey), hash);
    expect(
      autofillLoginHash(entry, Uint8List(32)..first = 1),
      isNot(hash),
    );
    expect(autofillLoginHash(add('Account'), loginKey), isNot(hash));
  });

  testWidgets('a refresh rebuilds Android URL matches', (tester) async {
    request();
    final removed = add('Obsolete', 'https://login.example.com');
    add('Current', 'https://login.example.com');
    add('Unrelated');
    await picker(tester);
    expect(find.byType(PasswordEntryTile), findsNWidgets(2));
    await refreshWithout(tester, removed);
    expect(find.byType(PasswordEntryTile), findsOneWidget);
    expect(find.text('Current'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('a refresh removes deleted entries from manual search', (
    tester,
  ) async {
    request();
    final removed = add('Account old');
    add('Account new');
    add('Unrelated');
    await picker(tester);
    await tester.tap(find.byIcon(AppIcons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Account');
    await tester.pumpAndSettle();
    expect(find.byType(PasswordEntryTile), findsNWidgets(2));
    await refreshWithout(tester, removed);
    expect(find.byType(PasswordEntryTile), findsOneWidget);
    expect(find.text('Account old'), findsNothing);
    expect(sent, isEmpty);
  });

  testWidgets(
    'a refresh during confirmation prevents filling a deleted entry',
    (tester) async {
      request(trusted: false);
      final removed = add('Account', 'https://login.example.com');
      add('Other');
      await picker(tester);
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      expect(find.text('Share once'), findsOneWidget);
      await refreshWithout(tester, removed);
      await tester.tap(find.text('Share once'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
    },
  );

  testWidgets(
    'unverified claim neither ranks nor searches, even for an exact URL',
    (tester) async {
      request(package: 'app.example.reader', trusted: false);
      add('Other');
      add('Account', 'https://login.example.com/');
      await picker(tester);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
      expect(find.byType(PasswordEntryTile), findsNWidgets(2));
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      expect(find.text('app.example.reader'), findsOneWidget);
      expect(find.text('https://login.example.com'), findsNWidgets(2));
      expect(sent, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share once'));
      await tester.pumpAndSettle();
      expect(analytics.outcomes, [
        AutofillOutcome.cancelled,
        AutofillOutcome.submitted,
      ]);
      expect(sent.single.arguments, {
        'label': 'Account',
        'username': 'synthetic',
        'password': 'dummy',
      });
    },
  );

  testWidgets('verified browser ranks extra URLs and fills exact HTTPS once', (
    tester,
  ) async {
    request();
    add('Browser', 'androidapp://com.android.chrome');
    add('Other');
    add('Account', 'https://elsewhere.test').setString(
      KdbxKey('KP2A_URL_1'),
      PlainValue('https://login.example.com/login'),
    );
    await picker(tester);
    expect(find.byType(PasswordEntryTile), findsOneWidget);
    expect(sent, isEmpty);
    await tester.tap(find.byType(PasswordEntryTile));
    await tester.tap(find.byType(PasswordEntryTile));
    await tester.pumpAndSettle();
    expect(sent.single.arguments, containsPair('label', 'Account'));
    expect(analytics.outcomes, [AutofillOutcome.submitted]);
  });

  testWidgets('a declined dataset is not a submission', (tester) async {
    request();
    messenger.setMockMethodCallHandler(service, (call) async => false);
    add('Account', 'https://login.example.com');
    await picker(tester);
    await tester.tap(find.byType(PasswordEntryTile));
    await tester.pumpAndSettle();
    expect(analytics.outcomes, [AutofillOutcome.unavailable]);
  });

  testWidgets(
    'manual search after no URL match requires consent and redacts URLs',
    (tester) async {
      request();
      add(
        'login.example.com',
        'https://user:secret@other.test/path?token=hidden',
      );
      add('Other');
      await picker(tester);
      expect(find.byType(PasswordEntryTile), findsNWidgets(2));
      await tester.tap(find.byIcon(AppIcons.search));
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'login');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PasswordEntryTile));
      await tester.pumpAndSettle();
      expect(find.text('com.android.chrome'), findsOneWidget);
      expect(find.text('https://login.example.com'), findsOneWidget);
      expect(find.text('https://other.test'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('secret'),
        ),
        findsNothing,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
    },
  );

  testWidgets(
    'native app ranks only its explicit package and asks before sharing',
    (tester) async {
      request(package: 'app.example.reader', trusted: false, claims: []);
      add('Web', 'https://app.example.reader');
      add('Native', 'androidapp://app.example.reader');
      await picker(tester);
      await tester.tap(find.byType(PasswordEntryTile));
      await tester.pumpAndSettle();
      expect(find.text('androidapp://app.example.reader'), findsOneWidget);
      expect(find.text('Unknown or unavailable'), findsOneWidget);
      expect(sent, isEmpty);
    },
  );

  testWidgets('a browser claim cannot cover fields outside its document', (
    tester,
  ) async {
    request(covered: false);
    add('Account', 'https://login.example.com');
    add('Other');
    await picker(tester);
    expect(find.byType(PasswordEntryTile), findsNWidgets(2));
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Share once'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('a saved non-default port requires confirmation', (tester) async {
    request();
    add('Account', 'https://login.example.com:8443/path');
    await picker(tester);
    await tester.tap(find.byType(PasswordEntryTile));
    await tester.pumpAndSettle();
    expect(find.text('https://login.example.com:8443'), findsOneWidget);
    expect(find.text('Share once'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('related host can rank but does not authorize a fill', (
    tester,
  ) async {
    request();
    add('Related', 'https://accounts.example.com');
    add('Other');
    await picker(tester);
    await tester.tap(find.byType(PasswordEntryTile));
    await tester.pumpAndSettle();
    expect(find.text('https://accounts.example.com'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('unknown app and multiple claims never authorize a manual pick', (
    tester,
  ) async {
    request(
      package: null,
      claims: [
        site,
        {...site, 'domain': 'other.test'},
      ],
    );
    add('No URL');
    await picker(tester);
    await tester.tap(find.byType(PasswordEntryTile));
    await tester.pumpAndSettle();
    expect(find.text('Unknown or unavailable'), findsNWidgets(2));
    expect(
      find.text('https://login.example.com\nhttps://other.test'),
      findsOneWidget,
    );
    expect(sent, isEmpty);
  });

  testWidgets('scheme missing and destination changed during confirmation', (
    tester,
  ) async {
    request(
      claims: [
        {...site, 'scheme': null},
      ],
    );
    final entry = add('Account', 'https://login.example.com');
    await picker(tester);
    await tester.tap(find.byType(PasswordEntryTile));
    await tester.pumpAndSettle();
    expect(find.text('Share once'), findsOneWidget);
    entry.setString(KdbxKeyCommon.URL, PlainValue('https://other.test'));
    await tester.tap(find.text('Share once'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(analytics.outcomes, [AutofillOutcome.unavailable]);
  });

  testWidgets(
    'a claim without a scheme asks even when the saved host is bare',
    (
      tester,
    ) async {
      request(
        claims: [
          {...site, 'scheme': null},
        ],
      );
      add('Account', 'login.example.com');
      await picker(tester);
      expect(find.byType(PasswordEntryTile), findsOneWidget);
      await tester.tap(find.byType(PasswordEntryTile));
      await tester.pumpAndSettle();
      expect(find.text('Share once'), findsOneWidget);
      expect(find.text('login.example.com'), findsNWidgets(2));
      expect(sent, isEmpty);
    },
  );

  testWidgets('missing private activity cannot return credentials', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(identity, null);
    add('Account');
    await picker(tester);
    await tester.tap(find.byType(PasswordEntryTile));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
  });

  test(
    'missing, insecure and ambiguous identities cannot select a site',
    () async {
      request(package: null);
      expect((await AndroidAutofillRequest.load())!.matchTarget, isNull);
      for (final claims in <List<Map<String, String?>>>[
        [],
        [
          site,
          {...site, 'domain': 'other.test'},
        ],
        [
          site,
          {...site, 'scheme': 'http'},
        ],
        [
          site,
          {...site, 'domain': ''},
        ],
        [
          {...site, 'domain': 'login.example.com\nother.test'},
        ],
        [
          {...site, 'scheme': 'http'},
        ],
      ]) {
        request(claims: claims);
        expect((await AndroidAutofillRequest.load())!.matchTarget, isNull);
      }
    },
  );
}
