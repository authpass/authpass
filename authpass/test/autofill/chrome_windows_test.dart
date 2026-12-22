import 'dart:convert';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../../_tools/chrome_fill/pairing.dart';
import '../../_tools/chrome_fill/presence.dart';
import '../../_tools/chrome_fill/sample_files.dart';
import '../../_tools/chrome_fill/windows/channel.dart';
import '../../_tools/chrome_fill/windows/open_files.dart';
import '../../_tools/chrome_fill/windows/security.dart';

class _Bloc extends Fake implements KdbxBloc {
  @override
  OpenedKdbxFiles openedFiles = OpenedKdbxFiles({});

  Future<void> publish(
    KdbxFile file, {
    String uuid = 'source',
    bool enabled = true,
  }) async {
    final source = FileSourceLocal(
      FileSourceLocal.localFile('sample.kdbx'),
      uuid: uuid,
    );
    final content = FileContent(await file.save());
    openedFiles = OpenedKdbxFiles({
      source: KdbxOpenedFile(
        fileSource: source,
        openedFile: OpenedFile.fromFileSource(
          source,
          'Same name',
          (b) => b.autofillEnabled = enabled,
        ),
        kdbxFile: file,
        kdbxFileContent: content,
      ),
    });
  }
}

class _MemoryStore implements PairingStore {
  String? record;

  @override
  String? read() => record;

  @override
  bool write(String value) {
    record = value;
    return true;
  }

