import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:authpass/bloc/app_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:simple_json_persistence/simple_json_persistence.dart';
// The IO backend exposes the test hooks for a partial write and gated rename.
// ignore: implementation_imports
import 'package:simple_json_persistence/src/persistence_io.dart' show StoreIo;

// The wire shape saved by 2.2.0, with a synthetic Android document identifier.
const _existingAppData = r'''
{
  "previousFiles": [
    {
      "uuid": "4c225897-1d6a-4bd6-b515-372e712fb2b6",
      "sourceType": "OpenedFilesSourceType.Local",
      "sourcePath": "/data/user/0/design.codeux.authpass/cache/picker-local.tmp",
      "name": "Picker Downloads",
      "filePickerIdentifier": "{\"identifier\":\"content://com.android.providers.downloads.documents/document/490\",\"persistable\":\"true\",\"uri\":\"content://com.android.providers.downloads.documents/document/490\",\"fileName\":\"picker-local.kdbx\"}"
    }
  ],
  "firstLaunchedAt": 1796815317652262,
  "lastBuildId": 167,
  "systemWideShortcuts": false
}
''';

void main() {
  test(
    'an interrupted AppData write keeps the previous JSON until retry publishes',
    () async {
      final directory = await Directory(
        '.dart_tool',
      ).createTemp('appdata-test-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File(p.join(directory.path, 'AppData.json'));
      await file.writeAsString(_existingAppData, flush: true);
      final ioStore = StoreIo(file);
      AppData fromJson(Map<String, dynamic> json) =>
          serializers.deserializeWith(AppData.serializer, json)!;
      final store = SimpleJsonPersistence.getForTypeWithDefault<AppData>(
        fromJson,
        name: 'AppData',
        defaultCreator: AppData.new,
        storeBackend: _FixtureBackend(ioStore),
      );

      final initial = await store.load();
      expect(initial.lastBuildId, 167);
      final recent = initial.previousFiles.single;
      expect(recent.name, 'Picker Downloads');
      expect(recent.filePickerIdentifier, contains('/document/490'));
      final next = initial.rebuild((b) => b.theme = AppDataTheme.dark);

      final staged = Completer<void>();
      final failWrite = Completer<void>();
      const diskError = FileSystemException(
        'Simulated disk error while writing',
      );
      final normalWrite = ioStore.writeData;
      ioStore.writeData = (pending, data) async {
        await pending.writeString(data.substring(0, data.length ~/ 2));
        await pending.flush();
        staged.complete();
        await failWrite.future;
        throw diskError;
      };
      final failing = expectLater(store.save(next), throwsA(same(diskError)));
      await staged.future;
      try {
        expect(await file.readAsString(), _existingAppData);
      } finally {
        failWrite.complete();
      }
      await failing;
      expect(await file.readAsString(), _existingAppData);

      ioStore.writeData = normalWrite;
      final renameReached = Completer<void>();
      final publish = Completer<void>();
      final normalRename = ioStore.renameFile;
      ioStore.renameFile = (pending, target) async {
        renameReached.complete();
        await publish.future;
        await normalRename(pending, target);
      };
      final retry = store.save(next);
      await renameReached.future;
      try {
        expect(await file.readAsString(), _existingAppData);
      } finally {
        publish.complete();
      }
      await retry;

      final reopened = fromJson(
        jsonDecode(await StoreIo(file).load()) as Map<String, dynamic>,
      );
      expect(reopened.theme, AppDataTheme.dark);
      expect(reopened.previousFiles.single, recent);
      expect(directory.listSync().map((entry) => entry.path), [file.path]);
    },
  );
}

class _FixtureBackend extends StoreBackend {
  _FixtureBackend(this.store);

  final StoreIo store;

  @override
  Future<Store> storeForFile(String name) async {
    expect(name, 'AppData');
    return store;
  }
}
