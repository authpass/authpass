import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'security.dart';

class WindowsChannel extends MethodChannel {
  WindowsChannel(this.store, {required this.simulated})
    : super('authpass/chrome-demo/windows'); // NON-NLS

  final PairingStore store;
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
    switch (method) {
      case 'smoke':
        return simulated;
      case 'registerHost':
        return switch (registerHost(0)) {
          1 => 'installed',
          2 => 'stale',
          _ => 'failed',
        };
      case 'repairHost':
        return registerHost(2) == 1 ? 'installed' : 'failed';
      case 'removeHost':
        return registerHost(1) == 1 ? 'removed' : 'failed';
      case 'hostStatus':
        return switch (hostStatus()) {
          1 => 'installed',
          2 => 'stale',
          3 => 'missing',
          _ => 'blocked',
        };
      case 'openGuide':
        // Test kits are not release builds and use their own Chrome profile.
        if (!simulated && kReleaseMode) {
          // The same Chrome that the helper accepts, see build_host.ps1.
          await Process.start(
            r'C:\Program Files\Google\Chrome\Application\chrome.exe',
            ['https://authpass.app/docs/chrome-autofill/'],
            mode: ProcessStartMode.detached,
          );
        }
        return null;
      case 'configured':
        return simulated || await hello(0) == 1;
      case 'restore':
        return _restore();
      case 'forget':
        _generation++;
        _app = null;
        _pending = null;
        _signing = null;
        _replies?.destroy();
        _replies = null;
        final removed = store.clear(failDelete: _failDelete);
        _failDelete = false;
        return removed;
      case 'elapsed':
        return simulated ? _clock.elapsedMilliseconds + _offset : elapsed();
      case 'simulate':
        if (!simulated) {
          throw const FormatException();
        }
        if (args == 'expire') {
          _offset += const Duration(minutes: 16).inMilliseconds;
        } else if (args == 'fail-delete') {
          _failDelete = true;
        } else if (args == 'session-lock') {
          notifyLock();
        } else if (args == 'deny' || args == 'hold') {
          _next = args as String;
        } else {
          throw const FormatException();
        }
        return null;
      case 'authenticate':
        if (!simulated) {
          activate();
          return await hello(++_token, args! as String) == 1;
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
          cancelHello(_token);
        }
        _held?.complete(false);
        _held = null;
        return null;
      case 'activate':
        if (!simulated) {
          activate();
        }
        return null;
      case 'requested':
        if (!simulated) {
          noteFront();
        }
        return null;
      case 'dismiss':
        if (!simulated) {
          dismiss();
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
        final saved = store.write(
          jsonEncode({
            'grant': data,
            'signing': base64Encode(_signing!.bytes),
            'replies': base64Encode(_replies!.bytes),
            'simulated': simulated,
          }),
        );
        if (!saved) {
          store.clear(failDelete: false);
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
  Map<String, String> _restore() {
    final record = store.read();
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
