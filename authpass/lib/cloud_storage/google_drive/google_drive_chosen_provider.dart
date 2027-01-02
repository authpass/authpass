import 'dart:async';
import 'dart:io' show HttpStatus;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/cloud_storage/account_sign_in.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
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
abstract class GoogleDriveChosenProvider
    extends CloudStorageProviderClientBase<AccountClient>
    with GoogleDriveFiles, AccountSignIn<AccountClient>
    implements CloudStorageFileChooser {
  GoogleDriveChosenProvider({
    required super.helper,
    this.id = GoogleDriveFiles.firstId,
  });

  @override
  final String id;

  /// Shows the pages of Google. Returns null if the user cancelled. Stores
  /// nothing.
  ///
  /// With [choose], the user also chooses files there. Returns their IDs. If
  /// [again] is set, Google only offers that one. [known] is who has to sign in,
  /// if that is known.
  @protected
  Future<({AccountClient client, List<String> files})?> askGoogle<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    required bool choose,
    required CloudStorageEntity? again,
    required StorageAccount? known,
  });

  /// Like [askGoogle], but also stores the sign-in, once it is clear that it
  /// belongs to this account. Returns null if it doesn't.
  Future<({AccountClient client, List<String> files})?> _signIn<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    bool choose = false,
    CloudStorageEntity? again,
  }) async {
    final known = await knownAccount();
    final signOuts = this.signOuts;
    final signedIn = await askGoogle(
      prompt,
      choose: choose,
      again: again,
      known: known,
    );
    if (signedIn == null) {
      return null;
    }
    final client = signedIn.client;
    var isUsed = false;
    try {
      isUsed = await _useFor(prompt, client, known: known, signOuts: signOuts);
    } finally {
      if (!isUsed) {
        client.close();
      }
    }
    return isUsed ? signedIn : null;
  }

  /// Returns false if the [client] must not be used for this account, or if
  /// somebody signed out since [signOuts].
  Future<bool> _useFor<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt,
    AccountClient client, {
    required StorageAccount? known,
    required int signOuts,
  }) async {
    if (!await isForThisAccount(prompt, client, known: known)) {
      return false;
    }
    if (signOuts != this.signOuts) {
      _logger.info('The account was removed while somebody signed in.');
      return false;
    }
    final signIn = client.toStored();
    if (signIn == null) {
      _logger.warning('Google sent nothing which lasts.');
      return true;
    }
    try {
      await helper.saveSignIn(id, signIn, account: client.account!);
    } on Exception catch (e) {
      // For example a locked keyring. The user can work until the next start.
      _logger.severe('Unable to store the sign-in (${e.runtimeType}).');
    }
    // Signing out in between also deleted what was just stored.
    return signOuts == this.signOuts;
  }

  @override
  Future<AccountClient?> clientFromAuthenticationFlow<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(PromptUserForCode<TF, UF> prompt) async => (await _signIn(prompt))?.client;

  @NonNls
  @override
  Future<CloudStorageEntity?> chooseFile<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt, {
    CloudStorageEntity? again,
  }) async {
    final signedIn = await _signIn(prompt, choose: true, again: again);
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
    learnAccountSoon();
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
  Future<String?> loadVersion(Map<String, String?> fileInfo) =>
      _requireChosen(() => super.loadVersion(fileInfo));

  @override
  Future<Map<String, dynamic>> saveEntity(
    CloudStorageEntity file,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) => _requireChosen(() => super.saveEntity(file, bytes, previousMetadata));

  Future<T> _requireChosen<T>(Future<T> Function() request) async {
    try {
      final result = await request();
      learnAccountSoon();
      return result;
    } on DetailedApiRequestError catch (e) {
      if (_isNotChosen(e)) {
        throw StorageFileChoiceRequiredException(
          'Google Drive has no such file, or AuthPass has no access to it.',
        );
      }
      rethrow;
    }
  }

  static bool _isNotChosen(DetailedApiRequestError error) =>
      error.status == HttpStatus.notFound ||
      error.errors.any((error) => error.reason == _ERROR_NOT_CHOSEN);

  @NonNls
  @override
  Future<bool> hasFileWith(
    Client client,
    Map<String, String?> fileInfo,
  ) async {
    try {
      await DriveApi(client).files.get(
        CloudStorageEntity.fromSimpleFileInfo(fileInfo).id,
        $fields: 'id',
        supportsAllDrives: true,
      );
      return true;
    } on DetailedApiRequestError catch (e) {
      if (_isNotChosen(e)) {
        return false;
      }
      rethrow;
    }
  }

  @NonNls
  static const _ERROR_NOT_CHOSEN = 'appNotAuthorizedToFile';

  /// Google can withdraw the access at any time, for example because the user
  /// removed AuthPass from their account. Only a new sign-in helps then, so
  /// forget the tokens. Otherwise AuthPass would never offer to sign in again.
  ///
  /// Only those of this [client]: the stored sign-in can be another one, if
  /// somebody signed in again in the meantime or still does.
  @protected
  Future<Never> forgetAccess(AccountClient client) async {
    _logger.info('Google Drive access is no longer valid.');
    if (identical(client, signInMarker)) {
      try {
        await logout();
      } on Exception catch (e) {
        _logger.severe('Unable to delete the sign-in (${e.runtimeType}).');
      }
    }
    throw StorageSignInRequiredException(
      'Please sign in to Google Drive again.',
    );
  }

  /// Google doesn't say that the `permissionId` never changes, see
  /// [SignedInAccount.compareWith]. Anything better needs another permission.
  @NonNls
  @override
  Future<StorageAccount> accountOf(Client client) async {
    final about = await DriveApi(
      client,
    ).about.get($fields: 'user(permissionId,emailAddress)');
    if (about.user case User(
      permissionId: final identity?,
      emailAddress: final name?,
    )) {
      return StorageAccount(identity: identity, name: name);
    }
    throw LoadFileException('Google Drive did not say whose account it is.');
  }
}
