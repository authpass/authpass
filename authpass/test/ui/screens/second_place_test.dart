import 'dart:async';
import 'dart:io' as io;

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/screens/new_vault_place_screen.dart';
import 'package:authpass/ui/screens/paper/paper_screen.dart';
import 'package:authpass/ui/screens/paper/paper_sheet.dart';
import 'package:authpass/ui/screens/second_place_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/settings/setup_settings.dart';
import 'package:authpass/ui/widgets/setup_card.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart' show FileInfo;
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';
import '../../util/test_util.dart';

const _pathChannel = MethodChannel('plugins.flutter.io/path_provider');

/// The account: somebody has to open the link in their email.
class _Account extends FakeMailCloud {
  _Account() : super(available: true);

  @override
  TokenStatus tokenStatus = TokenStatus.none;

  @override
  DateTime? tokenCreatedAt;

  @override
  Object? signInMarker;

  final sentTo = <String>[];
  bool linkWasOpened = false;
  int cleared = 0;

  @override
  Future<void> authenticate(String email) async {
    if (offline) {
      throw StateError('offline');
    }
    if (refusal case final refusal?) {
      throw refusal;
    }
    await gate?.future;
    sentTo.add(email);
    pendingEmail = email;
    tokenStatus = TokenStatus.created;
    tokenCreatedAt = clock.now();
  }

  EmailRefusedException? refusal;

  /// Holds back the email until it completes.
  Completer<void>? gate;

  @override
  Future<void> cancelSignIn() async {
    tokenStatus = TokenStatus.none;
    pendingEmail = null;
  }

  @override
  Future<bool> checkConfirmed() async {
    if (offline) {
      throw StateError('offline');
    }
    if (linkWasOpened) {
      tokenStatus = TokenStatus.confirmed;
    }
    return linkWasOpened;
  }

  @override
  Future<void> clearToken() async {
    cleared++;
    tokenStatus = TokenStatus.none;
  }
}

class _Storage extends Fake implements AuthPassCloudProvider {
  @override
  Object? get signInMarker => null;

  Object? error;

  /// Holds back saving until it completes.
  Completer<void>? gate;
  int saves = 0;
  Uint8List? stored;
  String? name;

  /// The vaults of the account, with what is in them.
  final vaults = <FileInfo, Uint8List>{};
  Object? listError;
  Completer<void>? listGate;
  bool refusesNew = false;

  /// The answer to the next save gets lost.
  bool losesAnswer = false;

  /// What was written to a vault which was there.
  String? savedTo;

  void add(String name, Uint8List content, {DateTime? changedAt}) {
    final time = changedAt ?? DateTime.utc(2026, 12, 1, 11);
    vaults[FileInfo(
          fileToken: 'there ${vaults.length}',
          versionToken: '1',
          name: name,
          createdAt: time,
          updatedAt: time,
          size: content.length,
          readOnly: false,
        )] =
        content;
  }

  int loads = 0;

  @override
  Future<List<FileInfo>> listVaults() async {
    await listGate?.future;
    return listError == null ? vaults.keys.toList() : throw listError!;
  }

  Future<String?> accountName = Future.value();

  @override
  String get id => 'AuthPassCloudProvider';

  @override
  String get type => id;

  @override
  String get displayName => 'AuthPass Cloud';

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.authPass;

  @override
  final PathUtil pathUtil = TestPathUtil();

  @override
  String displayPath(Map<String, String?> fileInfo) => fileInfo['name']!;

  @override
  String displayNameFromPath(Map<String, String?> fileInfo) =>
      fileInfo['name']!;

  @override
  Future<String?> loadAccountName() => accountName;

  @override
  Future<FileSource> createEntity(
    CloudStorageSelectorSaveResult saveAs,
    Uint8List bytes,
  ) async {
    saves++;
    await gate?.future;
    if (error case final error?) {
      throw error;
    }
    if (refusesNew) {
      throw StateError('synthetic');
    }
    stored = bytes;
    name = saveAs.fileName;
    if (losesAnswer) {
      losesAnswer = false;
      add(saveAs.fileName, bytes, changedAt: clock.now());
      throw StateError('synthetic');
    }
    return FileSourceCloudStorage(
      provider: this,
      fileInfo: {'id': 'remote', 'name': name},
      uuid: 'cloud',
      databaseName: 'Personal',
      initialCachedContent: FileContent(bytes, {'version': '1'}),
    );
  }

  @override
  bool refusesOutdatedWrite(Map<String, dynamic>? metadata) => true;

  @override
  Future<Map<String, dynamic>> saveFile(
    Map<String, String?> fileInfo,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    savedTo = fileInfo['id'];
    stored = bytes;
    return {'version': '1'};
  }

  @override
  Future<FileContent> loadFile(Map<String, String?> fileInfo) async {
    if (error != null) {
      throw LoadFileException('offline');
    }
    loads++;
    for (final MapEntry(:key, :value) in vaults.entries) {
      if (key.fileToken == fileInfo['id'] && savedTo != key.fileToken) {
        return FileContent(value, {'version': '1'});
      }
    }
    return FileContent(stored!, {'version': '1'});
  }
}

/// A cloud where the name of the account isn't enough to get into it.
class _OtherStorage extends Fake implements CloudStorageProvider {
  @override
  Object? get signInMarker => null;

  @override
  String get id => 'WebDAV';

  @override
  String get type => id;

  @override
  FileSourceIcon get displayIcon => FileSourceIcon.webDav;

  @override
  String get displayName => 'WebDAV';

  @override
  Future<String?> loadAccountName() async => 'alex';
}

