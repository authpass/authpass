import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/group_list.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:diac_client/diac_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/test_util.dart';

class _Analytics extends Fake implements Analytics {}

class _Cloud extends Fake with ChangeNotifier implements AuthPassCloudBloc {
  @override
  final BehaviorSubject<CloudStatus?> cloudStatus =
      BehaviorSubject<CloudStatus?>();
}

/// There are no announcements.
class _Diac extends Fake implements DiacBloc {
  @override
  Stream<Never> messageForLabel(String label) => const Stream.empty();
}

void main() {
  final credentials = kdbx3FixtureCredentials();
  final save = find.byIcon(AppIcons.save);
  final screens = <String, Widget Function()>{
    'password list': () =>
        PasswordList(selectedEntry: null, onEntrySelected: (_, _) {}),
    'group list': GroupListFlat.new,
  };

  Future<KdbxFile> createFile() async {
    final file = await KdbxFormat().read(
      await createKdbx3Fixture(),
      credentials,
    );
    for (final entry in file.body.rootGroup.getAllEntries()) {
      // The icon of the fixture is no image which can be shown.
      entry.customIcon = null;
    }
    return file;
  }

  Future<void> show(
    WidgetTester tester,
    UpgradeHarness harness,
    Widget screen,
  ) async {
    final cloud = _Cloud();
    addTearDown(cloud.cloudStatus.close);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
          Provider<Analytics>.value(value: _Analytics()),
          Provider<AppData>.value(value: AppData()),
          Provider<KdbxBloc>.value(value: harness.bloc),
          Provider.value(value: harness.bloc.openedFiles),
          ChangeNotifierProvider<AuthPassCloudBloc>.value(value: cloud),
          Provider.value(value: CommonFields(AppLocalizationsEn())),
          Provider.value(value: KeyboardShortcutEvents()),
          Provider<DiacBloc>.value(value: _Diac()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    await tester.pump();
    expect(save, findsNothing);
    expect(find.byType(UnsupportedWrite), findsNothing);
  }

  /// Only this device has an entry. The other one upgraded an old copy, and
  /// with [customData] it also has something which is missing here.
  Future<UpgradeHarness> openWithEntry({required bool customData}) async {
    final file = await createFile();
    final converted = await convertToKdbx4(
      KdbxFormat(),
      await file.save(),
      credentials,
    );
    file.body.rootGroup.addEntry(
      KdbxEntry.create(file, file.body.rootGroup)
        ..setString(KdbxKeyCommon.TITLE, PlainValue('Only here')),
    );
    final harness = await UpgradeHarness.open(await file.save());
    final other = await KdbxFormat().read(converted.bytes, credentials);
    // So that a merge does not change the other settings.
    other.body.meta.settingsChanged.set(
      harness.file.body.meta.settingsChanged.get(),
    );
    if (customData) {
      other.body.meta.customData['other'] = 'device';
    }
    harness.source.changeElsewhere(await other.save());
    return harness;
  }

  for (final MapEntry(key: name, value: screen) in screens.entries) {
    for (final customData in [false, true]) {
      testWidgets('$name offers to save a merged reload '
          '(custom data elsewhere: $customData)', (tester) async {
        final harness = (await tester.runAsync(
          () => openWithEntry(customData: customData),
        ))!;
        await show(tester, harness, screen());
        await tester.runAsync(
          () => harness.bloc.reload(harness.opened).last,
        );
        await tester.pump();
        expect(save, findsOneWidget);

        await tester.runAsync(() async {
          await tester.tap(save);
          for (var i = 0; i < 500 && harness.file.isDirty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        expect(harness.file.isDirty, isFalse);
        await tester.pumpAndSettle();
        expect(save, findsNothing);
        final stored = (await tester.runAsync(harness.readStored))!;
        expect(
          stored.header.version,
          // The date of the custom data needs KDBX 4.1.
          customData ? KdbxVersion.V4_1 : KdbxVersion.V4,
        );
        expect(
          stored.body.rootGroup.getAllEntries().map((entry) => entry.label),
          contains('Only here'),
        );
      });
    }

    testWidgets('$name tells why a file is not saved, and saves the others', (
      tester,
    ) async {
      final second = UpgradeFileSource(Uint8List(0), uuid: 'second');
      final harness = (await tester.runAsync(() async {
        final bytes = await (await createFile()).save();
        final harness = await UpgradeHarness.open(bytes);
        second.stored = await (KdbxFormat().create(
          credentials,
          'Second',
        )).save();
        await harness.bloc.openFile(second, credentials).last;
        final other = await KdbxFormat().read(bytes, credentials);
        other.credentials = Credentials(ProtectedValue.fromString('unknown'));
        harness.source.changeElsewhere(await other.save());
        return harness;
      }))!;
      final stored = harness.source.stored;
      await show(tester, harness, screen());
      final secondFile = harness.bloc.fileForFileSource(second)!.kdbxFile;
      await tester.runAsync(() async {
        harness.entry().setString(KdbxKeyCommon.USER_NAME, PlainValue('here'));
        secondFile.body.meta.databaseName.set('Renamed');
        await pumpEventQueue();
      });
      await tester.pump();
      expect(save, findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(save);
        for (var i = 0; i < 500 && secondFile.isDirty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        // The other file can come last.
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(secondFile.isDirty, isFalse);
      expect(second.written, hasLength(1));
      expect(harness.source.stored, stored);
      expect(harness.file.isDirty, isTrue);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('could not open the new'), findsOneWidget);
      expect(find.textContaining('"Save In..."'), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('$name ignores the save counter of a failed save', (
      tester,
    ) async {
      final harness = (await tester.runAsync(
        () async => UpgradeHarness.open(await (await createFile()).save()),
      ))!;
      await show(tester, harness, screen());
      harness.source.failWrite = true;
      await tester.runAsync(
        () => expectLater(
          harness.bloc.saveFile(harness.file),
          throwsStateError,
        ),
      );
      expect(harness.file.body.meta.customData.isDirty, isTrue);
      await tester.pump();
      expect(save, findsNothing);
    });
  }

  testWidgets('warns that a merged reload cannot be saved', (tester) async {
    final harness = (await tester.runAsync(
      () => openWithEntry(customData: true),
    ))!;
    harness.source.readOnly = true;
    await show(tester, harness, screens['password list']!());
    await tester.runAsync(() => harness.bloc.reload(harness.opened).last);
    await tester.pump();
    expect(save, findsNothing);
    expect(find.byType(UnsupportedWrite), findsOneWidget);
  });
}
