import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/bloc/cloud_code.dart';
import 'package:authpass/bloc/cloud_vault_accounts.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/mail_content.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:json_annotation/json_annotation.dart';
import 'package:logging/logging.dart';
import 'package:openapi_base/openapi_base.dart';
import 'package:rxdart/rxdart.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

part 'authpass_cloud_bloc.g.dart';

final _logger = Logger('authpass_cloud_bloc');

// ignore: deprecated_member_use
@JsonSerializable(nullable: false)
class _StoredToken {
  _StoredToken({
    required this.authToken,
    required this.isConfirmed,
    required DateTime? createdAt,
  }) : createdAt = createdAt ?? clock.now().toUtc();
  factory _StoredToken.fromJson(Map<String, dynamic> json) =>
      _$StoredTokenFromJson(json);
  Map<String, dynamic> toJson() => _$StoredTokenToJson(this);

  final String authToken;
  final bool isConfirmed;
  final DateTime createdAt;
}

enum TokenStatus {
  none,
  created,
  confirmed,
}

/// Why AuthPass Cloud sends no email.
enum EmailRefusal {
  tooMany,
  notWanted,
  invalid,

  /// Its mail arrives in AuthPass Cloud itself.
  ownAddress,

  /// The account has this address already.
  currentAddress,
}

/// The server got the request for an email, but doesn't send it.
class EmailRefusedException implements Exception {
  const EmailRefusedException(this.reason, {this.nextAt});

  final EmailRefusal reason;

  /// When the next email can go out, for [EmailRefusal.tooMany].
  final DateTime? nextAt;

  @NonNls
  @override
  String toString() => 'EmailRefusedException{${reason.name}}';
}

class AuthPassCloudBlocDummy with ChangeNotifier implements AuthPassCloudBloc {
  @override
  dynamic noSuchMethod(Invocation invocation) {}
}

/// Tells the server in which language to write, and notices if it refuses a
/// key.
class _CloudClient extends http.BaseClient {
  _CloudClient(
    this._client, {
    required String Function() language,
    required void Function(http.BaseRequest request) onRefused,
  }) : _language = language,
       _onRefused = onRefused;

  final http.Client _client;
  final String Function() _language;
  final void Function(http.BaseRequest request) _onRefused;

  @NonNls
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.headers['accept-language'] = _language();
    final response = await _client.send(request);
    if (response.statusCode == 401) {
      _onRefused(request);
    }
    return response;
  }

  @override
  void close() => _client.close();
}

/// mixin for classes which need a [AuthPassCloudClient]
mixin AuthPassCloudClientConsumer {
  @protected
  AuthPassCloudBloc getAuthPassCloudBloc();

  @protected
  Future<AuthPassCloudClient> getClient() async {
    return await getAuthPassCloudBloc()._getClient();
  }
}

class AuthPassCloudBloc with ChangeNotifier {
  AuthPassCloudBloc({
    required this.env,
    required this.featureFlags,
    this.language,
    this.onLost,
  }) {
    _logger.fine('Creating AuthPassCloudBloc with $featureFlags');
    _init();
  }

  final Env env;
  final FeatureFlags featureFlags;

  /// The language of AuthPass, as emails and web pages have the same.
  final String? Function()? language;

  /// Makes this device ask for the master password, after somebody reported it
  /// as lost on another one. If this fails, it is called again later.
  final Future<void> Function()? onLost;
  HttpRequestSender? _requestSender;
  AuthPassCloudClient? _client;

  /// The key which works. [_client] uses it.
  _StoredToken? _storedToken;

  /// Waits for its link to be opened, and then replaces [_storedToken].
  _StoredToken? _pendingToken;

  /// Whose link was sent before to the same address, [_pendingEmail]. An email
  /// can arrive late, after the next one was asked for.
  final _earlierTokens = <_StoredToken>[];

  /// Personal data, must never be logged.
  String? _pendingEmail;

  /// An email has a code, and a link which contains it. Only a server from
  /// before that needs [_pendingToken].
  late final _codes = CloudCodes(
    () => _getStorageFile('AuthPassCloudCode'), // NON-NLS
  );

  /// Pages which wait for a link, the newest last.
  final _linkHandlers = <bool Function(CloudSignInLink link)>[];

  /// The one [_storedToken] belongs to, once loaded.
  CloudAccount? _account;

  /// To which accounts the vaults on this device belong.
  late final vaultAccounts = CloudVaultAccounts(
    () => _getStorageFile('AuthPassCloudVaults'), // NON-NLS
  );

  /// See [loadLastEmail]. Only counts once [_knowsLastEmail].
  String? _lastEmail;
  bool _knowsLastEmail = false;
  final _lastEmailLock = Lock();
  final _tokenLock = Lock();

  /// The keys of sign-ins which are over here, but perhaps not yet at the
  /// server. Only complete once [_knowsEndedKeys].
  final _endedKeys = <String>{};
  bool _knowsEndedKeys = false;
  final _endedKeysLock = Lock();
  Timer? _endAgain;
  Future<AuthPassCloudClient> get client => _getClient();

  @NonNls
  late final imageBaseUrl = Uri.parse(
    '${ArgumentError.checkNotNull(featureFlags.authpassCloudUri)}website/image',
  );

  late final _cloudStatus = LazyBehaviorSubject<CloudStatus?>(() async {
    if (tokenStatus != TokenStatus.confirmed) {
      return null;
    }
    final c = await _getClient();
    final s = await c.statusGet().requireSuccess();
    return CloudStatus(
      lastFetched: clock.now().toUtc(),
      messagesUnread: s.mail.messagesUnread,
    );
  });
  ValueStream<CloudStatus?> get cloudStatus => _cloudStatus.streamReloadable();
  // ValueStream<CloudStatus?> get cloudStatus => _cloudStatus.stream(() async {
  //       if (tokenStatus != TokenStatus.confirmed) {
  //         return null;
  //       }
  //       final c = await _getClient();
  //       final s = await c.statusGet().requireSuccess();
  //       return CloudStatus(
  //         lastFetched: clock.now().toUtc(),
  //         messagesUnread: s.mail.messagesUnread,
  //       );
  //     });

  late final _mailboxList = LazyBehaviorSubject<MailboxList>(() async {
    final client = await _getClient();
    final mailboxResponse = await client.mailboxGet().requireSuccess();
    return MailboxList(mailboxes: mailboxResponse.data);
  });
  ReloadableValueStream<MailboxList> get mailboxList =>
      _mailboxList.streamReloadable();

  final _messageList = BehaviorSubject.seeded(const EmailMessageList.empty());
  ValueStream<EmailMessageList> get messageList => _messageList.stream;
  final _messageListMore = JoinRun<EmailMessageList>();
  final _messageListRefresh = JoinRun<EmailMessageList>();

  /// Ends together with the last request for the list. The next one waits, or
  /// else they would replace what the other one loaded.
  Future<void> _messageListIdle = Future.value();

  /// Mail which was marked or came back since the last request for the list.
  /// The response can still have its old state.
  final _changedMail = <ApiUuid, EmailMessage>{};

  /// What was deleted here, but may still be on the server.
  final _hiddenMail = <ApiUuid>{};

