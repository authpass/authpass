import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/oauth_redirect.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:built_collection/built_collection.dart';
import 'package:built_value/built_value.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

part 'cloud_storage_provider.g.dart';

final _logger = Logger('authpass.cloud_storage_provider');

typedef ExceptionCause = (Exception exception, StackTrace stackTrace);

class ExceptionWithMessage implements Exception {
  ExceptionWithMessage(this.message);

  final String message;

  @override
  String toString() {
    return '$runtimeType{message: $message}'; // NON-NLS
  }
}

class LoadFileException extends ExceptionWithMessage implements Exception {
  LoadFileException(super.message);
}

/// The user has to sign in to the cloud storage, for the first time or again.
/// AuthPass Cloud has its own exception for this.
class StorageSignInRequiredException extends LoadFileException {
  StorageSignInRequiredException(super.message);
}

/// Somebody signed in, but AuthPass couldn't store that. It works until AuthPass
/// is closed.
class SignInNotStoredException extends ExceptionWithMessage {
  SignInNotStoredException()
    : super('The sign-in could not be stored.'); // NON-NLS
}

/// The storage answered that it has a problem itself. See `isServerTrouble` for
/// those which have their own exception for this.
class StorageServerException extends LoadFileException {
  StorageServerException(int statusCode)
    : super('The server has a problem ($statusCode).'); // NON-NLS
}

class LoadFileNotFoundException extends LoadFileException {
  LoadFileNotFoundException(super.message);

  @NonNls
  @override
  String toString() {
    return 'LoadFileNotFoundException{message: $message}';
  }
}

/// The account which is signed in doesn't have the file. It can be in another
/// one, or gone. See [CloudStorageProvider.loadFileAccount].
class FileNotInAccountException extends LoadFileException {
  FileNotInAccountException()
    : super('The account does not have the file.'); // NON-NLS
}

/// The server of the file has another address, and nobody looked yet whether the
/// file is there. Must not have any address in its message.
class FileMovedException extends LoadFileException {
  FileMovedException() : super('The server has another address.'); // NON-NLS
}

/// Where a file is which the account doesn't have. The addresses are personal
/// data, and must never be logged.
class FileAccount {
  const FileAccount({this.owner, this.current, this.isGone = false});

  /// The last known address of the account with the file, if that is known.
  final String? owner;

  /// Who is signed in, if that could be loaded.
  final String? current;

  /// Whether it was in the account which is signed in.
  final bool isGone;
}

/// The storage only gives access to files the user chose there, and this one
/// isn't one of them. It can also be gone, the storage doesn't tell. See
/// [CloudStorageFileChooser].
class StorageFileChoiceRequiredException extends LoadFileException {
  StorageFileChoiceRequiredException(super.message);
}

/// The user chose something which isn't a vault. The message doesn't have the
/// [fileName], so that it stays out of the logs.
class ChosenFileNotAVaultException extends ExceptionWithMessage {
  ChosenFileNotAVaultException(this.fileName)
    : super('The chosen file is not a vault.'); // NON-NLS

  final String fileName;
}

enum CloudStorageEntityType {
  directory,
  file,
  unknown,
}

abstract class CloudStorageEntity
    implements Built<CloudStorageEntity, CloudStorageEntityBuilder> {
  factory CloudStorageEntity([
    void Function(CloudStorageEntityBuilder b)? updates,
  ]) = _$CloudStorageEntity;
  CloudStorageEntity._();

  // TODO: make this non-nullable
  String get id;
  CloudStorageEntityType? get type;
  String? get name;
  String? get path;

  /// The [StorageMove.id] of the last move of its server after which the file was
  /// seen here. Null if the server never moved before.
  String? get move;

  String get pathOrBaseName => path ?? name ?? id;

  static CloudStorageEntity fromSimpleFileInfo(Map<String, String?> fileInfo) {
    return nonNls(
      CloudStorageEntity(
        (b) => b
          ..id = fileInfo['id']
          ..type = CloudStorageEntityType.file
          ..name = fileInfo['name']
          ..path = fileInfo['path']
          ..move = fileInfo['move'],
      ),
    );
  }

  Map<String, String?> toSimpleFileInfo() => nonNls({
    'id': id,
    'name': name,
    'path': path,
    // Not for other storages, as older versions compare all of this.
    'move': ?move,
  });
}

