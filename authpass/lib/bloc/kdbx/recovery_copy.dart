import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:authpass/utils/path_utils.dart';
import 'package:file/file.dart';
import 'package:kdbx/kdbx.dart' show ByteUtils;
import 'package:pointycastle/export.dart' show SHA256Digest;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

/// The encrypted database a save was about to store.
class RecoveryCopy {
  RecoveryCopy(this.bytes, {required this.previous, required this.savedAt});

  final Uint8List bytes;

  /// What was stored right before the save.
  final Uint8List previous;
  final DateTime savedAt;

  /// Whether [stored] can be what the interrupted save left.
  ///
  /// Then it only has parts of the new and the previous file, and zeros where
  /// nothing was stored yet. After a power failure these can be in any order.
  /// Every KDBX file has another random master seed near its start, so a file
  /// stored by somebody else never fits, not even a part of it.
  bool explains(Uint8List stored) {
    if (stored.length > math.max(bytes.length, previous.length) ||
        ByteUtils.eq(stored, bytes)) {
      return false;
    }
    for (var i = 0; i < stored.length; i++) {
      final byte = stored[i];
      if (byte != 0 &&
          !(i < bytes.length && byte == bytes[i]) &&
          !(i < previous.length && byte == previous[i])) {
        return false;
      }
    }
    return true;
  }

  /// Whether [stored] has all of the new version already, and only the rest of
  /// a longer previous one was not cut off yet.
  bool isCompleteIn(Uint8List stored) =>
      stored.length >= bytes.length &&
      ByteUtils.eq(Uint8List.sublistView(stored, 0, bytes.length), bytes);

  /// Whether [stored] has enough content to tell whose it is. An empty file
  /// [explains] every save.
  static bool isDistinctive(Uint8List stored) =>
      stored.where((byte) => byte != 0).take(_distinctive).length ==
      _distinctive;

  /// More than the part of the header which is the same in every file.
  static const _distinctive = 96;
}

/// Keeps what is being saved while a file has to be overwritten in place.
///
/// If the app is killed during such a write, the file has only a part of the
/// new version and the old one is gone. The copies are in the private storage
/// of the app and as encrypted as the database itself.
class RecoveryCopies {
  RecoveryCopies({this.directory});

  /// Only for tests. Otherwise in the data directory of the app, not in the
  /// cache, which the system may clear at any time.
  final Directory? directory;

  /// A copy must not be replaced between looking at it and removing it.
  final _lock = Lock();

  @NonNls
  static const _directoryName = 'interrupted-saves';

  @NonNls
  static const _extension = '.save';

  /// Marks a copy whose file was opened since. See [opened].
  @NonNls
  static const _opened = '.opened';

  /// The length of the previous file, which comes next, before the new one.
  static const _headerLength = 4;

  Future<Directory> _base() async =>
      directory ??
      (await PathUtils().getAppDataDirectory()).childDirectory(_directoryName);

  /// [document] identifies the file, for example by its path. It is hashed, as
  /// it can be too long for a file name.
  Future<File> _fileFor(String document, {bool opened = false}) async {
    final hash = SHA256Digest().process(utf8.encode(document));
    return (await _base()).childFile(
      [
        for (final byte in hash) ...[
          byte.toRadixString(16).padLeft(2, nonNls('0')),
        ],
        if (opened) ...[
          _opened,
        ],
        _extension,
      ].join(),
    );
  }

  /// Replaces an earlier copy only once the new one is completely written.
  Future<void> keep(
    String document,
    Uint8List bytes, {
    required Uint8List previous,
  }) => _lock.synchronized(() async {
    final file = await _fileFor(document);
    await file.parent.create(recursive: true);
    final part = file.parent.childFile(
      [file.basename, nonNls('.part')].join(),
    );
    final header = ByteData(_headerLength)..setUint32(0, previous.length);
    await part.writeAsBytes(
      (BytesBuilder(copy: false)
            ..add(header.buffer.asUint8List())
            ..add(previous)
            ..add(bytes))
          .takeBytes(),
      flush: true,
    );
    await part.rename(file.path);
  });

  /// The copy of the save which left [stored] in the [document].
  ///
  /// The file can have been renamed or picked in another way since then. So
  /// this also looks at the copies of other files, but only if [stored] has
  /// enough content to be sure. More than one save can have stored nothing.
  /// Then the last one counts.
  Future<RecoveryCopy?> find(String document, Uint8List stored) =>
      _lock.synchronized(() async {
        final files = [
          await _fileFor(document),
          if (RecoveryCopy.isDistinctive(stored)) ...[
            ...await _files(),
          ],
        ];
        RecoveryCopy? last;
        for (final file in files) {
          final copy = await _read(file);
          if (copy != null &&
              copy.explains(stored) &&
              (last == null || copy.savedAt.isAfter(last.savedAt))) {
            last = copy;
          }
        }
        return last;
      });

  Future<RecoveryCopy?> _read(File file) async {
    if (!file.existsSync()) {
      return null;
    }
    final content = await file.readAsBytes();
    if (content.length < _headerLength) {
      return null;
    }
    final start = _headerLength + ByteData.sublistView(content).getUint32(0);
    if (start > content.length) {
      return null;
    }
    return RecoveryCopy(
      Uint8List.sublistView(content, start),
      previous: Uint8List.sublistView(content, _headerLength, start),
      savedAt: file.lastModifiedSync(),
    );
  }

  /// Has to be called after [document] was opened. It had [stored], which is an
  /// intact database.
  Future<void> opened(String document, Uint8List stored) =>
      _lock.synchronized(() async {
        await _removeStored(stored);
        final own = await _fileFor(document);
        if (own.existsSync()) {
          // From now on, an empty file tells nothing about that save any more.
          await own.rename((await _fileFor(document, opened: true)).path);
        }
      });

  /// Has to be called after [document] was saved, and read again as [stored].
  Future<void> saved(String document, Uint8List stored) =>
      _lock.synchronized(() async {
        if (!await _removeStored(stored)) {
          return;
        }
        final outdated = await _fileFor(document, opened: true);
        if (outdated.existsSync()) {
          await outdated.delete();
        }
      });

  /// Removes every copy which is exactly [stored]. Returns whether there was
  /// one.
  Future<bool> _removeStored(Uint8List stored) async {
    var removed = false;
    for (final file in await _files()) {
      final copy = await _read(file);
      if (copy != null && ByteUtils.eq(copy.bytes, stored)) {
        await file.delete();
        removed = true;
      }
    }
    return removed;
  }

  Future<List<File>> _files() async {
    final base = await _base();
    return [
      if (base.existsSync()) ...[
        for (final entity in base.listSync()) ...[
          if (entity is File && entity.basename.endsWith(_extension)) ...[
            entity,
          ],
        ],
      ],
    ];
  }
}
