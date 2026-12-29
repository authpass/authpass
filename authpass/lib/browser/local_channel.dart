import 'dart:async';
import 'dart:convert';
import 'dart:io' show stdout;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'desktop_browser.dart';

/// Where the keys of the pairing are kept.
abstract class PairingStore {
  /// Null if there is no pairing. Throws if it can't be read.
  FutureOr<String?> read();

  FutureOr<bool> write(String record);

  FutureOr<bool> clear({required bool failDelete});
}

/// What the operating system does for the Chrome integration.
abstract class DesktopSystem {
  /// 0 registers, 1 removes only this copy, 2 repairs a stale registration.
  /// Returns 1 if that worked and 2 if the registration is stale.
  FutureOr<int> registerHost(int operation, DesktopBrowser browser);

  /// 1 is this copy, 2 a stale one, 3 none. 0 is an error or another copy.
  FutureOr<int> hostStatus(DesktopBrowser browser);

  /// Opens the page in the browser chosen for pairing.
  Future<void> openGuide(DesktopBrowser browser);

  /// Whether the user can be asked, 1 if so.
  Future<int> canVerify();

  /// Asks the user. Returns 1 if they are who they say.
  Future<int> verify(int token, String reason);

  /// Ends all requests up to [token].
  void cancelVerification(int token);

  /// Milliseconds since the computer started, including sleep.
  int elapsed();

  /// Behaves as if the user locked the session, for tests.
  void notifyLock();

  /// Brings AuthPass to the front.
  void activate();

  /// Remembers the window that a request came from.
  void noteFront();

  /// Returns to that window.
  void dismiss();
}

/// The part of the Chrome integration that macOS has in Swift.
class LocalChannel extends MethodChannel {
  LocalChannel(super.name, this.store, this.system, {required this.simulated});

  final PairingStore store;
  final DesktopSystem system;
  final bool simulated;
  int _token = 0;
  bool _failDelete = false;

