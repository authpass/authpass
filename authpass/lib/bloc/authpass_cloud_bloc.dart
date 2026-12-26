import 'dart:async';
import 'dart:convert';

import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:clock/clock.dart';
import 'package:enough_mail/enough_mail.dart' as enough;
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

class AuthPassCloudBlocDummy with ChangeNotifier implements AuthPassCloudBloc {
  @override
  dynamic noSuchMethod(Invocation invocation) {}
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
  AuthPassCloudBloc({required this.env, required this.featureFlags}) {
    _logger.fine('Creating AuthPassCloudBloc with $featureFlags');
    _init();
  }

  final Env env;
  final FeatureFlags featureFlags;
  HttpRequestSender? _requestSender;
  AuthPassCloudClient? _client;
  _StoredToken? _storedToken;

  /// Email address of the user [_storedToken] belongs to, once loaded.
  String? _accountEmail;
  final _tokenLock = Lock();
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
  final _messageListFetch = JoinRun<EmailMessageList>();

  /// What was deleted here, but may still be on the server.
  final _hiddenMail = <ApiUuid>{};

  /// Whether mail went away, so that the next page starts earlier than
  /// [EmailMessageList.nextPageToken] says.
  bool _pagesMoved = false;

  /// The text of mail which was loaded last. It never changes.
  final _loadedMail = <ApiUuid, Future<enough.MimeMessage>>{};

  Future<void> _init() async {
    if (!featureFlags.authpassCloud!) {
      return;
    }
    await _loadToken();
  }

  TokenStatus get tokenStatus => _storedToken?.isConfirmed == null
      ? TokenStatus.none
      : _storedToken!.isConfirmed
      ? TokenStatus.confirmed
      : TokenStatus.created;

  DateTime? get tokenCreatedAt => _storedToken?.createdAt;

  Future<BiometricStorageFile> _getStorageFile() async {
    return await BiometricStorage().getStorage(
      nonNls('${env.storageNamespace ?? ''}AuthPassCloud'),
      options: StorageFileInitOptions(authenticationRequired: false),
    );
  }

  Future<void> _saveToken(_StoredToken? token) async {
    await _tokenLock.synchronized(() async {
      final f = await _getStorageFile();
      if (token == null) {
        // If this fails, the user stays signed in and can try again.
        await f.delete();
        _storedToken = null;
        _accountEmail = null;
        _client = null;
        _forgetMail();
        notifyListeners();
        return;
      }
      _storedToken = token;
      _accountEmail = null;
      await f.write(json.encode(token.toJson()));
      if (_client != null) {
        SecuritySchemes.authToken.setForClient(
          _client!,
          SecuritySchemeHttpData(bearerToken: token.authToken),
        );
      }
      notifyListeners();
      if (token.isConfirmed) {
        _messageListReload();
        unawaited(_reload(mailboxes: true, status: true));
      }
    });
  }