  /// Whether mail went away, so that the next page starts earlier than
  /// [EmailMessageList.nextPageToken] says.
  bool _pagesMoved = false;

  /// The text of mail which was loaded last. It never changes.
  final _loadedMail = <ApiUuid, Future<LoadedMail>>{};

  Future<void> _init() async {
    if (!featureFlags.authpassCloud!) {
      return;
    }
    await _loadToken();
    await _endSignIns();
    await checkSignIn();
  }

  DateTime? _signInCheckedAt;
  static const _checkSignInAfter = Duration(minutes: 5);

  /// Whether the server still accepts the sign-in, as another device can have
  /// ended it. Only matters if there is something to lock, see [onLost]. Not too
  /// often, so this can be called each time somebody comes back to AuthPass.
  /// Also finds out what somebody wants to change about the account. Never
  /// throws.
  Future<void> checkSignIn() async {
    final now = clock.now();
    final before = _signInCheckedAt;
    if (_isDisposed ||
        onLost == null ||
        _storedToken == null ||
        before != null && now.difference(before).abs() < _checkSignInAfter) {
      return;
    }
    _signInCheckedAt = now;
    try {
      // If the server refuses it, see [_refused].
      if (await reloadAccount().timeout(_endTimeout) != null) {
        await _loadMailAddresses();
      }
    } on UnexpectedResponseException catch (error) {
      _logger.info('The sign-in was not accepted. ${error.status}');
    } catch (error) {
      // Offline, for example.
      _signInCheckedAt = null;
      _logger.fine('Unable to check the sign-in. ${error.runtimeType}');
    }
  }

  /// The server refused the key of [request].
  @NonNls
  void _refused(http.BaseRequest request) {
    final key = _storedToken?.authToken;
    if (key != null && request.headers['authorization'] == 'Bearer $key') {
      unawaited(_askWhetherLost(key));
    }
  }

  /// By the key. Only one which failed is asked again.
  final _askedWhetherLost = <String, Future<bool>>{};

  /// Asks why the server doesn't accept [key] any more. If this device was
  /// reported as lost, it does what [onLost] says and signs out. Returns whether
  /// there is nothing left to ask.
  Future<bool> _askWhetherLost(String key) =>
      _askedWhetherLost[key] ??= (() async {
        final isAnswered = await _doAskWhetherLost(key);
        if (!isAnswered) {
          _askedWhetherLost.remove(key)?.ignore();
        }
        return isAnswered;
      })();

  Future<bool> _doAskWhetherLost(String key) async {
    try {
      final client = await _clientWithKey(key);
      final response = await client.userDeviceEndedGet().timeout(_endTimeout);
      if (response case UserDeviceEndedGetResponse200(
        body: DeviceEnded(isLost: true),
      )) {
        _logger.info('This device was reported as lost.');
        final onLost = this.onLost;
        if (onLost == null) {
          // Keeps the key for the one which can lock.
          return false;
        }
        await onLost();
        await _signOut(onlyKey: key);
        if (_storedToken == null) {
          await forgetLastEmail();
        }
      }
      return true;
    } on UnexpectedResponseException catch (error) {
      _logger.info('Unable to ask about the sign-in. ${error.status}');
      // A server which doesn't know that.
      return error.status == OpenApiHttpStatus.notFound;
    } catch (error) {
      _logger.warning('Unable to ask about the sign-in. ${error.runtimeType}');
      return false;
    }
  }

  /// For [hasOwnMailAddress]. They change so rarely that once is enough.
  Future<void> _loadMailAddresses() async {
    if (_mailboxList._subject.valueOrNull?.mailboxes == null) {
      await _reload(mailboxes: true);
      if (hasOwnMailAddress) {
        notifyListeners();
      }
    }
  }

  /// Whoever is signed in stays [TokenStatus.confirmed] while signing in again.
  TokenStatus get tokenStatus => _storedToken != null
      ? TokenStatus.confirmed
      : _pendingToken != null || _codes.waiting != null
      ? TokenStatus.created
      : TokenStatus.none;

  /// Where the last email went, if nobody signed in with it yet. Not always
  /// known after a restart. Personal data, must never be logged.
  String? get pendingEmail => _codes.waiting?.email ?? _pendingEmail;

  /// The code which can be typed. Null if there is none, or if the server only
  /// sends links, see [checkConfirmed].
  WaitingCloudCode? get waitingCode => _codes.waiting;

  /// Another object after each new sign-in. Only compare it.
  Object? get signInMarker => _storedToken;

  /// When the last email was sent.
  DateTime? get tokenCreatedAt =>
      _codes.waiting?.sentAt ?? (_pendingToken ?? _storedToken)?.createdAt;

  Future<BiometricStorageFile> _getStorageFile([
    @NonNls String name = 'AuthPassCloud',
  ]) async {
    return await BiometricStorage().getStorage(
      nonNls('${env.storageNamespace ?? ''}$name'),
      options: StorageFileInitOptions(authenticationRequired: false),
    );
  }

  /// Not in the file with the key, which goes away when somebody signs out.
  Future<BiometricStorageFile> _getLastEmailFile() =>
      _getStorageFile('AuthPassCloudAddress'); // NON-NLS

  @NonNls
  static const _pendingKey = 'pending';

  /// Versions which don't know [_pendingKey] only see the key which works.
  Future<void> _write(_StoredToken? token, _StoredToken? pending) async {
    final f = await _getStorageFile();
    final main = token ?? pending;
    if (main == null) {
      await f.delete();
      return;
    }
    await f.write(
      json.encode({
        ...main.toJson(),
        if (token != null && pending != null) ...{
          _pendingKey: pending.toJson(),
        },
      }),
    );
  }

  /// With [onlyKey], does nothing if somebody signed in with another one.
  Future<void> _signOut({String? onlyKey}) async {
    await _tokenLock.synchronized(() async {
      if (onlyKey != null && _storedToken?.authToken != onlyKey) {
        return;
      }
      // If this fails, the user stays signed in and can try again.
      await _write(null, null);
      final before = _storedToken;
      _storedToken = null;
      _forgetPending();
      await _codes.giveUp();
      _account = null;
      _client = null;
      _forgetMail();
      notifyListeners();
      if (before != null) {
        _endLater(before);
      }
    });
  }

  /// Has the server sign out the device with the key of [token], which nobody
  /// needs here any more. Doesn't wait for that, as it also works later.
  void _endLater(_StoredToken token) {
    _endedKeys.add(token.authToken);
    unawaited(_endSignIns());
  }

  static const _endAgainAfter = Duration(minutes: 15);

  /// Tells the server about each of [_endedKeys]. Without a connection it tries
  /// again later, also after a restart.
  Future<void> _endSignIns() => _endedKeysLock.synchronized(() async {
    _endAgain?.cancel();
    await _loadEndedKeys();
    if (_endedKeys.isEmpty) {
      return;
    }
    await _storeEndedKeys();
    for (final key in _endedKeys.toList()) {
      if (_isDisposed) {
        return;
      }
      if (await _endSignIn(key)) {
        _endedKeys.remove(key);
        await _storeEndedKeys();
      }
    }
    if (_endedKeys.isNotEmpty && !_isDisposed) {
      _endAgain = Timer(_endAgainAfter, _endSignIns);
    }
  });

