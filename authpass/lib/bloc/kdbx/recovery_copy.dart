import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:file/file.dart';
import 'package:kdbx/kdbx.dart' show ByteUtils;
import 'package:pointycastle/export.dart' show SHA256Digest;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The encrypted database a save was about to store.
class RecoveryCopy {
  RecoveryCopy(this.bytes, this.savedAt);

  final Uint8List bytes;
  final DateTime savedAt;

  /// Whether [stored] is what an interrupted write of this copy left behind,
  /// as far as its start tells.
  ///
  /// Every save uses another random master seed. So an intact file which was
  /// stored by somebody else never matches, even with the same password.
  bool wasInterruptedIn(Uint8List stored) {
    if (stored.isEmpty) {
      return true;
    }
    if (ByteUtils.eq(stored, bytes)) {
      return false;
    }
    final seed = _masterSeed(bytes);
    return seed != null &&
        stored.length >= seed.end &&
        ByteUtils.eq(
          Uint8List.sublistView(stored, seed.start, seed.end),
          Uint8List.sublistView(bytes, seed.start, seed.end),
        );
  }

  /// Where the master seed is in the header of the KDBX file [bytes].
  static ({int start, int end})? _masterSeed(Uint8List bytes) {
    const versionOffset = 10;
    const fieldsOffset = 12;
    const masterSeedField = 4;
    const endOfHeaderField = 0;
    if (bytes.length < fieldsOffset) {
      return null;
    }
    final data = ByteData.sublistView(bytes);
    // KDBX 4 has longer field sizes.
    final sizeLength = data.getUint16(versionOffset, Endian.little) >= 4
        ? 4
        : 2;
    var offset = fieldsOffset;
    while (offset + 1 + sizeLength <= bytes.length) {
      final field = data.getUint8(offset);
      final size = sizeLength == 4
          ? data.getUint32(offset + 1, Endian.little)
          : data.getUint16(offset + 1, Endian.little);
      final start = offset + 1 + sizeLength;
      final end = start + size;
      if (field == endOfHeaderField || end > bytes.length) {
        return null;
      }
      if (field == masterSeedField) {
        return (start: start, end: end);
      }
      offset = end;
    }
    return null;
  }
}

/// Keeps what is being saved while a file has to be overwritten in place.
///
/// If the app is killed during such a write, the file has only a part of the
/// new version and the old one is gone. The copies are in the private storage
/// of the app and as encrypted as the database itself.
class RecoveryCopies {
  const RecoveryCopies({this.directory});

  /// Only for tests. Otherwise in the data directory of the app, not in the
  /// cache, which the system may clear at any time.
  final Directory? directory;

  @NonNls
  static const _directoryName = 'interrupted-saves';

  /// [document] identifies the file, for example by its path. It is hashed, as
  /// it can be too long for a file name.
  Future<File> _fileFor(String document) async {
    final base =
        directory ??
        (await PathUtils().getAppDataDirectory()).childDirectory(
          _directoryName,
        );
    final hash = SHA256Digest().process(utf8.encode(document));
    return base.childFile(
      [
        for (final byte in hash) ...[
          byte.toRadixString(16).padLeft(2, nonNls('0')),
        ],
        AppConstants.kdbxExtension,
      ].join(),
    );
  }

  /// Replaces an earlier copy only once [bytes] are completely written.
  Future<void> keep(String document, Uint8List bytes) async {
    final file = await _fileFor(document);
    await file.parent.create(recursive: true);
    final part = file.parent.childFile(
      [file.basename, nonNls('.part')].join(),
    );
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(file.path);
  }

  Future<RecoveryCopy?> find(String document) async {
    final file = await _fileFor(document);
    if (!file.existsSync()) {
      return null;
    }
    return RecoveryCopy(await file.readAsBytes(), file.lastModifiedSync());
  }

  Future<void> remove(String document) async {
    final file = await _fileFor(document);
    if (file.existsSync()) {
      await file.delete();
    }
  }
}
