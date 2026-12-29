import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:flutter/services.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Creates passkeys for the AutoFill extension of macOS, which cannot write to
/// a vault itself.
///
/// PasskeyListener.swift receives the requests. It only accepts our own
/// extension, which has shown the site to the user and asked for Touch ID.
/// Never log or throw anything that contains a request or an entry.
class MacPasskeys {
  MacPasskeys(this._bloc) : _open = OpenPasskeys(_bloc);

  @NonNls
  static const _channel = OptionalMethodChannel(
    'design.codeux.authpass/mac_passkeys',
  );

  /// The site itself is all macOS says about who asks.
  @NonNls
  static const createdAt = 'macos';

  final KdbxBloc _bloc;
  final OpenPasskeys _open;

  /// Does nothing before macOS 15 and in a build without the extension.
  Future<void> start() async {
    _channel.setMethodCallHandler(handle);
    await listen();
  }

  /// Again whenever the user returns, in case another copy of the app had the
  /// connection until now, or somebody removed its file.
  Future<void> listen() => _channel.invokeMethod<void>('listen'); // NON-NLS

  void dispose() => _channel.setMethodCallHandler(null);

  @NonNls
  Future<Map<String, Object>> handle(MethodCall call) async {
    try {
      switch (call.method) {
        case 'vaults':
          return await _vaults();
        case 'create':
          return await _create(call.arguments as Map<Object?, Object?>);
      }
    } catch (_) {
      // Never forward an entry-bearing exception through the channel.
    }
    return const {'error': 'failed'};
  }

  @NonNls
  Future<Map<String, Object>> _vaults() async {
    // The extension runs, so AuthPass is turned on. Nobody may have told us.
    await _bloc.refreshAutofill();
    final copies = await _copies();
    return {
      'isOpen': _bloc.openedFiles.length > 0,
      'choose': _open.hasToAsk,
      'vaults': [
        for (final file in _open.vaults()) ...[
          if (copies.contains(_open.id(file))) ...[
            {
              'id': _open.id(file),
              'name': _bloc.fileForKdbxFile(file).openedFile.name,
            },
          ],
        ],
      ],
    };
  }

  /// The vaults the extension can open. A passkey saved in any other could not
  /// sign in on this Mac.
  Future<Set<String>> _copies() async => {
    for (final entry
        in (await _bloc.autofillMirror.readManifest()).entries) ...[
      entry.fileUuid,
    ],
  };

  @NonNls
  Future<Map<String, Object>> _create(Map<Object?, Object?> args) async {
    final vault = args['vault'] as String;
    final request = NewPasskeyRequest(
      rpId: args['site'] as String,
      userHandle: args['userHandle'] as Uint8List,
      username: args['username'] as String,
      algorithms: (args['algorithms'] as List<Object?>).cast<int>(),
      excluded: (args['excluded'] as List<Object?>).cast<Uint8List>(),
    );
    if (!(await _copies()).contains(vault)) {
      return const {'error': 'failed'};
    }
    final (response, problem) = await _open.create(
      request,
      vault: vault,
      createdAt: createdAt,
      respond: (passkey) async => {
        'credentialId': passkey.credentialId,
        'attestationObject': (await passkey.register(
          userVerified: true,
        )).attestationObject,
      },
    );
    return response ?? {'error': (problem ?? NewPasskeyProblem.failed).name};
  }
}