  /// Whether the server doesn't accept [key] any more.
  Future<bool> _endSignIn(String key) async {
    try {
      final client = await _clientWithKey(key);
      await client
          .userDeviceSignoutPost(const DeviceSignOutRequest())
          .requireSuccess()
          .timeout(_endTimeout);
      return true;
    } on UnexpectedResponseException catch (error) {
      _logger.info('Unable to end a sign-in. ${error.status}');
      if (error.status == OpenApiHttpStatus.unauthorized) {
        // Somebody can sign out before AuthPass knows that this device was
        // reported as lost.
        return await _askWhetherLost(key);
      }
      // A server which can't do that.
      return error.status == OpenApiHttpStatus.notFound;
    } catch (error) {
      _logger.info('Unable to end a sign-in. ${error.runtimeType}');
      return false;
    }
  }

  static const _endTimeout = Duration(seconds: 30);

  Future<BiometricStorageFile> _getEndedKeysFile() =>
      _getStorageFile('AuthPassCloudEnded'); // NON-NLS

  /// Only with [_endedKeysLock].
  Future<void> _loadEndedKeys() async {
    if (_knowsEndedKeys) {
      return;
    }
    _knowsEndedKeys = true;
    if (AuthPassPlatform.isWeb) {
      return;
    }
    try {
      final stored = await (await _getEndedKeysFile()).read();
      if (stored != null) {
        _endedKeys.addAll((json.decode(stored) as List).cast<String>());
      }
    } catch (error) {
      // Without the message, which can have the keys.
      _logger.warning('Unable to load ended sign-ins. ${error.runtimeType}');
    }
  }

  /// Only with [_endedKeysLock].
  Future<void> _storeEndedKeys() async {
    if (AuthPassPlatform.isWeb) {
      // Others can use the same browser, and its storage isn't encrypted.
      return;
    }
    try {
      final file = await _getEndedKeysFile();
      if (_endedKeys.isEmpty) {
        await file.delete();
      } else {
        await file.write(json.encode(_endedKeys.toList()));
      }
    } catch (error) {
      _logger.warning('Unable to store ended sign-ins. ${error.runtimeType}');
    }
  }

  void _forgetPending() {
    _pendingToken = null;
    _pendingEmail = null;
    _earlierTokens.clear();
  }

  /// Without the storage, signing in still works until AuthPass is closed.
  /// Returns whether it was stored.
  Future<bool> _tryWrite(_StoredToken? token, _StoredToken? pending) async {
    try {
      await _write(token, pending);
      return true;
    } catch (error, stackTrace) {
      _logger.warning(
        'Unable to store the sign-in. ${error.runtimeType}',
        null,
        stackTrace,
      );
      return false;
    }
  }

  /// Signs in with [pending], unless somebody gave it up or signed out
  /// meanwhile.
  Future<bool> _confirm(_StoredToken pending) async {
    return await _tokenLock.synchronized(() async {
      if (!identical(pending, _pendingToken) &&
          !_earlierTokens.contains(pending)) {
        return false;
      }
      final token = _StoredToken(
        authToken: pending.authToken,
        isConfirmed: true,
        createdAt: pending.createdAt,
      );
      await _signedIn(token, _pendingEmail);
      return true;
    });
  }

  /// Uses [token] from now on. Only with [_tokenLock].
  Future<void> _signedIn(_StoredToken token, String? email) async {
    final before = _storedToken;
    _storedToken = token;
    _forgetPending();
    _account = null;
    if (_client case final client?) {
      _useToken(client, token);
    }
    if (before != null) {
      // It can be another account.
      _forgetMail();
    } else {
      _messageListReload();
    }
    // If this fails, a link is still stored, so the next start can use it.
    final isStored = await _tryWrite(token, null);
    // Or else the next start still needs the one from before.
    if (isStored && before != null) {
      _endLater(before);
    }
    notifyListeners();
    unawaited(_reload(mailboxes: true, status: true));
    if (email != null) {
      unawaited(_rememberEmail(email));
    } else {
      // AuthPass was closed meanwhile. This remembers it, too.
      loadAccountEmail().ignore();
    }
  }

  static void _useToken(AuthPassCloudClient client, _StoredToken token) =>
      _useKey(client, token.authToken);

  static void _useKey(AuthPassCloudClient client, String key) =>
      SecuritySchemes.authToken.setForClient(
        client,
        SecuritySchemeHttpData(bearerToken: key),
      );

  /// For a request which isn't from whoever is signed in.
  Future<AuthPassCloudClient> _clientWithKey(String key) async {
    final client = await _createClient();
    _useKey(client, key);
    return client;
  }

  Future<_StoredToken?> _loadToken() async {
    if (_storedToken != null || _pendingToken != null) {
      return _storedToken;
    }
    return await _tokenLock.synchronized(() async {
      if (_storedToken != null || _pendingToken != null) {
        return _storedToken;
      }
      _logger.finest('Loading token.');
      await _codes.load();
      try {
        final f = await _getStorageFile();
        final str = await f.read();
        if (str == null) {
          if (_codes.waiting != null) {
            unawaited(Future<void>.microtask(notifyListeners));
          }
          return null;
        }
        final stored = json.decode(str) as Map<String, dynamic>;
        final token = _StoredToken.fromJson(stored);
        if (token.isConfirmed) {
          _storedToken = token;
          _pendingToken = _parsePending(stored[_pendingKey]);
        } else {
          _pendingToken = token;
        }
      } on AuthException catch (e, stackTrace) {
        _storedToken = null;
        _logger.warning(
          'Unable to load token, due to (known) error'
          ' from secure storage. ignoring.',
          e,
          stackTrace,
        );
      } on PlatformException catch (e, stackTrace) {
        _logger.severe('Unable to load cloud storage token', e, stackTrace);
        rethrow;
      } on FormatException catch (_, stackTrace) {
        _storedToken = null;
        // The exception quotes its input, which contains the auth token.
        _logger.warning(
          'Stored token is malformed. Ignoring stored token.',
          null,
          stackTrace,
        );
      } catch (e, stackTrace) {
        _storedToken = null;
        _logger.warning(
          'Error while loading token. Ignoring stored token.',
          e,
          stackTrace,
        );
      }
      _logger.finest('loaded. $tokenStatus --- $_storedToken');
      unawaited(Future<void>.microtask(() => notifyListeners()));
      return _storedToken;
    });
  }

  /// Whoever is signed in stays so, whatever is wrong with this.
  static _StoredToken? _parsePending(Object? json) {
    if (json is! Map<String, dynamic>) {
      return null;
    }
    try {
      return _StoredToken.fromJson(json);
    } catch (error) {
      _logger.warning('Ignoring a malformed link. ${error.runtimeType}');
      return null;
    }
  }

  @NonNls
  static String getUserAgent(AppInfo ai) =>
      '${ai.appName}/${ai.versionLabel} '
      '(${AuthPassPlatform.operatingSystem}) [${ai.packageName}]';

  static http.Client getUserAgentClient(AppInfo ai) =>
      UserAgentClient(nonNls(getUserAgent(ai)), http.Client());

  /// The locale of the system until AuthPass knows its own.
  String get _languageTag =>
      language?.call() ?? PlatformDispatcher.instance.locale.toLanguageTag();

