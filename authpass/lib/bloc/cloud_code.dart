import 'dart:convert';

import 'package:authpass/utils/platform.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:clock/clock.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

final _logger = Logger('cloud_code');

/// The link of an email for signing in to AuthPass Cloud. It has the code in it,
/// so it must never be logged.
class CloudSignInLink {
  const CloudSignInLink({required this.id, required this.code});

  /// Tells which email the link is from. It isn't secret.
  final String id;
  final String code;

  @NonNls
  static final _format = RegExp(r'^([\w-]{8,64})\.(\d{6}|\d{10})$');

  /// Null if [uri] is for something else, or not complete. The button of the
  /// web page has the scheme of AuthPass.
  @NonNls
  static CloudSignInLink? parse(Uri uri) {
    final isSignIn = switch (uri) {
      Uri(scheme: 'https', host: 'in.authpass.app', path: '/signin') => true,
      Uri(scheme: 'authpass', host: 'signin') => true,
      _ => false,
    };
    final match = isSignIn ? _format.firstMatch(uri.fragment) : null;
    return match == null
        ? null
        : CloudSignInLink(id: match.group(1)!, code: match.group(2)!);
  }
}

/// What a [CloudSignInLink] is to this device.
enum CloudSignInLinkState {
  /// Signs in here.
  waiting,

  /// Somebody signed in here with it already.
  used,

  /// From an email before the newest one.
  older,

  /// Nobody asked for it here.
  unknown,
}

/// Why AuthPass Cloud doesn't take a code.
enum CloudCodeRefusal {
  wrong,

  /// It had its time.
  expired,

  /// Used, replaced, or tried too often.
  ended,
}

class CloudCodeRefusedException implements Exception {
  const CloudCodeRefusedException(this.reason, {this.triesLeft = 0});

  final CloudCodeRefusal reason;

  /// Only for [CloudCodeRefusal.wrong].
  final int triesLeft;

  @NonNls
  @override
  String toString() => 'CloudCodeRefusedException{${reason.name}}';
}

/// Somebody asked for an email with a code, and didn't use it yet.
class WaitingCloudCode {
  const WaitingCloudCode({
    required this.secret,
    required this.linkId,
    required this.length,
    required this.sentAt,
    required this.expiresAt,
    required this.email,
  });

  @NonNls
  static WaitingCloudCode fromJson(Map<String, dynamic> json) =>
      WaitingCloudCode(
        secret: json['secret'] as String,
        linkId: json['linkId'] as String,
        length: json['length'] as int,
        sentAt: DateTime.parse(json['sentAt'] as String),
        expiresAt: DateTime.parse(json['expiresAt'] as String),
        email: json['email'] as String?,
      );

  @NonNls
  Map<String, Object?> toJson() => {
    'secret': secret,
    'linkId': linkId,
    'length': length,
    'sentAt': sentAt.toIso8601String(),
    'expiresAt': expiresAt.toIso8601String(),
    // Others can use the same browser, and its storage isn't encrypted.
    if (!AuthPassPlatform.isWeb) ...{'email': email},
  };

  /// The code only counts together with it. Must never be logged.
  final String secret;
  final String linkId;

  /// How many digits the code has.
  final int length;
  final DateTime sentAt;
  final DateTime expiresAt;

  /// Personal data, must never be logged.
  final String? email;

  bool get hasRunOut => !clock.now().isBefore(expiresAt);

  WaitingCloudCode ended() => WaitingCloudCode(
    secret: secret,
    linkId: linkId,
    length: length,
    sentAt: sentAt,
    expiresAt: clock.now().toUtc(),
    email: email,
  );
}

/// The emails with a code which were sent for this device. Survives a restart,
/// as the system can close AuthPass while somebody reads their email.
class CloudCodes {
  CloudCodes(this._openFile);

  final Future<BiometricStorageFile> Function() _openFile;
  final _lock = Lock();
  bool _isLoaded = false;

  WaitingCloudCode? _waiting;

  /// The links of earlier emails, the newest last.
  final _olderLinks = <String>[];
  static const _maxOlderLinks = 5;

  /// The link of the email with which somebody signed in last.
  String? _usedLink;

  /// Of a request which somebody gave up. The next one tells the server.
  String? _givenUpSecret;

  /// Only complete after [load].
  WaitingCloudCode? get waiting => _waiting;

  /// What to send along when asking for the next email. It either brings the same
  /// code again, or ends it.
  String? get secretBefore => _waiting?.secret ?? _givenUpSecret;

  /// Whether [link] is from the newest email. Only complete after [load].
  CloudSignInLinkState stateOf(CloudSignInLink link) => switch (link.id) {
    final id when id == _waiting?.linkId => CloudSignInLinkState.waiting,
    final id when id == _usedLink => CloudSignInLinkState.used,
    final id when _olderLinks.contains(id) => CloudSignInLinkState.older,
    _ => CloudSignInLinkState.unknown,
  };

  @NonNls
  static const _waitingKey = 'waiting';
  @NonNls
  static const _olderKey = 'older';
  @NonNls
  static const _usedKey = 'used';

  Future<void> load() => _lock.synchronized(_load);

  /// Only with [_lock].
  Future<void> _load() async {
    if (_isLoaded) {
      return;
    }
    _isLoaded = true;
    try {
      final stored = await (await _openFile()).read();
      if (stored == null) {
        return;
      }
      final data = json.decode(stored) as Map<String, dynamic>;
      _usedLink = data[_usedKey] as String?;
      _olderLinks.addAll((data[_olderKey] as List).cast());
      if (data[_waitingKey] case final Map<String, dynamic> waiting) {
        _waiting = WaitingCloudCode.fromJson(waiting);
      }
    } catch (error) {
      // Without the message, which can have the secret. Whoever waits for a
      // code asks again.
      _logger.warning('Unable to load the sign-in. ${error.runtimeType}');
    }
  }

  /// An email is on its way. Sending it again usually has the same link.
  Future<void> wait(WaitingCloudCode code) => _change(() {
    if (code.linkId != _waiting?.linkId) {
      _addOlder(_waiting?.linkId);
    }
    _waiting = code;
    _givenUpSecret = null;
  });

  /// The code of [code] doesn't count any more, but somebody can ask for it
  /// again.
  Future<void> end(WaitingCloudCode code) => _change(() {
    if (identical(code, _waiting)) {
      _waiting = code.ended();
    }
  });

  /// Somebody signed in with it.
  Future<void> use(WaitingCloudCode code) => _change(() {
    _addOlder(_usedLink);
    _usedLink = code.linkId;
    _waiting = null;
    _givenUpSecret = null;
  });

  /// Somebody doesn't want to sign in any more, or to another account.
  Future<void> giveUp() async {
    if (_waiting != null) {
      await _change(() {
        _givenUpSecret = _waiting?.secret;
        _addOlder(_waiting?.linkId);
        _waiting = null;
      });
    }
  }

  void _addOlder(String? linkId) {
    if (linkId != null) {
      _olderLinks.add(linkId);
      if (_olderLinks.length > _maxOlderLinks) {
        _olderLinks.removeAt(0);
      }
    }
  }

  /// Without the storage it still works until AuthPass is closed.
  Future<void> _change(void Function() change) => _lock.synchronized(() async {
    await _load();
    change();
    try {
      await (await _openFile()).write(
        json.encode({
          _waitingKey: _waiting?.toJson(),
          _olderKey: _olderLinks,
          _usedKey: _usedLink,
        }),
      );
    } catch (error) {
      _logger.warning('Unable to store the sign-in. ${error.runtimeType}');
    }
  });
}
