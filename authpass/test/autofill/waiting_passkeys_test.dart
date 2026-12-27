import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/autofill/waiting_passkeys.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/waiting_passkey.dart';
import 'package:autofill_shared/autofill_manifest.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:file/local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:mockito/mockito.dart';
import 'package:path/path.dart' as p;

import '../util/passkey_fixture.dart';
import '../util/test_util.dart';
import '../util/test_util.mocks.dart';

/// Only what [AutofillMirror] uses, without authentication.
class _Keychain extends Fake implements BiometricStorage {
  final items = <String, String>{};

  @override
  Future<BiometricStorageFile> getStorage(
    String name, {
    StorageFileInitOptions? options,
    bool forceInit = false,
    PromptInfo promptInfo = PromptInfo.defaultValues,
  }) async {
    expect(options?.authenticationRequired, isFalse);
    expect(options?.darwinKeychainAccessGroup, 'group.test');
    return _Item(items, name);
  }
}

class _Item extends Fake implements BiometricStorageFile {
  _Item(this.items, this.name);

  final Map<String, String> items;
  @override
  final String name;

  @override
  Future<String?> read({
    PromptInfo? promptInfo,
    bool forceBiometricAuthentication = false,
  }) async => items[name];

  @override
  Future<void> delete({PromptInfo? promptInfo}) async => items.remove(name);

  @override
  Future<bool> dispose({PromptInfo? promptInfo}) async => true;
}

class _AppData extends Fake implements AppDataBloc {
  _AppData(this.known);

  /// The uuids of the vaults the app has a record of.
  final Set<String> known;

  @override
  Future<AppData> load() async => AppData(
    (b) => b
      ..previousFiles.addAll([
        for (final uuid in known) ...[
          _record(uuid),
        ],
      ]),
  );
}

OpenedFile _record(String uuid, {bool? autofill}) => OpenedFile(
  (b) => b
    ..lastOpenedAt = DateTime.utc(2025)
    ..uuid = uuid
    ..sourceType = OpenedFilesSourceType.Local
    ..sourcePath = uuid
    ..autofillEnabled = autofill
    ..name = 'Personal',
);

