import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/recovery_store.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/uuid_util.dart';
import 'package:file/file.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

class PlatformRecoveryStore implements RecoveryStore {
  PlatformRecoveryStore({this.directory});

  final Directory? directory;

  Future<File> _file(String id) async {
    final base = directory ?? await PathUtils().getAppDataDirectory();
    return base.childFile(recoveryKey(id));
  }

  @override
  Future<Uint8List?> read(String id) async {
    final file = await _file(id);
    return file.existsSync() ? file.readAsBytes() : null;
  }

  @override
  @NonNls
  Future<void> put(String id, Uint8List bytes) async {
    final file = await _file(id);
    await file.parent.create(recursive: true);
    final tmp = file.parent.childFile('.${UuidUtil.createUuid()}.part');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
    } finally {
      if (tmp.existsSync()) {
        await tmp.delete();
      }
    }
  }

  @override
  Future<void> remove(String id) async {
    final file = await _file(id);
    if (file.existsSync()) {
      await file.delete();
    }
  }
}
