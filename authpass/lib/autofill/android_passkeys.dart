import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/passkey_request.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Answers Android's passkey requests from the open vaults.
///
/// The native side verifies the caller and the user before it asks for a
/// signature. Never log or throw anything that contains a request or an entry.
class AndroidPasskeys {
  AndroidPasskeys(this._bloc) : _open = OpenPasskeys(_bloc);

  final KdbxBloc _bloc;
  final OpenPasskeys _open;

  /// One row per matching passkey. `verified` tells whether unlocking its
  /// vault proved who is there, so that the same request need not ask twice.
  @NonNls
  List<Map<String, Object>> matches(String json) {
    final rows = <String, Map<String, Object>>{};
    final request = PasskeyRequest.parse(json);
    for (final (entry, passkey) in _open.find(request.rpId)) {
      if (!request.accepts(passkey)) {
        continue;
      }
      // AutoFill rule: protected-names (docs/autofill/rules.md)
      final title = entry.getString(KdbxKeyCommon.TITLE);
      final username =
          entry.getString(KdbxPasskey.legacyUsername) ??
          entry.getString(KdbxPasskey.username);
      final shownTitle = title is PlainValue
          ? OpenPasskeys.clean(title.getText())
          : '';
      final shownName = username is PlainValue
          ? OpenPasskeys.clean(passkey.username)
          : '';
      final id = handle(passkey);
      // The same vault can be open twice, for example as a copy.
      rows.putIfAbsent(
        id,
        () => {
          'id': id,
          'username': shownName.isNotEmpty
              ? shownName
              : (shownTitle.isNotEmpty ? shownTitle : passkey.relyingParty),
          'title': shownTitle,
          'verified': provesUser(entry.file.credentials),
        },
      );
    }
    return rows.values.toList();
  }

  /// Whether a vault that may hold more passkeys is still closed.
  Future<bool> hasClosedVault() async {
    final data = await _bloc.appDataBloc.load();
    return data.previousFiles.any(
      (recent) =>
          recent.autofillEnabledOrDefault &&
          !_bloc.openedFiles.values.any(
            (open) => open.openedFile.uuid == recent.uuid,
          ),
    );
  }

  /// Returns the response for the site, or null if the passkey is gone. The
  /// native side verified the caller for [site], so the request must name it.
  Future<String?> sign(
    String json,
    String id, {
    required String site,
    Uint8List? clientDataHash,
    String? origin,
  }) async {
    final request = PasskeyRequest.parse(json);
    if (request.rpId != site) {
      return null;
    }
    for (final (_, passkey) in _open.find(request.rpId)) {
      if (request.accepts(passkey) && handle(passkey) == id) {
        return request.sign(
          passkey,
          clientDataHash: clientDataHash,
          origin: origin,
        );
      }
    }
    return null;
  }

  /// The open vaults that can take a new passkey. For `verified` see [matches].
  @NonNls
  List<Map<String, Object>> vaults() {
    // A personal vault with unsaved edits must not silently redirect creation
    // to the only writable vault, which might be shared.
    // AutoFill rule: passkey-vault (docs/autofill/rules.md)
    final choose = AndroidAutofillRequest.eligibleVaults(_bloc).length > 1;
    return [
      for (final file in _open.vaults()) ...[
        {
          'id': _open.id(file),
          'name': _bloc.fileForKdbxFile(file).fileSource.displayName,
          'verified': provesUser(file.credentials),
          'choose': choose,
        },
      ],
    ];
  }

  /// Creates a passkey in a new entry of [vault] and saves it. The user must
  /// have agreed and been verified, because the outcome tells the site whether
  /// it is known here.
  ///
  /// The native side verified the caller for [site]. [createdAt] is where that
  /// caller runs, and [origin] the same for an app without its own client
  /// data. Returns the `response` for the site, or the `error`.
  @NonNls
  Future<Map<String, String>> create(
    String json, {
    required String site,
    required String vault,
    required String createdAt,
    String? origin,
  }) async {
    final request = NewPasskeyRequest.parse(json);
    if (request.rpId != site) {
      return const {'error': 'failed'};
    }
    final (response, problem) = await _open.create(
      request,
      vault: vault,
      createdAt: createdAt,
      respond: (passkey) => request.respond(passkey, origin: origin),
    );
    return response == null
        ? {'error': (problem ?? NewPasskeyProblem.failed).name}
        : {'response': response};
  }

  @NonNls
  @visibleForTesting
  static String handle(Passkey passkey) =>
      passkey.credentialId.map((byte) => byte.toRadixString(16)).join('.');

  /// A master password or Quick Unlock proves who is there. A key file alone
  /// does not. Quick Unlock is the only source of a stored hash, and it asks
  /// for a fingerprint or face on every read.
  @NonNls
  @visibleForTesting
  static bool provesUser(Credentials credentials) => switch (credentials) {
    HashCredentials() => true,
    KeyFileComposite(:final password?) => !listEquals(
      password.getBinary(),
      PasswordCredentials(ProtectedValue.fromString('')).getBinary(),
    ),
    _ => false,
  };
}
