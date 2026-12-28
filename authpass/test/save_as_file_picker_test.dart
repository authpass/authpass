import 'dart:io' as io;

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:clock/clock.dart';
import 'package:file/local.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'util/kdbx3_fixture.dart';
import 'util/kdbx4_upgrade_util.dart';

const _pickerChannel = MethodChannel('design.codeux.file_picker_writable');
const _pathChannel = MethodChannel('plugins.flutter.io/path_provider');

/// The Android file picker with a storage which, like Google Drive, drops a new
/// file if it is written again before it was uploaded.
class _Picker {
  _Picker(this.tempDir);

  final io.Directory tempDir;
  String host = 'com.google.android.apps.docs.storage';
  bool cancel = false;
  bool failCreate = false;
  bool uploaded = false;

  final written = <Uint8List>[];
  var reads = 0;
  var _dropped = false;

  String get _uri => 'content://$host/document/synthetic';

  Future<Object?> call(MethodCall call) async {
    switch (call.method) {
      case 'openFilePickerForCreate':
        if (cancel) {
          return null;
        }
        if (failCreate) {
          throw PlatformException(code: 'FatalError');
        }
        return _write(call);
      case 'writeFileWithIdentifier':
        _checkAccess();
        final result = _write(call);
        // Drive accepts the write, and drops the file a moment later.
        _dropped = !uploaded;
        return result;
      case 'readFileWithIdentifier':
        reads++;
        _checkAccess();
        final copy = io.File('${tempDir.path}/read-$reads');
        copy.writeAsBytesSync(written.last);
        return _info(copy.path);
    }
    throw MissingPluginException(call.method);
  }

  void _checkAccess() {
    if (_dropped) {
      throw PlatformException(code: 'SecurityException');
    }
  }

  Map<String, String> _write(MethodCall call) {
    final path = (call.arguments as Map)['path'] as String;
    written.add(io.File(path).readAsBytesSync());
    return _info(path);
  }

