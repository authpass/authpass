import 'dart:async';
import 'dart:convert';

import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/open_files.dart';
import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/panel.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/request_screen.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_models.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show FocusManager, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart' as ui;
import 'package:rxdart/rxdart.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';
import '../util/test_util.dart';

const origin = 'https://login.example.com';

class _Bloc extends Fake implements KdbxBloc {
  final _files = BehaviorSubject.seeded(OpenedKdbxFiles({}), sync: true);

  @override
  MacAutofill? get macAutofill => null;

  @override
  Future<void> refreshAutofill() async {}

  @override
  OpenedKdbxFiles get openedFiles => _files.value;

  @override
  ValueStream<OpenedKdbxFiles> get openedFilesChanged => _files.stream;

  void open(
    KdbxFile file,
    FileSource source, {
    bool autofill = true,
  }) => _files.add(
    OpenedKdbxFiles(
      Map.fromEntries([
        ...openedFiles.entries.where((entry) => entry.key != source),
        MapEntry(
          source,
          KdbxOpenedFile(
            fileSource: source,
            openedFile: OpenedFile.fromFileSource(
              source,
              'Name',
              (b) => b.autofillEnabled = autofill,
            ),
            kdbxFile: file,
            kdbxFileContent: FileContent(Uint8List(0)),
          ),
        ),
      ]),
    ),
  );

  /// Turning AutoFill off fails, because its copy could not be removed.
  bool stuck = false;

  @override
  Future<KdbxOpenedFile> updateOpenedFile(
    KdbxOpenedFile file,
    void Function(OpenedFileBuilder b) updater,
  ) async {
    if (stuck) {
      throw const AutofillRevocationException();
    }
    final updated = file.openedFile.rebuild(updater);
    open(
      file.kdbxFile,
      file.fileSource,
      autofill: updated.autofillEnabledOrDefault,
    );
    return openedFiles[file.fileSource]!;
  }

  void shut(KdbxFile file) => _files.add(
    OpenedKdbxFiles(
      Map.fromEntries(
        openedFiles.entries.where((entry) => entry.value.kdbxFile != file),
      ),
    ),
  );
}

/// Like Google Drive, whose IDs belong to one file whatever its name is.
class _Drive extends Fake implements CloudStorageProvider {
  @override
  Object? get signInMarker => null;

  @override
  String get id => 'drive';

  @override
  String get displayName => 'Google Drive';

  @override
  Future<String> loadFileIdentity(Map<String, String?> fileInfo) async =>
      fileInfo['id']!;
}

class _WebDavHelper extends CloudStorageHelperMock {
  String server = 'https://one.example.com/dav/';
  String username = 'synthetic';
  bool broken = false;

  @override
  Future<String?> loadCredentials(String cloudStorageId) async => broken
      ? throw StateError('synthetic')
      : json.encode(
          UserNamePasswordCredentials(
            baseUrl: server,
            username: username,
            password: 'synthetic',
          ),
        );
}

FileSource local(String uuid, String path) =>
    FileSourceLocal(FileSourceLocal.localFile(path), uuid: uuid);

