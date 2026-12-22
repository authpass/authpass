import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';

// Implements the existing v1 protocol only for the disposable Windows build.
// No key persistence, system authentication or access to non-sample vaults.
class WindowsSmokeChannel extends MethodChannel {
  WindowsSmokeChannel() : super('authpass/chrome-demo/windows-test');

  final _clock = Stopwatch()..start();
  int _offset = 0;
  String? _next;
  Completer<bool>? _held;
  String? _app;
  SimplePublicKey? _signing;
  SecretKey? _replies;
  int _generation = 0;

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    return await _call(method, arguments as Object?) as T?;
  }

  Future<Object?> _call(String method, Object? args) async {
    switch (method) {
      case 'smoke':
      case 'configured':
        return true;
      case 'restore':
        return <String, String>{};
      case 'forget':
        _generation++;
        _app = null;
        _signing = null;
        _replies = null;
        return true;
      case 'elapsed':
        return _clock.elapsedMilliseconds + _offset;
      case 'simulate':
        if (args == 'expire') {
          _offset += const Duration(minutes: 16).inMilliseconds;
        } else if (args == 'deny' || args == 'hold') {
          _next = args as String;
        } else {
          throw const FormatException();
        }
        return null;
      case 'authenticate':
        final next = _next;
        _next = null;
        stdout.writeln('presence');
        if (next == 'hold') {
          _held = Completer<bool>();
          return _held!.future;
        }
        return next != 'deny';
      case 'cancelAuthentication':
        _held?.complete(false);
        _held = null;
        return null;
      case 'activate':
      case 'dismiss':
        return null;
    }

    final data = (args! as Map).cast<String, String>();
    if (method == 'offer') {
      return _offer(data);
    }
    if (_app == null || data['app'] != _app) {
      throw const FormatException();
    }
    switch (method) {
      case 'remember':
      case 'update':
        // Scope stays in the live Profile. A new process starts unpaired.
        return true;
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

  Future<Map<String, String>> _offer(Map<String, String> data) async {
    final generation = _generation;
    final signing = base64Decode(data['signing']!);
    final box = base64Decode(data['box']!);
    if (_app != null || signing.length != 32 || box.length != 32) {
      throw const FormatException();
    }
    final exchange = X25519();
    final pair = await exchange.newKeyPair();
    final app = base64Encode((await pair.extractPublicKey()).bytes);
    final shared = await exchange.sharedSecretKey(
      keyPair: pair,
      remotePublicKey: SimplePublicKey(box, type: KeyPairType.x25519),
    );
    if ((await shared.extractBytes()).every((b) => b == 0)) {
      throw const FormatException();
    }
    final salt = utf8.encode(
      [
        'AuthPass demo 1',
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
    final replies = await derive('replies');
    final comparison = await (await derive('compare')).extractBytes();
    if (generation != _generation || _app != null) {
      throw const FormatException();
    }
    _app = app;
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