  @override
  bool clear({required bool failDelete}) {
    record = failDelete ? 'revoked' : null;
    return !failDelete;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  KdbxFile sample() {
    final file = KdbxFormat().create(
      Database.personal.credentials,
      'Same name',
    );
    addTearDown(file.dispose);
    return file;
  }

  test('chooser matches additional URLs and skips protected previews', () {
    final matcher = HumanAutofillMatcher(
      frameOrigin: 'https://login.example.com:8443',
    );
    final file = sample();
    final root = file.body.rootGroup;
    final entry = KdbxEntry.create(file, root)
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('synthetic'))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('demo'))
      ..setString(
        KdbxKeyCommon.URL,
        ProtectedValue.fromString('login.example.com:8443'),
      )
      ..setString(
        KdbxKey('KP2A_URL_1'),
        PlainValue('accounts.example.com:8443'),
      );
    root.addEntry(entry);
    expect(searchableEntries(root), [entry]);
    expect(matchingUrl(matcher, entry), 'accounts.example.com:8443');
    entry.setString(KdbxKey('KP2A_URL2'), PlainValue('login.example.com:8443'));
    expect(matchingUrl(matcher, entry), 'login.example.com:8443');
    entry.setString(
      KdbxKeyCommon.USER_NAME,
      ProtectedValue.fromString('hidden'),
    );
    expect(searchableEntries(root), isEmpty);
  });

  test('a grant follows the saved source and root, never its label', () async {
    final bloc = _Bloc();
    final files = OpenFiles(bloc);
    final original = sample();
    await bloc.publish(original);
    final grant = files.available.single;
    expect(await files.open(grant), same(original));
    await bloc.publish(original, uuid: 'other');
    expect(await files.open(grant), isNull);
    await bloc.publish(sample());
    expect(grant.label, startsWith('Same name · sample.kdbx · '));
    expect(files.available.single.label, isNot(grant.label));
    expect(await files.open(grant), isNull);
    await bloc.publish(original, enabled: false);
    expect(files.available, isEmpty);
    await bloc.publish(original);
    expect(files.resolve(grant.name), grant);
    original.body.rootGroup.name.set('changed');
    expect(files.current({grant: original}), isFalse);
    expect(files.available, isEmpty);
  });

  test(
    'lock drops borrowed files and closing the vault cancels a pending fill',
    () async {
      final bloc = _Bloc();
      final files = OpenFiles(bloc);
      final file = sample();
      await bloc.publish(file);
      final grant = files.available.single;
      final channel = demoChannel;
      addTearDown(() => demoChannel = channel);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'restore':
            return {
              'scope': grant.name,
              'app': 'paired',
              'frequency': 'recent',
              'files': files.identity({grant}),
              'configured': 'true',
            };
          case 'authenticate':
            return true;
          case 'elapsed':
            return 0;
          default:
            fail('Unexpected method');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final demo = Demo(
        'run',
        'https://login.example.com:8443',
        files,
        configured: true,
      );
      addTearDown(demo.dispose);
      final opened = bloc.openedFiles;
      final empty = OpenedKdbxFiles({});
      bloc.openedFiles = empty;
      await demo.restore();
      expect(demo.locked, isTrue);
      expect(demo.available, isEmpty);
      final waiting = demo.requestUnlock();
      bloc.openedFiles = opened;
      demo.filesChanged(onlyAdded: OpenFiles.onlyAdded(empty, opened));
      expect(demo.requestedUnlock, isTrue);
      expect(await demo.unlock({}), isTrue);
      expect(await waiting, isTrue);
      demo.lock();
      final cancelled = demo.requestUnlock();
      bloc.openedFiles = empty;
      demo.filesChanged(onlyAdded: OpenFiles.onlyAdded(opened, empty));
      expect(await cancelled, isFalse);
      bloc.openedFiles = opened;
      expect(await files.open(grant), same(file));
      expect(await demo.unlock({}), isTrue);
      final request = Request(demo.origin, 'both', []);
      demo.pending = request;
      bloc.openedFiles = OpenedKdbxFiles({});
      demo.filesChanged();
      expect(request.cancelled, isTrue);
      expect(await request.choice.future, isNull);
      expect(demo.locked, isTrue);
      expect(await demo.unlock({}), isFalse);
      expect(demo.profile!.scope, {grant});
    },
  );

  test('live access cannot pair without Windows Hello', () {
    final demo = Demo(
      'run',
      'https://login.example.com:8443',
      OpenFiles(_Bloc()),
      configured: false,
    );
    addTearDown(demo.dispose);
    demo.start();
    expect(demo.profile, isNull);
  });

  test('Windows smoke pairing uses the v1 envelope and forgets keys', () async {
    final original = demoChannel;
    addTearDown(() => demoChannel = original);
    final store = _MemoryStore();
    demoChannel = WindowsChannel(store, simulated: true);
    const origin = 'https://login.example.com:8443';
    final profile = Profile('run', origin, true);
    final signing = await Ed25519().newKeyPair();
    final box = await X25519().newKeyPair();
    final hello = {
      'run': 'run',
      'signing': base64Encode((await signing.extractPublicKey()).bytes),
      'box': base64Encode((await box.extractPublicKey()).bytes),
    };
    final app = (await profile.offer(hello))!;
    final shared = await X25519().sharedSecretKey(
      keyPair: box,
      remotePublicKey: SimplePublicKey(
        base64Decode(app),
        type: KeyPairType.x25519,
      ),
    );
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      nonce: utf8.encode(
        [
          'AuthPass demo 1',
          'run',
          app,
          hello['signing'],
          hello['box'],
        ].join('\n'),
      ),
      info: utf8.encode('replies'),
    );
    final body = jsonEncode({
      'run': 'run',
      'app': app,
      'origin': origin,
      'step': 'pair',
      'nonce': '11111111-2222-4333-8444-555555555555',
    });
    final signature = base64Encode(
      (await Ed25519().sign(utf8.encode(body), keyPair: signing)).bytes,
    );
    expect(await profile.authorize('$body ', signature), isNull);
    expect(await profile.authorize(body, signature), 'pair');
    expect(await profile.authorize(body, signature), isNull);
    final sealed = await profile.seal(body, {'paired': true});
    final reply = SecretBox.fromConcatenation(
      base64Decode(sealed!),
      nonceLength: 12,
      macLength: 16,
    );
    final bytes = await AesGcm.with256bits().decrypt(
      reply,
      secretKey: key,
      aad: utf8.encode(body),
    );
    expect(jsonDecode(utf8.decode(bytes)), {'paired': true});
    expect(store.record, isNull);
    final grant = {
      'app': app,
      'configured': 'true',
      'frequency': 'every',
      'scope': 'personal',
      'files': 'pin',
    };
    expect(await demoChannel.invokeMethod<bool>('remember', grant), isTrue);
    final real = WindowsChannel(store, simulated: false);
    await expectLater(
      real.invokeMethod<void>('simulate', 'deny'),
      throwsFormatException,
    );
    await expectLater(
      real.invokeMethod<Object>('restore'),
      throwsFormatException,
    );
    demoChannel = WindowsChannel(store, simulated: true);
    expect(await demoChannel.invokeMapMethod<String, String>('restore'), grant);
    expect(
      await demoChannel.invokeMethod<bool>('verify', {
        'app': app,
        'body': body,
        'signature': signature,
      }),
      isTrue,
    );
    final restored = await profile.seal(body, {'locked': true});
    expect(
      await AesGcm.with256bits().decrypt(
        SecretBox.fromConcatenation(
          base64Decode(restored!),
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: key,
        aad: utf8.encode(body),
      ),
      utf8.encode('{"locked":true}'),
    );
    await demoChannel.invokeMethod<void>('simulate', 'fail-delete');
    expect(await demoChannel.invokeMethod<bool>('forget'), isFalse);
    demoChannel = WindowsChannel(store, simulated: true);
    await expectLater(
      demoChannel.invokeMethod<Object>('restore'),
      throwsFormatException,
    );
    await demoChannel.invokeMethod<bool>('forget');
    await expectLater(profile.seal(body, {}), throwsFormatException);
    expect(
      await demoChannel.invokeMapMethod<String, String>('restore'),
      isEmpty,
    );
  });
}