  /// Without a key.
  Future<AuthPassCloudClient> _createClient() async {
    final ai = await env.getAppInfo();
    final sender = _requestSender ??= HttpRequestSender(
      clientCreator: () => _CloudClient(
        getUserAgentClient(ai),
        language: () => _languageTag,
        onRefused: _refused,
      ),
    );
    return AuthPassCloudClient(
      Uri.parse(featureFlags.authpassCloudUri!),
      sender,
    );
  }

  Future<AuthPassCloudClient> _getClient() async {
    return _client ??= await (() async {
      final client = await _createClient();
      final token = await _loadToken();
      if (token != null) {
        _useToken(client, token);
      }
      return client;
    })();
  }

  /// Sends an email with a code and a link to [email], see [signInWithCode].
  /// Whoever is signed in stays so until then. Asking again for the same address
  /// sends the same code. Throws an [EmailRefusedException] if AuthPass Cloud
  /// doesn't send it.
  Future<void> authenticate(String email) async {
    final client = await _getClient();
    try {
      if (!await _requestCode(client, email)) {
        await _requestLink(client, email);
      }
    } on UnexpectedResponseException catch (error) {
      if (await _refusalOf(error.response) case final refusal?) {
        throw refusal;
      }
      rethrow;
    }
  }

  /// Returns false if the server doesn't know codes.
  Future<bool> _requestCode(AuthPassCloudClient client, String email) async {
    final SignInStarted started;
    try {
      started = switch (await client.userSigninPost(
        SignInRequest(email: email, secret: _codes.secretBefore),
      )) {
        UserSigninPostResponse200(:final body) => body,
        UserSigninPostResponse400() => throw const EmailRefusedException(
          EmailRefusal.invalid,
        ),
        UserSigninPostResponse429(:final body) => throw EmailRefusedException(
          EmailRefusal.tooMany,
          nextAt: body.nextAt,
        ),
      };
    } on UnexpectedResponseException catch (error) {
      if (error.status == OpenApiHttpStatus.notFound) {
        return false;
      }
      rethrow;
    }
    await _tokenLock.synchronized(() async {
      final now = clock.now().toUtc();
      await _codes.wait(
        WaitingCloudCode(
          secret: started.secret,
          linkId: started.linkId,
          length: started.codeLength,
          sentAt: now,
          expiresAt: now.add(Duration(seconds: started.expiresInSeconds)),
          email: email,
        ),
      );
      if (_pendingToken != null) {
        _forgetPending();
        await _tryWrite(_storedToken, null);
      }
      notifyListeners();
    });
    return true;
  }

  /// Signs in with the [code] from the last email. Throws a
  /// [CloudCodeRefusedException] if AuthPass Cloud doesn't take it. If the
  /// account was deleted, nobody is signed in yet, and it returns what is left
  /// of it, see [takeBack] and [eraseDeleted].
  Future<DeletedCloudAccount?> signInWithCode(String code) async {
    await _loadToken();
    final waiting = _codes.waiting;
    if (waiting == null) {
      throw const CloudCodeRefusedException(CloudCodeRefusal.ended);
    }
    final client = await _createClient();
    final response = await client.userSigninCodePost(
      SignInCode(secret: waiting.secret, code: code, asksAboutDeleted: true),
    );
    switch (response) {
      case UserSigninCodePostResponse200(:final body):
        final token = _StoredToken(
          authToken: body.authToken,
          isConfirmed: true,
          // See [tokenCreatedAt].
          createdAt: waiting.sentAt,
        );
        final deleted = switch (body.deletedAccount) {
          final account? => DeletedCloudAccount(
            key: body.authToken,
            signedInAt: waiting.sentAt,
            email: waiting.email,
            erasedAt: account.erasedAt,
            vaults: account.vaultCount,
            mailAddresses: account.mailboxCount,
          ),
          null => null,
        };
        await _tokenLock.synchronized(() async {
          if (_codes.waiting?.linkId != waiting.linkId) {
            // Somebody gave it up meanwhile.
            _endLater(token);
            throw const CloudCodeRefusedException(CloudCodeRefusal.ended);
          }
          await _codes.use(waiting);
          if (deleted == null) {
            await _signedIn(token, waiting.email);
          } else {
            // Nobody waits for the code any more.
            notifyListeners();
          }
        });
        return deleted;
      case UserSigninCodePostResponse403(:final body):
        final reason = switch (body.reason) {
          SignInRefusedReason.wrongCode => CloudCodeRefusal.wrong,
          SignInRefusedReason.expired => CloudCodeRefusal.expired,
          SignInRefusedReason.ended => CloudCodeRefusal.ended,
        };
        if (reason != CloudCodeRefusal.wrong) {
          await _codes.end(waiting);
          notifyListeners();
        }
        throw CloudCodeRefusedException(reason, triesLeft: body.triesLeft);
    }
  }

  /// Takes a deleted account back, and signs in to it. Whoever is signed in stays
  /// so until then. Throws a [CloudAccountGoneException] if it is too late.
  Future<void> takeBack(DeletedCloudAccount account) async {
    final client = await _clientWithKey(account.key);
    _requireThere(await client.userAccountRestorePost());
    await _tokenLock.synchronized(
      () => _signedIn(
        _StoredToken(
          authToken: account.key,
          isConfirmed: true,
          createdAt: account.signedInAt,
        ),
        account.email,
      ),
    );
  }

  /// Erases a deleted account for good, so that its address can start anew.
  /// Throws a [CloudAccountGoneException] if there is nothing to erase.
  Future<void> eraseDeleted(DeletedCloudAccount account) async {
    final client = await _clientWithKey(account.key);
    _requireThere(await client.userAccountErasePost());
  }

  static void _requireThere(OpenApiResponse response) {
    if (response.status == OpenApiHttpStatus.unauthorized) {
      throw const CloudAccountGoneException();
    }
  }

  /// What a link from an email is to this device.
  Future<CloudSignInLinkState> stateOfLink(CloudSignInLink link) async {
    await _loadToken();
    final state = _codes.stateOf(link);
    return state == CloudSignInLinkState.used && _storedToken == null
        // Signed out since.
        ? CloudSignInLinkState.older
        : state;
  }

  /// A page which waits for a link gets it with [handler], which returns whether
  /// it took it.
  void addLinkHandler(bool Function(CloudSignInLink link) handler) =>
      _linkHandlers.add(handler);

  void removeLinkHandler(bool Function(CloudSignInLink link) handler) =>
      _linkHandlers.remove(handler);

  /// Whether a page took the link.
  bool handOver(CloudSignInLink link) =>
      _linkHandlers.reversed.toList().any((handler) => handler(link));