void main() {
  final loc = AppLocalizationsEn();
  final start = DateTime.utc(2026, 12, 1, 12);
  const device = 'other';

  late io.Directory documents;
  late io.File local;
  late KdbxBloc bloc;
  late FileSourceLocal source;
  late _Account account;
  late _Storage storage;
  late FakeAnalytics analytics;
  late DateTime now;

  setUp(() {
    documents = io.Directory.systemTemp.createTempSync('second_place');
    addTearDown(() => documents.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathChannel, (_) async => documents.path);
    account = _Account();
    storage = _Storage();
    now = start;
  });

  FakeAppDataBloc appData() => bloc.appDataBloc as FakeAppDataBloc;
  VaultSetup setup([String uuid = 'cloud']) =>
      appData().appData.recentFileByUuid(uuid)!.setup!;

  Future<void> atTime(Future<void> Function() body) =>
      withClock(Clock(() => now), body);

  /// A vault which was created here, with its first login.
  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    bool inOwnFolder = true,
    String subfolder = '',
    bool isFirst = true,
    int entries = 1,
    void Function(VaultSetupBuilder b)? updates,
    double textScale = 1,
    Locale? locale,
    ThemeData? theme,
    Set<CloudStorageProvider> others = const {},
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Personal');
      for (var i = 0; i < entries; i++) {
        file.body.rootGroup.addEntry(
          KdbxEntry.create(file, file.body.rootGroup)
            ..setString(KdbxKeyCommon.TITLE, PlainValue('Bakery')),
        );
      }
      // The folder of the app has a part of its own in tests.
      final folder = inOwnFolder
          ? documents
          : io.Directory.systemTemp.createTempSync('elsewhere');
      if (!inOwnFolder) {
        addTearDown(() => folder.deleteSync(recursive: true));
      }
      local = io.File('${folder.path}/${subfolder}Personal.kdbx')
        ..createSync(recursive: true)
        ..writeAsBytesSync(await file.save());
      source = FileSourceLocal(
        fs.file(local.path),
        uuid: 'local',
        databaseName: 'Personal',
      );
      final harness = await UpgradeHarness.create(
        UpgradeFileSource(Uint8List(0)),
      );
      bloc = harness.bloc;
      await bloc.openFile(source, kdbx3FixtureCredentials()).last;
    });
    appData().appData = AppData(
      (b) => b
        ..fetchWebsiteIcons = false
        ..previousFiles.add(
          OpenedFile((b) {
            b
              ..uuid = 'local'
              ..sourceType = OpenedFilesSourceType.Local
              ..sourcePath = local.path
              ..name = 'Personal';
            b.setup
              ..createdAt = start
              ..isFirst = isFirst
              ..fileName = 'Personal.kdbx';
            updates?.call(b.setup);
          }),
        ),
    );
    analytics = FakeAnalytics(enabled: true);
    await pumpMainApp(
      tester,
      bloc,
      analytics: analytics,
      liveAppData: true,
      cloud: account,
      storages: {storage, ...others},
      theme: theme,
      locale: locale,
      textScaler: TextScaler.linear(textScale),
    );
  }

  /// A page can have progress which never settles.
  Future<void> move(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await move(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) =>
      tap(tester, find.text(text));

  /// Saving encrypts, which takes real time.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 500 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(finder, findsOneWidget);
    await move(tester);
  }

  Future<void> sendLink(WidgetTester tester) async {
    await tapText(tester, loc.setupPlaceAction);
    expect(find.text(loc.placeTitle(device)), findsOneWidget);
    await tapText(tester, loc.placeUseCloud);
    await tester.enterText(find.byType(TextFormField), 'alex@example.com ');
    await tapText(tester, loc.cloudEmailSend);
  }

  testWidgets('carries on by itself once the link was opened', (tester) async {
    await atTime(() async {
      await show(tester);
      await sendLink(tester);
      expect(account.sentTo, ['alex@example.com']);
      expect(setup('local').cloudLinkSentAt, start);
      expect(
        find.text(loc.cloudLinkLead('alex@example.com')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(loc.cloudLinkTitle), findsOneWidget);

      // It can't ask right now, but that is no reason to stop.
      account.offline = true;
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
      account
        ..offline = false
        ..linkWasOpened = true;
      await tester.pump(const Duration(seconds: 3));
      await waitFor(tester, find.text(loc.placeCompleteTitle));

      expect(storage.name, 'Personal.kdbx');
      final opened = bloc.openedFiles.values.single;
      expect(opened.fileSource, isA<FileSourceCloudStorage>());
      expect(setup().done, containsAll(<String>['login', 'place']));
      expect(
        find.text(loc.placeCompleteLead('AuthPass Cloud')),
        findsOneWidget,
      );
      expect(
        tester.widget<KeyLogo>(find.byType(KeyLogo).last).parts,
        KeyLogo.allParts,
      );
      expect(
        analytics.onboarding,
        containsAllInOrder(<Object>[
          (OnboardingStep.placeChoice, OnboardingOutcome.seen),
          (OnboardingStep.placeChoice, OnboardingOutcome.cloud),
          (OnboardingStep.cloudEmail, OnboardingOutcome.seen),
          (OnboardingStep.cloudEmail, OnboardingOutcome.done),
          (OnboardingStep.cloudLink, OnboardingOutcome.seen),
          (OnboardingStep.cloudLink, OnboardingOutcome.done),
          (OnboardingStep.placeSaved, OnboardingOutcome.cloud),
        ]),
      );

      // Then the sheet, which names the place.
      await tapText(tester, loc.placeDone);
      expect(find.byType(SecondPlaceScreen), findsNothing);
      expect(find.text(loc.setupPaperTitle), findsOneWidget);
    });
  });

  group('right after creating a vault', () {
    final page = find.byType(NewVaultPlaceScreen);

    Future<void> showPlaces(
      WidgetTester tester, {
      Size size = const Size(400, 900),
      double textScale = 1,
      Locale? locale,
    }) async {
      await show(
        tester,
        entries: 0,
        size: size,
        textScale: textScale,
        locale: locale,
        others: {_OtherStorage()},
      );
      final progress = SetupProgress.of(
        bloc.openedFiles.values.single,
        appData().appData,
        autofillOn: null,
      )!;
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(NewVaultPlaceScreen.route(progress)),
      );
      await move(tester);
    }

    for (final (kind, size) in const [
      ('phone', Size(400, 900)),
      ('desktop', Size(1200, 900)),
    ]) {
      testWidgets('AuthPass Cloud is the first place on a $kind', (
        tester,
      ) async {
        await atTime(() async {
          await showPlaces(tester, size: size);
          final places = [
            loc.newVaultPlaceCloud(device),
            loc.newVaultPlaceHere(device),
            loc.newVaultPlaceOther(device),
          ].map((name) => tester.getTopLeft(find.text(name)).dy).toList();
          expect(places, [...places]..sort());
          expect(find.text('WebDAV'), findsOneWidget);
        });
      });
    }

    testWidgets('AuthPass Cloud asks for the address, then it is done', (
      tester,
    ) async {
      await atTime(() async {
        await showPlaces(tester);
        await tapText(tester, loc.newVaultPlaceCloud(device));
        expect(find.text(loc.cloudEmailTitle), findsOneWidget);
        // Somebody can still choose something else.
        await tester.binding.handlePopRoute();
        await move(tester);
        expect(find.byType(SecondPlaceScreen), findsNothing);
        expect(find.text(loc.newVaultPlaceTitle), findsOneWidget);

        await tapText(tester, loc.newVaultPlaceCloud(device));
        await tester.enterText(find.byType(TextFormField), 'alex@example.com');
        await tapText(tester, loc.cloudEmailSend);
        account.linkWasOpened = true;
        await tester.pump(const Duration(seconds: 3));
        await waitFor(tester, find.text(loc.placeSavedTitle('AuthPass Cloud')));
        await tapText(tester, loc.placeDone);
        expect(find.byType(SecondPlaceScreen), findsNothing);
        expect(page, findsNothing);
        expect(find.text(loc.setupLoginTitle), findsOneWidget);
        expect(
          analytics.onboarding,
          containsAllInOrder(<Object>[
            (OnboardingStep.newVaultPlace, OnboardingOutcome.seen),
            (OnboardingStep.newVaultPlace, OnboardingOutcome.cloud),
            (OnboardingStep.cloudEmail, OnboardingOutcome.seen),
            (OnboardingStep.placeSaved, OnboardingOutcome.cloud),
          ]),
        );
        expect(
          analytics.onboarding,
          isNot(
            contains((OnboardingStep.newVaultPlace, OnboardingOutcome.back)),
          ),
        );
      });
    });

    testWidgets('saves at once for who is signed in', (tester) async {
      await atTime(() async {
        account.tokenStatus = TokenStatus.confirmed;
        await showPlaces(tester);
        await tapText(tester, loc.newVaultPlaceCloud(device));
        await waitFor(tester, find.text(loc.placeSavedTitle('AuthPass Cloud')));
        expect(storage.name, 'Personal.kdbx');
      });
    });

    testWidgets('is answered once saving has started', (tester) async {
      await atTime(() async {
        account.tokenStatus = TokenStatus.confirmed;
        final gate = storage.gate = Completer<void>();
        await showPlaces(tester);
        await tapText(tester, loc.newVaultPlaceCloud(device));
        expect(find.text(loc.placeSaving), findsOneWidget);
        await tester.binding.handlePopRoute();
        await move(tester);
        expect(find.byType(SecondPlaceScreen), findsNothing);
        expect(page, findsNothing);
        gate.complete();
        await waitFor(tester, find.text(loc.placeSavedTitle('AuthPass Cloud')));
        expect(
          analytics.onboarding.where(
            (event) => event.$1 == OnboardingStep.newVaultPlace,
          ),
          [
            (OnboardingStep.newVaultPlace, OnboardingOutcome.seen),
            (OnboardingStep.newVaultPlace, OnboardingOutcome.cloud),
          ],
        );
      });
    });

    testWidgets('another cloud leads to the list of them', (tester) async {
      await atTime(() async {
        await showPlaces(tester);
        await tapText(tester, loc.newVaultPlaceOther(device));
        expect(find.text(loc.placeCopy), findsOneWidget);
        expect(find.text('WebDAV'), findsOneWidget);
      });
    });

    testWidgets('who asked for a link can still keep it only here', (
      tester,
    ) async {
      await atTime(() async {
        await showPlaces(tester);
        await tapText(tester, loc.newVaultPlaceCloud(device));
        await tester.enterText(find.byType(TextFormField), 'alex@example.com');
        await tapText(tester, loc.cloudEmailSend);
        expect(setup('local').cloudLinkSentAt, start);
        await tester.binding.handlePopRoute();
        await move(tester);
        expect(find.text(loc.newVaultPlaceTitle), findsOneWidget);
        await tapText(tester, loc.newVaultPlaceHere(device));
        expect(page, findsNothing);
        expect(setup('local').cloudLinkSentAt, isNull);
        // The second place is not the next thing to do any more.
        expect(find.text(loc.setupLoginTitle), findsOneWidget);
        expect(
          analytics.onboarding.where(
            (event) =>
                event.$1 == OnboardingStep.newVaultPlace ||
                event.$1 == OnboardingStep.cloudEmail ||
                event.$1 == OnboardingStep.cloudLink,
          ),
          [
            (OnboardingStep.newVaultPlace, OnboardingOutcome.seen),
            (OnboardingStep.newVaultPlace, OnboardingOutcome.cloud),
            (OnboardingStep.cloudEmail, OnboardingOutcome.seen),
            (OnboardingStep.cloudEmail, OnboardingOutcome.done),
            (OnboardingStep.cloudLink, OnboardingOutcome.seen),
            (OnboardingStep.cloudLink, OnboardingOutcome.back),
            (OnboardingStep.newVaultPlace, OnboardingOutcome.seen),
            (OnboardingStep.newVaultPlace, OnboardingOutcome.later),
          ],
        );
      });
    });

    testWidgets('going back also keeps it only here', (tester) async {
      await atTime(() async {
        await showPlaces(tester);
        await tapText(tester, loc.newVaultPlaceCloud(device));
        await tester.enterText(find.byType(TextFormField), 'alex@example.com');
        await tapText(tester, loc.cloudEmailSend);
        expect(setup('local').cloudLinkSentAt, start);
        for (var i = 0; i < 2; i++) {
          await tester.binding.handlePopRoute();
          await move(tester);
        }
        expect(page, findsNothing);
        expect(setup('local').cloudLinkSentAt, isNull);
        expect(
          analytics.onboarding,
          contains((OnboardingStep.newVaultPlace, OnboardingOutcome.back)),
        );
      });
    });

    testWidgets('is not counted again when locking removes it', (tester) async {
      await atTime(() async {
        await showPlaces(tester);
        await tapText(tester, loc.newVaultPlaceCloud(device));
        unawaited(
          Navigator.of(
            tester.element(find.byType(SecondPlaceScreen)),
          ).pushAndRemoveUntil(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/locked'),
              builder: (_) => const Scaffold(),
            ),
            (_) => false,
          ),
        );
        await move(tester);
        expect(page, findsNothing);
        expect(
          analytics.onboarding.where(
            (event) => event.$1 == OnboardingStep.newVaultPlace,
          ),
          [
            (OnboardingStep.newVaultPlace, OnboardingOutcome.seen),
            (OnboardingStep.newVaultPlace, OnboardingOutcome.cloud),
          ],
        );
      });
    });

    for (final (kind, size, scale, locale) in [
      ('on a small phone', const Size(320, 568), 1.0, null),
      ('with large text', const Size(320, 568), 3.0, null),
      ('with large text on a desktop', const Size(1200, 900), 3.0, null),
      ('from right to left', const Size(400, 900), 1.0, const Locale('ar')),
    ]) {
      testWidgets('fits $kind', (tester) async {
        await atTime(() async {
          await showPlaces(
            tester,
            size: size,
            textScale: scale,
            locale: locale,
          );
          expect(page, findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      });
    }
  });

  group('the file which is left behind', () {
    Future<void> moveToCloud(
      WidgetTester tester, {
      bool inOwnFolder = true,
      String subfolder = '',
      void Function(VaultSetupBuilder b)? updates,
    }) async {
      account.tokenStatus = TokenStatus.confirmed;
      await show(
        tester,
        inOwnFolder: inOwnFolder,
        subfolder: subfolder,
        updates: updates,
      );
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.placeUseCloud);
      await waitFor(tester, find.text(loc.placeCompleteTitle));
    }

    testWidgets('can go, but only if the vault arrived', (tester) async {
      await atTime(() async {
        await moveToCloud(tester);
        expect(local.existsSync(), isTrue);

        storage.error = StateError('offline');
        await tapText(tester, loc.placeOldRemove);
        await waitFor(tester, find.text(loc.placeOldFailed('AuthPass Cloud')));
        expect(local.existsSync(), isTrue);

        storage.error = null;
        final arrived = storage.stored!;
        storage.stored = Uint8List.fromList([1, 2, 3]);
        await tapText(tester, loc.placeOldRemove);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await move(tester);
        expect(local.existsSync(), isTrue);

        storage.stored = arrived;
        await tapText(tester, loc.placeOldRemove);
        await waitFor(tester, find.text(loc.placeOldRemoved));
        expect(local.existsSync(), isFalse);
        expect(appData().appData.recentFileByUuid('local'), isNull);
        expect(setup().isFirst, isTrue);
      });
    });

    testWidgets('stays if something was written to it since', (tester) async {
      await atTime(() async {
        await moveToCloud(tester);
        local.writeAsBytesSync([1, 2, 3]);
        await tapText(tester, loc.placeOldRemove);
        await waitFor(tester, find.text(loc.placeOldFailed('AuthPass Cloud')));
        expect(local.existsSync(), isTrue);
      });
    });

    testWidgets('stays where somebody chose to have it', (tester) async {
      await atTime(() async {
        await moveToCloud(tester, inOwnFolder: false);
        expect(find.text(loc.placeOldRemove), findsNothing);
        expect(local.existsSync(), isTrue);
      });
    });

    // On some computers the folder is the one for all documents.
    testWidgets('stays in a folder somebody made there', (tester) async {
      await atTime(() async {
        await moveToCloud(tester, subfolder: 'Passwords/');
        expect(find.text(loc.placeOldRemove), findsNothing);
      });
    });

    testWidgets('stays if it is another file than at the start', (
      tester,
    ) async {
      await atTime(() async {
        await moveToCloud(tester, updates: (b) => b.fileName = 'First.kdbx');
        expect(find.text(loc.placeOldRemove), findsNothing);
      });
    });
  });

  group('if the account has a vault', () {
    /// Another one than the one on this device.
    Future<Uint8List> vault({Credentials? credentials}) => KdbxFormat()
        .create(credentials ?? kdbx3FixtureCredentials(), 'x')
        .save();

    Future<void> addOther(WidgetTester tester, String name) async {
      storage.add(name, (await tester.runAsync(vault))!);
    }

    Future<void> save(WidgetTester tester, {bool isFirst = true}) async {
      account.tokenStatus = TokenStatus.confirmed;
      await show(tester, isFirst: isFirst);
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.placeUseCloud);
    }

    final question = find.text(loc.placeExistsTitle(1));

    testWidgets('it can be kept next to the new one', (tester) async {
      await atTime(() async {
        await addOther(tester, 'Personal.kdbx');
        await save(tester);
        await waitFor(tester, question);
        expect(
          find.text(loc.placeExistsLead(1, 'alex@example.com')),
          findsOneWidget,
        );
        expect(find.text('Personal'), findsOneWidget);
        expect(
          find.text(loc.placeExistsNewName(1, 'Personal 2')),
          findsOneWidget,
        );
        expect(storage.saves, 0);
        expect(bloc.openedFiles.values.single.fileSource, source);

        await tapText(tester, loc.placeExistsKeep(1));
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.name, 'Personal 2.kdbx');
        final meta = bloc.openedFiles.values.single.kdbxFile.body.meta;
        expect(meta.databaseName.get(), 'Personal 2');
        expect(
          analytics.onboarding,
          containsAllInOrder(<Object>[
            (OnboardingStep.placeExists, OnboardingOutcome.seen),
            (OnboardingStep.placeExists, OnboardingOutcome.cloud),
            (OnboardingStep.placeSaved, OnboardingOutcome.cloud),
          ]),
        );
      });
    });

    testWidgets('it can be opened instead', (tester) async {
      await atTime(() async {
        await addOther(tester, 'Family.kdbx');
        await save(tester);
        await waitFor(tester, question);
        expect(find.textContaining('Personal'), findsNothing);
        await tapText(tester, loc.placeExistsOpen);
        final screen = tester.widget<CredentialsScreen>(
          find.byType(CredentialsScreen),
        );
        expect(screen.kdbxFilePath.displayName, 'Family');
        expect(storage.saves, 0);
        expect(setup('local').putOff, ['place']);
        expect(
          analytics.onboarding,
          contains((OnboardingStep.placeExists, OnboardingOutcome.done)),
        );
      });
    });

    testWidgets('several are a list', (tester) async {
      await atTime(() async {
        await addOther(tester, 'Personal.kdbx');
        await addOther(tester, 'personal 2.kdbx');
        await save(tester);
        await waitFor(tester, find.text(loc.placeExistsTitle(2)));
        expect(find.byType(SetupChoice), findsNWidgets(2));
        expect(find.text(loc.placeExistsOpen), findsNothing);
        await tapText(tester, loc.placeExistsKeep(2));
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.name, 'Personal 3.kdbx');
      });
    });

    testWidgets('a later vault is only asked about its own name', (
      tester,
    ) async {
      await atTime(() async {
        await addOther(tester, 'Family.kdbx');
        await save(tester, isFirst: false);
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.name, 'Personal.kdbx');
        expect(storage.loads, 0);
      });
    });

    testWidgets('a later vault with the same name is asked about', (
      tester,
    ) async {
      await atTime(() async {
        await addOther(tester, 'Family.kdbx');
        await addOther(tester, 'PERSONAL.kdbx');
        await save(tester, isFirst: false);
        await waitFor(tester, question);
        expect(find.text('PERSONAL'), findsOneWidget);
        expect(find.text('Family'), findsNothing);
      });
    });

    testWidgets('the same one goes on, with what both have', (tester) async {
      await atTime(() async {
        account.tokenStatus = TokenStatus.confirmed;
        await show(tester);
        await tester.runAsync(() async {
          final other = await KdbxFormat().read(
            local.readAsBytesSync(),
            kdbx3FixtureCredentials(),
          );
          other.body.rootGroup.addEntry(
            KdbxEntry.create(other, other.body.rootGroup)
              ..setString(KdbxKeyCommon.TITLE, PlainValue('Florist')),
          );
          storage.add('Personal.kdbx', await other.save());
        });
        final file = bloc.openedFiles.values.single.kdbxFile;
        file.body.rootGroup.addEntry(
          KdbxEntry.create(file, file.body.rootGroup)
            ..setString(KdbxKeyCommon.TITLE, PlainValue('Railway')),
        );
        await tapText(tester, loc.setupPlaceAction);
        await tapText(tester, loc.placeUseCloud);
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.saves, 0);
        expect(storage.savedTo, 'there 0');
        final stored = await tester.runAsync(
          () => KdbxFormat().read(storage.stored!, kdbx3FixtureCredentials()),
        );
        expect(
          stored!.body.rootGroup.getAllEntries().map((entry) => entry.label),
          unorderedEquals(['Bakery', 'Florist', 'Railway']),
        );
        expect(file.isDirty, isFalse);
        expect(
          bloc.openedFiles.values.single.fileSource,
          isA<FileSourceCloudStorage>(),
        );
      });
    });

    testWidgets('trying again finds the vault if the answer was lost', (
      tester,
    ) async {
      await atTime(() async {
        storage.losesAnswer = true;
        await save(tester);
        await waitFor(tester, find.text(loc.placeFailedTitle));
        await tapText(tester, loc.placeTryAgain);
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.saves, 1);
        expect(storage.savedTo, 'there 0');
      });
    });

    testWidgets('trying again finds a vault which got a number, too', (
      tester,
    ) async {
      await atTime(() async {
        await addOther(tester, 'Personal.kdbx');
        await save(tester, isFirst: false);
        await waitFor(tester, question);
        storage.losesAnswer = true;
        await tapText(tester, loc.placeExistsKeep(1));
        await waitFor(tester, find.text(loc.placeFailedTitle));
        await tapText(tester, loc.placeTryAgain);
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.saves, 1);
        expect(storage.savedTo, 'there 1');
      });
    });

    testWidgets('it asks again if there is another one by now', (tester) async {
      await atTime(() async {
        await addOther(tester, 'Family.kdbx');
        await save(tester);
        await waitFor(tester, question);
        await addOther(tester, 'Personal.kdbx');
        await tapText(tester, loc.placeExistsKeep(1));
        await waitFor(tester, find.text(loc.placeExistsTitle(2)));
        expect(storage.saves, 0);
        await tapText(tester, loc.placeExistsKeep(2));
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.name, 'Personal 2.kdbx');
      });
    });

    testWidgets('the question is forgotten after signing in again', (
      tester,
    ) async {
      await atTime(() async {
        await addOther(tester, 'Personal.kdbx');
        account.signInMarker = Object();
        final gate = storage.listGate = Completer<void>();
        await save(tester);
        await tester.binding.handlePopRoute();
        await move(tester);
        gate.complete();
        await waitFor(tester, find.text(loc.placeExistsMessage));
        account.signInMarker = Object();
        await tapText(tester, loc.placeShow);
        expect(question, findsNothing);
        expect(find.text(loc.placeUseCloud), findsOneWidget);
      });
    });

    testWidgets('two taps open one page for the password', (tester) async {
      await atTime(() async {
        await addOther(tester, 'Family.kdbx');
        await save(tester);
        await waitFor(tester, question);
        await tester.ensureVisible(find.text(loc.placeExistsOpen));
        await tester.pump();
        await tester.tap(find.text(loc.placeExistsOpen));
        await tester.tap(find.text('Family'));
        await move(tester);
        expect(
          find.byType(CredentialsScreen, skipOffstage: false),
          findsOneWidget,
        );
        expect(
          analytics.onboarding.where(
            (event) =>
                event == (OnboardingStep.placeExists, OnboardingOutcome.done),
          ),
          hasLength(1),
        );
      });
    });

    testWidgets('another master password makes it another one', (tester) async {
      await atTime(() async {
        await show(tester);
        final other = await tester.runAsync(
          () => vault(
            credentials: Credentials(ProtectedValue.fromString('synthetic')),
          ),
        );
        storage.add('Personal.kdbx', other!);
        account.tokenStatus = TokenStatus.confirmed;
        await tapText(tester, loc.setupPlaceAction);
        await tapText(tester, loc.placeUseCloud);
        await waitFor(tester, question);
        expect(storage.loads, 1);
        expect(storage.savedTo, isNull);
      });
    });

    testWidgets('one from before this vault isn’t downloaded', (tester) async {
      await atTime(() async {
        final other = await tester.runAsync(vault);
        storage.add('Personal.kdbx', other!, changedAt: DateTime.utc(2026, 10));
        await save(tester);
        await waitFor(tester, question);
        expect(storage.loads, 0);
      });
    });

    testWidgets('the name comes back if saving fails', (tester) async {
      await atTime(() async {
        await addOther(tester, 'Personal.kdbx');
        await save(tester);
        await waitFor(tester, question);
        storage.refusesNew = true;
        await tapText(tester, loc.placeExistsKeep(1));
        await waitFor(tester, find.text(loc.placeFailedTitle));
        final meta = bloc.openedFiles.values.single.kdbxFile.body.meta;
        expect(meta.databaseName.get(), 'Personal');
        storage.refusesNew = false;
        // Already answered.
        await tapText(tester, loc.placeTryAgain);
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.name, 'Personal 2.kdbx');
      });
    });

    testWidgets('nothing is saved if AuthPass can’t look', (tester) async {
      await atTime(() async {
        storage.listError = StateError('offline');
        await save(tester);
        await waitFor(tester, find.text(loc.placeFailedTitle));
        expect(storage.saves, 0);
      });
    });

    testWidgets('it also asks who left the page', (tester) async {
      await atTime(() async {
        await addOther(tester, 'Personal.kdbx');
        account.tokenStatus = TokenStatus.confirmed;
        final gate = storage.listGate = Completer<void>();
        await show(tester);
        await tapText(tester, loc.setupPlaceAction);
        await tapText(tester, loc.placeUseCloud);
        await tester.binding.handlePopRoute();
        await move(tester);
        expect(find.byType(SecondPlaceScreen), findsNothing);
        gate.complete();
        await waitFor(tester, find.text(loc.placeExistsMessage));
        await tapText(tester, loc.placeShow);
        expect(question, findsOneWidget);
        await tester.binding.handlePopRoute();
        await move(tester);
        expect(find.byType(SecondPlaceScreen), findsNothing);
        expect(
          analytics.onboarding.last,
          (OnboardingStep.placeExists, OnboardingOutcome.back),
        );
        expect(storage.saves, 0);
      });
    });

    for (final (kind, size, scale) in [
      ('on a small phone', const Size(320, 568), 1.0),
      ('with large text', const Size(320, 568), 3.0),
      ('on a computer', const Size(1400, 900), 1.0),
    ]) {
      testWidgets('the question fits $kind', (tester) async {
        await atTime(() async {
          await addOther(tester, 'Personal.kdbx');
          account.tokenStatus = TokenStatus.confirmed;
          await show(tester, size: size, textScale: scale);
          await tap(
            tester,
            find.descendant(
              of: find.byType(SetupCard),
              matching: find.byType(SetupButton),
            ),
          );
          await tap(tester, find.byType(SetupButton).last);
          await waitFor(tester, question);
          expect(tester.takeException(), isNull);
        });
      });
    }
  });

  testWidgets('tries again if saving fails', (tester) async {
    await atTime(() async {
      account.tokenStatus = TokenStatus.confirmed;
      storage.error = StateError('offline');
      await show(tester);
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.placeUseCloud);
      await waitFor(tester, find.text(loc.placeFailedTitle));
      expect(bloc.openedFiles.values.single.fileSource, source);

      storage.error = null;
      await tapText(tester, loc.placeTryAgain);
      await waitFor(tester, find.text(loc.placeCompleteTitle));
      expect(
        analytics.onboarding,
        containsAllInOrder(<Object>[
          (OnboardingStep.placeSaved, OnboardingOutcome.failed),
          (OnboardingStep.placeSaved, OnboardingOutcome.cloud),
        ]),
      );
    });
  });

  testWidgets('asks for the address if the server forgot who it is', (
    tester,
  ) async {
    await atTime(() async {
      account.tokenStatus = TokenStatus.confirmed;
      storage.error = CloudSignInRequiredException();
      await show(tester);
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.placeUseCloud);
      await waitFor(tester, find.text(loc.cloudEmailTitle));
      expect(account.cleared, 1);
    });
  });

  testWidgets('says if the link was not sent, and checks the address', (
    tester,
  ) async {
    await atTime(() async {
      await show(tester);
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.placeUseCloud);
      await tester.enterText(find.byType(TextFormField), 'alex');
      await tapText(tester, loc.cloudEmailSend);
      expect(find.text(loc.authPassCloudAuthEmailInvalid), findsOneWidget);

      account.offline = true;
      await tester.enterText(find.byType(TextFormField), 'alex@example.com');
      await tapText(tester, loc.cloudEmailSend);
      expect(find.text(loc.cloudEmailFailed), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(account.sentTo, isEmpty);
    });
  });

  testWidgets('sends the link again after a while, or to another address', (
    tester,
  ) async {
    await atTime(() async {
      await show(tester);
      await sendLink(tester);
      expect(find.text(loc.cloudLinkAgain), findsNothing);

      now = now.add(const Duration(seconds: 31));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(loc.cloudLinkSpam), findsOneWidget);
      await tapText(tester, loc.cloudLinkAgain);
      expect(account.sentTo, hasLength(2));
      expect(find.text(loc.cloudLinkSentAgain), findsOneWidget);

      await tapText(tester, loc.cloudLinkOther);
      expect(find.text(loc.cloudEmailTitle), findsOneWidget);
      expect(find.text('alex@example.com '), findsOneWidget);
    });
  });

  testWidgets('a link for something else does not move the vault', (
    tester,
  ) async {
    await atTime(() async {
      account
        ..tokenStatus = TokenStatus.created
        ..tokenCreatedAt = start.subtract(const Duration(minutes: 5))
        ..linkWasOpened = true;
      // This vault asked for one before that.
      await show(
        tester,
        updates: (b) =>
            b.cloudLinkSentAt = start.subtract(const Duration(minutes: 20)),
      );
      await tapText(tester, loc.setupPlaceAction);
      expect(find.text(loc.cloudLinkTitle), findsNothing);
      await tapText(tester, loc.placeUseCloud);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(loc.cloudEmailTitle), findsOneWidget);
      expect(storage.saves, 0);
    });
  });

  testWidgets('a link for another vault does not move this one', (
    tester,
  ) async {
    await atTime(() async {
      account
        ..tokenStatus = TokenStatus.created
        ..tokenCreatedAt = start.subtract(const Duration(minutes: 5))
        ..linkWasOpened = true;
      // This vault never asked for one.
      await show(tester);
      await tapText(tester, loc.setupPlaceAction);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(loc.cloudLinkTitle), findsNothing);
      await tapText(tester, loc.placeUseCloud);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(loc.cloudEmailTitle), findsOneWidget);
      expect(storage.saves, 0);
    });
  });

  testWidgets('waits again after AuthPass was closed', (tester) async {
    await atTime(() async {
      account
        ..tokenStatus = TokenStatus.created
        ..tokenCreatedAt = start.subtract(const Duration(minutes: 5));
      await show(
        tester,
        updates: (b) => b.cloudLinkSentAt = account.tokenCreatedAt,
      );
      await tapText(tester, loc.setupPlaceAction);
      expect(find.text(loc.cloudLinkTitle), findsOneWidget);
      expect(find.text(loc.cloudLinkLeadAgain), findsOneWidget);
      // It doesn't know where to send it.
      expect(find.text(loc.cloudLinkAgain), findsNothing);

      account.linkWasOpened = true;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await waitFor(tester, find.text(loc.placeCompleteTitle));
    });
  });

  testWidgets('an old link is not what somebody waits for', (tester) async {
    await atTime(() async {
      account
        ..tokenStatus = TokenStatus.created
        ..tokenCreatedAt = start.subtract(const Duration(days: 2));
      await show(tester);
      await tapText(tester, loc.setupPlaceAction);
      expect(find.text(loc.placeTitle(device)), findsOneWidget);
    });
  });

  testWidgets('the list leads back to a link which is on its way', (
    tester,
  ) async {
    await atTime(() async {
      account
        ..tokenStatus = TokenStatus.created
        ..tokenCreatedAt = start;
      // For example after the vault was locked.
      await show(
        tester,
        entries: 0,
        updates: (b) => b.cloudLinkSentAt = start,
      );
      await tapText(tester, loc.setupPlaceAction);
      expect(find.text(loc.cloudLinkTitle), findsOneWidget);
    });
  });

  testWidgets('leads back to the other places after too many emails', (
    tester,
  ) async {
    await atTime(() async {
      account.refusal = const EmailRefusedException(EmailRefusal.tooMany);
      await show(tester);
      await sendLink(tester);
      expect(find.text(loc.cloudTooManyTitle), findsOneWidget);
      expect(setup('local').cloudLinkSentAt, isNull);
      await tapText(tester, 'OK');
      expect(find.text(loc.placeTitle(device)), findsOneWidget);
      expect(find.text(loc.placeOther), findsOneWidget);
      expect(
        analytics.onboarding,
        containsAllInOrder(<Object>[
          (OnboardingStep.cloudEmail, OnboardingOutcome.seen),
          (OnboardingStep.cloudEmail, OnboardingOutcome.failed),
          (OnboardingStep.cloudEmail, OnboardingOutcome.back),
          (OnboardingStep.placeChoice, OnboardingOutcome.seen),
        ]),
      );
    });
  });

  testWidgets('leads from a link before a restart to the other places', (
    tester,
  ) async {
    await atTime(() async {
      account
        ..tokenStatus = TokenStatus.created
        ..tokenCreatedAt = start
        ..refusal = const EmailRefusedException(EmailRefusal.tooMany);
      await show(tester, updates: (b) => b.cloudLinkSentAt = start);
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.cloudLinkOther);
      await tester.enterText(find.byType(TextFormField), 'alex@example.com');
      await tapText(tester, loc.cloudEmailSend);
      await tapText(tester, 'OK');
      expect(find.text(loc.placeOther), findsOneWidget);
    });
  });

  testWidgets('waits for a link which was sent after somebody went back', (
    tester,
  ) async {
    await atTime(() async {
      final gate = account.gate = Completer<void>();
      await show(tester);
      await sendLink(tester);
      await tester.binding.handlePopRoute();
      await move(tester);
      await tapText(tester, loc.placeUseCloud);
      expect(find.text(loc.cloudEmailTitle), findsOneWidget);
      gate.complete();
      await move(tester);
      expect(
        find.text(loc.cloudLinkLead('alex@example.com')),
        findsOneWidget,
      );
      account.linkWasOpened = true;
      await tester.pump(const Duration(seconds: 3));
      await waitFor(tester, find.text(loc.placeCompleteTitle));
      expect(
        analytics.onboarding.where(
          (event) => event.$1 == OnboardingStep.cloudLink,
        ),
        [
          (OnboardingStep.cloudLink, OnboardingOutcome.seen),
          (OnboardingStep.cloudLink, OnboardingOutcome.done),
        ],
      );
    });
  });

  testWidgets('also after the page was closed meanwhile', (tester) async {
    await atTime(() async {
      final gate = account.gate = Completer<void>();
      await show(tester);
      await sendLink(tester);
      for (var i = 0; i < 2; i++) {
        await tester.binding.handlePopRoute();
        await move(tester);
      }
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.placeUseCloud);
      expect(find.text(loc.cloudEmailTitle), findsOneWidget);
      gate.complete();
      await move(tester);
      expect(find.text(loc.cloudLinkTitle), findsOneWidget);
    });
  });

  group('after somebody left while it saves', () {
    late Completer<void> gate;

    Future<void> leave(WidgetTester tester) async {
      account.tokenStatus = TokenStatus.confirmed;
      gate = storage.gate = Completer<void>();
      await show(tester);
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.placeUseCloud);
      expect(find.text(loc.placeSavingLead), findsOneWidget);
      await tester.binding.handlePopRoute();
      await move(tester);
      expect(find.byType(SecondPlaceScreen), findsNothing);
      expect(bloc.openedFiles.values.single.fileSource, source);
    }

    testWidgets('it goes on and says so', (tester) async {
      await atTime(() async {
        await leave(tester);
        gate.complete();
        await waitFor(tester, find.text(loc.placeSavedTitle('AuthPass Cloud')));
        expect(
          bloc.openedFiles.values.single.fileSource,
          isA<FileSourceCloudStorage>(),
        );
        // There, the old copy can still be deleted.
        await tapText(tester, loc.placeShow);
        expect(find.text(loc.placeCompleteTitle), findsOneWidget);
        await tapText(tester, loc.placeOldRemove);
        await waitFor(tester, find.text(loc.placeOldRemoved));
        expect(storage.saves, 1);
      });
    });

    testWidgets('it says that it failed, and can be tried again', (
      tester,
    ) async {
      await atTime(() async {
        await leave(tester);
        storage.error = StateError('offline');
        gate.complete();
        await waitFor(tester, find.text(loc.placeFailedMessage));
        await tapText(tester, loc.placeShow);
        expect(find.text(loc.placeFailedTitle), findsOneWidget);
        storage.error = null;
        await tapText(tester, loc.placeTryAgain);
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.saves, 2);
      });
    });

    testWidgets('it asks who it is if the server forgot that', (tester) async {
      await atTime(() async {
        await leave(tester);
        storage.error = CloudSignInRequiredException();
        gate.complete();
        await waitFor(tester, find.text(loc.placeFailedMessage));
        await tapText(tester, loc.placeShow);
        expect(find.text(loc.cloudEmailTitle), findsOneWidget);
        expect(account.cleared, 1);
        await tester.binding.handlePopRoute();
        await move(tester);
        expect(find.text(loc.placeOther), findsOneWidget);
      });
    });

    testWidgets('a login added meanwhile gets there, too', (tester) async {
      await atTime(() async {
        await leave(tester);
        for (var i = 0; i < 500 && storage.saves == 0; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(storage.saves, 1);
        final before = local.readAsBytesSync();
        final file = bloc.openedFiles.values.single.kdbxFile;
        file.body.rootGroup.addEntry(
          KdbxEntry.create(file, file.body.rootGroup)
            ..setString(KdbxKeyCommon.TITLE, PlainValue('Florist')),
        );
        var isSaved = false;
        unawaited(bloc.saveFile(file).then((_) => isSaved = true));
        await move(tester);
        expect(isSaved, isFalse);
        gate.complete();
        await waitFor(tester, find.text(loc.placeShow));
        for (var i = 0; i < 500 && !isSaved; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(isSaved, isTrue);
        expect(file.isDirty, isFalse);
        expect(local.readAsBytesSync(), before);
        final stored = await tester.runAsync(
          () => KdbxFormat().read(storage.stored!, kdbx3FixtureCredentials()),
        );
        expect(
          stored!.body.rootGroup.getAllEntries().map((entry) => entry.label),
          unorderedEquals(['Bakery', 'Florist']),
        );
      });
    });

    testWidgets('it says so even while the page still goes away', (
      tester,
    ) async {
      await atTime(() async {
        account.tokenStatus = TokenStatus.confirmed;
        final gate = storage.gate = Completer<void>();
        await show(tester);
        await tapText(tester, loc.setupPlaceAction);
        await tapText(tester, loc.placeUseCloud);
        storage.error = StateError('offline');
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.byType(SecondPlaceScreen), findsOneWidget);
        gate.complete();
        // Not enough for the page to be gone.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.byType(SecondPlaceScreen), findsOneWidget);
        await move(tester);
        expect(find.byType(SecondPlaceScreen), findsNothing);
        await waitFor(tester, find.text(loc.placeFailedMessage));
      });
    });

    testWidgets('signing in for something else later doesn’t save', (
      tester,
    ) async {
      await atTime(() async {
        await leave(tester);
        storage.error = CloudSignInRequiredException();
        gate.complete();
        await waitFor(tester, find.text(loc.placeFailedMessage));
        storage.error = null;
        account.tokenStatus = TokenStatus.confirmed;
        await tapText(tester, loc.setupPlaceAction);
        expect(find.text(loc.placeUseCloud), findsOneWidget);
        expect(storage.saves, 1);
      });
    });

    testWidgets('an old success is forgotten once it is only here again', (
      tester,
    ) async {
      await atTime(() async {
        await leave(tester);
        gate.complete();
        await waitFor(tester, find.text(loc.placeShow));
        await tester.runAsync(
          () => bloc.saveAs(
            bloc.openedFiles.values.single,
            FileSourceLocal(
              fs.file('${documents.path}/Again.kdbx'),
              uuid: 'again',
              databaseName: 'Personal',
            ),
          ),
        );
        // The message is gone after a while.
        await tester.pump(const Duration(seconds: 9));
        await move(tester);
        await tapText(tester, loc.setupPlaceAction);
        expect(find.text(loc.placeTitle(device)), findsOneWidget);
      });
    });

    testWidgets('two taps on “Try again” save once', (tester) async {
      await atTime(() async {
        account.tokenStatus = TokenStatus.confirmed;
        storage.error = StateError('offline');
        await show(tester);
        await tapText(tester, loc.setupPlaceAction);
        await tapText(tester, loc.placeUseCloud);
        await waitFor(tester, find.text(loc.placeFailedTitle));
        storage.error = null;
        final again = find.text(loc.placeTryAgain);
        await tester.tap(again);
        await tester.tap(again);
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.saves, 2);
        expect(find.text(loc.placeShow), findsNothing);
      });
    });

    testWidgets('opening it again doesn’t save twice', (tester) async {
      await atTime(() async {
        await leave(tester);
        await tapText(tester, loc.setupPlaceAction);
        expect(find.text(loc.placeSaving), findsOneWidget);
        gate.complete();
        await waitFor(tester, find.text(loc.placeCompleteTitle));
        expect(storage.saves, 1);
        // The page says it already.
        expect(find.text(loc.placeShow), findsNothing);
      });
    });
  });

  testWidgets('Back goes one page at a time', (tester) async {
    await atTime(() async {
      await show(tester);
      await sendLink(tester);
      await tester.binding.handlePopRoute();
      await move(tester);
      expect(find.text(loc.placeTitle(device)), findsOneWidget);
      // The link is still on its way, so the address isn't asked for again.
      await tapText(tester, loc.placeUseCloud);
      expect(find.text(loc.cloudLinkTitle), findsOneWidget);
      expect(account.sentTo, hasLength(1));
      await tester.binding.handlePopRoute();
      await move(tester);
      await tapText(tester, loc.placeOther);
      expect(find.text(loc.placeCopy), findsOneWidget);
      // It was on the page before.
      expect(find.text('AuthPass Cloud'), findsNothing);
      await tester.binding.handlePopRoute();
      await move(tester);
      await tapText(tester, loc.placeLater);
      expect(find.byType(SecondPlaceScreen), findsNothing);
      expect(
        analytics.onboarding.last,
        (OnboardingStep.placeChoice, OnboardingOutcome.later),
      );
      // "Later" on the page is not "Not now" on the card.
      expect(find.byType(SetupCard), findsOneWidget);
    });
  });

  testWidgets('a vault without a login is not complete', (tester) async {
    await atTime(() async {
      account.tokenStatus = TokenStatus.confirmed;
      await show(tester, entries: 0);
      await tapText(tester, loc.navSettings);
      await tapText(tester, loc.setupPageTitle);
      await tapText(tester, loc.setupPartPlace);
      await tapText(tester, loc.placeUseCloud);
      await waitFor(tester, find.text(loc.placeSavedTitle('AuthPass Cloud')));
      expect(find.text(loc.placeSavedCloud(loc.setupOpen)), findsOneWidget);
    });
  });

  testWidgets('a copy counts, but the settings say what it is', (tester) async {
    await atTime(() async {
      await show(tester, updates: (b) => b.copySavedAt = start);
      expect(find.text(loc.setupPlaceComputer), findsNothing);
      expect(setup('local').done, containsAll(<String>['login', 'place']));
      await tapText(tester, loc.navSettings);
      await tapText(tester, loc.setupPageTitle);
      expect(find.byType(SetupSettings), findsOneWidget);
      await tap(tester, find.textContaining('There is a copy from'));
      expect(find.byType(SecondPlaceScreen), findsOneWidget);
    });
  });

  group('the sheet', () {
    testWidgets('comes first for who can only type the password', (
      tester,
    ) async {
      await atTime(() async {
        await show(tester, entries: 0, updates: (b) => b.paperFirst = true);
        expect(find.text(loc.setupPaperTitle), findsOneWidget);
        await tap(tester, find.byTooltip(loc.setupNotNow));
        // An empty vault has nothing else to show, so this doesn't wait.
        expect(find.text(loc.setupLoginTitle), findsOneWidget);
      });
    });

    testWidgets('is done by hand, too', (tester) async {
      await atTime(() async {
        await show(tester, updates: (b) => b.putOff.add('place'));
        await tapText(tester, loc.setupPaperAction);
        expect(find.byType(PaperSheetView), findsOneWidget);
        // Not in the cloud yet, so there is no account.
        expect(find.text(loc.paperAccount), findsNothing);
        expect(find.text(loc.paperLead), findsOneWidget);
        // Copying it by hand is the main way.
        expect(
          find.widgetWithText(SetupButton, loc.paperByHand),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(SetupTextButton, loc.paperPrint),
          findsOneWidget,
        );
        await tapText(tester, loc.paperByHand);
        expect(find.byType(PaperScreen), findsNothing);
        expect(setup('local').paperAt, start);
        expect(find.byType(SetupCard), findsNothing);
        expect(
          analytics.onboarding,
          containsAllInOrder(<Object>[
            (OnboardingStep.paper, OnboardingOutcome.seen),
            (OnboardingStep.paper, OnboardingOutcome.done),
          ]),
        );
      });
    });

    testWidgets('is printed as a PDF, and then needs a pen', (tester) async {
      await atTime(() async {
        await show(tester, updates: (b) => b.putOff.add('place'));
        final progress = tester
            .widget<SetupCard>(find.byType(SetupCard))
            .progress;
        final printed = <Uint8List>[];
        var fails = true;
        var isDismissed = true;
        unawaited(
          tester
              .state<NavigatorState>(find.byType(Navigator).first)
              .push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: '/paper'),
                  builder: (_) => PaperScreen(
                    progress: progress,
                    print: (pdf, button) async {
                      if (fails) {
                        throw StateError('no printer');
                      }
                      expect(button, isNotNull);
                      if (isDismissed) {
                        return false;
                      }
                      printed.add(pdf);
                      return true;
                    },
                  ),
                ),
              ),
        );
        await move(tester);
        await tapText(tester, loc.paperPrint);
        await waitFor(tester, find.text(loc.paperFailed));
        expect(find.text(loc.paperFilledIn), findsNothing);

        // Somebody closed the choices.
        fails = false;
        await tapText(tester, loc.paperPrint);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await move(tester);
        expect(find.text(loc.paperFilledIn), findsNothing);
        expect(find.text(loc.paperPrint), findsOneWidget);

        isDismissed = false;
        await tapText(tester, loc.paperPrint);
        await waitFor(tester, find.text(loc.paperFilledIn));
        expect(String.fromCharCodes(printed.single.take(5)), '%PDF-');
        expect(find.text(loc.paperPrintedLead), findsOneWidget);
        await tapText(tester, loc.paperPrintAgain);
        await waitFor(tester, find.text(loc.paperPrintAgain));
        for (var i = 0; i < 500 && printed.length < 2; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await move(tester);
        expect(printed, hasLength(2));
        expect(setup('local').paperAt, isNull);

        await tapText(tester, loc.paperFilledIn);
        expect(setup('local').paperAt, start);
        expect(
          analytics.onboarding,
          containsAllInOrder(<Object>[
            (OnboardingStep.paper, OnboardingOutcome.failed),
            (OnboardingStep.paper, OnboardingOutcome.printed),
            (OnboardingStep.paper, OnboardingOutcome.done),
          ]),
        );
      });
    });
  });

  group('the sheet of a vault in the cloud', () {
    const address = 'alex@example.com';

    Future<void> showSheet(WidgetTester tester, {FileSource? source}) async {
      account.tokenStatus = TokenStatus.confirmed;
      await show(tester);
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.placeUseCloud);
      await waitFor(tester, find.text(loc.placeCompleteTitle));
      final vault = bloc.openedFiles.values.single;
      final progress = SetupProgress.of(
        vault,
        appData().appData,
        autofillOn: null,
      )!;
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(
              PaperScreen.route(
                SetupProgress(
                  vault: KdbxOpenedFile(
                    fileSource: source ?? vault.fileSource,
                    openedFile: vault.openedFile,
                    kdbxFile: vault.kdbxFile,
                    kdbxFileContent: vault.kdbxFileContent,
                  ),
                  setup: progress.setup,
                  tasks: progress.tasks,
                  done: progress.done,
                ),
              ),
            ),
      );
      await move(tester);
    }

    testWidgets('has the address, and is short', (tester) async {
      await atTime(() async {
        storage.accountName = Future.value(address);
        await showSheet(tester);
        expect(find.text('AuthPass Cloud\n$address'), findsOneWidget);
        expect(find.text(loc.paperAccount), findsNothing);
        // Only the printed sheet has two lines for the password, and how to
        // open the vault.
        final view = find.byType(PaperSheetView);
        expect(
          find.descendant(of: view, matching: find.byType(Divider)),
          findsOneWidget,
        );
        expect(find.text(loc.paperHowTo(loc.setupOpen)), findsNothing);
        final sheet = tester.widget<PaperSheetView>(view).sheet;
        expect(sheet.howTo, loc.paperHowTo(loc.setupOpen));
        expect(sheet.fields.last.lines, 2);
      });
    });

    testWidgets('waits for the address, as the buttons move', (tester) async {
      await atTime(() async {
        final name = Completer<String?>();
        storage.accountName = name.future;
        await showSheet(tester);
        expect(find.byType(PaperSheetView), findsOneWidget);
        expect(find.text(loc.paperAccount), findsNothing);
        expect(find.text(loc.paperByHand), findsNothing);
        SetupTextButton printButton() => tester.widget(
          find.widgetWithText(SetupTextButton, loc.paperPrint),
        );
        // A sheet printed now would lack the address.
        expect(printButton().onPressed, isNull);
        name.complete(address);
        await move(tester);
        expect(find.text('AuthPass Cloud\n$address'), findsOneWidget);
        expect(find.text(loc.paperByHand), findsOneWidget);
        expect(printButton().onPressed, isNotNull);
      });
    });

    testWidgets('has room for the address if it takes long', (tester) async {
      await atTime(() async {
        final name = Completer<String?>();
        storage.accountName = name.future;
        await showSheet(tester);
        await tester.pump(const Duration(seconds: 3));
        await move(tester);
        expect(find.text(loc.paperAccount), findsOneWidget);
        expect(find.text(loc.paperByHand), findsOneWidget);
        // Too late, somebody may be writing already.
        name.complete(address);
        await move(tester);
        expect(find.text(loc.paperAccount), findsOneWidget);
      });
    });

    testWidgets('can be left before the address is there', (tester) async {
      await atTime(() async {
        final name = Completer<String?>();
        storage.accountName = name.future;
        await showSheet(tester);
        await tester.binding.handlePopRoute();
        await move(tester);
        expect(find.byType(PaperScreen), findsNothing);
        name.complete(address);
        await move(tester);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('has room for how to get into another cloud', (tester) async {
      await atTime(() async {
        await showSheet(
          tester,
          source: FileSourceCloudStorage(
            provider: _OtherStorage(),
            fileInfo: const {},
            uuid: 'other',
            databaseName: 'Personal',
          ),
        );
        expect(find.text('WebDAV'), findsOneWidget);
        expect(find.text(loc.paperAccount), findsOneWidget);
      });
    });
  });

  testWidgets('only the first vault is counted', (tester) async {
    await atTime(() async {
      account.tokenStatus = TokenStatus.confirmed;
      await show(tester, isFirst: false);
      await tapText(tester, loc.setupPlaceAction);
      await tapText(tester, loc.placeUseCloud);
      await waitFor(tester, find.text(loc.placeCompleteTitle));
      expect(analytics.onboarding, isEmpty);
    });
  });

  for (final (kind, size, scale, locale) in [
    ('on a small phone', const Size(320, 568), 1.0, null),
    ('with large text', const Size(320, 568), 3.0, null),
    ('from right to left', const Size(400, 900), 1.0, const Locale('ar')),
    ('on a tablet', const Size(860, 500), 2.0, null),
    ('on a computer', const Size(1400, 900), 1.0, null),
  ]) {
    testWidgets('all pages fit $kind', (tester) async {
      await atTime(() async {
        await show(
          tester,
          size: size,
          textScale: scale,
          locale: locale,
          theme: authPassDarkTheme,
        );
        final button = find.descendant(
          of: find.byType(SetupCard),
          matching: find.byType(SetupButton),
        );
        await tap(tester, button);
        expect(find.byType(SecondPlaceScreen), findsOneWidget);
        await tap(tester, find.byType(SetupTextButton).first);
        expect(find.byType(SetupChoice), findsOneWidget);
        await tester.binding.handlePopRoute();
        await move(tester);
        await tap(tester, find.byType(SetupButton).last);
        await tester.enterText(find.byType(TextFormField), 'a@example.com');
        // Scrolls to the field.
        await move(tester);
        await tap(tester, find.byType(SetupButton).last);
        expect(account.sentTo, hasLength(1));
        now = now.add(const Duration(minutes: 1));
        account.linkWasOpened = true;
        await tester.pump(const Duration(seconds: 3));
        await waitFor(tester, find.text(loc.placeOldRemove));
        expect(tester.takeException(), isNull);
      });
    });
  }
}
