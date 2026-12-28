import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/mac_passkeys.dart';
import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:autofill_shared/autofill_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:mockito/mockito.dart';

import '../util/test_util.dart';
import '../util/test_util.mocks.dart';

class _Mirror extends Fake implements AutofillMirror {
  _Mirror(this.uuids);

  Set<String> uuids;

  @override
  Future<AutofillManifest> readManifest() async => AutofillManifest(
    entries: [
      for (final uuid in uuids) ...[
        AutofillManifestEntry(
          fileUuid: uuid,
          name: 'fixture',
          fileName: 'vaults/$uuid.kdbx',
          updatedAt: DateTime.utc(2025),
          kdfFingerprint: 'fixture',
        ),
      ],
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const site = 'example.com';
  late KdbxFile file;
  late String vault;
  late MockKdbxBloc bloc;
  late _Mirror mirror;
  late MacPasskeys passkeys;

  void open({bool enabled = true}) {
    vault = AppDataBloc.createUuid();
    final source = FileSourceUrl(
      Uri.parse('https://vault.example/'),
      uuid: vault,
    );
    final opened = KdbxOpenedFile(
      fileSource: source,
      openedFile: OpenedFile(
        (b) => b
          ..lastOpenedAt = DateTime.utc(2025)
          ..autofillEnabled = enabled
          ..uuid = vault
          ..sourceType = OpenedFilesSourceType.Url
          ..sourcePath = 'fixture'
          ..name = 'Personal',
      ),
      kdbxFile: file,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
    when(bloc.openedFiles).thenReturn(OpenedKdbxFiles({source: opened}));
    when(bloc.fileForKdbxFile(any)).thenReturn(opened);
    mirror.uuids = {vault};
  }

  setUp(() {
    file = TestUtil().createFile();
    bloc = MockKdbxBloc();
    mirror = _Mirror({});
    when(bloc.autofillMirror).thenReturn(mirror);
    when(bloc.refreshAutofill()).thenAnswer((_) async {});
    when(bloc.canAddSavedEntry(any)).thenReturn(true);
    when(bloc.refreshForSavedEntry(any)).thenAnswer((_) async => true);
    when(bloc.addSavedEntry(any, any)).thenAnswer((call) async {
      final root = file.body.rootGroup;
      final entry = KdbxEntry.create(file, root);
      (call.positionalArguments[1] as void Function(KdbxEntry))(entry);
      root.addEntry(entry);
      return true;
    });
    open();
    passkeys = MacPasskeys(bloc);
  });

  Future<Map<String, Object>> vaults() =>
      passkeys.handle(const MethodCall('vaults'));

  Future<Map<String, Object>> create({
    List<int> userHandle = const [1, 2, 3],
    List<Uint8List> excluded = const [],
    int algorithm = -7,
    String? into,
  }) => passkeys.handle(
    MethodCall('create', {
      'site': site,
      'vault': into ?? vault,
      'userHandle': Uint8List.fromList(userHandle),
      'username': 'an\u202ena',
      'algorithms': <Object?>[algorithm],
      'excluded': <Object?>[...excluded],
    }),
  );

  List<KdbxEntry> entries() => file.body.rootGroup.getAllEntries().toList();

  test('lists the vaults that can store a passkey for this Mac', () async {
    expect(await vaults(), {
      'isOpen': true,
      'choose': false,
      'vaults': [
        {'id': vault, 'name': 'Personal'},
      ],
    });
    // Copies them first, if AutoFill was only just turned on.
    verify(bloc.refreshAutofill()).called(1);

    // The extension could not sign in with a passkey in a vault without a copy.
    mirror.uuids = {};
    expect(await vaults(), {
      'isOpen': true,
      'choose': false,
      'vaults': isEmpty,
    });
    open(enabled: false);
    expect(await vaults(), {
      'isOpen': true,
      'choose': false,
      'vaults': isEmpty,
    });
    open();
    when(bloc.canAddSavedEntry(any)).thenReturn(false);
    expect(await vaults(), {
      'isOpen': true,
      'choose': false,
      'vaults': isEmpty,
    });
    when(bloc.openedFiles).thenReturn(OpenedKdbxFiles({}));
    expect(await vaults(), {
      'isOpen': false,
      'choose': false,
      'vaults': isEmpty,
    });
  });

  test('asks if the only vault left may be the wrong one', () async {
    final personal = bloc.openedFiles.values.single;
    file = TestUtil().createFile();
    open();
    final shared = bloc.openedFiles.values.single;
    // Two sources need two addresses.
    final files = {
      FileSourceUrl(Uri.parse('https://one.example/'), uuid: 'one'): personal,
      FileSourceUrl(Uri.parse('https://two.example/'), uuid: 'two'): shared,
    };
    when(bloc.openedFiles).thenReturn(OpenedKdbxFiles(files));
    when(bloc.fileForKdbxFile(personal.kdbxFile)).thenReturn(personal);
    when(bloc.fileForKdbxFile(shared.kdbxFile)).thenReturn(shared);
    when(bloc.canAddSavedEntry(personal.kdbxFile)).thenReturn(false);
    expect(await vaults(), {
      'isOpen': true,
      'choose': true,
      'vaults': [
        {'id': vault, 'name': 'Personal'},
      ],
    });
  });

  test('stores a passkey and answers for the site', () async {
    final answer = await create();
    expect(answer.keys, {'credentialId', 'attestationObject'});
    final entry = entries().single;
    final passkey = KdbxPasskey.read(entry)!;
    expect(answer['credentialId'], passkey.credentialId);
    expect(
      answer['attestationObject'],
      (await passkey.register(userVerified: true)).attestationObject,
    );
    expect(passkey.relyingParty, site);
    expect(passkey.username, 'anna');
    expect(passkey.userHandle, [1, 2, 3]);
    expect(entry.getString(KdbxPasskey.origin)?.getText(), 'macos');
  });

  test('keeps one passkey per account', () async {
    final first = await create();
    // The window was closed before the site got the answer.
    expect(await create(), first);
    expect(await create(excluded: [first['credentialId']! as Uint8List]), {
      'error': 'registered',
    });
    entries().single.setString(KdbxPasskey.origin, null);
    expect(await create(), {'error': 'exists'});
    expect(entries(), hasLength(1));
    expect(await create(userHandle: [9]), contains('credentialId'));
    expect(entries(), hasLength(2));
  });

  test('answers nothing it could not save', () async {
    const failed = {'error': 'failed'};
    when(bloc.addSavedEntry(any, any)).thenAnswer((_) async => false);
    expect(await create(), failed);
    when(bloc.refreshForSavedEntry(any)).thenAnswer((_) async => false);
    expect(await create(), failed);
    verify(bloc.addSavedEntry(any, any)).called(1);
  });

  test('refuses other vaults, algorithms and broken requests', () async {
    const failed = {'error': 'failed'};
    expect(await create(into: 'other'), failed);
    expect(await create(algorithm: -257), failed);
    expect(await create(userHandle: []), failed);
    expect(await passkeys.handle(const MethodCall('create')), failed);
    expect(
      await passkeys.handle(const MethodCall('create', {'site': site})),
      failed,
    );
    expect(await passkeys.handle(const MethodCall('other')), failed);
    mirror.uuids = {};
    expect(await create(), failed);
    verifyNever(bloc.addSavedEntry(any, any));
  });

  // The same cases as testDisplayName in NewPasskeyTests.swift.
  test('account names cannot hide or reorder anything', () {
    for (final (name, shown) in [
      ('ann@example.com', 'ann@example.com'),
      (' ann\n', 'ann'),
      ('ann\u202emoc.elpmaxe', 'annmoc.elpmaxe'),
      ('a\u061cn\u2028n\ufeff', 'ann'),
      ('Zoë 👩‍💻', 'Zoë 👩‍💻'),
      ('\u200ban\u2060n\u200b', 'ann'),
      ('👍' * 120, '👍' * 100),
    ]) {
      expect(OpenPasskeys.clean(name), shown);
    }
  });

  test('adds nothing the site or the vault does not know', () async {
    final existing = Passkey.generate(
      relyingParty: 'example.org',
      username: 'anna',
      userHandle: Uint8List.fromList([1, 2, 3]),
      algorithms: const [-7],
    );
    final root = file.body.rootGroup;
    final entry = KdbxEntry.create(file, root);
    KdbxPasskey.write(entry, existing);
    root.addEntry(entry);
    // Same user handle, but on another site.
    expect(await create(), contains('credentialId'));
  });
}
