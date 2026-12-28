import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The memory which the protection of a vault needs is not available, so there
/// is no key to open or save it.
class NotEnoughMemoryException implements Exception {
  const NotEnoughMemoryException();

  @NonNls
  @override
  String toString() => 'NotEnoughMemoryException';
}