  /// For a server which only sends links, see [checkConfirmed].
  Future<void> _requestLink(AuthPassCloudClient client, String email) async {
    final response = switch (await client.userRegisterPost(
      RegisterRequest(email: email),
    )) {
      UserRegisterPostResponse200(:final body) => body,
      UserRegisterPostResponse400() => throw const EmailRefusedException(
        EmailRefusal.invalid,
      ),
      UserRegisterPostResponse429(:final body) => throw EmailRefusedException(
        EmailRefusal.tooMany,
        nextAt: body.nextAt,
      ),
    };
    await _tokenLock.synchronized(() async {
      final before = _pendingToken;
      if (_pendingEmail != email) {
        // Whoever opens the link of another address must not decide who is
        // signed in here.
        _earlierTokens.clear();
      } else if (before != null) {
        _earlierTokens.add(before);
        if (_earlierTokens.length > _maxEarlierTokens) {
          _earlierTokens.removeAt(0);
        }
      }
      _pendingEmail = email;
      await _codes.giveUp();
      final pending = _pendingToken = _StoredToken(
        authToken: response.authToken,
        isConfirmed: false,
        createdAt: null,
      );
      await _tryWrite(_storedToken, pending);
      notifyListeners();
    });
  }

  static const _maxEarlierTokens = 2;

  @NonNls
  static Future<EmailRefusedException?> _refusalOf(
    OpenApiClientResponse response,
  ) async {
    final String text;
    final Object? body;
    try {
      text = await response.responseBodyString();
      body = text.isEmpty ? null : json.decode(text);
    } on FormatException {
      // Whatever is between here and the server can refuse a request, too, but
      // with a page.
      return null;
    }
    return switch ((response.status, body)) {
      (403, Map()) => const EmailRefusedException(EmailRefusal.notWanted),
      _ => null,
    };
  }

  /// Email address of the signed in user, or null if nobody is signed in.
  /// Personal data, must never be logged.
  Future<String?> loadAccountEmail() async => (await loadAccount())?.email;

  /// The account of the signed in user, or null if nobody is signed in.
  Future<CloudAccount?> loadAccount() async {
    final token = await _loadToken();
    if (token == null) {
      return null;
    }
    return _account ?? await reloadAccount();
  }

  /// What is known about the account so far.
  CloudAccount? get account => _account;

  /// Like [loadAccount], but asks the server again, as another device can have
  /// changed something.
  Future<CloudAccount?> reloadAccount() async {
    final token = await _loadToken();
    if (token == null) {
      return null;
    }
    final client = await _getClient();
    final changes = _accountChanges;
    final user = await client.userGet().requireSuccess();
    if (changes != _accountChanges) {
      // The answer can be from before that.
      return _account;
    }
    return _useAccount(user, token);
  }

  /// Counts what this device changed about the account.
  int _accountChanges = 0;

  /// Null if somebody signed out meanwhile.
  CloudAccount? _useAccount(UserInfo user, _StoredToken? token) {
    if (user.emails.isEmpty || token == null || token != _storedToken) {
      return null;
    }
    final account = _account = CloudAccount(
      id: user.id?.encodeToString(),
      addresses: [
        for (final email in user.emails) ...[email.address],
      ],
      addressChange: user.emailChange,
      deletion: user.deletion,
    );
    final email = account.addresses.first;
    unawaited(_rememberEmail(email));
    if (account.id case final id?) {
      unawaited(vaultAccounts.updateEmail(id, email));
    }
    // Whoever asked without a connection can show it now.
    notifyListeners();
    return account;
  }

  /// Whether AuthPass Cloud itself gets the mail for the address of the account.
  /// Then nobody can read the code for signing in without being signed in. Only
  /// known once the mail addresses are there.
  bool get hasOwnMailAddress {
    final domain = _account?.addresses.first.split('@').last; // NON-NLS
    return domain != null &&
        (_mailboxList._subject.valueOrNull?.mailboxes ?? const []).any(
          (mailbox) => mailbox.address.split('@').last == domain, // NON-NLS
        );
  }

  /// Sends a code to the address of the account. With the one from [before], the
  /// same is sent again if it still counts. Throws an [EmailRefusedException] if
  /// AuthPass Cloud doesn't send it.
  Future<CloudAccountCode> sendAccountCode(
    AccountCodeRequestPurpose purpose, {
    CloudAccountCode? before,
  }) async {
    final client = await _getClient();
    return switch (await client.userCodePost(
      AccountCodeRequest(purpose: purpose, secret: before?.secret),
    )) {
      UserCodePostResponse200(:final body) => _codeOf(body),
      UserCodePostResponse429(:final body) => throw EmailRefusedException(
        EmailRefusal.tooMany,
        nextAt: body.nextAt,
      ),
    };
  }

  /// Like [sendAccountCode], but to the address which the account should get.
  Future<CloudAccountCode> sendNewAddressCode(
    String email, {
    CloudAccountCode? before,
  }) async {
    final client = await _getClient();
    return switch (await client.userEmailChangePost(
      EmailChangeRequest(email: email, secret: before?.secret),
    )) {
      UserEmailChangePostResponse200(:final body) => _codeOf(body),
      UserEmailChangePostResponse400() => throw const EmailRefusedException(
        EmailRefusal.invalid,
      ),
      UserEmailChangePostResponse403(:final body) =>
        throw EmailRefusedException(switch (body.reason) {
          EmailAddressRefusedReason.ownAddress => EmailRefusal.ownAddress,
          EmailAddressRefusedReason.currentAddress =>
            EmailRefusal.currentAddress,
        }),
      UserEmailChangePostResponse429(:final body) =>
        throw EmailRefusedException(
          EmailRefusal.tooMany,
          nextAt: body.nextAt,
        ),
    };
  }

  static CloudAccountCode _codeOf(AccountCodeSent sent) => CloudAccountCode(
    secret: sent.secret,
    length: sent.codeLength,
    expiresAt: clock.now().add(Duration(seconds: sent.expiresInSeconds)),
  );

  /// Gives the account another address, with the codes from [sendNewAddressCode]
  /// and [sendAccountCode]. Without the one from the [current] address, it
  /// changes after some days, see [CloudAccount.addressChange]. Throws a
  /// [CloudAccountRefusedException] if AuthPass Cloud doesn't do it.
  Future<CloudAccount?> changeAddress({
    required TypedCloudCode newAddress,
    TypedCloudCode? current,
  }) async {
    final client = await _getClient();
    final token = _storedToken;
    final response = await client.userEmailChangeConfirmPost(
      EmailChangeCodes(
        secret: newAddress.sent.secret,
        code: newAddress.code,
        currentSecret: current?.sent.secret,
        currentCode: current?.code,
      ),
    );
    switch (response) {
      case UserEmailChangeConfirmPostResponse200(:final body):
        _accountChanges++;
        return _useAccount(body, token);
      case UserEmailChangeConfirmPostResponse403(:final body):
        throw CloudAccountRefusedException(
          switch (body.reason) {
            EmailChangeRefusedReason.wrongCode => CloudAccountRefusal.wrongCode,
            EmailChangeRefusedReason.expired => CloudAccountRefusal.expired,
            EmailChangeRefusedReason.ended => CloudAccountRefusal.ended,
            EmailChangeRefusedReason.deviceWithoutCode =>
              CloudAccountRefusal.deviceWithoutCode,
            EmailChangeRefusedReason.addressInUse =>
              CloudAccountRefusal.addressInUse,
          },
          isCurrentAddress: body.isCurrentAddress,
          triesLeft: body.triesLeft,
        );
    }
  }

  /// Stops [CloudAccount.addressChange]. Returns the account after that, as it
  /// can be too late.
  Future<CloudAccount?> keepAddress() async {
    final client = await _getClient();
    await client.userEmailChangeCancelPost().requireSuccess();
    _accountChanges++;
    return await reloadAccount();
  }

