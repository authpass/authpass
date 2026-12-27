import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';

import 'kdbx_passkey.dart';
import 'passkey.dart';

/// A new passkey on its way into a vault.
///
/// The AutoFill extension of iOS must not write to a vault and cannot reach the
/// app. It seals each new passkey into an encrypted file of its own. The app
/// adds it to the vault later and deletes the file. Nobody ever changes such a
/// file, so the two cannot overwrite each other.
///
/// The file is a small kdbx with one entry. Its key is random and belongs into
/// the keychain. Errors never contain anything from the file.
abstract final class WaitingPasskey {
  /// The size of the key in bytes.
  static const secretLength = 32;

  static const _invalid = FormatException('Invalid waiting passkey');

  /// A key for one file.
  static Uint8List newSecret() {
    final random = Random.secure();
    return Uint8List.fromList([
      for (var i = 0; i < secretLength; i++) ...[
        random.nextInt(256),
      ],
    ]);
  }

  /// Returns the content of the file, and the entry as it will be read again.
  ///
  /// [vault] is where the passkey belongs, and [origin] where it was created, see
  /// [KdbxPasskey.origin].
  static Future<(Uint8List, KdbxEntry)> seal(
    Passkey passkey, {
    required KdbxFile vault,
    required Uint8List secret,
    required String origin,
  }) async {
    final file = KdbxFormat().create(_credentials(secret), _vaultId(vault));
    // The extension has too little memory for Argon2. Guessing a random key is
    // hopeless anyway, so one round is enough.
    final parameters = file.header.readKdfParameters;
    KdfField.uuid.write(
      parameters,
      KeyEncrypterKdf.kdfUuidForType(KdfType.Aes).toBytes(),
    );
    KdfField.rounds.write(parameters, 1);
    file.header.writeKdfParameters(parameters);

    final group = file.body.rootGroup;
    final entry = KdbxEntry.create(file, group);
    group.addEntry(entry);
    KdbxPasskey.writeNew(entry, passkey, origin: origin);
    return (await file.save(), entry);
  }

  /// The entry with the passkey. Throws a [FormatException] if the file is
  /// damaged or belongs to another key.
  static Future<KdbxEntry> open(
    Uint8List bytes, {
    required Uint8List secret,
  }) async {
    final credentials = _credentials(secret);
    try {
      final file = await KdbxFormat().read(bytes, credentials);
      final entry = file.body.rootGroup.getAllEntries().single;
      if (KdbxPasskey.read(entry) != null) {
        return entry;
      }
    } on Object {
      // Without the text, which may quote from the file.
    }
    throw _invalid;
  }

  /// Whether [vault] already has the passkey of [waiting], also in the recycle
  /// bin. The app can end between saving the vault and deleting the file.
  static bool isIn(KdbxFile vault, KdbxEntry waiting) {
    final id = _id(waiting);
    return vault.body.rootGroup.getAllEntries().any(
      (entry) => _id(entry) == id,
    );
  }

  /// Whether [waiting] was created for [vault] or for a copy of it.
  static bool isFor(KdbxFile vault, KdbxEntry waiting) =>
      waiting.file.body.meta.databaseName.get() == _vaultId(vault);

  /// Stays the same wherever the vault is stored, and in every copy.
  static String _vaultId(KdbxFile vault) => vault.body.rootGroup.uuid.uuid;

  /// Copies everything from [waiting] to a new [entry] of the vault.
  static void copy(KdbxEntry waiting, KdbxEntry entry) {
    for (final field in waiting.stringEntries) {
      entry.setString(field.key, field.value);
    }
  }

  static String? _id(KdbxEntry entry) {
    try {
      return entry.getString(KdbxPasskey.credentialId)?.getText();
    } on FormatException {
      return null;
    }
  }

  static Credentials _credentials(Uint8List secret) {
    if (secret.length != secretLength) {
      throw _invalid;
    }
    return Credentials(ProtectedValue.fromString(base64.encode(secret)));
  }
}
