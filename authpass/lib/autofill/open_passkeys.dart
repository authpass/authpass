import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:clock/clock.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Why no passkey was created. The native sides have a message for each.
enum NewPasskeyProblem {
  /// The site says that it knows a passkey which is stored here.
  registered,

  /// The account has a passkey here which the site did not mention.
  exists,

  /// The vault is gone, cannot be changed right now or could not be saved.
  failed,
}

/// Finds the passkeys of the open vaults and stores new ones. The same rules
/// apply on Android and macOS.
///
/// Never log or throw anything that contains a request or an entry.
class OpenPasskeys {
  OpenPasskeys(this._bloc);

  final KdbxBloc _bloc;

  static final _unsafe = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u061c\u200b\u200e\u200f\u2028-\u202e\u2060' // NON-NLS
    r'\u2066-\u2069\ufeff]', // NON-NLS
  );

  /// How long loading the current vault may take before creating a passkey.
  static const refreshLimit = Duration(seconds: 50);

  /// The open vaults that can take a new passkey.
  Iterable<KdbxFile> vaults() => AndroidAutofillRequest.eligibleVaults(
    _bloc,
  ).where(_bloc.canAddSavedEntry);

  String id(KdbxFile file) => _bloc.fileForKdbxFile(file).openedFile.uuid;

  Iterable<(KdbxEntry, Passkey)> find(String rpId) sync* {
    for (final file in AndroidAutofillRequest.eligibleVaults(_bloc)) {
      for (final entry in file.body.rootGroup.getAllEntries()) {
        if (entry.isRemovedByMerge || entry.isInRecycleBin()) {
          continue;
        }
        // Read the private key only for the requesting site.
        if (plain(entry, KdbxPasskey.relyingParty) != rpId) {
          continue;
        }
        final Passkey? passkey;
        try {
          passkey = KdbxPasskey.read(entry);
        } catch (_) {
          // One damaged passkey must not hide the others.
          continue;
        }
        if (passkey != null) {
          yield (entry, passkey);
        }
      }
    }
  }

  /// Creates a passkey in a new entry of [vault] and saves it. The user must
  /// have agreed and been verified, because the outcome tells the site whether
  /// it is known here.
  ///
  /// The native side verified the caller for the site of [request].
  /// [createdAt] is where that caller runs. Returns what [respond] makes of the
  /// passkey, or the problem. Exactly one of them is null.
  Future<(T?, NewPasskeyProblem?)> create<T extends Object>(
    NewPasskeyRequest request, {
    required String vault,
    required String createdAt,
    required Future<T> Function(Passkey passkey) respond,
  }) async {
    final file = AndroidAutofillRequest.eligibleVaults(
      _bloc,
    ).where((file) => id(file) == vault).firstOrNull;
    // Only this part has a time limit. A write which storage already has could
    // still finish later, and replace what the next attempt saved.
    if (file == null ||
        !await _bloc
            .refreshForSavedEntry(file)
            .timeout(refreshLimit, onTimeout: () => false)) {
      return (null, NewPasskeyProblem.failed);
    }
    final known = find(request.rpId).toList();
    if (known.any((item) => request.excludes(item.$2))) {
      return (null, NewPasskeyProblem.registered);
    }
    for (final (entry, passkey) in known) {
      if (!request.isSameAccount(passkey)) {
        continue;
      }
      if (_isRetry(entry, createdAt)) {
        return (await respond(passkey), null);
      }
      return (null, NewPasskeyProblem.exists);
    }
    final passkey = request.generate(username: clean(request.username));
    // Nothing may fail after the vault was saved.
    final response = await respond(passkey);
    final saved = await _bloc.addSavedEntry(file, (entry) {
      entry
        ..setString(KdbxKeyCommon.TITLE, PlainValue(request.rpId))
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue(passkey.username))
        ..setString(
          KdbxKeyCommon.URL,
          PlainValue('https://${request.rpId}'), // NON-NLS
        );
      KdbxPasskey.write(entry, passkey, origin: createdAt);
    });
    return saved ? (response, null) : (null, NewPasskeyProblem.failed);
  }

  /// The system can lose the answer after the vault was saved, for example when
  /// Android ends the browser's dialog to free memory, or when the user closes
  /// the window on a Mac. The site never saw that passkey and does not list it,
  /// so trying again returns it instead of refusing. Only for a short time:
  /// later on, the user expects a new key.
  bool _isRetry(KdbxEntry entry, String createdAt) {
    final created = entry.times.creationTime.get();
    return created != null &&
        clock.now().difference(created).abs() < const Duration(minutes: 10) &&
        plain(entry, KdbxPasskey.origin) == createdAt &&
        _bloc.canAddSavedEntry(entry.file);
  }

  static String? plain(KdbxEntry entry, KdbxKey key) {
    try {
      return entry.getString(key)?.getText();
    } on FormatException {
      return null;
    }
  }

  @NonNls
  static String oneLine(String? text) =>
      (text ?? '').replaceAll(_unsafe, '').trim();

  static String clean(String? text) {
    final value = oneLine(text);
    return value.length <= 100
        ? value
        : String.fromCharCodes(value.runes.take(100));
  }
}
