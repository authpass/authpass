import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/recovery_store.dart';
import 'package:authpass/env/_base.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:web/web.dart' as web;

class PlatformRecoveryStore implements RecoveryStore {
  @NonNls
  String _key(String id) =>
      '${Env.value?.storageNamespace ?? ''}:${recoveryKey(id)}';

  @override
  Future<Uint8List?> read(String id) async {
    final data = web.window.localStorage.getItem(_key(id));
    return data == null ? null : base64Decode(data);
  }

  @override
  Future<void> put(String id, Uint8List bytes) async {
    web.window.localStorage.setItem(_key(id), base64Encode(bytes));
  }

  @override
  Future<void> remove(String id) async {
    web.window.localStorage.removeItem(_key(id));
  }
}
