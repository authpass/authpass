import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:clock/clock.dart';
import 'package:kdbx/kdbx.dart';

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

  /// How long loading the current vault may take before creating a passkey.
  static const refreshLimit = Duration(seconds: 50);

  /// The open vaults that can take a new passkey.
  Iterable<KdbxFile> vaults() => AndroidAutofillRequest.eligibleVaults(
    _bloc,
  ).where(_bloc.canAddSavedEntry);

  /// Whether the user has to choose, even if [vaults] has only one. A personal
  /// vault with unsaved edits must not silently redirect a new passkey to the
  /// only writable vault, which might be shared.
  // AutoFill rule: passkey-vault (docs/autofill/rules.md)
  bool get hasToAsk => AndroidAutofillRequest.eligibleVaults(_bloc).length > 1;

  String id(KdbxFile file) => _bloc.fileForKdbxFile(file).openedFile.uuid;

  Iterable<(KdbxEntry, Passkey)> find(String rpId) =>
      findIn(AndroidAutofillRequest.eligibleVaults(_bloc), rpId);

  /// Every passkey of [file], to tell the system which ones exist. Reads no
  /// private key.
  static Iterable<(KdbxEntry, PasskeyAccount)> accounts(KdbxFile file) =>
      _read(_entries(file), KdbxPasskey.readAccount);

  /// Only in [files]. Chrome may not use every open vault.
  static Iterable<(KdbxEntry, Passkey)> findIn(
    Iterable<KdbxFile> files,
    String rpId,
  ) => _read(
    // Read the private key only for the requesting site.
    files
        .expand(_entries)
        .where((entry) => plain(entry, KdbxPasskey.relyingParty) == rpId),
    KdbxPasskey.read,
  );

  static Iterable<KdbxEntry> _entries(KdbxFile file) => file.body.rootGroup
      .getAllEntries()
      .where((entry) => !entry.isRemovedByMerge && !entry.isInRecycleBin());

  static Iterable<(KdbxEntry, T)> _read<T extends Object>(
    Iterable<KdbxEntry> entries,
    T? Function(KdbxEntry entry) read,
  ) sync* {
    for (final entry in entries) {
      final T? passkey;
      try {
        passkey = read(entry);
      } catch (_) {
        // One damaged passkey must not hide the others.
        continue;
      }
      if (passkey != null) {
        yield (entry, passkey);
      }
    }
  }

  /// Whether any of the [files] has a passkey. Reads no private key.
  static bool isAnyIn(Iterable<KdbxFile> files) => files
      .expand(_entries)
      .any(
        (entry) => plain(entry, KdbxPasskey.relyingParty)?.isNotEmpty ?? false,
      );

  /// Creates a passkey in a new entry of [vault] and saves it. The user must
  /// have agreed and been verified, because the outcome tells the site whether
  /// it is known here.
  ///
  /// The native side verified the caller for the site of [request].
  /// [createdAt] is where that caller runs. Returns what [respond] makes of the
  /// passkey, or the problem. Exactly one of them is null.
  ///
  /// Only looks at the vaults [within], if not all may be used. Asks [proceed]
  /// right before saving, or answering with a passkey that is there already.
  /// Nothing can stop it afterwards.
  Future<(T?, NewPasskeyProblem?)> create<T extends Object>(
    NewPasskeyRequest request, {
    required String vault,
    required String createdAt,
    required Future<T> Function(Passkey passkey) respond,
    Iterable<KdbxFile>? within,
    bool Function()? proceed,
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
    final known =
        (within == null ? find(request.rpId) : findIn(within, request.rpId))
            .toList();
    if (known.any((item) => request.excludes(item.$2))) {
      return (null, NewPasskeyProblem.registered);
    }
    for (final (entry, passkey) in known) {
      if (!request.isSameAccount(passkey)) {
        continue;
      }
      // AutoFill rule: passkey-retry (docs/autofill/rules.md)
      if (identical(entry.file, file) && _isRetry(entry, createdAt)) {
        final response = await respond(passkey);
        return proceed?.call() == false
            ? (null, NewPasskeyProblem.failed)
            : (response, null);
      }
      return (null, NewPasskeyProblem.exists);
    }
    final passkey = request.generate(username: clean(request.username));
    // Nothing may fail after the vault was saved.
    final response = await respond(passkey);
    if (proceed?.call() == false) {
      return (null, NewPasskeyProblem.failed);
    }
    final saved = await _bloc.addSavedEntry(file, (entry) {
      KdbxPasskey.writeNew(entry, passkey, origin: createdAt);
    });
    return saved ? (response, null) : (null, NewPasskeyProblem.failed);
  }

  bool _isRetry(KdbxEntry entry, String createdAt) =>
      KdbxPasskey.isRetry(entry, origin: createdAt, now: clock.now()) &&
      _bloc.canAddSavedEntry(entry.file);

  static String? plain(KdbxEntry entry, KdbxKey key) {
    try {
      return entry.getString(key)?.getText();
    } on FormatException {
      return null;
    }
  }

  static String oneLine(String? text) => NewPasskeyRequest.oneLine(text);

  static String clean(String? text) => NewPasskeyRequest.cleanName(text);
}
