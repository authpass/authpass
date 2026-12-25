import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/database_comparison.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';

import 'util/kdbx3_fixture.dart';
import 'util/test_util.dart';

class _FakeAppDataBloc extends Fake implements AppDataBloc {
  var data = AppData();

  @override
  Future<AppData> load() async => data;
}

class _FakeCloudStorageBloc extends Fake implements CloudStorageBloc {}

class _FakeAnalytics extends Fake implements Analytics {}

class _Bloc extends KdbxBloc {
  _Bloc({
    required super.env,
    required super.appDataBloc,
    required super.analytics,
    required super.cloudStorageBloc,
  });

  var files = OpenedKdbxFiles({});

  @override
  OpenedKdbxFiles get openedFiles => files;
}

void main() {
  final format = KdbxFormat();
  late Uint8List stored;

  setUpAll(() async => stored = await createKdbx3Fixture());

  Future<ComparedDatabase> read(String name) async => ComparedDatabase.picked(
    name: name,
    file: await format.read(stored, kdbx3FixtureCredentials()),
  );

  KdbxEntry entryIn(ComparedDatabase database, String label) => database
      .file
      .body
      .rootGroup
      .getAllEntries()
      .singleWhere((entry) => entry.label == label);

  group('of two databases', () {
    late ComparedDatabase first;
    late ComparedDatabase second;

    setUp(() async {
      first = await read('first');
      second = await read('second');
    });

    tearDown(() {
      first.dispose();
      second.dispose();
    });

    test('takes the one which was changed last as the newer one', () {
      entryIn(
        second,
        'Login',
      ).setString(KdbxKeyCommon.USER_NAME, PlainValue('synthetic'));
      entryIn(
        second,
        'Login',
      ).times.lastModificationTime.set(DateTime.utc(2100));
      for (final comparison in [
        DatabaseComparison.of(first, second),
        DatabaseComparison.of(second, first),
      ]) {
        expect(comparison.older, same(first));
        expect(comparison.newer, same(second));
      }
    });

    test('takes the first one as the newer one if both are the same', () {
      final comparison = DatabaseComparison.of(first, second);
      expect(comparison.newer, same(first));
      expect(comparison.differences.isEmpty, isTrue);
      expect(comparison.hasNothingInCommon, isFalse);
    });

    test('can be turned around', () {
      final root = second.file.body.rootGroup;
      final entry = KdbxEntry.create(second.file, root);
      root.addEntry(entry);
      entry
        ..setString(KdbxKeyCommon.TITLE, PlainValue('Added'))
        ..times.lastModificationTime.set(DateTime.utc(2100));
      final comparison = DatabaseComparison.of(first, second);
      expect(
        comparison.differences.objects.single.kind,
        DifferenceKind.added,
      );

      final swapped = comparison.swapped();
      expect(swapped.older, same(comparison.newer));
      expect(swapped.newer, same(comparison.older));
      expect(swapped.differences.objects.single.kind, DifferenceKind.deleted);
    });

    test('has nothing in common with a separate one', () {
      final other = format.create(kdbx3FixtureCredentials(), 'Synthetic');
      final entry = KdbxEntry.create(other, other.body.rootGroup);
      other.body.rootGroup.addEntry(entry);
      // It looks the same, but is another entry.
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Login'));
      final comparison = DatabaseComparison.of(
        first,
        ComparedDatabase.picked(name: 'other', file: other),
      );
      expect(comparison.hasNothingInCommon, isTrue);
    });

    test('counts entries without the recycle bin', () {
      first.file.deleteEntry(entryIn(first, 'Other'));
      expect(first.entryCount, 1);
      expect(second.entryCount, 2);
    });

    test('logs nothing about a recycle bin which does not exist', () async {
      for (final database in [first, second]) {
        database.file.body.meta.recycleBinUUID.set(KdbxUuid.random());
      }
      final logged = <LogRecord>[];
      final log = Logger.root.onRecord.listen(logged.add);
      addTearDown(log.cancel);
      final comparison = DatabaseComparison.of(first, second);
      expect(comparison.differences.isEmpty, isTrue);
      expect(first.entryCount, 2);
      expect(logged, isEmpty);
    });

    test('changes neither of them', () {
      final before = second.file.body.toXml().toXmlString();
      entryIn(first, 'Other').setString(KdbxKeyCommon.URL, PlainValue('a'));
      final dirty = {...first.file.dirtyObjects};
      DatabaseComparison.of(first, second).swapped();
      expect(second.file.body.toXml().toXmlString(), before);
      expect(second.file.isDirty, isFalse);
      expect(first.file.dirtyObjects, dirty);
    });

    test('does not have the name in its description', () {
      expect(first.toString(), isNot(contains('first')));
    });
  });

  // Every program writes the same content in another way.
  group('a file of another program is the same after AuthPass saved it:', () {
    const files = {
      'KeePass, KDBX 3': 'keepass2test.kdbx',
      'KeePass, KDBX 4': 'keepass2kdbx4binaries.kdbx',
      'KeePassXC, KDBX 3': 'test_files/binarytest-keepassxc.kdbx',
      'KeePassXC, KDBX 4': 'test_files/tombstonetest.kdbx',
    };
    for (final MapEntry(key: program, value: path) in files.entries) {
      test(program, () async {
        final bytes = await TestUtil.filePath(
          '../deps/kdbx.dart/test/$path',
        ).readAsBytes();
        final credentials = Credentials(ProtectedValue.fromString('asdf'));
        final original = await format.read(bytes, credentials);
        expect(program, startsWith('${original.body.meta.generator.get()},'));
        final file = await format.read(bytes, credentials);
        if (file.header.version < KdbxVersion.V4) {
          file.upgrade(4);
        }
        final saved = await format.read(await file.save(), credentials);
        for (final comparison in [
          KdbxComparison.of(original, saved),
          KdbxComparison.of(saved, original),
        ]) {
          expect(comparison.isEmpty, isTrue, reason: '$comparison');
        }
      });
    }
  });

  group('reading a file only to compare it', () {
    late KdbxBloc bloc;
    late KdbxFile open;

    setUp(() async {
      bloc = KdbxBloc(
        env: await TestUtil.createEnv(),
        appDataBloc: _FakeAppDataBloc(),
        analytics: _FakeAnalytics(),
        cloudStorageBloc: _FakeCloudStorageBloc(),
        kdbxFormat: format,
      );
      open = await format.read(stored, kdbx3FixtureCredentials());
    });

    tearDown(() {
      bloc.dispose();
      open.dispose();
    });

    Future<Uint8List> withPassword(String password) => format
        .create(Credentials(ProtectedValue.fromString(password)), 'other')
        .save();

    // The fakes throw if it is added to the recent files.
    test('uses the password of the open one, and does not open it', () async {
      final file = await bloc.readForComparison(stored, open: open);
      expect(file, isNotNull);
      expect(file, isNot(same(open)));
      expect(bloc.openedFiles.length, 0);
    });

    test('needs another password', () async {
      final bytes = await withPassword('another');
      await expectLater(
        bloc.readForComparison(bytes, open: open),
        throwsA(isA<KdbxInvalidKeyException>()),
      );
      await expectLater(
        bloc.readForComparisonWithPassword(bytes, password: 'wrong'),
        throwsA(isA<KdbxInvalidKeyException>()),
      );
      expect(
        await bloc.readForComparisonWithPassword(bytes, password: 'another'),
        isNotNull,
      );
      expect(bloc.openedFiles.length, 0);
    });

    test('can have an empty password', () async {
      final bytes = await withPassword('');
      expect(
        await bloc.readForComparisonWithPassword(bytes, password: ''),
        isNotNull,
      );
    });

    test('is dropped if the app is locked in the meantime', () async {
      final right = bloc.readForComparison(stored, open: open);
      bloc.cancelPendingUnlocks();
      expect(await right, isNull);

      final wrong = bloc.readForComparisonWithPassword(
        stored,
        password: 'wrong',
      );
      bloc.cancelPendingUnlocks();
      expect(await wrong, isNull);
    });
  });

  group('the permission of Android for a chosen file', () {
    const channel = MethodChannel('design.codeux.file_picker_writable');
    const chosen = 'content://synthetic/document/chosen';
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    late _FakeAppDataBloc appData;
    late _Bloc bloc;
    late List<Object?> released;

    setUp(() async {
      released = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'disposeIdentifier') {
          released.add((call.arguments as Map)['identifier']);
        }
        return null;
      });
      appData = _FakeAppDataBloc();
      bloc = _Bloc(
        env: await TestUtil.createEnv(),
        appDataBloc: appData,
        analytics: _FakeAnalytics(),
        cloudStorageBloc: _FakeCloudStorageBloc(),
      );
    });

    tearDown(() {
      bloc.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });

    FileSourceLocal source(String uri) => FileSourceLocal(
      FileSourceLocal.localFile('/data/synthetic.kdbx'),
      uuid: 'synthetic',
      filePickerIdentifier:
          '{"identifier":"$uri","persistable":"true","uri":"$uri"}',
    );

    test('is given up, but not the one of another recent file', () async {
      appData.data = AppData(
        (b) => b.previousFiles.add(
          OpenedFile.fromFileSource(source('$chosen-other'), 'Synthetic'),
        ),
      );
      await bloc.forgetAndroidDocument(chosen);
      expect(released, [chosen]);
    });

    test('is kept for a recent file', () async {
      appData.data = AppData(
        (b) => b.previousFiles.add(
          OpenedFile.fromFileSource(source(chosen), 'Synthetic'),
        ),
      );
      await bloc.forgetAndroidDocument(chosen);
      expect(released, isEmpty);
    });

    test('is kept for an open file', () async {
      final open = source(chosen);
      bloc.files = OpenedKdbxFiles({
        open: KdbxOpenedFile(
          fileSource: open,
          openedFile: OpenedFile.fromFileSource(open, 'Synthetic'),
          kdbxFile: await format.read(stored, kdbx3FixtureCredentials()),
          kdbxFileContent: FileContent(stored),
        ),
      });
      await bloc.forgetAndroidDocument(chosen);
      expect(released, isEmpty);
    });

    test('does not matter if Android refuses', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'SecurityException'),
      );
      await bloc.forgetAndroidDocument(chosen);
    });
  });
}