  /// Deletes the account with a [code] from [sendAccountCode]. Every device is
  /// signed out then, this one too. Until the time it returns, whoever signs in
  /// can take the account back.
  ///
  /// Without the code it returns null and waits for some days first, see
  /// [CloudAccount.deletion]. Throws a [CloudAccountRefusedException] or an
  /// [EmailRefusedException] if AuthPass Cloud doesn't do it.
  Future<DateTime?> deleteAccount({TypedCloudCode? code}) async {
    final client = await _getClient();
    final token = _storedToken;
    final response = await client.userAccountDeletePost(
      AccountDeletionRequest(secret: code?.sent.secret, code: code?.code),
    );
    switch (response) {
      case UserAccountDeletePostResponse200(:final body):
        _accountChanges++;
        if (!body.isClosed) {
          await _setWaiting(body, token);
          return null;
        }
        try {
          if (token != null && token == _storedToken) {
            await forgetLastEmail();
          }
          await _signOut(onlyKey: token?.authToken);
        } catch (error) {
          // The next request finds out that nobody is signed in.
          _logger.warning('Unable to forget the sign-in. ${error.runtimeType}');
        }
        return body.erasedAt;
      case UserAccountDeletePostResponse403(:final body):
        throw CloudAccountRefusedException(
          switch (body.reason) {
            AccountDeletionRefusedReason.wrongCode =>
              CloudAccountRefusal.wrongCode,
            AccountDeletionRefusedReason.expired => CloudAccountRefusal.expired,
            AccountDeletionRefusedReason.ended => CloudAccountRefusal.ended,
            AccountDeletionRefusedReason.deviceWithoutCode =>
              CloudAccountRefusal.deviceWithoutCode,
          },
          isCurrentAddress: true,
          triesLeft: body.triesLeft,
        );
      case UserAccountDeletePostResponse429(:final body):
        throw EmailRefusedException(EmailRefusal.tooMany, nextAt: body.nextAt);
    }
  }

  /// Asks for the account, which has a deletion now. If that fails, the answer
  /// says enough about it.
  Future<void> _setWaiting(
    AccountDeletionStarted started,
    _StoredToken? token,
  ) async {
    try {
      await reloadAccount();
      return;
    } catch (error) {
      _logger.info('Unable to load the account. ${error.runtimeType}');
    }
    final account = _account;
    if (account != null && token == _storedToken) {
      _account = CloudAccount(
        id: account.id,
        addresses: account.addresses,
        addressChange: account.addressChange,
        deletion: AccountDeletion(
          requestedAt: clock.now().toUtc(),
          closesAt: started.closesAt,
          system: AccountDeletionSystem.unknown,
          isCurrentDevice: true,
        ),
      );
      notifyListeners();
    }
  }

  /// Stops [CloudAccount.deletion]. Returns the account after that. Throws a
  /// [CloudAccountGoneException] and signs out if the server doesn't know this
  /// device any more, probably because the account is closed already.
  Future<CloudAccount?> keepAccount() async {
    final client = await _getClient();
    final token = _storedToken;
    try {
      await client.userAccountDeleteCancelPost().requireSuccess();
    } on UnexpectedResponseException catch (error) {
      if (error.status != OpenApiHttpStatus.unauthorized) {
        rethrow;
      }
      await _signOut(onlyKey: token?.authToken);
      throw const CloudAccountGoneException();
    }
    _accountChanges++;
    return await reloadAccount();
  }

  /// The address which somebody signed in with last, also after signing out.
  /// Null if there is none. Personal data, must never be logged.
  Future<String?> loadLastEmail() =>
      _lastEmailLock.synchronized(_readLastEmail);

  /// Only with [_lastEmailLock].
  Future<String?> _readLastEmail() async {
    if (!_knowsLastEmail && !AuthPassPlatform.isWeb) {
      try {
        _lastEmail = await (await _getLastEmailFile()).read();
        _knowsLastEmail = true;
      } catch (error) {
        // Then somebody types it.
        _logger.warning('Unable to load the address. ${error.runtimeType}');
      }
    }
    return _lastEmail;
  }

  Future<void> _rememberEmail(String email) =>
      _lastEmailLock.synchronized(() async {
        if (await _readLastEmail() != email) {
          await _writeLastEmail(email);
        }
      });

  /// For an account which was probably deleted.
  Future<void> forgetLastEmail() => _lastEmailLock.synchronized(() async {
    if (await _readLastEmail() case final email?) {
      await vaultAccounts.forgetEmail(email);
    }
    await _writeLastEmail(null);
  });

  /// Only with [_lastEmailLock].
  Future<void> _writeLastEmail(String? email) async {
    _lastEmail = email;
    _knowsLastEmail = true;
    if (AuthPassPlatform.isWeb) {
      // Others can use the same browser, and its storage isn't encrypted.
      return;
    }
    try {
      final file = await _getLastEmailFile();
      if (email == null) {
        await file.delete();
      } else {
        await file.write(email);
      }
    } catch (error) {
      _logger.warning('Unable to store the address. ${error.runtimeType}');
    }
  }

  /// Loads the mail addresses and how much mail is new. If that fails, the ones
  /// from before stay.
  Future<void> refreshAccount() => _reload(mailboxes: true, status: true);

  /// Whether the link of an email was opened. Then this is signed in with its
  /// address. Only for a server which doesn't know codes, as otherwise the link
  /// leads to [signInWithCode].
  Future<bool> checkConfirmed() async {
    await _loadToken();
    final pending = _pendingToken;
    if (pending == null) {
      return _storedToken != null;
    }
    for (final token in [pending, ..._earlierTokens]) {
      final client = await _clientWithKey(token.authToken);
      final response = await client.emailStatusGet().requireSuccess();
      if (response.status == EmailStatusGetResponseBody200Status.confirmed) {
        return await _confirm(token);
      }
    }
    return false;
  }

  /// Forgets the emails which were sent. Whoever was signed in stays so.
  Future<void> cancelSignIn() => _tokenLock.synchronized(() async {
    if (_codes.waiting != null) {
      await _codes.giveUp();
      notifyListeners();
    }
    if (_pendingToken != null) {
      _forgetPending();
      await _tryWrite(_storedToken, null);
      notifyListeners();
    }
  });

  Future<String?> createMailbox({
    String label = CharConstants.empty,
    String entryUuid = CharConstants.empty,
  }) async {
    final client = await _getClient();
    final ret = await client
        .mailboxCreatePost(
          MailboxCreatePostSchema(
            label: label,
            entryUuid: entryUuid,
          ),
        )
        .requireSuccess();
    unawaited(_reload(mailboxes: true));
    return ret.address;
  }

  Future<void> deleteMailbox(Mailbox mailbox) async {
    final client = await _getClient();
    await client
        .mailboxUpdate(
          MailboxUpdateSchema(isDeleted: true),
          mailboxAddress: mailbox.address,
        )
        .requireSuccess();
    // The server deletes the mail to it, too.
    _changeMessages(
      (messages) => messages.where(
        (message) => message.mailboxEntryUuid != mailbox.id,
      ),
    );
    await _reload(mailboxes: true, status: true);
  }

