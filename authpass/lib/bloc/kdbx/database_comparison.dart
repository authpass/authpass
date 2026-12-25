import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// One side of a [DatabaseComparison].
class ComparedDatabase {
  ComparedDatabase.open(KdbxOpenedFile opened)
    : name = opened.fileSource.displayName,
      path = opened.fileSource.displayPath,
      file = opened.kdbxFile,
      isOpen = true;

  /// A file which was only decrypted for the comparison. It is not known to the
  /// [KdbxBloc], so whoever shows the comparison has to [dispose] it.
  ComparedDatabase.picked({required this.name, required this.file})
    : path = null,
      isOpen = false;

  final String name;

  /// Null for a picked file, whose location means nothing on some platforms.
  final String? path;
  final KdbxFile file;

  /// Whether it is one of [KdbxBloc.openedFiles].
  final bool isOpen;

  late final DateTime? lastChange = lastChangeIn(file);

  /// Without what is in the recycle bin.
  late final int entryCount = () {
    final bin = recycleBinIn(file);
    return file.body.rootGroup
        .getAllEntries()
        .where((entry) => bin == null || !entry.isInGroup(bin))
        .length;
  }();

  /// Only the first of several entries with the same uuid is compared.
  late final bool hasDuplicates = () {
    final objects = file.body.rootGroup.getAllGroupsAndEntries();
    return {
          for (final object in objects) ...{
            object.uuidOrNull,
          },
        }.length !=
        objects.length;
  }();

  /// Leaves an open file alone.
  void dispose() {
    if (!isOpen) {
      file.dispose();
    }
  }

  /// The name must not end up in a log.
  @NonNls
  @override
  String toString() => 'ComparedDatabase{isOpen: $isOpen}';
}

/// Compares any two databases for the user. Changes neither of them.
class DatabaseComparison {
  DatabaseComparison._(this.older, this.newer)
    : differences = KdbxComparison.of(older.file, newer.file),
      hasNothingInCommon = _haveNothingInCommon(older.file, newer.file);

  /// The one which was changed last is the newer one. If that does not tell,
  /// it is the [first].
  factory DatabaseComparison.of(
    ComparedDatabase first,
    ComparedDatabase second,
  ) {
    final firstChange = first.lastChange;
    final secondChange = second.lastChange;
    final isSecondNewer =
        firstChange != null &&
        secondChange != null &&
        secondChange.isAfter(firstChange);
    return isSecondNewer
        ? DatabaseComparison._(first, second)
        : DatabaseComparison._(second, first);
  }

  final ComparedDatabase older;
  final ComparedDatabase newer;
  final KdbxComparison differences;

  /// Whether they were created separately. Then everything in them is
  /// different, even entries which look the same.
  final bool hasNothingInCommon;

  /// The date of the last change can be misleading, for example if both files
  /// were changed.
  DatabaseComparison swapped() => DatabaseComparison._(newer, older);

  static bool _haveNothingInCommon(KdbxFile a, KdbxFile b) {
    Set<KdbxUuid> uuidsIn(KdbxFile file) => {
      for (final object in file.body.rootGroup.getAllGroupsAndEntries()) ...{
        ?object.uuidOrNull,
      },
    };
    return uuidsIn(a).intersection(uuidsIn(b)).isEmpty;
  }
}
