import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_models.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'util/kdbx3_fixture.dart';
import 'util/kdbx4_upgrade_util.dart';
import 'util/test_util.dart';

class _CountingDelegate extends Fake implements KdbxBlocDelegate {
  var merged = 0;

  @override
  void conflictMerged(
    FileSource fileSource,
    KdbxFile file,
    MergeContext merge,
  ) => merged++;
}

/// Takes until [gate] completes to write.
class _SlowSource extends FileSourceLocal {
  _SlowSource(super.file, {required super.uuid});

  final started = Completer<void>();
  final gate = Completer<void>();

  @override
  Future<FileContent> contentWrite(
    Uint8List bytes, {
    required Map<String, dynamic>? metadata,
    bool useCachedMetadata = true,
  }) async {
    if (!started.isCompleted) {
      started.complete();
    }
    await gate.future;
    return super.contentWrite(
      bytes,
      metadata: metadata,
      useCachedMetadata: useCachedMetadata,
    );
  }
}

/// Tells when a file was decrypted.
class _WatchedFormat extends KdbxFormat {
  void Function()? onRead;

  @override
  Future<KdbxFile> read(Uint8List input, Credentials credentials) async {
    final file = await super.read(input, credentials);
    onRead?.call();
    return file;
  }
}

/// A server with one file. Without [etags] it replaces whatever is there.
class _WebDavServer {
  _WebDavServer(this._server, this.stored) {
    _server.listen(_handle);
  }

  static Future<_WebDavServer> start(Uint8List stored) async => _WebDavServer(
    await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0),
    stored,
  );

  final io.HttpServer _server;
  Uint8List? stored;
  var _revision = 1;
  bool etags = false;
  final requests = <String>[];

  String get baseUrl =>
      'http://${_server.address.address}:${_server.port}/dav/';

  String get _etag => '"$_revision"';

  void changeElsewhere(Uint8List? bytes) {
    stored = bytes;
    _revision++;
  }

  Future<void> _handle(io.HttpRequest request) async {
    requests.add(request.method);
    final body = await request.fold(
      BytesBuilder(),
      (builder, part) => builder..add(part),
    );
    final response = request.response;
    final expected = request.headers.value(io.HttpHeaders.ifMatchHeader);
    if (request.method == 'PUT') {
      if (expected != null && expected != _etag) {
        response.statusCode = io.HttpStatus.preconditionFailed;
      } else {
        changeElsewhere(body.takeBytes());
      }
    } else if (stored == null) {
      response.statusCode = io.HttpStatus.notFound;
    }
    if (etags) {
      response.headers.set(io.HttpHeaders.etagHeader, _etag);
    }
    if (request.method == 'GET' && stored != null) {
      response.add(stored!);
    }
    await response.close();
  }

  Future<void> close() => _server.close(force: true);
}

class _WebDavHelper extends CloudStorageHelperMock {
  _WebDavHelper(this.baseUrl);

  final String baseUrl;

  @override
  Future<String?> loadCredentials(String cloudStorageId) async => json.encode(
    UserNamePasswordCredentials(
      baseUrl: baseUrl,
      username: 'synthetic',
      password: 'synthetic',
    ),
  );
}

