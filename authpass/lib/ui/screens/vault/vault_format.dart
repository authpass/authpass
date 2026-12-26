import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The technical details of a vault, for somebody who knows them.
class VaultFormat extends StatelessWidget {
  const VaultFormat({super.key, required this.file});

  final KdbxFile file;

  /// The most important ones in a line.
  static String summary(KdbxFile file) => [
    _version(file),
    _cipher(file),
    _kdf(file),
  ].join(nonNls(' · '));

  @NonNls
  static String _version(KdbxFile file) => 'KDBX ${file.header.version}';

  @NonNls
  static String _cipher(KdbxFile file) => switch (file.header.cipher?.name) {
    'aes' => 'AES-256',
    'chaCha20' => 'ChaCha20',
    final other => '$other',
  };

  @NonNls
  static String _kdf(KdbxFile file) => _isArgon2(file) ? 'Argon2' : 'AES-KDF';

  static bool _isArgon2(KdbxFile file) =>
      file.header.version >= KdbxVersion.V4 &&
      KeyEncrypterKdf.kdfTypeFor(file.header.readKdfParameters) ==
          KdfType.Argon2;

  static const _kibibyte = 1024;

  static String _capitalized(String name) =>
      name.substring(0, 1).toUpperCase() + name.substring(1);

  @NonNls
  static String _number(int? value) => value == null ? '?' : '$value';

  @NonNls
  static String _memory(int bytes) => bytes < _kibibyte * _kibibyte
      ? '${bytes ~/ _kibibyte} KiB'
      : '${bytes ~/ (_kibibyte * _kibibyte)} MiB';

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final header = file.header;
    return Column(
      children: [
        for (final (name, value) in [
          (loc.vaultFormatVersion, _version(file)),
          (loc.vaultFormatCipher, _cipher(file)),
          (
            loc.vaultFormatInner,
            _capitalized(header.innerRandomStreamEncryption.name),
          ),
          (loc.vaultFormatKdf, _kdf(file)),
          if (_isArgon2(file)) ...[
            if (header.readKdfParameters case final parameters) ...[
              (
                loc.vaultFormatMemory,
                _memory(KdfField.memory.read(parameters) ?? 0),
              ),
              (
                loc.vaultFormatRounds,
                _number(KdfField.iterations.read(parameters)),
              ),
              (
                loc.vaultFormatThreads,
                _number(KdfField.parallelism.read(parameters)),
              ),
            ],
          ] else ...[
            (
              loc.vaultFormatRounds,
              _number(
                header.version < KdbxVersion.V4
                    ? header.v3KdfTransformRounds
                    : KdfField.rounds.read(header.readKdfParameters),
              ),
            ),
          ],
        ]) ...[
          ListTile(
            title: Text(name),
            trailing: Text(
              value,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.merge(AuthPassTheme.monoStyle),
            ),
          ),
        ],
      ],
    );
  }
}
