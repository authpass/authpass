import 'dart:convert';
import 'dart:io';

import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kdbx/kdbx.dart';

/// The app's own screen is native. Only [provider] runs.
void main() {}

/// Runs without a view. Answers the Android credential provider from a
/// synthetic KDBX file, using the real passkey package.
@pragma('vm:entry-point')
void provider() {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('probe');
  final vault = _Vault();
  channel.setMethodCallHandler((call) async {
    final args = (call.arguments as Map<Object?, Object?>)
        .cast<String, Object?>();
    return switch (call.method) {
      'matches' => vault.matches(args),
      'sign' => vault.sign(args),
      'create' => vault.create(args),
      _ => throw MissingPluginException(),
    };
  });
  channel.invokeMethod<void>('ready');
}

String _encode(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
Uint8List _decode(Object? text) =>
    base64Url.decode(base64Url.normalize(text! as String));

final class _Vault {
  KdbxFile? _file;
  final _credentials = Credentials(ProtectedValue.fromString('synthetic'));

  Future<KdbxFile> _open(String path) async {
    if (_file case final file?) {
      return file;
    }
    final stored = File(path);
    final format = KdbxFormat();
    return _file = stored.existsSync()
        ? await format.read(await stored.readAsBytes(), _credentials)
        : format.create(_credentials, 'Synthetic');
  }

  Future<List<Passkey>> _passkeys(Map<String, Object?> args) async {
    final file = await _open(args['path']! as String);
    return file.body.rootGroup
        .getAllEntries()
        .map(KdbxPasskey.read)
        .nonNulls
        .toList();
  }

  Future<List<Map<String, String>>> matches(Map<String, Object?> args) async {
    final request =
        jsonDecode(args['request']! as String) as Map<String, Object?>;
    final allowed = [
      for (final item
          in request['allowCredentials'] as List<Object?>? ?? []) ...[
        _decode((item! as Map<String, Object?>)['id']),
      ],
    ];
    return [
      for (final passkey in await _passkeys(args)) ...[
        if (passkey.matches(request['rpId']! as String, allowed: allowed)) ...[
          {'id': _encode(passkey.credentialId), 'username': passkey.username},
        ],
      ],
    ];
  }

  Future<String> sign(Map<String, Object?> args) async {
    final request =
        jsonDecode(args['request']! as String) as Map<String, Object?>;
    final id = args['id']! as String;
    final passkey = (await _passkeys(args))
        .singleWhere((passkey) => _encode(passkey.credentialId) == id);
    final result = await passkey.authenticate(
      rpId: request['rpId']! as String,
      clientDataHash: args['hash']! as Uint8List,
      userVerified: true,
    );
    return jsonEncode({
      'id': id,
      'rawId': id,
      'type': 'public-key',
      'authenticatorAttachment': 'platform',
      'clientExtensionResults': <String, Object?>{},
      'response': {
        // The browser replaces this with its own client data.
        'clientDataJSON': _encode(utf8.encode('{}')),
        'authenticatorData': _encode(result.authenticatorData),
        'signature': _encode(result.signature),
        'userHandle': _encode(passkey.userHandle),
      },
    });
  }

  Future<String> create(Map<String, Object?> args) async {
    final request =
        jsonDecode(args['request']! as String) as Map<String, Object?>;
    final user = request['user']! as Map<String, Object?>;
    final path = args['path']! as String;
    final file = await _open(path);
    final passkey = Passkey.generate(
      relyingParty: (request['rp']! as Map<String, Object?>)['id']! as String,
      username: user['name']! as String,
      userHandle: _decode(user['id']),
      algorithms: [
        for (final item in request['pubKeyCredParams']! as List<Object?>) ...[
          (item! as Map<String, Object?>)['alg']! as int,
        ],
      ],
    );
    final group = file.body.rootGroup;
    final entry = KdbxEntry.create(file, group);
    group.addEntry(entry);
    entry.setString(KdbxKeyCommon.TITLE, PlainValue(passkey.relyingParty));
    KdbxPasskey.write(entry, passkey);
    await File(path).writeAsBytes(await file.save(), flush: true);
    final result = await passkey.register(userVerified: true);
    final id = _encode(passkey.credentialId);
    return jsonEncode({
      'id': id,
      'rawId': id,
      'type': 'public-key',
      'authenticatorAttachment': 'platform',
      'clientExtensionResults': <String, Object?>{},
      'response': {
        'clientDataJSON': _encode(utf8.encode('{}')),
        'attestationObject': _encode(result.attestationObject),
        'authenticatorData': _encode(result.authenticatorData),
        'publicKey': _encode(await passkey.key.spkiPublicKey()),
        'publicKeyAlgorithm': passkey.key.algorithm.cose,
        'transports': ['internal', 'hybrid'],
      },
    });
  }
}