abstract class SearchResponse
    implements Built<SearchResponse, SearchResponseBuilder> {
  factory SearchResponse([void Function(SearchResponseBuilder b)? updates]) =
      _$SearchResponse;
  SearchResponse._();

  BuiltList<CloudStorageEntity?> get results;
  bool get hasMore;
}

enum PromptType {
  oauthTokenFlow,
  oauthBrowser,
  urlUsernamePassword,
  authPassCloudAuth,
  account,
}

abstract class UserAuthenticationPromptResult {}

class OAuthTokenResult extends UserAuthenticationPromptResult {
  OAuthTokenResult(this.code);
  final String? code;
}

class OAuthBrowserResult extends UserAuthenticationPromptResult {
  OAuthBrowserResult(this.answer);

  /// Null if the user cancelled.
  final OAuthAnswer? answer;
}

class UrlUsernamePasswordResult extends UserAuthenticationPromptResult {
  UrlUsernamePasswordResult(this.url, this.username, this.password);
  final String url;
  final String username;
  final String password;
}

abstract class UserAuthenticationPromptData<
  T extends UserAuthenticationPromptResult?
> {
  PromptType get type;
}

class OAuthTokenFlowPromptData
    extends UserAuthenticationPromptData<OAuthTokenResult> {
  OAuthTokenFlowPromptData(this.openUri);
  @override
  PromptType get type => PromptType.oauthTokenFlow;
  final String openUri;
}

/// The user signs in with the browser on this device, which hands the answer to
/// [redirect].
class OAuthBrowserPromptData
    extends UserAuthenticationPromptData<OAuthBrowserResult> {
  OAuthBrowserPromptData(this.openUri, this.redirect);

  @override
  PromptType get type => PromptType.oauthBrowser;
  final String openUri;
  final OAuthRedirect redirect;
}

/// Right now this is a pretty WebDAV specific prompt. But anyway.
class UrlUsernamePasswordPromptData
    extends UserAuthenticationPromptData<UrlUsernamePasswordResult> {
  UrlUsernamePasswordPromptData({this.account});

  /// Set if somebody signs in again. Only the password is asked for then, as the
  /// vaults of this account must not lead to another one. Also set if the server
  /// gets another address, which then counts as well.
  final StorageAccount? account;

  @override
  PromptType get type => PromptType.urlUsernamePassword;
}

class AccountPromptResult extends UserAuthenticationPromptResult {
  AccountPromptResult({required this.isSame});

  /// Whether the sign-in is for the account which had to sign in.
  final bool isSame;
}

/// Somebody signed in to an account which already has vaults or a name, but it
/// isn't sure that it is the same one. Nothing is stored yet.
class AccountPromptData
    extends UserAuthenticationPromptData<AccountPromptResult> {
  AccountPromptData(this.signedIn, {this.known});

  @override
  PromptType get type => PromptType.account;

  /// Who signed in.
  final SignedInAccount signedIn;

  /// Who had to sign in. Null if nobody knows.
  final StorageAccount? known;
}

class UserAuthenticationPrompt<
  RESULT extends UserAuthenticationPromptResult,
  U extends UserAuthenticationPromptData<RESULT>
> {
  UserAuthenticationPrompt(this.data, this.result);
  final U data;
  final PromptUserResult<RESULT> result;
}

typedef PromptUserForCode<
  T extends UserAuthenticationPromptResult,
  U extends UserAuthenticationPromptData<T>
> = Future<void> Function(UserAuthenticationPrompt<T, U> prompt);
typedef PromptUserResult<T extends UserAuthenticationPromptResult> =
    void Function(T? result);

class CloudStorageSaveTarget {
  CloudStorageSaveTarget({required this.provider, this.parent});

  final CloudStorageEntity? parent;
  final CloudStorageProvider provider;
}

abstract class CloudStorageProvider {
  CloudStorageProvider({required this.helper});

  @protected
  final CloudStorageHelperBase helper;
  PathUtil get pathUtil => helper.pathUtil;

  /// whether we are initialized, authenticated and ready for requests.
  bool get isAuthenticated;

