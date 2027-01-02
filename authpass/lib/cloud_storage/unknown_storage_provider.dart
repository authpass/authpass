import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';

/// This version of AuthPass doesn't know the storage of a vault. Nothing the
/// user does helps, except for an update.
class UnknownStorageException extends LoadFileException {
  UnknownStorageException()
    : super('This version does not know the storage.'); // NON-NLS
}

/// Stands in for a storage which only a newer version of AuthPass knows, so that
/// its vaults stay in the list and don't get in the way of the others.
///
/// It keeps the [id], with which the newer version finds its vaults again.
class UnknownStorageProvider extends CloudStorageProvider {
  UnknownStorageProvider({
    required this.id,
    required super.helper,
    this.similar,
  });

  @override
  final String id;

  /// The storage of the same kind, if this version knows that one.
  final CloudStorageProvider? similar;

  /// The kind of storage [id] belongs to. Further accounts of it have
  /// something after a colon.
  static String typeOf(String id) => id.split(':').first; // NON-NLS

  @override
  String get displayName => similar?.displayName ?? 'Cloud'; // NON-NLS

  @override
  FileSourceIcon get displayIcon =>
      similar?.displayIcon ?? FileSourceIcon.externalLink;

  @override
  bool isSupported() => false;

  @override
  bool get isAuthenticated => false;

  @override
  Object? get signInMarker => null;

  @override
  Future<bool> loadSavedAuth() async => false;

  @override
  Future<bool> startAuth<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(PromptUserForCode<RESULT, DATA> prompt) async =>
      throw UnknownStorageException();

  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async =>
      throw UnknownStorageException();

  @override
  Future<FileContent> loadEntity(CloudStorageEntity file) async =>
      throw UnknownStorageException();

  @override
  Future<Map<String, dynamic>> saveEntity(
    CloudStorageEntity file,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) async => throw UnknownStorageException();

  @override
  Future<FileSource> createEntity(
    CloudStorageSelectorSaveResult saveAs,
    Uint8List bytes,
  ) async => throw UnknownStorageException();

  /// There is no sign-in which this version could find.
  @override
  Future<void> logout() async {}
}