FileSource cloud(
  String uuid, {
  required CloudStorageProvider provider,
  required String id,
  String name = 'vault.kdbx',
}) => FileSourceCloudStorage(
  provider: provider,
  fileInfo: {'id': id, 'name': name, 'path': '/private/folder/$name'},
  uuid: uuid,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late _Bloc bloc;
  late OpenFiles files;
  late Demo demo;

  /// What Keychain or the registry would hold. Null needs a reset.
  Map<String, String>? stored;
  late bool writable;

  /// Runs while a change is written.
  void Function()? onWrite;
  late List<String> prompts;
  late Future<bool> Function() authenticate;

  Demo start() {
    files = OpenFiles(bloc);
    final demo = Demo('run', origin, files, configured: true);
    addTearDown(demo.dispose);
    files.watch(onFiles: demo.filesChanged, onContents: demo.contentsChanged);
    return demo;
  }

  setUp(() {
    bloc = _Bloc();
    stored = {};
    writable = true;
    onWrite = null;
    prompts = [];
    authenticate = () async => true;
    messenger.setMockMethodCallHandler(demoChannel, (call) async {
      switch (call.method) {
        case 'restore':
          return stored;
        case 'update':
          onWrite?.call();
          stored = writable
              ? (call.arguments as Map).cast<String, String>()
              : null;
          return writable;
        case 'forget':
          stored = {};
          return true;
        case 'authenticate':
          prompts.add(call.arguments as String);
          return authenticate();
        case 'cancelAuthentication':
          return null;
        case 'elapsed':
          return 0;
        case 'hostStatus':
          return 'installed';
        default:
          fail('Unexpected ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(demoChannel, null));
    demo = start();
  });

  Future<KdbxFile> vault(String name) async {
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      name,
    );
    final root = file.body.rootGroup;
    root.addEntry(
      KdbxEntry.create(file, root)
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue('in $name'))
        ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('demo'))
        ..setString(KdbxKeyCommon.URL, PlainValue(origin)),
    );
    await file.save();
    addTearDown(file.dispose);
    return file;
  }

  /// The pairing as AuthPass 1.10.0 saved it, which has no names.
  Future<void> paired(Iterable<Database> databases) async {
    final scope = databases.toSet();
    stored = {
      'app': 'paired',
      'scope': scope.map((db) => db.name).join(','),
      'files': OpenFiles(bloc).identity(scope),
      'frequency': 'recent',
      'configured': 'true',
      'otherSites': 'true',
    };
    await demo.restore();
    expect(demo.storageError, isFalse);
  }

  Future<void> restart() async {
    demo = start();
    await demo.restore();
  }

  Iterable<String> labels() => demo.states.keys.map(demo.label);
  Iterable<String?> logins() => demo.profile!
      .candidates(demo.databases)
      .map((entry) => entry.getString(KdbxKeyCommon.USER_NAME)?.getText());

  // Announcements about changed contents arrive a moment later.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('An old pairing', () {
    test('gets its names once it was unlocked, and keeps them', () async {
      final file = await vault('Personal');
      bloc.open(file, local('a', '/private/folder/personal.kdbx'));
      await paired(demo.available);
      bloc.shut(file);
      expect(labels().single, startsWith('Closed vault · '));
      expect(demo.states.values, [DatabaseState.closed]);
      expect(demo.ready, isFalse);
      bloc.open(file, local('a', '/private/folder/personal.kdbx'));
      expect(labels(), ['Personal · personal.kdbx']);
      // Nothing is written before somebody approves.
      expect(stored, isNot(contains('databases')));
      expect(await demo.unlock(), isTrue);
      expect(stored, contains('databases'));
      expect(jsonEncode(stored), isNot(contains('folder')));

      bloc.shut(file);
      await restart();
      expect(demo.storageError, isFalse);
      expect(labels(), ['Personal · personal.kdbx']);
      expect(demo.states.values, [DatabaseState.closed]);
    });

    test('stays locked if its new name cannot be stored', () async {
      bloc.open(await vault('Personal'), local('a', 'personal.kdbx'));
      await paired(demo.available);
      writable = false;
      expect(await demo.unlock(), isFalse);
      expect(demo.locked, isTrue);
      expect(demo.databases, isEmpty);
      expect(demo.storageError, isTrue);
    });

    test('works without the website setting, too', () async {
      bloc.open(await vault('Personal'), local('a', 'personal.kdbx'));
      final db = demo.available.single;
      stored = {
        'app': 'paired',
        'scope': db.name,
        'files': OpenFiles(bloc).identity({db}),
        'frequency': 'every',
        'configured': 'true',
      };
      await demo.restore();
      expect(demo.storageError, isFalse);
      expect(await demo.unlock(), isTrue);
    });

    test('is refused with details for other databases', () async {
      bloc.open(await vault('Personal'), local('a', 'personal.kdbx'));
      final scope = demo.available;
      await paired(scope);
      for (final details in ['[]', '[{},{}]', 'text']) {
        stored = {...stored!, 'databases': details};
        final other = start();
        await other.restore();
        expect(other.storageError, isTrue, reason: details);
        expect(other.profile, isNull);
      }
    });
  });

  test('names never contain paths, line breaks or endless text', () async {
    final file = await vault('A\nname\u202e  that${' goes on' * 20}');
    bloc.open(
      file,
      cloud('a', provider: _Drive(), id: '1', name: '/private/vault.kdbx'),
    );
    await settle();
    final label = demo.available.single.label;
    expect(label, startsWith('A name that goes on'));
    expect(label, endsWith('… · vault.kdbx · Google Drive'));
    expect(label.length, lessThan(80));
  });

  test('many long names stay within what Windows can store', () async {
    final scope = <Database>[];
    for (var i = 0; i < 40; i++) {
      final file = await vault('$i${'"密碼' * 20}');
      bloc.open(file, local('$i', '/private/$i${'庫' * 60}.kdbx'));
      if (![0, 1, 9, 19, 39].contains(i)) {
        continue;
      }
      scope
        ..clear()
        ..addAll(demo.available);
      demo = start();
      await paired(scope);
      expect(await demo.unlock(), isTrue);
      final record = jsonEncode({
        'grant': {...stored!, 'app': base64Encode(List.filled(32, 0))},
        'signing': base64Encode(List.filled(32, 0)),
        'replies': base64Encode(List.filled(32, 0)),
        'simulated': false,
      });
      expect(utf8.encode(record).length, lessThan(4096), reason: '${i + 1}');
      await restart();
      expect(demo.storageError, isFalse);
      expect(demo.states, hasLength(i + 1));
    }
  });

  group('The same file', () {
    test('is recognized when it is chosen from the cloud again', () async {
      final drive = _Drive();
      final file = await vault('Work');
      bloc.open(file, cloud('a', provider: drive, id: '1'));
      await settle();
      await paired(demo.available);
      expect(await demo.unlock(), isTrue);
      bloc.shut(file);
      // Renaming it there does not matter either.
      bloc.open(file, cloud('b', provider: drive, id: '1', name: 'new.kdbx'));
      await settle();
      expect(demo.states.values, [DatabaseState.ready]);
      expect(demo.addable, isEmpty);
      expect(await demo.unlock(), isTrue);
      expect(logins(), ['in Work']);
      await restart();
      await settle();
      expect(demo.ready, isTrue);
      expect(labels(), ['Work · new.kdbx · Google Drive']);
    });

    test('is not mistaken for a copy next to it', () async {
      final drive = _Drive();
      final file = await vault('Work');
      bloc.open(file, cloud('a', provider: drive, id: '1'));
      await settle();
      await paired(demo.available);
      expect(await demo.unlock(), isTrue);
      bloc.shut(file);
      for (final copy in [
        cloud('b', provider: drive, id: '2'),
        local('c', 'vault.kdbx'),
      ]) {
        bloc.open(file, copy);
        await settle();
        expect(demo.states.values, [DatabaseState.closed]);
        expect(demo.ready, isFalse);
        prompts.clear();
        expect(await demo.unlock(), isFalse);
        expect(prompts, isEmpty);
        expect(logins(), isEmpty);
        // Somebody can still add it, and can tell it from the paired one.
        expect(demo.addable, hasLength(1));
        expect(
          {...labels(), demo.label(demo.addable.single)},
          hasLength(2),
        );
        bloc.shut(file);
      }
    });

    test('is another one on another WebDAV server or account', () async {
      final helper = _WebDavHelper();
      Future<FileSource> source(String uuid) async => cloud(
        uuid,
        provider: WebDavProvider(helper: helper),
        id: '/dav/v',
      );
      final file = await vault('Work');
      bloc.open(file, await source('a'));
      await settle();
      await settle();
      await paired(demo.available);
      expect(await demo.unlock(), isTrue);
      expect(stored!['databases'], contains('location'));
      expect(jsonEncode(stored), isNot(contains('example.com')));

      Future<bool> matches(String uuid) async {
        bloc.shut(file);
        bloc.open(file, await source(uuid));
        await settle();
        await settle();
        return demo.ready;
      }

      expect(await matches('b'), isTrue);
      helper.username = 'another';
      expect(await matches('b'), isFalse);
      // Also with the entry in the last opened files that was paired.
      expect(await matches('a'), isFalse);
      helper.username = 'synthetic';
      helper.server = 'https://two.example.com/dav/';
      expect(await matches('b'), isFalse);
      expect(await matches('a'), isFalse);
      helper.server = 'https://one.example.com/dav/';
      expect(await matches('a'), isTrue);

      // The server moved. The person can allow the file there.
      helper.server = 'https://two.example.com/dav/';
      expect(await matches('a'), isFalse);
      expect(await demo.add(demo.addable.single), isTrue);
      expect(demo.states.values, [DatabaseState.ready]);
      expect(demo.addable, isEmpty);
      expect(await demo.unlock(), isTrue);
      helper.server = 'https://one.example.com/dav/';
      expect(await matches('a'), isFalse);
    });

    test('does not count until the storage says which one it is', () async {
      final helper = _WebDavHelper();
      final file = await vault('Work');
      FileSource source() => cloud(
        'a',
        provider: WebDavProvider(helper: helper),
        id: '/dav/v',
      );
      bloc.open(file, source());
      await settle();
      await settle();
      await paired(demo.available);
      expect(await demo.unlock(), isTrue);
      bloc.shut(file);

      helper.broken = true;
      bloc.open(file, source());
      await settle();
      await settle();
      expect(demo.states.values, [DatabaseState.unlocated]);
      expect(demo.ready, isFalse);
      expect(demo.others, isEmpty);
      expect(files.available, isEmpty);
      prompts.clear();
      expect(await demo.unlock(), isFalse);
      expect(await demo.add(demo.states.keys.single), isFalse);
      expect(prompts, isEmpty);

      // Signed in again, while the file stays open.
      helper.broken = false;
      files.locate();
      expect(demo.ready, isFalse);
      await settle();
      expect(demo.states.values, [DatabaseState.ready]);
      expect(await demo.unlock(), isTrue);
      // Nothing more to ask, so nothing ends the session.
      files.locate();
      await settle();
      expect(demo.locked, isFalse);
    });

    test('is not replaced by one that nobody can check', () async {
      final helper = _WebDavHelper();
      final file = await vault('Work');
      FileSource source(String uuid, WebDavProvider provider) =>
          cloud(uuid, provider: provider, id: '/dav/v');
      bloc.open(file, source('a', WebDavProvider(helper: helper)));
      await settle();
      await paired(demo.available);
      expect(await demo.unlock(), isTrue);
      bloc.shut(file);
      // The same ID, signed out. And the paired one, chosen again.
      final broken = _WebDavHelper()..broken = true;
      bloc
        ..open(
          await vault('Other'),
          source('a', WebDavProvider(helper: broken)),
        )
        ..open(file, source('b', WebDavProvider(helper: helper)));
      await settle();
      expect(demo.states.values, [DatabaseState.ready]);
      expect(await demo.unlock(), isTrue);
      expect(logins(), ['in Work']);
    });

    test('cannot be allowed before its place is known', () async {
      final helper = _WebDavHelper()..broken = true;
      final work = await vault('Work');
      final source = cloud(
        'a',
        provider: WebDavProvider(helper: helper),
        id: '/dav/v',
      );
      bloc.open(work, source);
      await settle();
      // Neither when pairing,
      expect(demo.available, isEmpty);
      bloc.open(await vault('Home'), local('b', 'home.kdbx'));
      await paired(demo.available);
      expect(demo.states, hasLength(1));
      // nor later.
      expect(demo.others.values, [DatabaseState.unlocated]);
      expect(demo.addable, isEmpty);
      expect(await demo.add(demo.others.keys.single), isFalse);
      expect(prompts, isEmpty);
      helper.broken = false;
      files.locate();
      await settle();
      expect(await demo.add(demo.addable.single), isTrue);
      expect(jsonDecode(stored!['databases']!), [
        containsPair('location', isA<String>()),
        containsPair('location', isA<String>()),
      ]);
    });

    test('in an old pairing waits for its place, too', () async {
      final helper = _WebDavHelper();
      final file = await vault('Work');
      FileSource source() => cloud(
        'a',
        provider: WebDavProvider(helper: helper),
        id: '/dav/v',
      );
      bloc.open(file, source());
      await settle();
      final scope = demo.available;
      bloc.shut(file);
      helper.broken = true;
      bloc.open(file, source());
      await settle();
      await paired([Database(scope.single.name, '')]);
      expect(demo.states.values, [DatabaseState.unlocated]);
      expect(await demo.unlock(), isFalse);
      helper.broken = false;
      files.locate();
      await settle();
      expect(await demo.unlock(), isTrue);
      expect(stored!['databases'], contains('location'));
    });

    test('has its own name in the prompt on another WebDAV server', () async {
      final helper = _WebDavHelper();
      FileSource source() => cloud(
        'a',
        provider: WebDavProvider(helper: helper),
        id: '/dav/v',
      );
      final file = await vault('Work');
      bloc.open(file, source());
      await settle();
      await settle();
      await paired(demo.available);
      expect(await demo.unlock(), isTrue);
      bloc.shut(file);

      helper.server = 'https://two.example.com/dav/';
      bloc.open(file, source());
      await settle();
      await settle();
      // It has the same ID and even the same name.
      final both = [...labels(), demo.label(demo.addable.single)];
      expect(both.toSet(), hasLength(2));
      expect(both, everyElement(startsWith('Work · vault.kdbx · WebDAV · ')));

      file.body.meta.databaseName.set('Private');
      await file.save();
      await settle();
      expect(labels(), ['Work · vault.kdbx · WebDAV']);
      prompts.clear();
      expect(await demo.add(demo.addable.single), isTrue);
      expect(
        prompts.single,
        'let your browser also use Private · vault.kdbx · WebDAV',
      );
      expect(labels(), ['Private · vault.kdbx · WebDAV']);
    });

    test('counts once when it is open twice', () async {
      final file = await vault('Work');
      final other = await vault('Other');
      bloc.open(file, local('a', 'work.kdbx'));
      await paired(demo.available);
      expect(await demo.unlock(), isTrue);
      bloc
        ..open(file, local('b', 'work.kdbx'))
        ..open(other, local('c', 'other.kdbx'));
      expect(demo.states.values, [DatabaseState.ready]);
      expect(demo.addable.map(demo.label), ['Other · other.kdbx']);
    });
  });

  group('Two paired databases', () {
    late KdbxFile first;
    late KdbxFile second;

    setUp(() async {
      first = await vault('First');
      second = await vault('Second');
      bloc
        ..open(first, local('1', 'first.kdbx'))
        ..open(second, local('2', 'second.kdbx'));
      await paired(demo.available);
    });

    test('are used without the one that is closed', () async {
      bloc.shut(second);
      expect(demo.states.values, [DatabaseState.ready, DatabaseState.closed]);
      expect(await demo.unlock(), isTrue);
      expect(logins(), ['in First']);
      expect(
        demo.allows(demo.profile!, second.body.rootGroup.entries.first),
        isFalse,
      );
    });

    test('need a new approval when the other one opens', () async {
      bloc.shut(second);
      expect(await demo.unlock(), isTrue);
      bloc.open(second, local('2', 'second.kdbx'));
      expect(demo.locked, isTrue);
      expect(demo.fileError, isFalse);
      expect(prompts, hasLength(1));
      expect(await demo.unlock(), isTrue);
      expect(prompts, hasLength(2));
      expect(logins(), ['in First', 'in Second']);
    });

    test('need it also when the other one was saved', () async {
      second.body.rootGroup.name.set('Edited');
      await settle();
      expect(demo.states.values, [DatabaseState.ready, DatabaseState.unsaved]);
      expect(await demo.unlock(), isTrue);
      expect(logins(), ['in First']);
      await second.save();
      await settle();
      expect(demo.locked, isTrue);
    });

    test('finish a request before the other one counts', () async {
      bloc.shut(second);
      expect(await demo.unlock(), isTrue);
      final request = Request(
        origin,
        'both',
        demo.profile!.candidates(demo.databases),
      );
      demo
        ..busy = true
        ..pending = request;
      bloc.open(second, local('2', 'second.kdbx'));
      expect(request.cancelled, isFalse);
      expect(logins(), ['in First']);
      expect(demo.allows(demo.profile!, request.entries.single), isTrue);
      expect(
        demo.allows(demo.profile!, second.body.rootGroup.entries.first),
        isFalse,
      );
      demo
        ..pending = null
        ..releaseSession();
      expect(demo.locked, isTrue);
    });

    test('go on while others open during the approval', () async {
      bloc.shut(second);
      final other = await vault('Other');
      final waiting = demo.requestUnlock('https://shop.example');
      authenticate = () async {
        bloc.open(second, local('2', 'second.kdbx'));
        bloc.open(other, local('3', 'other.kdbx'));
        await settle();
        return true;
      };
      expect(await demo.unlock(), isTrue);
      expect(await waiting, isTrue);
      expect(prompts, hasLength(1));
      // The approval was not for this one.
      expect(logins(), ['in First']);
    });

    test('go on when AuthPass would ask by itself meanwhile', () async {
      bloc
        ..shut(first)
        ..shut(second);
      final other = await vault('Other');
      final waiting = demo.requestUnlock('https://shop.example');
      await demo.unlockFor(waiting);
      // The person doesn't wait for the second one.
      bloc.open(first, local('1', 'first.kdbx'));
      expect(prompts, isEmpty);
      authenticate = () async {
        bloc.open(second, local('2', 'second.kdbx'));
        await settle();
        expect(await demo.unlock(), isFalse);
        bloc.open(other, local('3', 'other.kdbx'));
        await settle();
        return true;
      };
      expect(await demo.unlock(), isTrue);
      expect(await waiting, isTrue);
      expect(prompts, hasLength(1));
      expect(logins(), ['in First']);
    });

    test('stop when one of them closes during the approval', () async {
      final waiting = demo.requestUnlock('https://shop.example');
      authenticate = () async {
        bloc.shut(second);
        await settle();
        return true;
      };
      expect(await demo.unlock(), isFalse);
      expect(await waiting, isFalse);
      expect(demo.locked, isTrue);
    });

    test('do not add one that is saved during the approval', () async {
      second.body.rootGroup.name.set('Edited');
      await settle();
      authenticate = () async {
        await second.save();
        await settle();
        return true;
      };
      await demo.unlock();
      expect(logins(), isNot(contains('in Second')));
    });

    test('are not reported as broken when one is edited meanwhile', () async {
      authenticate = () async {
        second.body.rootGroup.name.set('Edited');
        await settle();
        return true;
      };
      expect(await demo.unlock(), isFalse);
      // The list shows it, and the other one can be unlocked.
      expect(demo.states.values, [DatabaseState.ready, DatabaseState.unsaved]);
      expect(demo.fileError, isFalse);
      authenticate = () async => true;
      expect(await demo.unlock(), isTrue);
    });

    test('end access when one closes, and the rest can be unlocked', () async {
      expect(await demo.unlock(), isTrue);
      bloc.shut(second);
      expect(demo.locked, isTrue);
      expect(demo.ready, isTrue);
      // There is nothing to reopen or save.
      expect(demo.fileError, isFalse);
      expect(await demo.unlock(), isTrue);
      expect(logins(), ['in First']);
    });

    test('keep a request waiting until none is left', () async {
      final waiting = demo.requestUnlock();
      bloc.shut(first);
      expect(demo.requestedUnlock, isTrue);
      bloc.shut(second);
      expect(await waiting, isFalse);
    });

    test('lose one at once without a prompt', () async {
      expect(await demo.unlock(), isTrue);
      prompts.clear();
      final [one, two] = demo.states.keys.toList();
      final removal = demo.remove(two);
      expect(
        demo.allows(demo.profile!, second.body.rootGroup.entries.first),
        isFalse,
      );
      await removal;
      expect(prompts, isEmpty);
      expect(demo.locked, isFalse);
      expect(logins(), ['in First']);
      expect(stored!['scope'], one.name);
      await restart();
      expect(demo.states.keys, [one]);
      expect(demo.addable, [two]);
    });

    test('cancel a request when one of them is removed', () async {
      expect(await demo.unlock(), isTrue);
      final request = Request(origin, 'both', []);
      demo
        ..busy = true
        ..pending = request;
      await demo.remove(demo.states.keys.last);
      expect(request.cancelled, isTrue);
      expect(demo.locked, isTrue);
      expect(demo.states, hasLength(1));
    });

    test('disconnect when the last one is removed', () async {
      await demo.remove(demo.states.keys.first);
      expect(demo.profile, isNotNull);
      await demo.remove(demo.states.keys.first);
      expect(demo.profile, isNull);
      expect(stored, isEmpty);
    });

    test('are gone if a change cannot be stored', () async {
      expect(await demo.unlock(), isTrue);
      writable = false;
      await demo.remove(demo.states.keys.last);
      expect(demo.storageError, isTrue);
      expect(demo.locked, isTrue);
      await restart();
      expect(demo.storageError, isTrue);
    });

    test('are gone, too, if storing a change throws', () async {
      expect(await demo.unlock(), isTrue);
      onWrite = () => throw PlatformException(code: 'synthetic');
      await demo.remove(demo.states.keys.last);
      expect(demo.storageError, isTrue);
      expect(demo.saving, isFalse);
      expect(demo.locked, isTrue);
      expect(demo.databases, isEmpty);
      expect(await demo.unlock(), isFalse);
    });
  });

  group('Another database', () {
    late KdbxFile file;
    late KdbxFile other;

    setUp(() async {
      file = await vault('Paired');
      other = await vault('Other');
      bloc.open(file, local('1', 'paired.kdbx'));
      await paired(demo.available);
    });

    test('can be added while the paired one is closed', () async {
      bloc
        ..shut(file)
        ..open(other, local('2', 'other.kdbx'));
      expect(demo.locked, isTrue);
      expect(await demo.add(demo.addable.single), isTrue);
      expect(prompts.single, 'let your browser also use Other · other.kdbx');
      expect(demo.states.values, [DatabaseState.closed, DatabaseState.ready]);
      // The approval was not for unlocking.
      expect(demo.locked, isTrue);
      await restart();
      expect(demo.states, hasLength(2));
      expect(labels().last, 'Other · other.kdbx');
      expect(await demo.unlock(), isTrue);
      expect(logins(), ['in Other']);
    });

    test('is added to a session that is unlocked', () async {
      expect(await demo.unlock(), isTrue);
      bloc.open(other, local('2', 'other.kdbx'));
      // One that isn't paired changes nothing.
      expect(demo.locked, isFalse);
      prompts.clear();
      expect(await demo.add(demo.addable.single), isTrue);
      expect(prompts, hasLength(1));
      expect(demo.locked, isFalse);
      expect(logins(), ['in Paired', 'in Other']);
    });

    test('is added while Chrome waits', () async {
      bloc
        ..shut(file)
        ..open(other, local('2', 'other.kdbx'));
      final waiting = demo.requestUnlock();
      demo.busy = true;
      expect(demo.canChangeDatabases, isTrue);
      expect(await demo.add(demo.addable.single), isTrue);
      expect(demo.requestedUnlock, isTrue);
      expect(await demo.unlock(), isTrue);
      expect(await waiting, isTrue);
    });

    test('is not added without an approval', () async {
      bloc.open(other, local('2', 'other.kdbx'));
      final db = demo.addable.single;
      final before = {...?stored};
      authenticate = () async => false;
      expect(await demo.add(db), isFalse);
      // It has to stay open meanwhile.
      authenticate = () async {
        bloc.shut(other);
        return true;
      };
      expect(await demo.add(db), isFalse);
      expect(demo.states, hasLength(1));
      expect(stored, before);
      expect(demo.saving, isFalse);
      // Nor one that isn't open.
      authenticate = () async => true;
      expect(await demo.add(db), isFalse);
    });

    test('is not added when that cannot be stored', () async {
      expect(await demo.unlock(), isTrue);
      bloc.open(other, local('2', 'other.kdbx'));
      expect(demo.locked, isFalse);
      writable = false;
      expect(await demo.add(demo.addable.single), isFalse);
      expect(demo.storageError, isTrue);
      expect(demo.locked, isTrue);
      expect(demo.databases, isEmpty);
    });

    test('stays added when access is locked while it is stored', () async {
      expect(await demo.unlock(), isTrue);
      bloc.open(other, local('2', 'other.kdbx'));
      onWrite = demo.lock;
      expect(await demo.add(demo.addable.single), isTrue);
      expect(demo.locked, isTrue);
      expect(demo.saving, isFalse);
      expect(demo.states, hasLength(2));
      await restart();
      expect(demo.states, hasLength(2));
      expect(demo.locked, isTrue);
    });

    test('is not added when Chrome access is locked meanwhile', () async {
      expect(await demo.unlock(), isTrue);
      bloc.open(other, local('2', 'other.kdbx'));
      final before = {...?stored};
      // For example because the computer goes to sleep.
      authenticate = () async {
        demo.lock();
        return true;
      };
      expect(await demo.add(demo.addable.single), isFalse);
      expect(demo.locked, isTrue);
      expect(demo.states, hasLength(1));
      expect(stored, before);
      authenticate = () async {
        unawaited(demo.forget());
        return true;
      };
      expect(await demo.add(demo.addable.single), isFalse);
      await settle();
      expect(demo.profile, isNull);
      expect(stored, isEmpty);
    });

    test('says why it is not ready', () async {
      bloc.open(file, local('1', 'paired.kdbx'), autofill: false);
      expect(demo.states.values, [DatabaseState.disabled]);
      expect(demo.ready, isFalse);
      bloc.open(file, local('1', 'paired.kdbx'));
      expect(demo.states.values, [DatabaseState.ready]);
      // Settings are real changes, unlike the save counter.
      file.body.meta.databaseName.set('Renamed');
      await settle();
      expect(demo.states.values, [DatabaseState.unsaved]);
    });
  });

  group('The settings', () {
    late KdbxFile home;
    late KdbxFile work;
    late KdbxFile family;
    late PreviewVisibility visible;

    Finder button(String label) => find.bySemanticsLabel(label);
    bool enabled(WidgetTester tester, String label) => tester
        .widget<ui.ButtonStyleButton>(
          find.ancestor(
            of: button(label),
            matching: find.bySubtype<ui.ButtonStyleButton>(),
          ),
        )
        .enabled;

    /// Personal and Work are paired. Work is closed, Family is open.
    Future<void> show(
      WidgetTester tester, {
      Stream<AppData>? preferences,
    }) async {
      await tester.runAsync(() async {
        home = await vault('Personal');
        work = await vault('Work');
        family = await vault('Family');
        bloc
          ..open(home, local('1', 'personal.kdbx'))
          ..open(work, local('2', 'work.kdbx'));
        await paired(demo.available);
        // Remembers the names.
        expect(await demo.unlock(), isTrue);
        bloc
          ..shut(work)
          ..open(family, local('3', 'family.kdbx'));
      });
      prompts.clear();
      expect(demo.locked, isTrue);
      visible = PreviewVisibility(true);
      addTearDown(visible.dispose);
      await tester.pumpWidget(
        ChromePanel(demo, visible, files: files, appDataChanged: preferences),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('name each database and say why it is not used', (
      tester,
    ) async {
      await show(tester);
      expect(find.text('Personal · personal.kdbx'), findsOneWidget);
      expect(find.text('Work · work.kdbx'), findsOneWidget);
      expect(find.text('Chrome · Not open in AuthPass'), findsOneWidget);
      expect(find.text('Family · family.kdbx'), findsOneWidget);
      expect(find.text('Chrome · Not allowed'), findsOneWidget);
      expect(
        find.text('1 of 2 vaults can be unlocked.'),
        findsOneWidget,
      );
      expect(enabled(tester, 'Add Family · family.kdbx'), isTrue);
      expect(find.text('Chrome · Ready'), findsOneWidget);
      // Only the open ones can be switched.
      expect(find.byType(ui.Switch), findsNWidgets(2));

      await tap(tester, find.text('Unlock'));
      expect(find.text('Your browser can use 1 of 2 vaults.'), findsOneWidget);
      expect(find.text('Chrome · Not open in AuthPass'), findsOneWidget);
      // Also of databases that the unlocked session doesn't watch.
      family.body.meta.databaseName.set('Renamed');
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(demo.locked, isFalse);
      expect(
        find.text('Chrome · Save your changes in AuthPass first'),
        findsOneWidget,
      );
      expect(enabled(tester, 'Add Renamed · family.kdbx'), isFalse);

      bloc.open(home, local('1', 'personal.kdbx'), autofill: false);
      await tester.pumpAndSettle();
      expect(demo.locked, isTrue);
      expect(find.text('Unlock'), findsNothing);
      expect(find.textContaining('any of its vaults'), findsOneWidget);
      expect(
        find.text('AutoFill is turned off for this vault'),
        findsOneWidget,
      );
    });

    testWidgets('say when a database is signed out, and check again', (
      tester,
    ) async {
      const signIn = 'Chrome · Sign in to its cloud storage in AuthPass first';
      final helper = _WebDavHelper()..broken = true;
      await show(tester);
      await tester.runAsync(() async {
        bloc
          ..shut(family)
          ..open(
            family,
            cloud(
              '4',
              provider: WebDavProvider(helper: helper),
              id: '/dav/v',
            ),
          );
        await settle();
      });
      await tester.pumpAndSettle();
      expect(find.text(signIn), findsOneWidget);
      expect(enabled(tester, 'Add Family · vault.kdbx · WebDAV'), isFalse);
      // It can still be switched off.
      expect(find.byType(ui.Switch), findsNWidgets(2));

      // Signing in happens elsewhere in AuthPass.
      visible.value = false;
      await tester.pumpAndSettle();
      helper.broken = false;
      expect(find.text(signIn, skipOffstage: false), findsOneWidget);
      visible.value = true;
      await tester.pumpAndSettle();
      expect(find.text(signIn), findsNothing);
      expect(enabled(tester, 'Add Family · vault.kdbx · WebDAV'), isTrue);
    });

    testWidgets('turn AutoFill on and off for a database', (tester) async {
      await show(tester);
      await tap(tester, find.text('Unlock'));
      expect(demo.locked, isFalse);
      final personal = button('Personal · personal.kdbx');
      expect(
        tester.getSemantics(personal),
        isSemantics(hasToggledState: true, isToggled: true),
      );
      await tap(tester, personal);
      expect(demo.locked, isTrue);
      expect(demo.states.values.first, DatabaseState.disabled);
      expect(
        find.text('AutoFill is turned off for this vault'),
        findsOneWidget,
      );
      // It stays paired, and turning it on again asks for nothing.
      await tap(tester, personal);
      expect(demo.states.values.first, DatabaseState.ready);
      expect(demo.locked, isTrue);
      expect(prompts, hasLength(1));

      // Chrome gets nothing it was not allowed to use.
      final other = button('Family · family.kdbx');
      await tap(tester, other);
      await tap(tester, other);
      expect(demo.states, hasLength(2));

      bloc.stuck = true;
      await tap(tester, personal);
      expect(find.byType(ui.AlertDialog), findsOneWidget);
      await tap(tester, find.text('OK'));
      expect(demo.states.values.first, DatabaseState.ready);
    });

    testWidgets('list the databases before Chrome is paired', (tester) async {
      await show(tester);
      await demo.forget();
      await tester.pumpAndSettle();
      expect(find.text('Family · family.kdbx'), findsOneWidget);
      expect(find.byType(ui.Switch), findsNWidgets(2));
      expect(find.textContaining('Chrome · '), findsNothing);
      expect(find.text('Add…'), findsNothing);
      expect(find.text('Connect a browser profile'), findsOneWidget);
      // There is nothing to list.
      bloc
        ..shut(home)
        ..shut(family);
      await tester.pumpAndSettle();
      expect(find.text('Vaults'), findsNothing);
    });

    testWidgets('come second while Chrome waits', (tester) async {
      await show(tester);
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('Vaults'), lessThan(top('Browser access locked')));
      unawaited(demo.requestUnlock());
      await tester.pumpAndSettle();
      expect(top('Vaults'), greaterThan(top('Browser access locked')));
    });

    testWidgets('add and remove with the keyboard', (tester) async {
      await show(tester);
      Future<void> press(String label) async {
        for (var i = 0; i < 20; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          final focused = FocusManager.instance.primaryFocus?.context;
          if (focused != null &&
              find
                  .descendant(
                    of: find.byElementPredicate((e) => e == focused),
                    matching: find.byWidgetPredicate(
                      (widget) =>
                          widget is Text && widget.semanticsLabel == label,
                    ),
                  )
                  .evaluate()
                  .isNotEmpty) {
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            return;
          }
        }
        fail('Tab never reaches $label');
      }

      await press('Add Family · family.kdbx');
      expect(prompts, ['let your browser also use Family · family.kdbx']);
      expect(demo.states, hasLength(3));
      expect(find.text('Add…'), findsNothing);
      await press('Remove Work · work.kdbx');
      // Without a question or an approval.
      expect(demo.states.keys.map(demo.label), [
        'Personal · personal.kdbx',
        'Family · family.kdbx',
      ]);
      expect(prompts, hasLength(1));
    });

    testWidgets('ask before removing the last one', (tester) async {
      await show(tester);
      await tap(tester, button('Remove Work · work.kdbx'));
      expect(find.text('Disconnect the browser?'), findsNothing);
      // The second half of a double-click hits the next row.
      await tap(tester, button('Remove Personal · personal.kdbx'));
      expect(find.text('Disconnect the browser?'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await tap(tester, button('Remove Personal · personal.kdbx'));
      expect(find.text('Disconnect the browser?'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(demo.states, hasLength(1));
      await tap(tester, button('Remove Personal · personal.kdbx'));
      await tap(
        tester,
        find.widgetWithText(ui.FilledButton, 'Disconnect browser'),
      );
      expect(demo.profile, isNull);
      expect(stored, isEmpty);
      expect(find.text('Connect a browser profile'), findsOneWidget);
    });

    testWidgets('say once that adding was not approved', (tester) async {
      await show(tester);
      final failed = find.text('Authentication failed or was cancelled.');
      authenticate = () async => false;
      await tap(tester, button('Add Family · family.kdbx'));
      expect(failed, findsOneWidget);
      authenticate = () async => true;
      await tap(tester, find.text('Unlock'));
      expect(failed, findsNothing);
      authenticate = () async => false;
      await tap(tester, button('Add Family · family.kdbx'));
      expect(failed, findsOneWidget);
      expect(demo.locked, isFalse);
      expect(demo.states, hasLength(2));
    });

    testWidgets('fit a narrow window with large text', (tester) async {
      tester.view.physicalSize = const Size(360, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final preferences = StreamController<AppData>();
      addTearDown(preferences.close);
      preferences.add(AppData((b) => b.themeFontSizeFactor = 2));
      // An overflow fails the test.
      await show(tester, preferences: preferences.stream);
      await tap(tester, button('Add Family · family.kdbx'));
      await tap(tester, find.text('Unlock'));
      expect(demo.locked, isFalse);
      await tap(tester, button('Remove Work · work.kdbx'));
      await tester.pump(const Duration(milliseconds: 500));
      await tap(tester, button('Remove Family · family.kdbx'));
      await tester.pump(const Duration(milliseconds: 500));
      await tap(tester, button('Remove Personal · personal.kdbx'));
      expect(find.text('Disconnect the browser?'), findsOneWidget);
    });
  });

  group('A failed save', () {
    late KdbxBloc real;
    late KdbxFile file;
    late bool full;
    late File path;

    setUp(() async {
      full = false;
      final fs = MemoryFileSystem.test(
        opHandle: (path, operation) {
          if (full &&
              (operation == FileSystemOp.copy ||
                  operation == FileSystemOp.write)) {
            throw const FileSystemException('Disk full');
          }
        },
      );
      final bytes = await createKdbx3Fixture();
      path = fs.currentDirectory.childFile('vault.kdbx');
      await path.writeAsBytes(bytes);
      final harness = await UpgradeHarness.create(UpgradeFileSource(bytes));
      real = harness.bloc;
      final source = FileSourceLocal(path, uuid: 'local');
      await real.openFile(source, kdbx3FixtureCredentials()).last;
      file = real.fileForFileSource(source)!.kdbxFile;
      await real.saveFile(file);
      expect(OpenFiles(real).available, hasLength(1));
      full = true;
    });

    test('does not block Chrome when there is nothing to save', () async {
      await expectLater(real.saveFile(file), throwsA(isA<Exception>()));
      // AuthPass offers no save button now.
      expect(file.isDirty, isTrue);
      expect(file.hasChangesToSave, isFalse);
      final files = OpenFiles(real);
      final db = files.available.single;
      expect(await files.open(db), same(file));
      expect(files.current({db: file}), isTrue);
    });

    test('still blocks Chrome with an edit or a new password', () async {
      final files = OpenFiles(real);
      final db = files.available.single;
      Future<void> blocks(Future<void> save) async {
        await expectLater(save, throwsA(isA<Exception>()));
        expect(files.available, isEmpty);
        expect(files.find({db})[db]!.state, DatabaseState.unsaved);
        full = false;
        await real.saveFile(file);
        full = true;
        expect(files.available, [db]);
      }

      file.body.rootGroup.getAllEntries().first.setString(
        KdbxKeyCommon.USER_NAME,
        PlainValue('edited'),
      );
      await blocks(real.saveFile(file));
      await blocks(
        real.saveFile(
          file,
          updateCredentials: Credentials(ProtectedValue.fromString('new')),
        ),
      );
    });
  });
}