  /// Another object after each new sign-in, and null without one. Only compare
  /// it: whoever knows which sign-in was refused doesn't have to use it again.
  Object? get signInMarker;

  /// Which account of which storage this is. A vault remembers it. The first
  /// account of a storage only has the [type], and a further one has something
  /// random after it, which says nothing about the account.
  String get id;

  /// Which kind of storage this is, the same for all of its accounts.
  String get type => typeOf(id);

  /// The kind of storage which [id] belongs to.
  static String typeOf(String id) => id.split(_accountSeparator).first;

  /// Whether [id] belongs to a further account, and not to the first one.
  static bool isFurtherAccount(String id) => id.contains(_accountSeparator);

  /// The id for a further account of this [type], with something random.
  static String idOfAccount(String type, String random) =>
      '$type$_accountSeparator$random'; // NON-NLS

  static const _accountSeparator = ':'; // NON-NLS

  /// The name of the storage, never that of an account. It can end up in logs
  /// and reports.
  String get displayName;
  FileSourceIcon get displayIcon;

  /// Email address or user name of the signed in account.
  /// Returns null if nobody is signed in, or the provider can't tell without
  /// asking for additional permissions. Throws if the request fails.
  Future<String?> loadAccountName() async => null;

  /// The account which somebody signed in with last, also if nobody is signed
  /// in now. Returns null if that isn't known. Must never be logged.
  Future<String?> loadLastAccountName() async => null;

  /// After a [FileNotInAccountException].
  Future<FileAccount> loadFileAccount(Map<String, String?> fileInfo) async =>
      const FileAccount();

  /// Nobody wants the file on this device any more.
  Future<void> forgetFile(Map<String, String?> fileInfo) async {}

  /// Identifies the file for as long as it exists, whatever its name. Two
  /// files have the same identity only if they are the same one. Providers
  /// whose IDs also depend on the server or account have to include that.
  ///
  /// Throws if it is not available, for example when nobody is signed in.
  Future<String> loadFileIdentity(Map<String, String?> fileInfo) async =>
      CloudStorageEntity.fromSimpleFileInfo(fileInfo).id;

  bool get supportSearch => false;
  Future<bool> loadSavedAuth();

  /// Returns whether the user signed in. Whoever cancels keeps the sign-in from
  /// before, but the storage can have refused that one. Throws
  /// [SignInNotStoredException] if the user is signed in, but not for long.
  Future<bool> startAuth<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(PromptUserForCode<RESULT, DATA> prompt);

  /// make sure to check [supportSearch] before calling this method, otherwise a [UnsupportedError] will be thrown.
  Future<SearchResponse> search({String name = Env.KeePassExtension}) =>
      throw UnsupportedError('Search not supported');
  Future<SearchResponse> list({CloudStorageEntity? parent});

  @protected
  Future<void> storeCredentials(String credentials) async {
    await helper.saveCredentials(id, credentials);
  }

  @protected
  Future<String?> loadCredentials() async {
    return await helper.loadCredentials(id);
  }

  String displayNameFromPath(Map<String, String?> fileInfo) =>
      path.basename(displayPath(fileInfo));

  String displayPath(Map<String, String?> fileInfo) =>
      CloudStorageEntity.fromSimpleFileInfo(fileInfo).pathOrBaseName;

  FileSource toFileSourceFromFileInfo(
    Map<String, String?> fileInfo, {
    required String uuid,
    required FileContent? initialCachedContent,
    String? databaseName,
  }) => FileSourceCloudStorage(
    provider: this,
    fileInfo: fileInfo,
    uuid: uuid,
    databaseName: databaseName,
    initialCachedContent: initialCachedContent,
  );

  FileSource toFileSource(
    CloudStorageEntity entity, {
    required String uuid,
    required FileContent? initialCachedContent,
    String? databaseName,
  }) => FileSourceCloudStorage(
    provider: this,
    fileInfo: entity.toSimpleFileInfo(),
    uuid: uuid,
    databaseName: databaseName,
    initialCachedContent: initialCachedContent,
  );

  Future<FileContent> loadFile(Map<String, String?> fileInfo) =>
      loadEntity(CloudStorageEntity.fromSimpleFileInfo(fileInfo));