  final _clock = Stopwatch()..start();
  int _offset = 0;
  String? _next;
  Completer<bool>? _held;
  String? _app;
  // Made before AuthPass sees any key from Chrome. Chrome gets only the
  // commitment until its own keys are fixed, so neither side can choose a key
  // that depends on the other one.
  ({SimpleKeyPair pair, String run, String app, String commitment})? _pending;
  SimplePublicKey? _signing;
  SecretKeyData? _replies;
  int _generation = 0;

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    return await _call(method, arguments as Object?) as T?;
  }

  @NonNls
  Future<Object?> _call(String method, Object? args) async {
    DesktopBrowser browser() => DesktopBrowser.values.byName(
      args as String? ?? DesktopBrowser.chrome.name,
    );
    switch (method) {
      case 'smoke':
        return simulated;
      case 'registerHost':
        return switch (await system.registerHost(0, browser())) {
          1 => 'installed',
          2 => 'stale',
          _ => 'failed',
        };
      case 'repairHost':
        return await system.registerHost(2, browser()) == 1
            ? 'installed'
            : 'failed';
      case 'removeHost':
        return await system.registerHost(1, browser()) == 1
            ? 'removed'
            : 'failed';
      case 'hostStatus':
        return switch (await system.hostStatus(browser())) {
          1 => 'installed',
          2 => 'stale',
          3 => 'missing',
          _ => 'blocked',
        };
      case 'openGuide':
        // Test kits are not release builds and use their own Chrome profile.
        if (!simulated && kReleaseMode) {
          await system.openGuide(browser());
        }
        return null;
      case 'configured':
        return simulated || await system.canVerify() == 1;
      case 'restore':
        return _restore();
      case 'forget':
        _generation++;
        _app = null;
        _pending = null;
        _signing = null;
        _replies?.destroy();
        _replies = null;
        final removed = await store.clear(failDelete: _failDelete);
        _failDelete = false;
        return removed;
      case 'elapsed':
        return simulated
            ? _clock.elapsedMilliseconds + _offset
            : system.elapsed();
      case 'simulate':
        if (!simulated) {
          throw const FormatException();
        }
        if (args == 'expire') {
          _offset += const Duration(minutes: 16).inMilliseconds;
        } else if (args == 'fail-delete') {
          _failDelete = true;
        } else if (args == 'session-lock') {
          system.notifyLock();
        } else if (args == 'deny' || args == 'hold') {
          _next = args as String;
        } else {
          throw const FormatException();
        }
        return null;
      case 'authenticate':
        if (!simulated) {
          system.activate();
          return await system.verify(++_token, args! as String) == 1;
        }
        final next = _next;
        _next = null;
        stdout.writeln('presence');
        if (next == 'hold') {
          _held = Completer<bool>();
          return _held!.future;
        }
        return next != 'deny';
      case 'cancelAuthentication':
        if (!simulated) {
          system.cancelVerification(_token);
        }
        _held?.complete(false);
        _held = null;
        return null;
      case 'activate':
        if (!simulated) {
          system.activate();
        }
        return null;
      case 'requested':
        if (!simulated) {
          system.noteFront();
        }
        return null;
      case 'dismiss':
        if (!simulated) {
          system.dismiss();
        }
        return null;
    }

    final data = (args! as Map).cast<String, String>();
    if (method == 'commit') {
      return _commit(data['run']!);
    }
    if (method == 'offer') {
      return _offer(data);
    }
    if (_app == null || data['app'] != _app) {
      throw const FormatException();
    }
    switch (method) {
      case 'remember':
      case 'update':
        final saved = await store.write(
          jsonEncode({
            'grant': data,
            'signing': base64Encode(_signing!.bytes),
            'replies': base64Encode(_replies!.bytes),
            'simulated': simulated,
          }),
        );
        if (!saved) {
          await store.clear(failDelete: false);
        }
        return saved;
      case 'verify':
        final signature = base64Decode(data['signature']!);
        return signature.length == 64 &&
            await Ed25519().verify(
              utf8.encode(data['body']!),
              signature: Signature(signature, publicKey: _signing!),
            );
      case 'seal':
        final box = await AesGcm.with256bits().encrypt(
          utf8.encode(data['reply']!),
          secretKey: _replies!,
          aad: utf8.encode(data['body']!),
        );
        return base64Encode(box.concatenation());
      default:
        throw const FormatException();
    }
  }

  @NonNls
  Future<Map<String, String>> _restore() async {
    final record = await store.read();
    if (record == null) {
      return {};
    }
    final data = jsonDecode(record) as Map<String, dynamic>;
    final grant = (data['grant'] as Map<String, dynamic>)
        .cast<String, String>();
    final signing = base64Decode(data['signing'] as String);
    final replies = base64Decode(data['replies'] as String);
    if (_app != null ||
        data['simulated'] != simulated ||
        signing.length != 32 ||
        replies.length != 32 ||
        base64Decode(grant['app']!).length != 32 ||
        grant['configured'] != 'true') {
      throw const FormatException();
    }
    _app = grant['app'];
    _signing = SimplePublicKey(signing, type: KeyPairType.ed25519);
    _replies = SecretKeyData(replies);
    return grant;
  }

  @NonNls
  Future<String> _commit(String run) async {
    final generation = _generation;
    final pair = await X25519().newKeyPair();
    final app = base64Encode((await pair.extractPublicKey()).bytes);
    final promise = await Sha256().hash(
      utf8.encode(['AuthPass pairing 2', run, app].join('\n')),
    );
    if (generation != _generation || _app != null) {
      throw const FormatException();
    }
    final commitment = base64Encode(promise.bytes);
    _pending = (pair: pair, run: run, app: app, commitment: commitment);
    return commitment;
  }

  @NonNls
  Future<Map<String, String>> _offer(Map<String, String> data) async {
    final generation = _generation;
    final pending = _pending;
    final signing = base64Decode(data['signing']!);
    final box = base64Decode(data['box']!);
    if (_app != null ||
        pending == null ||
        data['run'] != pending.run ||
        data['commitment'] != pending.commitment ||
        signing.length != 32 ||
        box.length != 32) {
      throw const FormatException();
    }
    final app = pending.app;
    final shared = await X25519().sharedSecretKey(
      keyPair: pending.pair,
      remotePublicKey: SimplePublicKey(box, type: KeyPairType.x25519),
    );
    if ((await shared.extractBytes()).every((b) => b == 0)) {
      throw const FormatException();
    }
    final salt = utf8.encode(
      [
        'AuthPass demo 2',
        data['run'],
        app,
        data['signing'],
        data['box'],
      ].join('\n'),
    );
    Future<SecretKey> derive(String label) =>
        Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
          secretKey: shared,
          nonce: salt,
          info: utf8.encode(label),
        );
    final replies = await (await derive('replies')).extract();
    final comparison = await (await derive(
      'compare',
    )).extractBytes();
    if (generation != _generation || _app != null) {
      throw const FormatException();
    }
    _app = app;
    // Each key belongs to a single pairing.
    _pending = null;
    _signing = SimplePublicKey(signing, type: KeyPairType.ed25519);
    _replies = replies;
    final code = comparison
        .take(4)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
    return {'app': app, 'code': code};
  }
}