  Future<void> updateMailbox(Mailbox mailbox, {bool? isDisabled}) async {
    final client = await _getClient();
    await client
        .mailboxUpdate(
          MailboxUpdateSchema(isDisabled: isDisabled),
          mailboxAddress: mailbox.address,
        )
        .requireSuccess();
    await _reload(mailboxes: true);
  }

  /// Loads the next page.
  Future<EmailMessageList> loadMessageListMore() => _messageListMore.joinRun(
    () => _fetchMessageList((pagesMoved) async {
      final old = _messageList.value;
      if (!old.hasMore) {
        return old;
      }
      var list = pagesMoved ? const EmailMessageList.empty() : old;
      final authToken = (await _loadToken())?.authToken;
      do {
        final page = await _loadPage(list.nextPageToken);
        list = list.followedBy(page);
      } while (list.hasMore && list.messages.length <= old.messages.length);
      return _loaded(list, authToken);
    }),
  );

  /// Loads everything again which was there. That also finds out what was
  /// deleted on other devices.
  Future<EmailMessageList> reloadMessageList() async {
    final list = await _fetchMessageList((_) async {
      final wanted = _messageList.value.messages.length;
      final authToken = (await _loadToken())?.authToken;
      var list = await _loadPage(null);
      while (list.hasMore && list.messages.length < wanted) {
        list = list.followedBy(await _loadPage(list.nextPageToken));
      }
      return _loaded(list, authToken);
    });
    await _reload(mailboxes: true, status: true);
    return list;
  }

  /// Runs [fetch] after all others. It gets whether the pages moved before.
  Future<EmailMessageList> _fetchMessageList(
    Future<EmailMessageList> Function(bool pagesMoved) fetch,
  ) {
    final result = _messageListIdle.then((_) async {
      final pagesMoved = _pagesMoved;
      // They can move again while this is loading.
      _pagesMoved = false;
      _changedMail.clear();
      try {
        return await fetch(pagesMoved);
      } catch (_) {
        _pagesMoved = _pagesMoved || pagesMoved;
        rethrow;
      }
    });
    _messageListIdle = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Looks for new mail, and keeps the pages which are loaded already.
  Future<EmailMessageList> refreshMessageList() => _messageListRefresh.joinRun(
    () => _fetchMessageList((pagesMoved) async {
      final authToken = (await _loadToken())?.authToken;
      final newest = await _loadPage(null);
      final old = _messageList.value;
      final list = _loaded(old.refreshedWith(newest), authToken);
      if (list.nextPageToken != newest.nextPageToken) {
        _pagesMoved = _pagesMoved || pagesMoved;
      }
      final known = {for (final message in old.messages) message.id};
      final isNew = list.messages.any(
        (message) => !known.contains(message.id),
      );
      if (isNew || list.unread != old.unread) {
        unawaited(
          _reload(mailboxes: _hasUnknownAddress(list), status: true),
        );
      }
      return list;
    }),
  );

  /// Whether some mail is for an address which was made on another device.
  bool _hasUnknownAddress(EmailMessageList list) {
    final mailboxes = _mailboxList._subject.valueOrNull?.mailboxes;
    if (mailboxes == null) {
      // They are loading, or nobody needs them yet.
      return false;
    }
    final known = {for (final mailbox in mailboxes) mailbox.id};
    return list.messages.any(
      (message) => !known.contains(message.mailboxEntryUuid),
    );
  }

  Future<EmailMessageList> _loadPage(String? pageToken) async {
    final client = await _getClient();
    final page = await client
        .mailboxListGet(pageToken: pageToken)
        .requireSuccess();
    return EmailMessageList(
      messages: page.data
          .where((message) => !_hiddenMail.contains(message.id))
          .toList(),
      hasMore: page.page.nextPageToken != null,
      nextPageToken: page.page.nextPageToken,
    );
  }

  EmailMessageList _loaded(EmailMessageList list, String? authToken) {
    if (authToken != _storedToken?.authToken) {
      // Signed out meanwhile.
      return const EmailMessageList.empty();
    }
    // Something can have been deleted, marked or brought back while this was
    // loading.
    var current = list.withMessages(
      list.messages
          .where((message) => !_hiddenMail.contains(message.id))
          .map((message) => _changedMail[message.id] ?? message),
    );
    for (final message in _changedMail.values) {
      if (!_hiddenMail.contains(message.id)) {
        current = current.withMessage(message);
      }
    }
    _messageList.add(current);
    return current;
  }

  void _changeMessages(
    Iterable<EmailMessage> Function(List<EmailMessage> messages) change,
  ) {
    final old = _messageList.value;
    final list = old.withMessages(change(old.messages));
    if (list.messages.length < old.messages.length) {
      _pagesMoved = true;
    }
    _messageList.add(list);
  }

  /// Loads again what a change on the server affects. That worked, even if this
  /// doesn't.
  Future<void> _reload({bool mailboxes = false, bool status = false}) async {
    if (tokenStatus != TokenStatus.confirmed) {
      // Signed out while a request was running.
      return;
    }
    try {
      await Future.wait([
        if (mailboxes) ...[
          _mailboxList.reload(),
        ],
        if (status) ...[
          _cloudStatus.reload(),
        ],
      ]);
    } catch (error, stackTrace) {
      _logger.warning('Unable to update the mail.', error, stackTrace);
    }
  }

  /// The next user must not see anything of the previous one.
  void _forgetMail() {
    _hiddenMail.clear();
    _changedMail.clear();
    _loadedMail.clear();
    _messageListReload();
    _mailboxList.reset(MailboxList.empty);
    _cloudStatus.reset(null);
  }

  void _messageListReload() {
    _messageList.add(const EmailMessageList.empty());
  }

  /// Loads the text of [message]. That doesn't mark it as read, see
  /// [markMail].
  Future<LoadedMail> loadMail(EmailMessage message) {
    if (message.size > _maxKeptSize) {
      return _loadMail(message);
    }
    final loaded = _loadedMail.remove(message.id) ?? _loadMail(message);
    // The one which was used last is at the end.
    _loadedMail[message.id] = loaded;
    if (_loadedMail.length > _maxLoadedMail) {
      _loadedMail.remove(_loadedMail.keys.first);
    }
    return loaded;
  }

  static const _maxLoadedMail = 20;

  /// Mail with large attachments would fill the memory.
  static const _maxKeptSize = 2 * 1024 * 1024;

  Future<LoadedMail> _loadMail(EmailMessage message) async {
    try {
      final client = await _getClient();
      final body = await client
          .mailboxMessageGet(messageId: message.id)
          .requireSuccess();
      return await readMail(body, subject: message.subject);
    } catch (_) {
      // The next one tries again.
      _loadedMail.remove(message.id)?.ignore();
      rethrow;
    }
  }

  Future<void> markMail(EmailMessage message, {required bool isRead}) async {
    final client = await _getClient();
    final token = _storedToken;
    if (isRead) {
      await client
          .mailboxMessageMarkRead(messageId: message.id)
          .requireSuccess();
    } else {
      await client
          .mailboxMessageMarkUnRead(messageId: message.id)
          .requireSuccess();
    }
    if (!identical(token, _storedToken)) {
      // Signed out meanwhile, or into another account.
      return;
    }
    _changedMail[message.id] = message.marked(isRead);
    _changeMessages(
      (messages) => messages.map(
        (other) => other.id == message.id ? other.marked(isRead) : other,
      ),
    );
    await _reload(status: true);
  }

  Future<void> forwardMail(EmailMessage message) async {
    final client = await _getClient();
    await client
        .mailboxMessageForward(
          MailboxMessageForwardSchema(),
          messageId: message.id,
        )
        .requireSuccess();
  }

  /// Takes [message] out of the list, until [deleteMail] or [restoreMail]. The
  /// server can't bring back what it deleted.
  void hideMail(EmailMessage message) {
    _hiddenMail.add(message.id);
    _changeMessages(
      (messages) => messages.where((other) => other.id != message.id),
    );
  }

  void restoreMail(EmailMessage message) {
    if (!_hiddenMail.remove(message.id)) {
      // Somebody signed out meanwhile.
      return;
    }
    _changedMail[message.id] = message;
    _messageList.add(
      // It was there before, so the older ones are not loaded.
      _messageList.value.withMessage(message, wasLoaded: true),
    );
  }

  /// Deletes what [hideMail] took out of the list.
  Future<void> deleteMail(EmailMessage message) async {
    if (!_hiddenMail.contains(message.id)) {
      // Somebody signed out meanwhile.
      return;
    }
    try {
      final client = await _getClient();
      await client.mailboxMessageDelete(messageId: message.id).requireSuccess();
      _pagesMoved = true;
    } catch (_) {
      restoreMail(message);
      rethrow;
    }
    await _reload(status: true);
  }

  bool _isDisposed = false;

  @override
  void dispose() {
    super.dispose();
    _isDisposed = true;
    _endAgain?.cancel();
    _logger.fine('Disposing AuthPassCloudBloc');
    _requestSender?.dispose();
  }

  /// Signs out this device, also at the server as soon as that answers.
  Future<void> clearToken() async {
    await _signOut();
  }
}

class EmailMessageList {
  const EmailMessageList({
    required this.messages,
    required this.hasMore,
    required this.nextPageToken,
  });
  const EmailMessageList.empty()
    : this(messages: const [], hasMore: true, nextPageToken: null);
  final List<EmailMessage> messages;
  final bool hasMore;
  final String? nextPageToken;

