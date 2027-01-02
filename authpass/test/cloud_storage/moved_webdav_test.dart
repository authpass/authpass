import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart' show Color;

import '../util/fast_argon2.dart';
import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';
import '../util/memory_cloud_helper.dart';
import '../util/secure_storage_util.dart';
import '../util/test_util.dart';
import '../util/webdav_server_util.dart';

const _type = 'WebDavProvider';
const _before = 'https://before.example/dav/';
const _after = 'https://after.example/files/somebody/';
const _pathBefore = '/dav/My folder/vault.kdbx';
const _pathAfter = '/files/somebody/My folder/vault.kdbx';

/// Without storages of others, which need plugins.
class _WebDavEnv extends TestEnv {
  _WebDavEnv() : super(EnvSecrets.nullSecrets);

  @override
  bool get featureCloudStorageProprietary => false;
}

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Analytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _Events();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Remembers where the vaults are, like the real one.
class _AppData extends FakeAppDataBloc {
  @override
  Future<OpenedFile> openedFile(
    FileSource file, {
    required String? name,
    OpenedFile? oldFile,
    Color? defaultColor,
  }) => update((b, data) {
    final opened = OpenedFile.fromFileSource(file, name);
    b.previousFiles
      ..removeWhere((old) => old.uuid == file.uuid)
      ..add(opened);
    return opened;
  });
}

final _format = KdbxFormat(FastArgon2());

Future<Uint8List> _vault(String title) async {
  final file = _format.create(kdbx3FixtureCredentials(), 'Vault');
  _addEntry(file, title);
  return await file.save();
}

/// [stored] after somebody added [title] on another device.
Future<Uint8List> _changed(Uint8List stored, String title) async {
  final file = await _format.read(stored, kdbx3FixtureCredentials());
  _addEntry(file, title);
  return await file.save();
}

void _addEntry(KdbxFile file, String title) => file.body.rootGroup.addEntry(
  KdbxEntry.create(file, file.body.rootGroup)
    ..setString(KdbxKeyCommon.TITLE, PlainValue(title)),
);

Set<String?> _titles(KdbxFile file) => {
  for (final entry in file.body.rootGroup.entries) ...[
    entry.label,
  ],
};

