import 'dart:async';
import 'dart:io' show HttpStatus;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_provider.dart';
import 'package:authpass/utils/constants.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter/foundation.dart' show protected;
import 'package:googleapis/drive/v3.dart';
import 'package:http/http.dart';
import 'package:kdbx/kdbx.dart' show ByteUtils;
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.google_drive_chosen_provider');

/// Google Drive with access to nothing but the vaults the user chose, and those
/// AuthPass created. How the user signs in depends on the system.
///
/// Asking for all files instead needs an approval by Google. Without it, only
/// 100 people can ever sign in.
abstract class GoogleDriveChosenProvider<CLIENT extends Client>
    extends CloudStorageProviderClientBase<CLIENT>
    with GoogleDriveFiles
    implements CloudStorageFileChooser {
  GoogleDriveChosenProvider({required super.helper});

  /// Shows the pages of Google. Returns null if the user cancelled.
  ///
  /// With [choose], the user also chooses files there. Returns their IDs. If
  /// [again] is set, Google only offers that one.
  @protected
  Future<({CLIENT client, List<String> files})?> signIn<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    bool choose = false,
    CloudStorageEntity? again,
  });

  @override
  Future<CLIENT?> clientFromAuthenticationFlow<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(PromptUserForCode<TF, UF> prompt) async => (await signIn(prompt))?.client;

  @NonNls
  @override
  Future<CloudStorageEntity?> chooseFile<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    CloudStorageEntity? again,
  }) async {
    final signedIn = await signIn(prompt, choose: true, again: again);
    if (signedIn == null) {
      return null;
    }
    useClient(signedIn.client);
    final id = signedIn.files.firstOrNull;
    if (id == null) {
      return null;
    }
    final files = DriveApi(signedIn.client).files;
    final (file, isVault) = await _requireChosen(() async {
      final file =
          await files.get(id, $fields: 'id,name,size', supportsAllDrives: true)
              as File;
      // Documents of Google itself have no size.
      final size = int.tryParse(file.size ?? '') ?? 0;
      return (
        file,
        size >= _vaultSignature.length && await _isVault(signedIn.client, id),
      );
    });
    _knownVaults[id] = isVault;
    if (!isVault) {
      throw ChosenFileNotAVaultException(file.name ?? '');
    }
    return CloudStorageEntity(
      (b) => b
        ..id = id
        ..name = file.name
        ..type = CloudStorageEntityType.file,
    );
  }

  /// What every kdbx file starts with. Neither its name nor the type Google
  /// Drive has for it are reliable.
  static const _vaultSignature = [
    0x03, 0xD9, 0xA2, 0x9A, 0x67, 0xFB, 0x4B, 0xB5, //
  ];

  /// Whether a file is a vault, by its id. AuthPass keeps access to everything
  /// the user chose, even if it wasn't one.
  final _knownVaults = <String, bool>{};

  /// Only downloads the start of the file. Not with [DriveApi], which refuses a
  /// partial answer without the exact length, for example if it is compressed.
  @NonNls
  Future<bool> _isVault(Client client, String id) async {
    final request =
        Request(
            'GET',
            Uri.https('www.googleapis.com', '/drive/v3/files/$id', {
              'alt': 'media',
              'supportsAllDrives': 'true',
            }),
          )
          ..headers['range'] = 'bytes=0-${_vaultSignature.length - 1}'
          ..headers['accept-encoding'] = 'identity';
    final response = await client.send(request);
    if (response.statusCode != HttpStatus.ok &&
        response.statusCode != HttpStatus.partialContent) {
      await response.stream.drain<void>();
      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        // It is empty.
        return false;
      }
      throw DetailedApiRequestError(
        response.statusCode,
        'Unable to read the chosen file.',
      );
    }
    final start = <int>[];
    await for (final chunk in response.stream) {
      start.addAll(chunk);
      if (start.length >= _vaultSignature.length) {
        break;
      }
    }
    return ByteUtils.eq(
      Uint8List.fromList(start.take(_vaultSignature.length).toList()),
      Uint8List.fromList(_vaultSignature),
    );
  }

  @override
  Future<Client> driveClient() => requireAuthenticatedClient();

  /// The folders of the files aren't accessible, so this has the vaults of all
  /// of them. Leaves out folders and documents of Google itself.
  @NonNls
  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async {
    final found = await query(
      "not mimeType contains 'application/vnd.google-apps' "
      'and trashed = false',
    );
    final client = await driveClient();
    final files = found.results.nonNulls.toList();
    final areVaults = await Future.wait(
      files.map((file) => _isListed(client, file)),
    );
    return found.rebuild(
      (b) => b.results.replace([
        for (final (index, file) in files.indexed) ...[
          if (areVaults[index]) ...[file],
        ],
      ]),
    );
  }

  /// Only looks into files whose name doesn't tell.
  Future<bool> _isListed(Client client, CloudStorageEntity file) async {
    if (_knownVaults[file.id] case final known?) {
      return known;
    }
    if (file.name?.toLowerCase().endsWith(AppConstants.kdbxExtension) ??
        false) {
      return true;
    }
    try {
      return _knownVaults[file.id] = await _isVault(client, file.id);
    } on StorageSignInRequiredException {
      rethrow;
    } on Exception catch (e) {
      _logger.warning('Unable to look into a file (${e.runtimeType}).');
      return true;
    }
  }

  @override
  Future<FileContent> loadEntity(CloudStorageEntity file) =>
      _requireChosen(() => super.loadEntity(file));

  @override
  Future<Map<String, dynamic>> saveEntity(
    CloudStorageEntity file,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) => _requireChosen(() => super.saveEntity(file, bytes, previousMetadata));

  Future<T> _requireChosen<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on DetailedApiRequestError catch (e) {
      if (e.status == HttpStatus.notFound ||
          e.errors.any((error) => error.reason == _ERROR_NOT_CHOSEN)) {
        throw StorageFileChoiceRequiredException(
          'Google Drive has no such file, or AuthPass has no access to it.',
        );
      }
      rethrow;
    }
  }

  @NonNls
  static const _ERROR_NOT_CHOSEN = 'appNotAuthorizedToFile';

  /// Google can withdraw the access at any time, for example because the user
  /// removed AuthPass from their account. Only a new sign-in helps then, so
  /// forget the tokens. Otherwise AuthPass would never offer to sign in again.
  @protected
  Future<Never> forgetAccess() async {
    _logger.info('Google Drive access is no longer valid.');
    try {
      await logout();
    } on Exception catch (e) {
      _logger.severe('Unable to delete the sign-in (${e.runtimeType}).');
    }
    throw StorageSignInRequiredException(
      'Please sign in to Google Drive again.',
    );
  }

  /// Doesn't tell Google. That could also sign out AuthPass on the user's other
  /// devices.
  @override
  Future<void> logout() async {
    // First, so that nothing can load the tokens in between.
    final deleted = helper.deleteCredentials(id);
    await super.logout();
    await deleted;
  }

  @NonNls
  @override
  Future<String?> loadAccountName() async {
    if (!isAuthenticated && !await loadSavedAuth()) {
      return null;
    }
    return await accountName(await driveClient());
  }

  @NonNls
  @protected
  Future<String?> accountName(Client client) async {
    final about = await DriveApi(
      client,
    ).about.get($fields: 'user(emailAddress)');
    return about.user?.emailAddress;
  }
}
