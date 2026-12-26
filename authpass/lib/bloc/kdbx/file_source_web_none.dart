import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:file_selector/file_selector.dart' show XFile;

abstract class FileSourceWeb extends FileSource {
  factory FileSourceWeb({
    // ignore: avoid_unused_constructor_parameters
    required String databaseName,
    // ignore: avoid_unused_constructor_parameters
    required String uuid,
    // ignore: avoid_unused_constructor_parameters
    String? fileName,
    // ignore: avoid_unused_constructor_parameters
    FileContent? initialCachedContent,
  }) {
    throw UnimplementedError();
  }

  static Future<FileSourceWeb> fromPickedFile(
    XFile file, {
    required String uuid,
  }) => throw UnimplementedError();

  static bool isStored(String uuid) => throw UnimplementedError();

  static List<String> get storedUuids => const [];

  static Stream<void> get changesInOtherTabs => const Stream.empty();

  static void deleteStored(String uuid) => throw UnimplementedError();

  String? get fileName;
}