  /// The version of the stored file, without downloading it. Another one means
  /// that the file was changed, or at least can be. Returns null if the storage
  /// doesn't tell. Throws the same as [loadFile].
  Future<String?> loadVersion(Map<String, String?> fileInfo) async => null;

  /// The version of what [loadFile] or [saveFile] had, in the words of
  /// [loadVersion]. Returns null if it isn't known.
  String? versionOf(FileContent content) => null;

  /// Whether [saveFile] with [previousMetadata] fails with a conflict if the
  /// file was changed in the meantime. Otherwise it would replace that file.
  bool refusesOutdatedWrite(Map<String, dynamic>? previousMetadata) =>
      previousMetadata != null;

  /// Saves the given bytes into the file source.
  /// [previousMetadata] will contain the metadata returned from the last [load] call.
  /// Can return a new metadata object for the next call.
  Future<Map<String, dynamic>> saveFile(
    Map<String, String?> fileInfo,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  ) => saveEntity(
    CloudStorageEntity.fromSimpleFileInfo(fileInfo),
    bytes,
    previousMetadata,
  );

  Future<FileContent> loadEntity(CloudStorageEntity file);
  Future<Map<String, dynamic>> saveEntity(
    CloudStorageEntity file,
    Uint8List bytes,
    Map<String, dynamic>? previousMetadata,
  );
  Future<FileSource> createEntity(
    CloudStorageSelectorSaveResult saveAs,
    Uint8List bytes,
  );

  Future<void> logout();

  bool isSupported() => true;

  /// Whether the user can copy a code from the login page into AuthPass.
  bool get supportsEnteringCode => true;
}

/// A storage which only gives AuthPass access to the files the user chose on a
/// page of the storage, and to those AuthPass created. [CloudStorageProvider.list]
/// has exactly these, without folders.
abstract interface class CloudStorageFileChooser {
  /// Lets the user choose a file, which also signs in. Returns null if the user
  /// cancelled or chose nothing. Throws [ChosenFileNotAVaultException] if it is
  /// some other file, as the page can't tell them apart.
  ///
  /// With [again], only offers that file, to get access to it.
  Future<CloudStorageEntity?> chooseFile<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(PromptUserForCode<RESULT, DATA> prompt, {CloudStorageEntity? again});
}

abstract class CloudStorageHelperBase {
  PathUtil get pathUtil;
  Analytics get analytics;
  Future<String?> loadCredentials(String cloudStorageId);

  /// Replaces the sign-in of an account which is there, for example after
  /// renewing it.
  Future<void> saveCredentials(String cloudStorageId, String data);

  /// Stores the sign-in which somebody just made, and whose it is. A vault can
  /// need an account which isn't there: a backup of a phone has the list of
  /// vaults, but no sign-ins and accounts.
  Future<void> saveSignIn(
    String cloudStorageId,
    String data, {
    required StorageAccount account,
  });

  Future<void> deleteCredentials(String cloudStorageId);

  /// Who the account belongs to, also after signing out. Null if nobody knows.
  Future<StorageAccount?> loadAccount(String cloudStorageId);
}