  Map<String, String> _info(String path) => {
    'path': path,
    'identifier': _uri,
    'persistable': 'true',
    'uri': _uri,
    'fileName': 'copy.kdbx',
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late io.Directory tempDir;
  late _Picker picker;
  late UpgradeHarness harness;

  setUp(() async {
    tempDir = io.Directory.systemTemp.createTempSync('save_as_file_picker');
    picker = _Picker(tempDir);
    messenger.setMockMethodCallHandler(_pickerChannel, picker.call);
    messenger.setMockMethodCallHandler(
      _pathChannel,
      (call) async => tempDir.path,
    );
    final checkDelay = FileSourceLocal.createdFileCheckDelay;
    FileSourceLocal.createdFileCheckDelay = Duration.zero;
    addTearDown(() => FileSourceLocal.createdFileCheckDelay = checkDelay);
    FileSourceLocal.recoveryCopies = RecoveryCopies(
      directory: const LocalFileSystem().directory('${tempDir.path}/copies'),
    );
    addTearDown(() => FileSourceLocal.recoveryCopies = RecoveryCopies());

    final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Synthetic');
    harness = await UpgradeHarness.open(await file.save());
  });

  tearDown(() async {
    harness.bloc.dispose();
    messenger.setMockMethodCallHandler(_pickerChannel, null);
    messenger.setMockMethodCallHandler(_pathChannel, null);
    // Temporary files are deleted without waiting for it.
    await pumpEventQueue();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<KdbxOpenedFile?> saveAs() => harness.bloc.saveAsPickedFile(
    harness.opened,
    (bytes) => FileSourceLocal.createWithFilePicker(
      fileName: 'copy.kdbx',
      bytes: bytes,
      uuid: 'picked',
    ),
  );

  void rename(String name) => harness.file.body.meta.databaseName.set(name);

  Future<String?> storedName() async => (await KdbxFormat().read(
    picker.written.last,
    kdbx3FixtureCredentials(),
  )).body.meta.databaseName.get();

  test('writes the database as the only content of the new file', () async {
    final file = harness.file;
    rename('Changed');

    final saved = (await saveAs())!;

    expect(picker.written, hasLength(1));
    expect(await storedName(), 'Changed');
    expect(saved.fileSource.uuid, 'picked');
    expect(saved.fileSource.lastContent!.content, picker.written.single);
    expect(harness.bloc.fileForKdbxFile(file).fileSource, saved.fileSource);
    expect(harness.source.written, isEmpty);
    expect(file.isDirty, isFalse);
  });

  for (final changed in [false, true]) {
    test('canceling keeps the open file, changed: $changed', () async {
      final file = harness.file;
      picker.cancel = true;
      if (changed) {
        rename('Changed');
      }

      expect(await saveAs(), isNull);
      expect(picker.written, isEmpty);
      expect(harness.bloc.fileForKdbxFile(file).fileSource, harness.source);
      expect(file.isDirty, changed);
    });
  }

  test('keeps the open file if the new one cannot be written', () async {
    final file = harness.file;
    rename('Changed');
    picker.failCreate = true;

    await expectLater(saveAs(), throwsA(isA<PlatformException>()));
    expect(harness.bloc.fileForKdbxFile(file).fileSource, harness.source);
    expect(file.isDirty, isTrue);
  });

  test('opens only one file picker at a time', () async {
    final file = harness.file;
    final first = saveAs();
    expect(await saveAs(), isNull);
    final saved = (await first)!;

    expect(picker.written, hasLength(1));
    expect(harness.bloc.fileForKdbxFile(file).fileSource, saved.fileSource);
  });

  for (final failed in [false, true]) {
    test('can be tried again, failed before: $failed', () async {
      if (failed) {
        picker.failCreate = true;
        await expectLater(saveAs(), throwsA(isA<PlatformException>()));
      } else {
        picker.cancel = true;
        expect(await saveAs(), isNull);
      }

      picker
        ..cancel = false
        ..failCreate = false;
      expect(await saveAs(), isNotNull);
      expect(picker.written, hasLength(1));
    });
  }

  test('a copy has unsaved changes, which stay unsaved', () async {
    final file = harness.file;
    rename('Changed');

    final copy = await harness.bloc.copyToBytes(file);

    final read = await KdbxFormat().read(copy, kdbx3FixtureCredentials());
    expect(read.body.meta.databaseName.get(), 'Changed');
    expect(file.isDirty, isTrue);
    expect(harness.source.written, isEmpty);
    expect(harness.bloc.fileForKdbxFile(file).fileSource, harness.source);

    await harness.bloc.saveFile(file);
    expect(harness.source.written, hasLength(1));
    expect(file.isDirty, isFalse);
  });

  test('a temporary folder is gone once its file was used', () async {
    late io.Directory folder;
    final result = await FileSourceLocal.createFileInNewTempDirectory(
      'copy.kdbx',
      (file) async {
        await file.writeAsString('synthetic');
        folder = file.parent;
        return 'written';
      },
    );

    expect(result, 'written');
    expect(folder.existsSync(), isFalse);
  });

  test('a temporary folder which is already gone is no error', () async {
    final result = await FileSourceLocal.createFileInNewTempDirectory(
      'copy.kdbx',
      (file) async {
        await file.parent.delete(recursive: true);
        return 'written';
      },
    );

    expect(result, 'written');
  });

  group('the next save', () {
    late KdbxFile file;

    Future<void> saveAsAndChange() async {
      file = harness.file;
      await saveAs();
      file.body.meta.databaseName.set('Changed later');
    }

    test('fails if the storage dropped the new file', () async {
      await saveAsAndChange();

      await expectLater(
        harness.bloc.saveFile(file),
        throwsA(isA<PlatformException>()),
      );
      expect(file.isDirty, isTrue);
    });

    test('works if the new file is still there', () async {
      picker.uploaded = true;
      await saveAsAndChange();

      await harness.bloc.saveFile(file);
      expect(await storedName(), 'Changed later');
      expect(file.isDirty, isFalse);
      expect(picker.reads, 1);
    });

    test('fails after the database was renamed as well', () async {
      await saveAsAndChange();
      final FileSource source = harness.bloc.fileForKdbxFile(file).fileSource;

      await expectLater(
        harness.bloc.saveAs(
          harness.bloc.fileForKdbxFile(file),
          source.copyWithDatabaseName('Changed later'),
        ),
        throwsA(isA<PlatformException>()),
      );
    });

    test('is not checked on the storage of the device', () async {
      picker
        ..host = 'com.android.externalstorage.documents'
        ..uploaded = true;
      await saveAsAndChange();

      await harness.bloc.saveFile(file);
      expect(picker.reads, 0);
    });

    test('is not checked some time later', () async {
      picker.uploaded = true;
      await saveAsAndChange();

      await withClock(
        Clock.fixed(clock.now().add(const Duration(minutes: 2))),
        () => harness.bloc.saveFile(file),
      );
      expect(picker.reads, 0);
    });
  });
}
