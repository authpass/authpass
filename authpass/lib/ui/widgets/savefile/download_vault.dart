import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/utils/constants.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as path;

/// Makes the browser download [bytes], a copy of the vault at [source].
///
/// The browser chooses the place, and does not tell us the result.
Future<void> downloadVault(FileSource source, Uint8List bytes) {
  final name = path.basename(source.displayPath);
  final hasExtension = name.toLowerCase().endsWith(AppConstants.kdbxExtension);
  return XFile.fromData(
    bytes,
    name: hasExtension ? name : name + AppConstants.kdbxExtension,
  ).saveTo(CharConstants.empty);
}
