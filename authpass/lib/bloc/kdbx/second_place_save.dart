import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';

enum SecondPlaceOutcome { saved, failed, signInRequired }

/// Saving a vault in a second place. That goes on after somebody left the page,
/// so whoever opens it again sees this one instead of starting another.
class SecondPlaceSave {
  SecondPlaceSave({required this.save, required this.place});

  /// To try it again. Must not need the page which started it.
  final Future<void> Function() save;

  /// How the place is counted.
  final OnboardingOutcome place;

  /// Never fails.
  late final Future<SecondPlaceOutcome> outcome;

  /// The [outcome], or null while it is still saving.
  SecondPlaceOutcome? result;

  /// The file from which the vault moved away, if AuthPass can delete it. Known
  /// once [outcome] is.
  FileSourceLocal? oldFile;

  /// How many pages show it. Without one, a message has to say how it ended.
  int pages = 0;
}