void main() {
  late Directory container;
  late _Keychain keychain;
  late KdbxFile file;
  late String vault;
  late MockKdbxBloc bloc;
  late WaitingPasskeys passkeys;
  final known = <String>{};
  final notSaved = <String>[];
  final problems = <WaitingPasskeyProblem>[];

  void report(WaitingPasskeyProblem problem, String name) {
    problems.add(problem);
    notSaved.add(name);
  }

  final asked = <String>[];
  bool? answer;

  Future<bool?> ask(String website, String name) async {
    asked.add('$website $name');
    return answer;
  }

  void open({bool? autofill}) {
    final source = FileSourceLocal(
      const LocalFileSystem().file(p.join(container.path, 'fixture.kdbx')),
      uuid: vault,
      databaseName: 'Personal',
      macOsSecureBookmark: null,
      filePickerIdentifier: null,
    );
    final opened = KdbxOpenedFile(
      fileSource: source,
      openedFile: _record(vault, autofill: autofill),
      kdbxFile: file,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
    when(bloc.openedFiles).thenReturn(OpenedKdbxFiles({source: opened}));
  }

  setUp(() {
    notSaved.clear();
    problems.clear();
    asked.clear();
    answer = true;
    container = Directory.systemTemp.createTempSync('waiting-passkeys');
    keychain = _Keychain();
    file = TestUtil().createFile();
    vault = AppDataBloc.createUuid();
    bloc = MockKdbxBloc();
    open();
    known
      ..clear()
      ..add(vault);
    when(bloc.appDataBloc).thenReturn(_AppData(known));
    when(bloc.autofillMirror).thenReturn(
      AutofillMirror(
          appGroupIdentifier: 'group.test',
          biometricStorage: keychain,
        )
        ..macAutofill = MacAutofill(
          appGroup: 'group.test',
          container: container.path,
        ),
    );
    when(bloc.canAddSavedEntry(any)).thenReturn(true);
    when(bloc.refreshForSavedEntry(any)).thenAnswer((_) async => true);
    when(bloc.addSavedEntry(any, any)).thenAnswer((call) async {
      final root = file.body.rootGroup;
      final entry = KdbxEntry.create(file, root);
      (call.positionalArguments[1] as void Function(KdbxEntry))(entry);
      root.addEntry(entry);
      return true;
    });
    passkeys = WaitingPasskeys(bloc, onProblem: report, askForVault: ask);
  });

  tearDown(() {
    passkeys.dispose();
    container.deleteSync(recursive: true);
  });

  /// As the extension leaves it.
  Future<File> create(String id, {String? into, KdbxFile? of}) async {
    final secret = WaitingPasskey.newSecret();
    final (bytes, _) = await WaitingPasskey.seal(
      generatePasskey(),
      vault: of ?? file,
      secret: secret,
      origin: 'ios',
    );
    keychain.items['AutofillNewPasskey_$id'] = base64.encode(secret);
    return File(
        p.join(container.path, 'new_passkeys', into ?? vault, '$id.kdbx'),
      )
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
  }

  Iterable<KdbxEntry> saved() =>
      file.body.rootGroup.getAllEntries().where(KdbxPasskey.isPresent);

  test('adds each passkey to its vault, and then deletes the file', () async {
    final files = [await create('one'), await create('two')];
    // A copy which other people may have, too. The app knows where the vault is.
    final copied = AppDataBloc.createUuid();
    known.add(copied);
    File(p.join(container.path, AutofillManifest.fileName)).writeAsStringSync(
      AutofillManifest(
        entries: [
          AutofillManifestEntry(
            fileUuid: copied,
            name: 'Original',
            fileName: 'original.kdbx',
            updatedAt: DateTime.utc(2025),
            kdfFingerprint: '',
          ),
        ],
      ).encode(),
    );
    final other = await create('other', into: copied);
    await passkeys.save();
    expect(saved().map(KdbxPasskey.read), everyElement(isNotNull));
    expect(saved(), hasLength(2));
    expect(files.any((file) => file.existsSync()), isFalse);
    expect(other.existsSync(), isTrue);
    expect(keychain.items.keys, ['AutofillNewPasskey_other']);
    expect(notSaved, isEmpty);
    expect(asked, isEmpty);
  });

  test(
    'keeps what could not be saved, and tries when the user returns',
    () async {
      final waiting = await create('one');
      when(bloc.addSavedEntry(any, any)).thenAnswer((_) async => false);
      await passkeys.save();
      await passkeys.save();
      verify(bloc.addSavedEntry(any, any)).called(1);
      expect(notSaved, ['Personal']);
      expect(waiting.existsSync(), isTrue);
      expect(keychain.items, hasLength(1));

      // Without a connection it is not even tried.
      when(bloc.refreshForSavedEntry(any)).thenAnswer((_) async => false);
      final again = WaitingPasskeys(bloc, onProblem: report, askForVault: ask);
      await again.save();
      verifyNever(bloc.addSavedEntry(any, any));
      expect(waiting.existsSync(), isTrue);
    },
  );

  test('waits quietly while the user is editing', () async {
    final waiting = await create('one');
    when(bloc.canAddSavedEntry(any)).thenReturn(false);
    await passkeys.save();
    expect(notSaved, isEmpty);
    expect(waiting.existsSync(), isTrue);
    when(bloc.canAddSavedEntry(any)).thenReturn(true);
    await passkeys.save();
    expect(waiting.existsSync(), isFalse);
    expect(saved(), hasLength(1));
  });

  test('does not add a passkey twice', () async {
    final waiting = await create('one');
    final bytes = waiting.readAsBytesSync();
    final key = Map.of(keychain.items);
    await passkeys.save();
    // As if the app had ended right after saving.
    waiting.writeAsBytesSync(bytes);
    keychain.items.addAll(key);
    await passkeys.save();
    expect(saved(), hasLength(1));
    expect(waiting.existsSync(), isFalse);
  });

  test('never deletes a file it cannot read', () async {
    final damaged = await create('damaged');
    damaged.writeAsBytesSync([1, 2, 3]);
    final keyless = await create('keyless');
    keychain.items.remove('AutofillNewPasskey_keyless');
    await create('good');
    await passkeys.save();
    expect(saved(), hasLength(1));
    for (final file in [damaged, keyless]) {
      expect(File('${file.path}.unreadable').existsSync(), isTrue);
    }
    // The user only hears of it once.
    expect(problems, [WaitingPasskeyProblem.unreadable]);
    await passkeys.save();
    expect(problems, hasLength(1));
  });

  test('asks about a vault which was forgotten', () async {
    final forgotten = AppDataBloc.createUuid();
    final waiting = await create('one', into: forgotten);
    final foreign = await create(
      'foreign',
      into: forgotten,
      of: TestUtil().createFile(),
    );
    await passkeys.save();
    expect(saved(), hasLength(1));
    expect(waiting.existsSync(), isFalse);
    expect(foreign.existsSync(), isTrue);
    expect(problems, isEmpty);
    expect(asked, ['example.com Personal']);
  });

  test('never adds a passkey to another vault without a yes', () async {
    final waiting = await create('one', into: AppDataBloc.createUuid());
    answer = null;
    await passkeys.save();
    await passkeys.save();
    expect(asked, hasLength(1));

    answer = false;
    passkeys = WaitingPasskeys(bloc, onProblem: report, askForVault: ask);
    await passkeys.save();
    await passkeys.save();
    expect(asked, hasLength(2));
    expect(waiting.existsSync(), isTrue);
    expect(saved(), isEmpty);
    verifyNever(bloc.addSavedEntry(any, any));
  });

  test('asks if the copy for AutoFill is gone', () async {
    // Created while the vault was saved in another place.
    final before = AppDataBloc.createUuid();
    known.add(before);
    await create('one', into: before);
    await passkeys.save();
    expect(asked, hasLength(1));
    expect(saved(), hasLength(1));
  });

  test('moves only the passkeys of this vault', () async {
    final before = AppDataBloc.createUuid();
    final own = await create('own', into: before);
    final foreign = await create(
      'foreign',
      into: before,
      of: TestUtil().createFile(),
    );
    await bloc.autofillMirror.moveWaitingPasskeys(
      before,
      vault,
      onlyFor: file,
    );
    expect(own.existsSync(), isFalse);
    expect(foreign.existsSync(), isTrue);
    await passkeys.save();
    expect(saved(), hasLength(1));
    expect(asked, isEmpty);
  });

  test('new passkeys follow a vault which is saved elsewhere', () async {
    final before = AppDataBloc.createUuid();
    known.add(before);
    final waiting = await create('one', into: before);
    await bloc.autofillMirror.moveWaitingPasskeys(before, vault);
    expect(waiting.existsSync(), isFalse);
    await passkeys.save();
    expect(saved(), hasLength(1));
    expect(keychain.items, isEmpty);
  });

  test('says only once that a vault does not take passkeys', () async {
    final waiting = await create('one');
    open(autofill: false);
    await passkeys.save();
    await passkeys.save();
    expect(problems, [WaitingPasskeyProblem.notAllowed]);
    expect(waiting.existsSync(), isTrue);
    open();
    await passkeys.save();
    expect(saved(), hasLength(1));
  });

  test('gives up on a download which never ends', () async {
    final waiting = await create('one');
    when(
      bloc.refreshForSavedEntry(any),
    ).thenAnswer((_) => Completer<bool>().future);
    passkeys = WaitingPasskeys(
      bloc,
      onProblem: report,
      askForVault: ask,
      refreshLimit: const Duration(milliseconds: 10),
    );
    await passkeys.save();
    expect(problems, [WaitingPasskeyProblem.notSaved]);
    expect(waiting.existsSync(), isTrue);
    verifyNever(bloc.addSavedEntry(any, any));
  });

  test('looks again if a vault was opened meanwhile', () async {
    final refresh = Completer<bool>();
    when(bloc.refreshForSavedEntry(any)).thenAnswer((_) => refresh.future);
    await create('one');
    final running = passkeys.save();
    await untilCalled(bloc.refreshForSavedEntry(any));
    await create('two');
    unawaited(passkeys.save());
    refresh.complete(true);
    await running;
    expect(saved(), hasLength(2));
  });
}