  int get unread => messages.where((message) => !message.isRead).length;

  EmailMessageList withMessages(Iterable<EmailMessage> messages) =>
      EmailMessageList(
        messages: messages.toList(),
        hasMore: hasMore,
        nextPageToken: nextPageToken,
      );

  /// This list with [message], unless its page is not loaded yet.
  EmailMessageList withMessage(
    EmailMessage message, {
    bool wasLoaded = false,
  }) {
    if (messages.any((other) => other.id == message.id)) {
      return this;
    }
    final after = messages.indexWhere(
      (other) => !other.createdAt.isAfter(message.createdAt),
    );
    if (after < 0 && hasMore && !wasLoaded) {
      return this;
    }
    return withMessages(
      messages.toList()..insert(after < 0 ? messages.length : after, message),
    );
  }

  EmailMessageList followedBy(EmailMessageList page) {
    final ids = {for (final message in messages) message.id};
    return page.withMessages([
      ...messages,
      ...page.messages.where((message) => !ids.contains(message.id)),
    ]);
  }

  /// This list with the page of the [newest] mail instead of what was there.
  EmailMessageList refreshedWith(EmailMessageList newest) {
    if (!newest.hasMore || newest.messages.isEmpty) {
      return newest;
    }
    final ids = {for (final message in newest.messages) message.id};
    final end = messages.indexWhere(
      (message) => message.id == newest.messages.last.id,
    );
    if (end < 0) {
      // Something may be missing between them.
      return newest;
    }
    return withMessages([
      ...newest.messages,
      ...messages.skip(end + 1).where((message) => !ids.contains(message.id)),
    ]);
  }
}

extension on EmailMessage {
  EmailMessage marked(bool isRead) => EmailMessage(
    id: id,
    subject: subject,
    sender: sender,
    mailboxEntryUuid: mailboxEntryUuid,
    createdAt: createdAt,
    size: size,
    isRead: isRead,
  );
}

class MailboxList {
  const MailboxList({required this.mailboxes});
  static const empty = MailboxList(mailboxes: null);
  final List<Mailbox>? mailboxes;
}

class JoinRun<T> with ChangeNotifier {
  bool get isRunning => _currentRun != null;

  Future<T>? _currentRun;
  Future<T> joinRun(Future<T> Function() callback) async {
    if (_currentRun != null) {
      return _currentRun!;
    }
    try {
      _currentRun = callback();
      notifyListeners();
      return await _currentRun!;
    } finally {
      _currentRun = null;
      notifyListeners();
    }
  }
}

class CloudStatus {
  CloudStatus({required this.lastFetched, required this.messagesUnread});
  final DateTime lastFetched;
  final int messagesUnread;
}

class ReloadableValueStream<T> extends StreamView<T> implements ValueStream<T> {
  ReloadableValueStream(this._stream)
    : _valueStream = _stream._subject.stream,
      super(_stream._subject.stream);

  final LazyBehaviorSubject<T> _stream;
  final ValueStream<T> _valueStream;

  Future<T> load() async => _stream.load();

  Future<T?> reload() async => await _stream.reload();

  @override
  Object get error => _valueStream.error;

  @override
  Object? get errorOrNull => _valueStream.errorOrNull;

  @override
  bool get hasError => _valueStream.hasError;

  @override
  bool get hasValue => _valueStream.hasValue;

  @override
  StackTrace? get stackTrace => _valueStream.stackTrace;

  @override
  T get value => _valueStream.value;

  @override
  T? get valueOrNull => _valueStream.valueOrNull;

  @override
  StreamNotification<T>? get lastEventOrNull => _valueStream.lastEventOrNull;
}

class LazyBehaviorSubject<T> {
  LazyBehaviorSubject(this._loadData);

  final _subject = BehaviorSubject<T>();
  final _joinRun = JoinRun<T>();
  final Future<T> Function() _loadData;

  bool _dirty = true;
  int _resets = 0;

  ReloadableValueStream<T> streamReloadable() {
    if (_dirty) {
      // The stream has the error, too.
      load().ignore();
    }
    // TODO do we really need to return a new stream each time?
    return ReloadableValueStream(this);
  }

  Future<T?> reload() async {
    dirty();
    return await load();
  }

  Future<T> load() async {
    return await _joinRun.joinRun(() async {
      if (!_dirty) {
        return _subject.value;
      }
      final resets = _resets;
      try {
        final data = await _loadData();
        if (resets == _resets) {
          _subject.add(data);
        }
        return data;
      } catch (error, stackTrace) {
        if (resets == _resets) {
          _subject.addError(error, stackTrace);
        }
        rethrow;
      } finally {
        if (resets == _resets) {
          _dirty = false;
        }
      }
    });
  }

  /// Replaces what was loaded, or is just loading, with [value] until the next
  /// time somebody needs it.
  void reset(T value) {
    _resets++;
    _dirty = true;
    _subject.add(value);
  }

  void dirty() {
    _dirty = true;
  }
}
