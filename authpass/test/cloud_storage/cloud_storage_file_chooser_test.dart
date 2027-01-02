import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:built_collection/built_collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../util/test_util.dart';

CloudStorageEntity _file(String id) => CloudStorageEntity(
  (b) => b
    ..id = id
    ..name = '$id.kdbx'
    ..type = CloudStorageEntityType.file,
);

class _FakeProvider extends Fake
    implements CloudStorageProvider, CloudStorageFileChooser {
  @override
  Object? get signInMarker => null;

  @override
  bool isAuthenticated = true;

  bool supported = true;

  List<CloudStorageEntity> files = [];

  /// What the user chooses in the browser.
  CloudStorageEntity? choice;

  /// The user chooses something else.
  bool notAVault = false;

  /// What [chooseFile] was asked for.
  final asked = <String?>[];

  @override
  String get id => 'test';

  @override
  String get type => id;

  @override
  String get displayName => 'Test Drive';

  @override
  String displayPath(Map<String, String?> fileInfo) => fileInfo['name']!;

  @override
  bool get supportSearch => true;

  @override
  bool get supportsEnteringCode => false;

  @override
  bool isSupported() => supported;

  @override
  Future<bool> loadSavedAuth() async => isAuthenticated;

  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async =>
      SearchResponse(
        (b) => b
          ..hasMore = false
          ..results = ListBuilder(files),
      );

  @override
  Future<Map<String, dynamic>> saveFile(
    Map<String, String?> fileInfo,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) => throw StorageFileChoiceRequiredException('test');

  @override
  Future<CloudStorageEntity?> chooseFile<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    CloudStorageEntity? again,
  }) async {
    asked.add(again?.id);
    isAuthenticated = true;
    if (notAVault) {
      throw ChosenFileNotAVaultException('photo.jpg');
    }
    return choice;
  }
}

void main() {
  late _FakeProvider provider;
  late BuildContext context;

  setUp(() => provider = _FakeProvider());

  Future<void> start(WidgetTester tester) => tester.pumpWidget(
    Provider<Analytics>.value(
      value: MockAnalytics() as Analytics,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    ),
  );

  FileSourceCloudStorage source() => FileSourceCloudStorage(
    provider: provider,
    fileInfo: _file('old').toSimpleFileInfo(),
    uuid: 'test',
  );

  group('opening', () {
    CloudStorageSelectorLoadResult? result;

    Future<void> open(WidgetTester tester) async {
      result = null;
      await start(tester);
      unawaited(
        Navigator.of(context)
            .push(
              CloudStorageSelector.route(provider, CloudStorageOpenConfig()),
            )
            .then((value) => result = value),
      );
      await tester.pumpAndSettle();
    }

    String? openedId() =>
        (result?.fileSource as FileSourceCloudStorage?)?.fileInfo['id'];

    testWidgets('lists the vaults which were chosen before', (tester) async {
      provider.files = [_file('b'), _file('a')];
      await open(tester);
      expect(
        tester.getTopLeft(find.text('a.kdbx')).dy,
        lessThan(tester.getTopLeft(find.text('b.kdbx')).dy),
      );
      await tester.tap(find.text('b.kdbx'));
      await tester.pumpAndSettle();
      expect(openedId(), 'b');
      expect(provider.asked, isEmpty);
    });

    testWidgets('names the button after what is there', (tester) async {
      provider.files = [_file('a')];
      await open(tester);
      expect(find.text('Choose another vault'), findsOneWidget);
    });

    testWidgets('offers to choose another one', (tester) async {
      await open(tester);
      expect(find.textContaining('doesn’t have access'), findsOneWidget);
      final button = find.text('Choose a vault');
      await tester.tap(button);
      await tester.pumpAndSettle();
      // Nothing chosen, so it can be tried again.
      expect(result, isNull);

      provider.choice = _file('new');
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(openedId(), 'new');
      expect(provider.asked, [null, null]);
    });

    testWidgets('says if the chosen file is not a vault', (tester) async {
      provider
        ..isAuthenticated = false
        ..notAVault = true;
      await open(tester);
      await tester.tap(find.text('Choose a vault'));
      await tester.pumpAndSettle();
      expect(find.text('Not a vault'), findsOneWidget);
      expect(find.textContaining('photo.jpg'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(result, isNull);

      // Still there, to choose another one.
      provider
        ..notAVault = false
        ..choice = _file('new');
      await tester.tap(find.text('Choose a vault'));
      await tester.pumpAndSettle();
      expect(openedId(), 'new');
    });

    testWidgets('signs in and chooses in one step', (tester) async {
      provider
        ..isAuthenticated = false
        ..choice = _file('new');
      await open(tester);
      await tester.tap(find.text('Choose a vault'));
      await tester.pumpAndSettle();
      expect(openedId(), 'new');
    });
  });

  group('without access, saving', () {
    test('says what is missing', () async {
      final vault = source();
      await expectLater(
        vault.write(Uint8List(1), null),
        throwsA(
          isA<StorageAccessRequiredException>().having(
            (e) => e.source,
            'source',
            same(vault),
          ),
        ),
      );
      provider.supported = false;
      await expectLater(
        vault.write(Uint8List(1), null),
        throwsA(isA<StorageFileChoiceRequiredException>()),
      );
    });

    Future<bool> solve(
      WidgetTester tester, {
      required String button,
      CloudStorageEntity? choice,
      Future<void> Function()? afterwards,
    }) async {
      provider.choice = choice;
      await start(tester);
      final solved = DialogUtils.showSaveError(
        context,
        StorageAccessRequiredException(source()),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('old.kdbx'), findsOneWidget);
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      await afterwards?.call();
      return await solved;
    }

    testWidgets('goes on with the same vault', (tester) async {
      expect(
        await solve(tester, button: 'Choose a vault', choice: _file('old')),
        isTrue,
      );
      expect(provider.asked, ['old']);
    });

    testWidgets('never goes on with another vault', (tester) async {
      expect(
        await solve(
          tester,
          button: 'Choose a vault',
          choice: _file('new'),
          afterwards: () async {
            expect(find.textContaining('a different vault'), findsOneWidget);
            await tester.tap(find.text('OK'));
          },
        ),
        isFalse,
      );
    });

    testWidgets('goes on if only the sign-in was missing', (tester) async {
      provider.isAuthenticated = false;
      expect(await solve(tester, button: 'Choose a vault'), isTrue);
      // It was not, so choosing nothing means no.
      expect(await solve(tester, button: 'Choose a vault'), isFalse);
      expect(provider.asked, ['old', 'old']);
    });

    testWidgets('can be cancelled', (tester) async {
      expect(await solve(tester, button: 'Cancel'), isFalse);
      expect(provider.asked, isEmpty);
    });
  });
}
