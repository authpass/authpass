import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/passkey_request.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Answers Android's passkey requests from the open vaults.
///
/// The native side verifies the caller and the user before it asks for a
/// signature. Never log or throw anything that contains a request or an entry.
class AndroidPasskeys {
  AndroidPasskeys(this._bloc);

  final KdbxBloc _bloc;

  static final _unsafe = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]', // NON-NLS
  );

  /// One row per matching passkey. `verified` tells whether unlocking its
  /// vault proved who is there, so that the same request need not ask twice.
  @NonNls
  List<Map<String, Object>> matches(String json) {
    final rows = <String, Map<String, Object>>{};
    final request = PasskeyRequest.parse(json);
    for (final (entry, passkey) in _find(request.rpId)) {
      if (!request.accepts(passkey)) {
        continue;
      }
      final title = _clean(_plain(entry, KdbxKeyCommon.TITLE));
      final username = _clean(passkey.username);
      final id = handle(passkey);
      // The same vault can be open twice, for example as a copy.
      rows.putIfAbsent(
        id,
        () => {
          'id': id,
          'username': username.isNotEmpty
              ? username
              : (title.isNotEmpty ? title : passkey.relyingParty),
          'title': title,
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
    for (final (_, passkey) in _find(request.rpId)) {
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
  List<Map<String, Object>> vaults() => [
    for (final file in AndroidAutofillRequest.eligibleVaults(_bloc)) ...[
      if (_bloc.canAddSavedEntry(file)) ...[
        {
          'id': _id(file),
          'name': _bloc.fileForKdbxFile(file).fileSource.displayName,
          'verified': provesUser(file.credentials),
        },
      ],
    ],
  ];

  /// How long loading the current vault may take before creating a passkey.
  static const refreshLimit = Duration(seconds: 50);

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
    final file = AndroidAutofillRequest.eligibleVaults(
      _bloc,
    ).where((file) => _id(file) == vault).firstOrNull;
    // Only this part has a time limit. A write which storage already has could
    // still finish later, and replace what the next attempt saved.
    if (file == null ||
        !await _bloc
            .refreshForSavedEntry(file)
            .timeout(refreshLimit, onTimeout: () => false)) {
      return const {'error': 'failed'};
    }
    final known = _find(site).toList();
    if (known.any((item) => request.excludes(item.$2))) {
      return const {'error': 'registered'};
    }
    for (final (entry, passkey) in known) {
      if (!request.isSameAccount(passkey)) {
        continue;
      }
      if (_isRetry(entry, createdAt)) {
        return {'response': await request.respond(passkey, origin: origin)};
      }
      return const {'error': 'exists'};
    }
    final passkey = request.generate(username: _clean(request.username));
    // Nothing may fail after the vault was saved.
    final response = await request.respond(passkey, origin: origin);
    final saved = await _bloc.addSavedEntry(file, (entry) {
      entry
        ..setString(KdbxKeyCommon.TITLE, PlainValue(site))
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue(passkey.username))
        ..setString(KdbxKeyCommon.URL, PlainValue('https://$site'));
      KdbxPasskey.write(entry, passkey, origin: createdAt);
    });
    return saved ? {'response': response} : const {'error': 'failed'};
  }

  /// Android can lose the answer after the vault was saved, for example when it
  /// ends the browser's dialog to free memory. The site never saw that passkey
  /// and does not list it, so trying again returns it instead of refusing.
  /// Only for a short time: later on, the user expects a new key.
  bool _isRetry(KdbxEntry entry, String createdAt) {
    final created = entry.times.creationTime.get();
    return created != null &&
        clock.now().difference(created).abs() < const Duration(minutes: 10) &&
        _plain(entry, KdbxPasskey.origin) == createdAt &&
        _bloc.canAddSavedEntry(entry.file);
  }

  String _id(KdbxFile file) => _bloc.fileForKdbxFile(file).openedFile.uuid;

  Iterable<(KdbxEntry, Passkey)> _find(String rpId) sync* {
    for (final file in AndroidAutofillRequest.eligibleVaults(_bloc)) {
      for (final entry in file.body.rootGroup.getAllEntries()) {
        if (entry.isRemovedByMerge || entry.isInRecycleBin()) {
          continue;
        }
        // Read the private key only for the requesting site.
        if (_plain(entry, KdbxPasskey.relyingParty) != rpId) {
          continue;
        }
        final Passkey? passkey;
        try {
          passkey = KdbxPasskey.read(entry);
        } on FormatException {
          // One damaged passkey must not hide the others.
          continue;
        }
        if (passkey != null) {
          yield (entry, passkey);
        }
      }
    }
  }

  static String? _plain(KdbxEntry entry, KdbxKey key) {
    try {
      return entry.getString(key)?.getText();
    } on FormatException {
      return null;
    }
  }

  @NonNls
  static String _clean(String? text) {
    final value = (text ?? '').replaceAll(_unsafe, '').trim();
    return value.length <= 100
        ? value
        : String.fromCharCodes(value.runes.take(100));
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
