import 'dart:typed_data';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/master_password_change.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';
import '../util/main_app_util.dart';

class _Provider extends Fake implements CloudStorageProvider {
  @override
  String get id => 'AuthPassCloudProvider';

  @override
  String get type => id;
}

/// A vault in AuthPass Cloud, as far as saving is concerned.
class _CloudFileSource extends UpgradeFileSource
    implements FileSourceCloudStorage {
  _CloudFileSource(super.stored, {super.cached, required super.uuid});

  int refusedWrites = 0;

  @override
  final Map<String, String?> fileInfo = {};

  @override
  bool get hasNewPlace => false;

  @override
  Future<Map<String, String?>?> findNewPlace() async => null;

  @override
  Future<Map<String, dynamic>> write(
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async {
    if (signedOut) {
      refusedWrites++;
    }
    return (await super.write(bytes, previousMetadata))!;
  }

  @override
  final CloudStorageProvider provider = _Provider();

  @override
  String storageName(AppLocalizations loc) => 'AuthPass Cloud';

  @override
  String storageNameOnScreen(AppLocalizations loc) => storageName(loc);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Signs in with a new token, which the storage accepts again.
class _Cloud extends FakeMailCloud {
  _Cloud(this.sources, {super.signedIn}) : super(available: true);

  final List<UpgradeFileSource> sources;
  int cleared = 0;

  @override
  Future<void> clearToken() async {
    cleared++;
    await super.clearToken();
  }

  void signIn() {
    for (final source in sources) {
      source.signedOut = false;
    }
    signedIn = true;
  }
}

void main() {
  final loc = AppLocalizationsEn();
  final question = find.text(loc.saveSignInTitle);
  final signInScreen = find.byType(AuthPassCloudAuthScreen);

  late UpgradeHarness harness;
  late _CloudFileSource second;
  late _Cloud cloud;

  /// Two vaults in AuthPass Cloud, which cannot be saved. With [fromCache] they
  /// could not be downloaded either, like after a restart.
  Future<void> open(
    WidgetTester tester, {
    bool tokenRejected = false,
    bool fromCache = false,
  }) async {
    await tester.runAsync(() async {
      Future<_CloudFileSource> source(String uuid) async {
        final file = KdbxFormat().create(kdbx3FixtureCredentials(), uuid);
        file.body.rootGroup.addEntry(
          KdbxEntry.create(file, file.body.rootGroup)
            ..setString(KdbxKeyCommon.TITLE, PlainValue('Entry $uuid')),
        );
        final bytes = await file.save();
        return _CloudFileSource(
          bytes,
          uuid: uuid,
          cached: fromCache ? bytes : null,
        )..signedOut = fromCache;
      }

      harness = await UpgradeHarness.create(await source('first'));
      second = await source('second');
      for (final source in [harness.source, second]) {
        final opened = harness.bloc.openFile(source, kdbx3FixtureCredentials());
        if (fromCache) {
          await opened.handleError((Object _) {}).drain<void>();
        } else {
          await opened.last;
        }
        source.signedOut = true;
      }
    });
    cloud = _Cloud([harness.source, second], signedIn: tokenRejected);
  }

  Future<void> show(WidgetTester tester, {Widget? home}) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpMainApp(tester, harness.bloc, cloud: cloud, home: home);
  }

  /// Saving encrypts, which takes real time.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
    // The dialogs and pages move for a moment.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  bool asks() => question.evaluate().isNotEmpty;

  Future<void> signIn(WidgetTester tester) async {
    await tester.tap(find.text(loc.saveSignInButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(signInScreen, findsOneWidget);
    cloud.signIn();
    // The screen closes itself after it was built again.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(signInScreen, findsNothing);
  }

  Future<void> edit(WidgetTester tester) async {
    for (final source in [harness.source, second]) {
      harness.bloc
          .fileForFileSource(source)!
          .kdbxFile
          .body
          .rootGroup
          .entries
          .single
          .setString(KdbxKeyCommon.USER_NAME, PlainValue('changed'));
    }
    await tester.pump();
    await tester.pump();
  }

  for (final (tokenRejected, fromCache) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets('signing in saves all vaults (token no longer valid: '
        '$tokenRejected, opened from the cache: $fromCache)', (tester) async {
      await open(tester, tokenRejected: tokenRejected, fromCache: fromCache);
      await show(tester);
      await edit(tester);
      await tester.tap(find.byIcon(AppIcons.save));
      await waitFor(tester, asks);
      expect(find.text(loc.saveSignInBody), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
      expect(harness.source.written, isEmpty);
      // What came from the cache can be outdated, so it is downloaded first.
      expect(second.refusedWrites, fromCache ? 0 : 1);

      await signIn(tester);
      expect(cloud.cleared, tokenRejected ? 1 : 0);
      await waitFor(
        tester,
        () => harness.source.written.isNotEmpty && second.written.isNotEmpty,
      );
      await waitFor(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(harness.source.written, hasLength(1));
      expect(second.written, hasLength(1));
      expect(question, findsNothing);
      expect(find.byIcon(AppIcons.save), findsNothing);
    });
  }

  testWidgets('asks once for all vaults, and keeps the changes', (
    tester,
  ) async {
    await open(tester);
    await show(tester);
    await edit(tester);
    await tester.tap(find.byIcon(AppIcons.save));
    await waitFor(tester, asks);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(question, findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(signInScreen, findsNothing);
    expect(harness.file.isDirty, isTrue);
    expect(find.byIcon(AppIcons.save), findsOneWidget);
  });

  testWidgets('leaving the sign in screen saves nothing', (tester) async {
    await open(tester);
    await show(tester);
    await edit(tester);
    await tester.tap(find.byIcon(AppIcons.save));
    await waitFor(tester, asks);
    await tester.tap(find.text(loc.saveSignInButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(signInScreen, findsNothing);
    expect(question, findsNothing);
    expect(harness.source.written, isEmpty);
    expect(harness.file.isDirty, isTrue);
  });

  testWidgets('the form of an entry is saved after signing in', (tester) async {
    await open(tester);
    await show(tester);
    await tester.tap(find.text('Entry first'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.edit));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Entry first'),
      'Renamed',
    );
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.save).first);
    await waitFor(tester, asks);
    await signIn(tester);
    await waitFor(tester, () => harness.source.written.isNotEmpty);
    final stored = (await tester.runAsync(harness.readStored))!;
    expect(stored.body.rootGroup.entries.single.label, 'Renamed');
    expect(question, findsNothing);
  });

  testWidgets('the master password is changed after signing in', (
    tester,
  ) async {
    await open(tester);
    await show(
      tester,
      home: Scaffold(
        body: MasterPasswordChangeForm(
          fileSource: harness.source,
          file: harness.file,
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField).last, 'new synthetic');
    await tester.tap(find.text(loc.changeMasterPasswordFormSubmit));
    await waitFor(tester, asks);
    // What is open still has the password of what is stored.
    expect(
      harness.file.credentials.getHash(),
      kdbx3FixtureCredentials().getHash(),
    );
    await signIn(tester);
    await waitFor(tester, () => harness.source.written.isNotEmpty);
    await waitFor(
      tester,
      () => find.text(loc.changeMasterPasswordSuccess).evaluate().isNotEmpty,
    );
    expect(cloud.tokenStatus, TokenStatus.confirmed);
  });
}
