import 'package:kdbx/kdbx.dart';
import 'package:meta/meta.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// How much work somebody has for every guess of the master password. AuthPass
/// has the same work whenever it unlocks or saves the vault.
@immutable
class VaultProtection {
  const VaultProtection({
    required this.memory,
    required this.rounds,
    this.threads = 1,
  });

  /// For devices which are too slow for [standard].
  static const light = VaultProtection(memory: 19 * mebibyte, rounds: 2);

  /// What new vaults get. The recommendation of RFC 9106 for devices with little
  /// memory, but with one thread. Few phones are faster with more.
  ///
  /// Every unlock and every save takes about 0.2 seconds longer than with the
  /// 1 MiB from before on an iPhone XR. A Galaxy A54 is about as fast.
  static const standard = VaultProtection(memory: 64 * mebibyte, rounds: 3);

  static const mebibyte = 1024 * 1024;

  /// The version of Argon2 which all programs use.
  static const _argon2Version = 0x13;

  /// In bytes.
  final int memory;
  final int rounds;
  final int threads;

  /// Null if [file] uses the method from before Argon2.
  static VaultProtection? of(KdbxFile file) {
    if (file.header.version < KdbxVersion.V4) {
      return null;
    }
    final parameters = file.header.readKdfParameters;
    if (KeyEncrypterKdf.kdfTypeFor(parameters) != KdfType.Argon2) {
      return null;
    }
    return VaultProtection(
      memory: KdfField.memory.read(parameters) ?? 0,
      rounds: KdfField.iterations.read(parameters) ?? 0,
      threads: KdfField.parallelism.read(parameters) ?? 1,
    );
  }

  /// Compares two of them. More threads only make it faster.
  int get work => memory * rounds;

  /// Whether it reaches one of the minimums from the OWASP password storage
  /// cheat sheet. Many rounds can't replace memory, because a graphics card
  /// does them for many guesses at once.
  bool get isEnough {
    final least = switch (rounds) {
      <= 0 => null,
      1 => 46,
      2 => 19,
      3 => 12,
      4 => 9,
      _ => 7,
    };
    return least != null && memory >= least * mebibyte;
  }

  /// Whether [other] would be no improvement.
  bool reaches(VaultProtection other) =>
      work >= other.work && (memory >= other.memory || isEnough);

  /// Used by the next save of [file], which has to be KDBX 4.
  void applyTo(KdbxFile file) {
    final parameters = file.header.readKdfParameters;
    KdfField.uuid.write(
      parameters,
      KeyEncrypterKdf.kdfUuidForType(KdfType.Argon2).toBytes(),
    );
    KdfField.version.write(parameters, _argon2Version);
    KdfField.memory.write(parameters, memory);
    KdfField.iterations.write(parameters, rounds);
    KdfField.parallelism.write(parameters, threads);
    file.header.writeKdfParameters(parameters);
  }

  @override
  bool operator ==(Object other) =>
      other is VaultProtection &&
      other.memory == memory &&
      other.rounds == rounds &&
      other.threads == threads;

  @override
  int get hashCode => Object.hash(memory, rounds, threads);

  @override
  @NonNls
  String toString() =>
      'VaultProtection(memory: $memory, rounds: $rounds, threads: $threads)';
}