/// A WebDAV server which gets another address. All servers give the first
/// version of a file the same `ETag`.
void main() {
  late FakeSecureStorage storage;
  late PathUtil paths;
  late _AppData appData;
  late CloudStorageBloc clouds;
  late KdbxBloc vaults;
  late MemoryDav before;
  late MemoryDav after;
  late MemoryDav other;

  void Function(Uri uri)? onRequest;

  /// Runs before something is saved.
  void Function()? onSave;

  /// Holds back saving until it completes.
  Completer<void>? saveGate;

  /// New objects, like after a start.
  Future<void> start() async {
    clouds = CloudStorageBloc(
      _WebDavEnv(),
      paths,
      MockAnalytics() as Analytics,
    );
    vaults = KdbxBloc(
      env: await TestUtil.createEnv(),
      appDataBloc: appData,
      analytics: _Analytics(),
      cloudStorageBloc: clouds,
      kdbxFormat: _format,
      quickUnlockStorage: UntouchedQuickUnlock(),
      autofillMirror: RecordingMirror(),
    );
    await clouds.loadAccounts();
  }

  setUp(() {
    storage = FakeSecureStorage();
    paths = MemoryCloudHelper().pathUtil;
    appData = _AppData();
    before = MemoryDav();
    after = MemoryDav(folder: '/files/somebody/');
    other = MemoryDav();
    saveGate = null;
    onSave = null;
  });

  /// Everything in [body] reaches the servers by their names.
  void testMoved(String description, Future<void> Function() body) => test(
    description,
    () => http.runWithClient(
      () async {
        await start();
        await body();
      },
      () => davClient(
        {
          'before.example': before,
          'after.example': after,
          'other.example': other,
        },
        before: (request) async {
          onRequest?.call(request.url);
          if (request.method == 'PUT') {
            onSave?.call();
            await saveGate?.future;
          }
        },
      ),
    ),
  );

  CloudStorageProvider provider() => clouds.providerById(_type)!;

  Future<CloudStorageProvider> add(String address, MemoryDav server) async {
    final adding = await clouds.startAdding(
      clouds.availableCloudStorage.firstWhere((kind) => kind.type == _type),
      used: appData.appData.cloudStorageIds,
    );
    await signInToDav(adding.provider, address, server);
    return (await adding.finish()).provider;
  }

  Future<bool> move(
    String address,
    MemoryDav server, {
    CloudStorageProvider? of,
  }) => clouds.changeAddress(
    (of ?? provider()) as CloudStorageOnServer,
    (prompt) async {
      expect(prompt.data.changesAddress, isTrue);
      prompt.result(
        // The user name can't be changed there.
        UrlUsernamePasswordResult(address, 'ignored', server.password),
      );
    },
  );

  FileSourceCloudStorage recent() =>
      appData.appData.previousFiles.single.toFileSource(clouds)
          as FileSourceCloudStorage;

  /// What the list of recent vaults has about the place.
  Map<String, String?> storedPlace() => recent().fileInfo;

  /// The way unlocking does: whoever opens a vault gets its copy, and the
  /// current version is loaded in the background.
  Future<KdbxFile> open(FileSourceCloudStorage source) async {
    final results = StreamIterator(
      vaults.openFile(source, kdbx3FixtureCredentials()),
    );
    await results.moveNext();
    await vaults.continueLoadInBackground(
      results,
      debugName: 'test',
      fileSource: source,
    );
    // The copy is written in the background.
    await pumpEventQueue();
    return vaults.fileForFileSource(source)!.kdbxFile;
  }

  /// Adds the server and opens its vault.
  Future<(FileSourceCloudStorage, KdbxFile)> openFirst() async {
    final added = await add(_before, before);
    final file = (await added.list()).results.single!;
    final source = FileSourceCloudStorage(
      provider: added,
      fileInfo: file.toSimpleFileInfo(),
      uuid: 'vault',
    );
    return (source, await open(source));
  }

  Future<Set<String?>> titlesAfter() async => _titles(
    await _format.read(
      after.files[Uri.encodeFull(_pathAfter)]!,
      kdbx3FixtureCredentials(),
    ),
  );

  void putBefore(Uint8List bytes) =>
      before.put(Uri.encodeFull(_pathBefore), bytes);

  void putAfter(Uint8List bytes) =>
      after.put(Uri.encodeFull(_pathAfter), bytes);

  OfflineReason? reason(FileSourceCloudStorage source) =>
      vaults.offlineCopies.value[source]?.reason;

  for (final isWhole in [false, true]) {
    group('with ${isWhole ? 'whole addresses' : 'only paths'} of files', () {
      late Uint8List vault;

      setUp(() async {
        before = MemoryDav(
          calledItself: isWhole ? 'https://before.example' : '',
        );
        after = MemoryDav(
          folder: '/files/somebody/',
          calledItself: isWhole ? 'https://after.example' : '',
        );
        vault = await _vault('One');
        putBefore(vault);
      });

      testMoved('an open vault goes on at its new place', () async {
        final (source, file) = await openFirst();
        final path = source.displayPath;
        putAfter(vault);
        before.requests.clear();

        expect(await move(_after, after), isTrue);
        await vaults.followMovedVaults(provider());
        expect(reason(source), isNull);
        expect(file.hasChangesToSave, isFalse);
        expect(source.displayPath, path);
        expect(storedPlace(), source.fileInfo);
        expect(storedPlace()['move'], isNotNull);

        _addEntry(file, 'New');
        await vaults.saveFile(file);
        expect(await titlesAfter(), {'One', 'New'});
        expect(before.files.values.single, same(vault));
        expect(before.requests, isEmpty);

        // Everything is settled after a start, too.
        await start();
        after.requests.clear();
        final again = await open(recent());
        expect(_titles(again), {'One', 'New'});
        expect(after.requests, [
          'GET ${Uri.encodeFull(_pathAfter)}',
        ]);
        expect(before.requests, isEmpty);
      });

      testMoved('a vault which was not open follows later', () async {
        await openFirst();
        await start();
        putAfter(await _changed(vault, 'Elsewhere'));
        before.requests.clear();
        await move(_after, after);
        final place = storedPlace();

        await start();
        final source = recent();
        expect(source.fileInfo, place);
        final file = await open(source);
        expect(_titles(file), {'One', 'Elsewhere'});
        expect(file.hasChangesToSave, isFalse);
        expect(reason(source), isNull);
        expect(storedPlace(), isNot(place));
        expect(before.requests, isEmpty);
      });

      testMoved('a second move counts from where the vault was', () async {
        await openFirst();
        await move('https://other.example/dav/', other);
        putAfter(vault);
        await move(_after, after);
        await start();
        final source = recent();
        final file = await open(source);
        expect(reason(source), isNull);
        _addEntry(file, 'New');
        await vaults.saveFile(file);
        expect(await titlesAfter(), {'One', 'New'});
        expect(other.requests, ['PROPFIND /dav/']);
      });
    });
  }

  group('what is at the new place', () {
    late Uint8List vault;

    setUp(() async {
      vault = await _vault('One');
      putBefore(vault);
    });

    testMoved('can be a newer version with the same ETag', () async {
      final (source, file) = await openFirst();
      putAfter(await _changed(vault, 'Elsewhere'));
      await move(_after, after);

      // Saving is the first thing which happens.
      _addEntry(file, 'New');
      await vaults.saveFile(file);
      expect(await titlesAfter(), {'One', 'Elsewhere', 'New'});
      expect(storedPlace(), source.fileInfo);
    });

    testMoved('is not overwritten by saves which started before', () async {
      final (source, file) = await openFirst();
      // The same versions as on the old server after the first save.
      putAfter(vault);
      putAfter(await _changed(vault, 'Elsewhere'));

      final gate = saveGate = Completer<void>();
      _addEntry(file, 'First');
      final saves = [vaults.saveFile(file)];
      await pumpEventQueue();
      _addEntry(file, 'Second');
      saves.add(vaults.saveFile(file));
      await pumpEventQueue();
      await move(_after, after);
      final following = vaults.followMovedVaults(provider());
      await pumpEventQueue();
      gate.complete();
      await saves.wait;
      await following;

      if (file.hasChangesToSave) {
        await vaults.saveFile(file);
      }
      expect(await titlesAfter(), {'One', 'Elsewhere', 'First', 'Second'});
      expect(storedPlace(), source.fileInfo);
      expect(reason(source), isNull);
    });

    testMoved('can be an older version', () async {
      final (_, file) = await openFirst();
      _addEntry(file, 'Only here');
      await vaults.saveFile(file);
      await start();
      // Somebody copied it to the new server before that.
      putAfter(vault);
      await move(_after, after);
      final place = storedPlace();

      // AuthPass can be closed before somebody saves it.
      for (var i = 0; i < 2; i++) {
        await start();
        final source = recent();
        final file = await open(source);
        expect(reason(source), isNull);
        expect(_titles(file), {'One', 'Only here'});
        expect(file.hasChangesToSave, isTrue);
        expect(await titlesAfter(), {'One'});
        expect(storedPlace(), place);
      }

      await vaults.saveFile(vaults.openedFiles.values.single.kdbxFile);
      expect(await titlesAfter(), {'One', 'Only here'});
      expect(storedPlace(), isNot(place));
    });

    for (final isSaving in [false, true]) {
      testMoved('can change before somebody saves what it does not have'
          '${isSaving ? ', also if saving fails' : ''}', () async {
        final (_, file) = await openFirst();
        _addEntry(file, 'Only here');
        await vaults.saveFile(file);
        putAfter(vault);
        await move(_after, after);
        await vaults.followMovedVaults(provider());
        putAfter(await _changed(vault, 'Elsewhere'));
        final source = vaults.openedFiles.values.single.fileSource;
        if (isSaving) {
          final newer = await _changed(vault, 'Elsewhere');
          var saves = 0;
          onSave = () {
            // Somebody is faster, and then the connection is lost.
            if (++saves > 1) {
              throw http.ClientException('Connection reset by peer');
            }
            putAfter(newer);
          };
          await expectLater(vaults.saveFile(file), throwsA(anything));
          expect(saves, 2);
          onSave = null;
        } else {
          expect(await vaults.loadChange(source), LoadedChange.merged);
        }
        await pumpEventQueue();
        expect(_titles(file), {'One', 'Only here', 'Elsewhere'});

        // AuthPass is closed before somebody saves it.
        await start();
        final again = await open(recent());
        expect(_titles(again), {'One', 'Only here', 'Elsewhere'});
        expect(again.hasChangesToSave, isTrue);
        await vaults.saveFile(again);
        expect(await titlesAfter(), {'One', 'Only here', 'Elsewhere'});
      });
    }

    testMoved('is merged with changes which are not saved yet', () async {
      final (source, file) = await openFirst();
      _addEntry(file, 'New');
      putAfter(await _changed(vault, 'Elsewhere'));
      await move(_after, after);
      await vaults.followMovedVaults(provider());
      expect(reason(source), isNull);
      expect(_titles(file), {'One', 'Elsewhere', 'New'});
      expect(file.hasChangesToSave, isTrue);
      expect(await titlesAfter(), {'One', 'Elsewhere'});
      await vaults.saveFile(file);
      expect(await titlesAfter(), {'One', 'Elsewhere', 'New'});
    });

    for (final (description, put) in [
      ('another vault', () async => putAfter(await _vault('Another'))),
      ('no vault', () async => putAfter(utf8.encode('<html></html>'))),
      ('nothing', () async {}),
    ]) {
      testMoved('can be $description, which stays as it is', () async {
        final (source, file) = await openFirst();
        await put();
        final there = {...after.files};
        await move(_after, after);
        final place = storedPlace();
        await vaults.followMovedVaults(provider());
        expect(reason(source), OfflineReason.moved);
        expect(vaults.offlineCopies.value[source]!.needsUser, isTrue);

        _addEntry(file, 'New');
        await expectLater(
          vaults.saveFile(file),
          throwsA(isA<StorageMovedException>()),
        );
        expect(_titles(file), {'One', 'New'});
        expect(after.files, there);
        expect(storedPlace(), place);

        // Neither after a start, where the copy still opens.
        await start();
        final again = recent();
        expect(_titles(await open(again)), {'One'});
        expect(reason(again), OfflineReason.moved);
        expect(await vaults.loadChange(again), LoadedChange.none);

        // Somebody copies it there after all.
        putAfter(vault);
        expect(await vaults.loadOfflineCopies(), OfflineLoadResult.done);
        expect(reason(again), isNull);
        expect(storedPlace(), isNot(place));
      });
    }

    testMoved('is unknown if the vault was not below the address', () async {
      await add(_before, before);
      final source = FileSourceCloudStorage(
        provider: provider(),
        fileInfo: {'id': '/elsewhere/vault.kdbx', 'name': 'vault.kdbx'},
        uuid: 'vault',
      );
      before.put('/elsewhere/vault.kdbx', vault);
      await open(source);
      after.put('/elsewhere/vault.kdbx', vault);
      await move(_after, after);
      after.requests.clear();
      await vaults.followMovedVaults(provider());
      expect(reason(source), OfflineReason.moved);
      expect(after.requests, isEmpty);
    });

    testMoved('is not asked for without a copy to compare with', () async {
      final added = await add(_before, before);
      final file = (await added.list()).results.single!;
      putAfter(vault);
      await move(_after, after);
      after.requests.clear();
      final source = FileSourceCloudStorage(
        provider: added,
        fileInfo: file.toSimpleFileInfo(),
        uuid: 'vault',
      );
      await expectLater(
        source.contentPreCache(),
        throwsA(isA<StorageMovedException>()),
      );
      await expectLater(
        source.loadVersion(),
        throwsA(isA<StorageMovedException>()),
      );
      await expectLater(
        added.loadFileIdentity(source.fileInfo),
        throwsA(isA<FileMovedException>()),
      );
      expect(after.requests, isEmpty);

      // From the list of files there, it opens like any other.
      final there = (await added.list()).results.single!;
      expect(
        _titles(
          await open(
            FileSourceCloudStorage(
              provider: added,
              fileInfo: there.toSimpleFileInfo(),
              uuid: 'from there',
            ),
          ),
        ),
        {'One'},
      );
      expect(vaults.offlineCopies.value, isEmpty);
    });

    testMoved('waits while the server can not be reached', () async {
      final (source, _) = await openFirst();
      putAfter(vault);
      await move(_after, after);
      final password = after.password;
      after.password = 'changed';
      await vaults.followMovedVaults(provider());
      expect(reason(source), OfflineReason.noAccess);
      after.password = password;
      await vaults.loadOfflineCopies(regained: provider());
      expect(reason(source), isNull);
      expect(storedPlace(), source.fileInfo);
    });
  });

  group('the account', () {
    List<StorageMove> moves() => clouds.accountById(_type)!.moves;

    testMoved('has the new name, and keeps its moves', () async {
      await add(_before, before);
      expect(await move(_after, after), isTrue);
      expect(provider().nameOnScreen, 'after.example');
      expect(moves().single.from, _before);
      final known = moves();

      // Adding it again, and signing out and in again.
      await add(_after, after);
      expect(moves(), known);
      await start();
      expect(moves(), known);
      await provider().logout();
      await start();
      await signInToDav(provider(), _after, after);
      await start();
      expect(moves(), known);
      await provider().list();
    });

    testMoved('is not changed by its own address', () async {
      await add(_before, before);
      expect(await move('https://BEFORE.example:443/dav', before), isTrue);
      expect(moves(), isEmpty);
    });

    testMoved('can not get the address of another one', () async {
      await add(_before, before);
      final second = await add('https://other.example/dav/', other);
      final records = {...storage.records};
      await expectLater(
        move(_before, before, of: second),
        throwsA(
          isA<AccountAlreadyThereException>().having(
            (e) => e.provider.id,
            'provider',
            _type,
          ),
        ),
      );
      expect(storage.records, records);
      await second.list();
      expect(other.requests, hasLength(2));
    });

    testMoved('stays as it is if nobody can sign in there', () async {
      await add(_before, before);
      final records = {...storage.records};
      await expectLater(
        move('https://gone.example/', after),
        throwsA(anything),
      );
      after.password = 'another';
      await expectLater(
        clouds.changeAddress(
          provider() as CloudStorageOnServer,
          (prompt) async =>
              prompt.result(UrlUsernamePasswordResult(_after, '', 'wrong')),
        ),
        throwsA(anything),
      );
      expect(
        await clouds.changeAddress(
          provider() as CloudStorageOnServer,
          (prompt) async => prompt.result(null),
        ),
        isFalse,
      );
      expect(storage.records, records);
      await provider().list();
    });

    for (final isFurther in [false, true]) {
      for (final closes in [false, true]) {
        testMoved(
          'of a ${isFurther ? 'further' : 'first'} server moves '
          'completely or not at all, whatever '
          '${closes ? 'is stored before AuthPass closes' : 'fails'}',
          () async {
            if (isFurther) {
              await add('https://other.example/dav/', other);
            }
            final id = (await add(_before, before)).id;
            final records = {...storage.records};
            for (var step = 1; ; step++) {
              storage
                ..restart()
                ..records.clear()
                ..records.addAll(records);
              await start();
              storage.changes = 0;
              if (closes) {
                storage.closedAfter = step;
              } else {
                storage.failingChange = step;
              }
              try {
                await move(_after, after, of: clouds.providerById(id));
              } catch (_) {
                // Nothing else may happen.
              }
              final isOver = storage.changes < step;
              storage.restart();
              await start();
              final account = clouds.accountById(id)!;
              final hasMoved = account.address == _after;
              expect(account.address, hasMoved ? _after : _before);
              expect(account.moves, hasLength(hasMoved ? 1 : 0));
              final server = hasMoved ? after : before;
              server.requests.clear();
              await clouds.providerById(id)!.list();
              expect(server.requests, hasLength(1), reason: 'step $step');
              if (isOver) {
                expect(hasMoved, isTrue);
                expect(step, greaterThan(1));
                break;
              }
            }
          },
        );
      }
    }
  });

  group('a sign-in only goes to its own server', () {
    testMoved('whatever a vault remembers', () async {
      other.put('/dav/vault.kdbx', await _vault('Other'));
      final added = await add(_before, before);
      final source = FileSourceCloudStorage(
        provider: added,
        fileInfo: {'id': 'https://other.example/dav/vault.kdbx'},
        uuid: 'vault',
      );
      await expectLater(
        source.contentPreCache(),
        throwsA(
          isA<LoadFileException>().having(
            (e) => '$e',
            'text',
            isNot(contains('example')),
          ),
        ),
      );
      expect(other.requests, isEmpty);
      expect(other.refused, 0);
    });

    testMoved('also if it changes during a save', () async {
      putBefore(await _vault('One'));
      before.tellsVersionOfSave = false;
      after.password = 'another';
      final (_, file) = await openFirst();
      final gate = saveGate = Completer<void>();
      _addEntry(file, 'New');
      final save = vaults.saveFile(file);
      await pumpEventQueue();
      await move(_after, after);
      gate.complete();
      await save;
      expect(before.refused, 0);
      expect(before.requests.last, 'HEAD ${Uri.encodeFull(_pathBefore)}');
    });

    testMoved('with the address which somebody entered', () async {
      putBefore(await _vault('One'));
      await openFirst();
      for (final host in ['before.example:8080', 'www.before.example']) {
        await start();
        final asked = <Uri>[];
        onRequest = asked.add;
        final source = FileSourceCloudStorage(
          provider: provider(),
          fileInfo: {
            'id': 'http://$host${Uri.encodeFull(_pathBefore)}',
            'name': 'vault.kdbx',
          },
          uuid: 'vault',
        );
        expect(_titles(await open(source)), {'One'});
        expect(reason(source), isNull);
        expect(asked, isNotEmpty);
        for (final uri in asked) {
          expect(uri.origin, 'https://before.example');
        }
        onRequest = null;
      }
      // The list has the right place by now.
      expect(storedPlace()['id'], Uri.encodeFull(_pathBefore));
    });

    testMoved('whatever the server calls itself', () async {
      before = MemoryDav(calledItself: 'http://internal:8080');
      putBefore(await _vault('One'));
      final (_, file) = await openFirst();
      expect(_titles(file), {'One'});
    });
  });
}
