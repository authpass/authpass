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

void main() {
  late Directory container;
  late _Keychain keychain;
  late KdbxFile file;
  late String vault;
  late MockKdbxBloc bloc;
  late WaitingPasskeys passkeys;
  final notSaved = <String>[];

  setUp(() {
    notSaved.clear();
    container = Directory.systemTemp.createTempSync('waiting-passkeys');
    keychain = _Keychain();
    file = TestUtil().createFile();
    vault = AppDataBloc.createUuid();
    bloc = MockKdbxBloc();
    final source = FileSourceLocal(
      const LocalFileSystem().file(p.join(container.path, 'fixture.kdbx')),
      uuid: vault,
      databaseName: 'Personal',
      macOsSecureBookmark: null,
      filePickerIdentifier: null,
    );
    final opened = KdbxOpenedFile(
      fileSource: source,
      openedFile: OpenedFile(
        (b) => b
          ..lastOpenedAt = DateTime.utc(2025)
          ..uuid = vault
          ..sourceType = OpenedFilesSourceType.Local
          ..sourcePath = 'fixture'
          ..name = 'Personal',
      ),
      kdbxFile: file,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
    when(bloc.openedFiles).thenReturn(OpenedKdbxFiles({source: opened}));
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
    passkeys = WaitingPasskeys(bloc, onNotSaved: notSaved.add);
  });

  tearDown(() {
    passkeys.dispose();
    container.deleteSync(recursive: true);
  });

  /// As the extension leaves it.
  Future<File> create(String id, {String? into}) async {
    final secret = WaitingPasskey.newSecret();
    final (bytes, _) = await WaitingPasskey.seal(
      generatePasskey(),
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
    final other = await create('other', into: AppDataBloc.createUuid());
    await passkeys.save();
    expect(saved().map(KdbxPasskey.read), everyElement(isNotNull));
    expect(saved(), hasLength(2));
    expect(files.any((file) => file.existsSync()), isFalse);
    expect(other.existsSync(), isTrue);
    expect(keychain.items.keys, ['AutofillNewPasskey_other']);
    expect(notSaved, isEmpty);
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
      final again = WaitingPasskeys(bloc, onNotSaved: notSaved.add);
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
    expect(damaged.existsSync(), isTrue);
    expect(keyless.existsSync(), isTrue);
  });
}