  Future<_StoredToken?> _loadToken() async {
    return _storedToken ??= await _tokenLock.synchronized(() async {
      if (_storedToken != null) {
        return _storedToken;
      }
      _logger.finest('Loading token.');
      try {
        final f = await _getStorageFile();
        final str = await f.read();
        if (str == null) {
          return null;
        }
        _storedToken = _StoredToken.fromJson(
          json.decode(str) as Map<String, dynamic>,
        );
        // TODO: The following should only matter for old stored tokens,
        //       this can probably be removed in the next version.
        ArgumentError.checkNotNull(_storedToken!.authToken);
        ArgumentError.checkNotNull(_storedToken!.isConfirmed);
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

  @NonNls
  static String getUserAgent(AppInfo ai) =>
      '${ai.appName}/${ai.versionLabel} '
      '(${AuthPassPlatform.operatingSystem}) [${ai.packageName}]';

  static http.Client getUserAgentClient(AppInfo ai) =>
      UserAgentClient(nonNls(getUserAgent(ai)), http.Client());

  Future<AuthPassCloudClient> _getClient() async {
    return _client ??= await (() async {
      final ai = await env.getAppInfo();

      _requestSender = HttpRequestSender(
        clientCreator: () => getUserAgentClient(ai),
      );
      final baseUri = Uri.parse(featureFlags.authpassCloudUri!);
      final client = AuthPassCloudClient(baseUri, _requestSender!);
      final token = await _loadToken();
      if (token != null) {
        SecuritySchemes.authToken.setForClient(
          client,
          SecuritySchemeHttpData(bearerToken: token.authToken),
        );
      }
      return client;
    })();
  }

  Future<void> authenticate(String email) async {
    final client = await _getClient();
    final response = await client
        .userRegisterPost(RegisterRequest(email: email))
        .requireSuccess();
    await _saveToken(
      _StoredToken(
        authToken: response.authToken,
        isConfirmed: false,
        createdAt: null,
      ),
    );
  }

  /// Email address of the signed in user, or null if nobody is signed in.
  /// Personal data, must never be logged.
  Future<String?> loadAccountEmail() async {
    final token = await _loadToken();
    if (token == null || !token.isConfirmed) {
      return null;
    }
    if (_accountEmail case final email?) {
      return email;
    }
    final client = await _getClient();
    final user = await client.userGet().requireSuccess();
    if (user.emails.isEmpty || !identical(token, _storedToken)) {
      return null;
    }
    return _accountEmail = user.emails
        .map((e) => e.address)
        .join(', '); // NON-NLS
  }

  Future<bool> checkConfirmed() async {
    final storedToken = _storedToken;
    if (storedToken == null) {
      throw ArgumentError('_storedToken');
    }
    final client = await _getClient();
    final response = await client.emailStatusGet().requireSuccess();
    if (response.status == EmailStatusGetResponseBody200Status.confirmed) {
      await _saveToken(
        _StoredToken(
          authToken: storedToken.authToken,
          isConfirmed: true,
          createdAt: storedToken.createdAt,
        ),
      );
      return true;
    }
    return false;
  }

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

  /// Loads the next page, or with [reload] only the first one.
  Future<EmailMessageList> loadMessageListMore({bool reload = false}) =>
      _messageListFetch.joinRun(() async {
        final old = _messageList.value;
        if (!reload && !old.hasMore) {
          return old;
        }
        var list = reload || _pagesMoved ? const EmailMessageList.empty() : old;
        final wanted = reload ? 0 : old.messages.length;
        final authToken = (await _loadToken())?.authToken;
        do {
          final page = await _loadPage(list.nextPageToken);
          list = list.followedBy(page);
        } while (list.hasMore && list.messages.length <= wanted);
        _pagesMoved = false;
        return _loaded(list, authToken);
      });

  /// Looks for new mail, and keeps the pages which are loaded already.
  Future<EmailMessageList> refreshMessageList() =>
      _messageListFetch.joinRun(() async {
        final authToken = (await _loadToken())?.authToken;
        final newest = await _loadPage(null);
        final old = _messageList.value;
        final list = _loaded(old.refreshedWith(newest), authToken);
        if (list.nextPageToken == newest.nextPageToken) {
          _pagesMoved = false;
        }
        final known = {for (final message in old.messages) message.id};
        if (list.messages.any((message) => !known.contains(message.id)) ||
            list.unread != old.unread) {
          // It can be for an address which was made on another device.
          unawaited(
            _reload(mailboxes: old.messages.isNotEmpty, status: true),
          );
        }
        return list;
      });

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
    // Something can have been deleted while this was loading.
    final visible = list.withMessages(
      list.messages.where((message) => !_hiddenMail.contains(message.id)),
    );
    _messageList.add(visible);
    return visible;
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
    _loadedMail.clear();
    _messageListReload();
    _mailboxList.reset(const MailboxList(mailboxes: []));
    _cloudStatus.reset(null);
  }

  void _messageListReload() {
    _messageList.add(const EmailMessageList.empty());
  }

  /// Loads the text of [message]. That doesn't mark it as read, see
  /// [markMail].
  Future<enough.MimeMessage> loadMail(EmailMessage message) {
    final loaded = _loadedMail.remove(message.id) ?? _loadMail(message);
    // The one which was used last is at the end.
    _loadedMail[message.id] = loaded;
    if (_loadedMail.length > _maxLoadedMail) {
      _loadedMail.remove(_loadedMail.keys.first);
    }
    return loaded;
  }

  static const _maxLoadedMail = 20;

  Future<enough.MimeMessage> _loadMail(EmailMessage message) async {
    try {
      final client = await _getClient();
      final body = await client
          .mailboxMessageGet(messageId: message.id)
          .requireSuccess();
      return enough.MimeMessage.parseFromText(body);
    } catch (_) {
      // The next one tries again.
      _loadedMail.remove(message.id)?.ignore();
      rethrow;
    }
  }

  Future<void> markMail(EmailMessage message, {required bool isRead}) async {
    final client = await _getClient();
    if (isRead) {
      await client
          .mailboxMessageMarkRead(messageId: message.id)
          .requireSuccess();
    } else {
      await client
          .mailboxMessageMarkUnRead(messageId: message.id)
          .requireSuccess();
    }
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
    _changeMessages(
      (messages) => [
        ...messages.where(
          (other) => other.createdAt.isAfter(message.createdAt),
        ),
        message,
        ...messages.where(
          (other) =>
              !other.createdAt.isAfter(message.createdAt) &&
              other.id != message.id,
        ),
      ],
    );
  }

  Future<void> deleteMail(EmailMessage message) async {
    hideMail(message);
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

  @override
  void dispose() {
    super.dispose();
    _logger.fine('Disposing AuthPassCloudBloc');
    _requestSender?.dispose();
  }

  Future<void> clearToken() async {
    await _saveToken(null);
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
