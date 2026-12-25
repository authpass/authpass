import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';

/// A save which was interrupted before it changed the file.
class UnfinishedSave {
  const UnfinishedSave(
    this.copy, {
    this.changes,
    this.fileSavedAt,
    this.lastChangeInFile,
  });

  final RecoveryCopy copy;

  /// What restoring it does to the file as it was opened. Null if that is not
  /// known.
  final KdbxComparison? changes;

  /// When the version in the file was saved. Not every storage tells.
  final DateTime? fileSavedAt;

  /// The last change which is in the file.
  final DateTime? lastChangeInFile;
}