abstract class CloudStorageProviderClientBase<CLIENT>
    extends CloudStorageProvider {
  CloudStorageProviderClientBase({required super.helper});

  CLIENT? _client;

  /// Counts [logout].
  int _signOuts = 0;

  /// Changes with each [logout]. Somebody can sign out or remove the account
  /// while a sign-in still waits for its answer, which must not count then.
  @protected
  int get signOuts => _signOuts;

  @override
  bool get isAuthenticated => _client != null;

  @override
  Object? get signInMarker => _client;

  /// Forgets the sign-in on this device. Doesn't tell the storage, as that could
  /// also sign out AuthPass on the user's other devices.
  @override
  Future<void> logout() async {
    _signOuts++;
    // First, so that nothing can load the sign-in in between.
    final deleted = helper.deleteCredentials(id);
    final c = _client;
    if (c is http.Client) {
      c.close();
    }
    _client = null;
    await deleted;
  }

  /// Signs in with [client].
  @protected
  void useClient(CLIENT client) => _client = client;

  /// See [CloudStorageWithAccounts.useSignIn].
  String useSignIn(String stored, {StorageAccount? known}) {
    useClient(clientWithStoredCredentials(stored));
    return stored;
  }

  @protected
  Future<String?> oAuthTokenPrompt(PromptUserForCode prompt, String uri) async {
    final result = await promptUser<OAuthTokenResult, OAuthTokenFlowPromptData>(
      prompt as PromptUserForCode<OAuthTokenResult, OAuthTokenFlowPromptData>,
      OAuthTokenFlowPromptData(uri),
    );
    return result?.code;
  }

  Future<RESULT?> promptUser<
    RESULT extends UserAuthenticationPromptResult,
    U extends UserAuthenticationPromptData<RESULT>
  >(PromptUserForCode<RESULT, U> prompt, U promptData) {
    final completer = Completer<RESULT?>();
    prompt(
          UserAuthenticationPrompt(promptData, (result) {
            completer.complete(result);
          }),
        )
        .then((_) {
          if (!completer.isCompleted) {
            _logger.severe(
              'prompt callback completed, without calling result code.',
              null,
              StackTrace.current,
            );
          }
        })
        .catchError((Object error, StackTrace stackTrace) {
          completer.completeError(error, stackTrace);
        });
    return completer.future;
  }

  @protected
  Future<CLIENT> requireAuthenticatedClient() async {
    if (_client case final client?) {
      return client;
    }
    final client = await _useStoredCredentials();
    if (client == null) {
      throw StorageSignInRequiredException(
        'Unable to load cloud storage credentials.',
      );
    }
    return client;
  }

  /// Signs in with what is stored. Somebody can sign out while it is loading,
  /// and then it must not count any more.
  ///
  /// Several vaults can load at once. They share the first client, so that only
  /// that one has to renew its access.
  Future<CLIENT?> _useStoredCredentials() async {
    final signOuts = _signOuts;
    final stored = await _loadStoredCredentials();
    if (signOuts == _signOuts) {
      _client ??= stored;
    }
    return _client;
  }

  Future<CLIENT?> _loadStoredCredentials() async {
    final credentialsJson = await loadCredentials();
    _logger.finer(
      'Tried to load auth. ${credentialsJson == null ? 'not found' : 'found'}',
    );
    if (credentialsJson == null) {
      return null;
    }
    try {
      return clientWithStoredCredentials(credentialsJson);
    } catch (e, stackTrace) {
      // Parse errors quote their input, so neither log nor rethrow `e`: it can
      // contain the tokens or password. Treating the user as signed out lets
      // them log in again, which replaces the unreadable value.
      _logger.severe(
        'Unable to read stored credentials for $id (${e.runtimeType}). '
        'Treating as signed out.',
        null,
        stackTrace,
      );
      return null;
    }
  }

  @override
  Future<bool> startAuth<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(PromptUserForCode<RESULT, DATA> prompt) async {
    final client = await clientFromAuthenticationFlow(prompt);
    if (client == null) {
      return false;
    }
    _client = client;
    return true;
  }

  /// Creates a client from the value previously passed to [storeCredentials].
  /// May throw if [stored] is malformed. The caller must not expose that
  /// exception, because it can contain [stored].
  @protected
  CLIENT clientWithStoredCredentials(String stored);

  Future<CLIENT?> clientFromAuthenticationFlow<
    TF extends UserAuthenticationPromptResult,
    UF extends UserAuthenticationPromptData<TF>
  >(PromptUserForCode<TF, UF> prompt);

  /// Keeps a sign-in which is already in use: it can be one which couldn't be
  /// stored, and with OAuth it has an access token, which never is.
  @override
  Future<bool> loadSavedAuth() async {
    if (!isAuthenticated) {
      await _useStoredCredentials();
    }
    return isAuthenticated;
  }
}

abstract class CloudStorageSelectorResult {}

class CloudStorageSelectorSaveResult implements CloudStorageSelectorResult {
  CloudStorageSelectorSaveResult(this.parent, this.fileName, {this.provider});
  final CloudStorageEntity? parent;
  final String fileName;

  /// The account which somebody chose. It can be a new one.
  final CloudStorageProvider? provider;
}

class CloudStorageSelectorLoadResult implements CloudStorageSelectorResult {
  CloudStorageSelectorLoadResult(this.fileSource);
  final FileSource fileSource;
}