/// Another device or program changes the file, and the storage does not notice
/// that a save here would replace it.
void main() {
  late Uint8List original;
  late Uint8List changed;
  late Uint8List upgraded;

  setUpAll(() async {
    original = await createKdbx3Fixture();
    final other = await KdbxFormat().read(original, kdbx3FixtureCredentials());
    other.body.rootGroup
        .getAllEntries()
        .singleWhere((entry) => entry.label == 'Other')
        .setString(KdbxKeyCommon.URL, PlainValue('elsewhere'));
    changed = await other.save();
    other.dispose();
    upgraded = (await convertToKdbx4(
      KdbxFormat(),
      changed,
      kdbx3FixtureCredentials(),
    )).bytes;
  });

  late KdbxBloc bloc;
  late _CountingDelegate delegate;

  Future<KdbxFile> open(FileSource source, {KdbxFormat? format}) async {
    final harness = await UpgradeHarness.create(
      UpgradeFileSource(original),
      format: format,
    );
    bloc = harness.bloc..delegate = delegate = _CountingDelegate();
    await bloc.openFile(source, kdbx3FixtureCredentials()).last;
    return bloc.fileForFileSource(source)!.kdbxFile;
  }

  void edit(KdbxFile file, String url) => file.body.rootGroup
      .getAllEntries()
      .singleWhere((entry) => entry.label == 'Login')
      .setString(KdbxKeyCommon.URL, PlainValue(url));

  Future<void> expectStored(
    Uint8List bytes,
    Set<String> urls, {
    KdbxVersion? version,
  }) async {
    final stored = await KdbxFormat().read(bytes, kdbx3FixtureCredentials());
    expect(
      stored.body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.URL)?.getText(),
      ),
      containsAll(urls),
    );
    if (version != null) {
      expect(stored.header.version.major, version.major);
    }
  }

  group('a local file', () {
    late void Function(String path, FileSystemOp operation)? onOperation;
    late File vault;
    late FileSourceLocal source;

    setUp(() async {
      onOperation = null;
      final fs = MemoryFileSystem.test(
        opHandle: (path, operation) => onOperation?.call(path, operation),
      );
      vault = fs.currentDirectory.childFile('vault.kdbx');
      await vault.writeAsBytes(original);
      source = FileSourceLocal(vault, uuid: 'local');
    });

    test('keeps an edit made elsewhere', () async {
      final file = await open(source);
      await vault.writeAsBytes(changed);
      edit(file, 'here');
      await bloc.saveFile(file);
      await expectStored(await vault.readAsBytes(), {'here', 'elsewhere'});
      expect(file.isDirty, isFalse);
      expect(delegate.merged, 1);
    });

    test('stays on KDBX 4 after an upgrade elsewhere', () async {
      final file = await open(source);
      await vault.writeAsBytes(upgraded);
      edit(file, 'here');
      await bloc.saveFile(file);
      await expectStored(
        await vault.readAsBytes(),
        {'here', 'elsewhere'},
        version: KdbxVersion.V4,
      );
    });

    test('is not upgraded over a change made at the same time', () async {
      final format = _WatchedFormat();
      final file = await open(source, format: format);
      final plan = await bloc.prepareKdbx4Upgrade(file);
      format.onRead = () => vault.writeAsBytesSync(changed);
      await expectLater(
        bloc.upgradeToKdbx4(plan),
        throwsA(
          isA<Kdbx4UpgradeException>().having(
            (e) => e.failure,
            'failure',
            Kdbx4UpgradeFailure.changed,
          ),
        ),
      );
      format.onRead = null;
      expect(await vault.readAsBytes(), changed);
      expect(file.header.version, lessThan(KdbxVersion.V4));
    });

    test('is just saved if nobody else changed it', () async {
      final file = await open(source);
      for (final url in ['first', 'second', 'third']) {
        edit(file, url);
        await bloc.saveFile(file);
        await expectStored(await vault.readAsBytes(), {url});
      }
      expect(delegate.merged, 0);
    });

    test('is created again if it was deleted', () async {
      final file = await open(source);
      await vault.delete();
      edit(file, 'here');
      await bloc.saveFile(file);
      await expectStored(await vault.readAsBytes(), {'here'});
      expect(delegate.merged, 0);
    });

    /// The file cannot be replaced, and writing it stops after nothing.
    void interruptNextWrite() {
      var interrupt = true;
      onOperation = (path, operation) {
        if (operation == FileSystemOp.copy) {
          throw const FileSystemException(
            'Not permitted',
            null,
            io.OSError('Not permitted', 1),
          );
        }
        if (interrupt &&
            path == vault.path &&
            operation == FileSystemOp.write) {
          interrupt = false;
          vault.writeAsBytesSync(const []);
          throw const FileSystemException(
            'Disk full',
            null,
            io.OSError('Disk full', 28),
          );
        }
      };
    }

    for (final changePassword in [false, true]) {
      test('can be saved after a write in place was interrupted '
          '(new password: $changePassword)', () async {
        final file = await open(source);
        interruptNextWrite();
        edit(file, 'here');
        await expectLater(
          bloc.saveFile(
            file,
            updateCredentials: changePassword
                ? Credentials(ProtectedValue.fromString('new'))
                : null,
          ),
          throwsA(isA<FileSystemException>()),
        );
        expect(await vault.readAsBytes(), isEmpty);

        await bloc.saveFile(file);
        await expectStored(await vault.readAsBytes(), {'here'});
        expect(file.isDirty, isFalse);
      });
    }

    for (final duringRename in [false, true]) {
      test('can be renamed after a write in place was interrupted '
          '(by the rename: $duringRename)', () async {
        final file = await open(source);
        interruptNextWrite();
        edit(file, 'here');
        Future<void> rename() => bloc.saveAs(
          bloc.fileForKdbxFile(file),
          source.copyWithDatabaseName('Renamed'),
        );
        await expectLater(
          duringRename ? rename() : bloc.saveFile(file),
          throwsA(isA<FileSystemException>()),
        );
        expect(await vault.readAsBytes(), isEmpty);

        await (duringRename ? bloc.saveFile(file) : rename());
        await expectStored(await vault.readAsBytes(), {'here'});
        expect(file.isDirty, isFalse);
      });
    }

    test('is not overwritten if it cannot be decrypted', () async {
      final file = await open(source);
      final other = await KdbxFormat().read(
        original,
        kdbx3FixtureCredentials(),
      );
      other.credentials = Credentials(ProtectedValue.fromString('unknown'));
      final stored = await other.save();
      await vault.writeAsBytes(stored);
      edit(file, 'here');
      await expectLater(
        bloc.saveFile(file),
        throwsA(
          isA<StoredFileUnreadableException>().having(
            (e) => e.fileName,
            'fileName',
            source.displayName,
          ),
        ),
      );
      expect(await vault.readAsBytes(), stored);
      expect(file.isDirty, isTrue);

      // There is still a way to keep the edit.
      final copy = vault.parent.childFile('copy.kdbx');
      await bloc.saveAs(
        bloc.fileForKdbxFile(file),
        FileSourceLocal(copy, uuid: 'copy'),
      );
      await expectStored(await copy.readAsBytes(), {'here'});
    });

    test('is not overwritten if it is no database any more', () async {
      final file = await open(source);
      // For example a sync which was interrupted.
      final stored = original.sublist(0, original.length ~/ 2);
      await vault.writeAsBytes(stored);
      edit(file, 'here');
      await expectLater(
        bloc.saveFile(file),
        throwsA(isA<StoredFileUnreadableException>()),
      );
      expect(await vault.readAsBytes(), stored);
      expect(file.isDirty, isTrue);
    });

    group('which changed elsewhere, for the browser extension', () {
      const site = 'https://shop.example.net';

      KdbxEntry other(KdbxFile file) => file.body.rootGroup
          .getAllEntries()
          .singleWhere((entry) => entry.label == 'Other');

      Future<Uint8List> changeOther(
        void Function(KdbxFile file, KdbxEntry entry) change,
      ) async {
        final file = await KdbxFormat().read(
          original,
          kdbx3FixtureCredentials(),
        );
        change(file, other(file));
        return file.save();
      }

      Future<KdbxEntry?> create(KdbxFile file) => bloc.createAutofillLogin(
        file,
        origin: site,
        username: 'new@example.net',
        password: 'secret',
      );

      test('takes a new login', () async {
        final file = await open(source);
        await vault.writeAsBytes(changed);
        final created = await create(file);
        expect(file.body.rootGroup.getAllEntries(), contains(same(created)));
        expect(file.isDirty, isFalse);
        final bytes = await vault.readAsBytes();
        await expectStored(bytes, {site, 'elsewhere'});
        final stored = await KdbxFormat().read(
          bytes,
          kdbx3FixtureCredentials(),
        );
        expect(stored.body.rootGroup.getAllEntries(), hasLength(3));
        // Nobody had anything unsaved, so there was nothing to merge.
        expect(delegate.merged, 0);
      });

      test('is not saved twice if the newer version has it already', () async {
        final file = await open(source);
        final bytes = await changeOther(
          (_, entry) => entry.setString(KdbxKeyCommon.URL, PlainValue(site)),
        );
        await vault.writeAsBytes(bytes);
        var asked = 0;
        final created = await bloc.createAutofillLogin(
          file,
          origin: site,
          username: 'new@example.net',
          password: 'secret',
          isNew: () {
            asked++;
            return other(file).getString(KdbxKeyCommon.URL)?.getText() != site;
          },
        );
        expect(created, isNull);
        expect(asked, 2);
        expect(await vault.readAsBytes(), bytes);
        expect(file.body.rootGroup.getAllEntries(), hasLength(2));
        expect(file.isDirty, isFalse);
      });

      for (final url in [site, 'androidapp://app.fixture.login']) {
        Future<bool> add(KdbxEntry entry) => url == site
            ? bloc.addAutofillWebsite(entry, url)
            : bloc.addAutofillLink(entry, url);

        test('takes $url for a login which is still the same', () async {
          final file = await open(source);
          final entry = file.body.rootGroup.getAllEntries().singleWhere(
            (entry) => entry.label == 'Login',
          );
          await vault.writeAsBytes(changed);
          expect(await add(entry), isTrue);
          await expectStored(await vault.readAsBytes(), {'elsewhere'});
          final stored = await KdbxFormat().read(
            await vault.readAsBytes(),
            kdbx3FixtureCredentials(),
          );
          expect(
            stored.body.rootGroup
                .getAllEntries()
                .singleWhere((entry) => entry.label == 'Login')
                .autofillUrls,
            contains(url),
          );
          expect(file.isDirty, isFalse);
          expect(delegate.merged, 0);
        });

        test('does not take $url for a login which changed', () async {
          final file = await open(source);
          final entry = other(file);
          const saved = 'https://www.example.net';
          final bytes = await changeOther(
            (_, entry) => entry.setString(KdbxKeyCommon.URL, PlainValue(saved)),
          );
          await vault.writeAsBytes(bytes);
          // It was confirmed for the login as it was before.
          expect(await add(entry), isFalse);
          expect(await vault.readAsBytes(), bytes);
          expect(entry.getString(KdbxKeyCommon.URL)?.getText(), saved);
          expect(file.isDirty, isFalse);
          // Now it can be confirmed for the new version.
          expect(await add(entry), isTrue);
          expect(entry.getString(KdbxKeyCommon.URL)?.getText(), saved);
          expect(entry.autofillUrls, contains(url));
        });
      }

      test('can already have the website', () async {
        final file = await open(source);
        final bytes = await changeOther(
          (_, entry) => entry.setString(KdbxKeyCommon.URL, PlainValue(site)),
        );
        await vault.writeAsBytes(bytes);
        expect(await bloc.addAutofillWebsite(other(file), site), isTrue);
        expect(await vault.readAsBytes(), bytes);
        expect(file.isDirty, isFalse);
      });

      test('does not get back a login which was deleted', () async {
        final file = await open(source);
        final entry = other(file);
        final bytes = await changeOther(
          (file, entry) => file.deletePermanently(entry),
        );
        await vault.writeAsBytes(bytes);
        expect(await bloc.addAutofillWebsite(entry, site), isFalse);
        expect(await vault.readAsBytes(), bytes);
        expect(file.isDirty, isFalse);
      });

      test('is left alone if it cannot be decrypted', () async {
        final file = await open(source);
        final bytes = await changeOther(
          (file, _) => file.credentials = Credentials(
            ProtectedValue.fromString('unknown'),
          ),
        );
        await vault.writeAsBytes(bytes);
        expect(await create(file), isNull);
        expect(await vault.readAsBytes(), bytes);
        expect(file.body.rootGroup.getAllEntries(), hasLength(2));
        expect(file.isDirty, isFalse);
      });

      test('is not loaded over an edit made meanwhile', () async {
        final file = await open(source);
        await vault.writeAsBytes(changed);
        final creating = create(file);
        edit(file, 'here');
        expect(await creating, isNull);
        expect(await vault.readAsBytes(), changed);
        expect(file.isDirty, isTrue);
        await bloc.saveFile(file);
        await expectStored(await vault.readAsBytes(), {'here', 'elsewhere'});
      });
    });

    test('replaces the file which was chosen for Save As', () async {
      final file = await open(source);
      final target = vault.parent.childFile('target.kdbx');
      await target.writeAsBytes([1, 2, 3]);
      edit(file, 'here');
      await bloc.saveAs(
        bloc.fileForKdbxFile(file),
        FileSourceLocal(target, uuid: 'target'),
      );
      await expectStored(await target.readAsBytes(), {'here'});
      expect(delegate.merged, 0);
    });

    test('saves in the new place what is edited during Save As', () async {
      final file = await open(source);
      final target = _SlowSource(
        vault.parent.childFile('target.kdbx'),
        uuid: 'target',
      );
      final moved = bloc.saveAs(bloc.fileForKdbxFile(file), target);
      await target.started.future;
      edit(file, 'here');
      final saved = bloc.saveFile(file);
      target.gate.complete();
      await moved;
      await saved;
      await expectStored(await target.file.readAsBytes(), {'here'});
      expect(await vault.readAsBytes(), original);
      expect(file.isDirty, isFalse);
    });

    test('is saved in the old place if Save As fails meanwhile', () async {
      final file = await open(source);
      final target = _SlowSource(
        vault.parent.childFile('target.kdbx'),
        uuid: 'target',
      );
      final moved = expectLater(
        bloc.saveAs(bloc.fileForKdbxFile(file), target),
        throwsStateError,
      );
      await target.started.future;
      edit(file, 'here');
      final saved = bloc.saveFile(file);
      target.gate.completeError(StateError('offline'));
      await moved;
      await saved;
      await expectStored(await vault.readAsBytes(), {'here'});
      expect(file.isDirty, isFalse);
    });

    test('is open only once after Save As was asked for twice', () async {
      final file = await open(source);
      final opened = bloc.fileForKdbxFile(file);
      await Future.wait([
        for (final name in ['first', 'second']) ...[
          bloc.saveAs(
            opened,
            FileSourceLocal(vault.parent.childFile('$name.kdbx'), uuid: name),
          ),
        ],
      ]);
      expect(bloc.openedFiles.values.single.fileSource.uuid, 'second');
    });
  });

  group('leftovers of an interrupted write', () {
    final before = Uint8List.fromList([1, 2, 3, 4, 5]);
    final failed = Uint8List.fromList([6, 7, 8, 9]);

    for (final (name, current, leftover) in [
      ('nothing', <int>[], true),
      ('the first part', [6, 7], true),
      ('the first part over the old file', [6, 7, 3, 4, 5], true),
      ('the whole file', [6, 7, 8, 9], false),
      ('the old file', [1, 2, 3, 4, 5], false),
      ('another file', [6, 7, 0], false),
      ('a longer file', [6, 7, 8, 9, 5, 0], false),
    ]) {
      test(name, () async {
        final fs = MemoryFileSystem.test(
          opHandle: (_, operation) {
            if (operation == FileSystemOp.write) {
              throw const FileSystemException(
                'Disk full',
                null,
                io.OSError('Disk full', 28),
              );
            }
          },
        );
        final source = FileSourceLocal(
          fs.currentDirectory.childFile('vault.kdbx'),
          uuid: 'local',
        );
        final bytes = Uint8List.fromList(current);
        expect(source.isLeftover(bytes, before), isFalse);
        await expectLater(
          source.contentWrite(failed, metadata: null),
          throwsA(isA<FileSystemException>()),
        );
        expect(source.isLeftover(bytes, before), leftover);
      });
    }
  });

  group('WebDAV', () {
    late _WebDavServer server;
    late FileSourceCloudStorage source;

    setUp(() async {
      server = await _WebDavServer.start(original);
      addTearDown(server.close);
      source = FileSourceCloudStorage(
        provider: WebDavProvider(helper: _WebDavHelper(server.baseUrl)),
        fileInfo: CloudStorageEntity(
          (b) => b
            ..id = 'vault.kdbx'
            ..type = CloudStorageEntityType.file
            ..name = 'vault.kdbx',
        ).toSimpleFileInfo(),
        uuid: 'webdav',
      );
    });

    for (final etags in [true, false]) {
      test('keeps an edit made elsewhere (ETag: $etags)', () async {
        server.etags = etags;
        final file = await open(source);
        server.changeElsewhere(changed);
        edit(file, 'here');
        await bloc.saveFile(file);
        await expectStored(server.stored!, {'here', 'elsewhere'});
        expect(delegate.merged, 1);
      });

      test('is just saved if nobody else changed it (ETag: $etags)', () async {
        server.etags = etags;
        final file = await open(source);
        edit(file, 'first');
        await bloc.saveFile(file);
        server.requests.clear();
        edit(file, 'second');
        await bloc.saveFile(file);
        await expectStored(server.stored!, {'second'});
        expect(delegate.merged, 0);
        // Only without an ETag it has to look first.
        expect(server.requests, etags ? ['PUT'] : ['GET', 'PUT', 'HEAD']);
      });
    }

    test('creates the file again if it was deleted', () async {
      final file = await open(source);
      edit(file, 'first');
      await bloc.saveFile(file);
      server.changeElsewhere(null);
      edit(file, 'here');
      await bloc.saveFile(file);
      await expectStored(server.stored!, {'here'});
    });
  });

  test('a reload which cannot decrypt the file does not lead to its '
      'replacement', () async {
    final harness = await UpgradeHarness.create(
      UpgradeFileSource(original)..knowsRevisions = false,
    );
    await harness.bloc.openFile(harness.source, kdbx3FixtureCredentials()).last;
    final other = await KdbxFormat().read(original, kdbx3FixtureCredentials());
    other.credentials = Credentials(ProtectedValue.fromString('unknown'));
    final stored = await other.save();
    harness.source.changeElsewhere(stored);
    await expectLater(
      harness.bloc.reload(harness.opened).last,
      throwsA(isA<KdbxInvalidKeyException>()),
    );
    harness.entry().setString(KdbxKeyCommon.URL, PlainValue('here'));
    await expectLater(
      harness.bloc.saveFile(harness.file),
      throwsA(isA<StoredFileUnreadableException>()),
    );
    expect(harness.source.stored, stored);
  });
}
