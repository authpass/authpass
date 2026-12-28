import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart' show FileInfo;

enum SecondPlaceOutcome {
  saved,
  failed,
  signInRequired,

  /// Nothing was saved yet, see [SecondPlaceSave.there].
  asks,
}

/// Vaults which the account has already, so somebody has to say whether they
/// want one of them or another one.
class VaultsThere {
  const VaultsThere({
    required this.email,
    required this.vaults,
    required this.newName,
    required this.signInMarker,
  });

  /// Of the account. Null if the server doesn't tell.
  final String? email;

  /// At least one.
  final List<FileInfo> vaults;

  /// What the new vault is called next to them, if its name is taken.
  final String? newName;

  /// Whose [vaults] these are, see `AuthPassCloudBloc.signInMarker`.
  final Object? signInMarker;

  bool has(FileInfo vault) =>
      vaults.any((other) => other.fileToken == vault.fileToken);
}

/// Saving a vault in a second place. That goes on after somebody left the page,
/// so whoever opens it again sees this one instead of starting another.
class SecondPlaceSave {
  SecondPlaceSave({required this.save, required this.place});

  /// To try it again. Must not need the page which started it. Returns what is
  /// there already if somebody has to decide first.
  final Future<VaultsThere?> Function() save;

  /// How the place is counted.
  final OnboardingOutcome place;

  /// Never fails.
  late final Future<SecondPlaceOutcome> outcome;

  /// The [outcome], or null while it is still saving.
  SecondPlaceOutcome? result;

  /// What to ask about if the [outcome] is [SecondPlaceOutcome.asks].
  VaultsThere? there;

  /// The file from which the vault moved away, if AuthPass can delete it. Known
  /// once [outcome] is.
  FileSourceLocal? oldFile;

  /// How many pages show it. Without one, a message has to say how it ended.
  int pages = 0;
}
