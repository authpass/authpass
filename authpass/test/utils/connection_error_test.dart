import 'dart:async';
import 'dart:io';

import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' show DetailedApiRequestError;
import 'package:http/http.dart' as http;

class _Provider extends Fake implements CloudStorageProvider {
  @override
  Object? get signInMarker => null;

  @override
  String get displayName => 'Test Drive';
}

void main() {
  /// What a real request to [server] throws.
  Future<Object> errorOf(Future<Object?> request) async {
    try {
      await request;
    } catch (e) {
      return e;
    }
    fail('There was an answer.');
  }

  Future<ServerSocket> serve(void Function(Socket socket) answer) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((socket) {
      // The client can be gone already.
      socket.done.ignore();
      socket.listen((_) => answer(socket), onError: (_) {});
    });
    return server;
  }

  Uri uri(int port, [String scheme = 'http']) =>
      Uri(scheme: scheme, host: '127.0.0.1', port: port, path: '/secret');

  group('there is no connection if', () {
    test('nobody listens', () async {
      final server = await serve((_) {});
      final port = server.port;
      await server.close();
      expect(isConnectionError(await errorOf(http.get(uri(port)))), isTrue);
    });

    test('the server says nothing', () async {
      final server = await serve((socket) => socket.destroy());
      expect(
        isConnectionError(await errorOf(http.get(uri(server.port)))),
        isTrue,
      );
    });

    test('the answer ends too early', () async {
      final server = await serve((socket) async {
        socket.write('HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\npart');
        await socket.flush();
        socket.destroy();
      });
      expect(
        isConnectionError(await errorOf(http.get(uri(server.port)))),
        isTrue,
      );
    });

    test('it is lost before anything is encrypted', () async {
      final server = await serve((socket) => socket.destroy());
      expect(
        isConnectionError(await errorOf(http.get(uri(server.port, 'https')))),
        isTrue,
      );
    });

    test('it takes too long, or something else says so', () {
      expect(isConnectionError(TimeoutException('slow')), isTrue);
      expect(isConnectionError(const NoConnectionException()), isTrue);
    });
  });

  test('there is no connection, whatever the system calls that', () {
    for (final text in [
      'Software caused connection abort',
      'Operation timed out',
      'Broken pipe',
      'Der angegebene Netzwerkname ist nicht mehr verfügbar.',
    ]) {
      expect(isConnectionError(http.ClientException(text)), isTrue);
    }
  });

  group('it is another error if', () {
    test('nobody can read the answer', () async {
      final server = await serve((socket) async {
        socket.write('HTTP/1.1 2x0 OK\r\n\r\n');
        await socket.flush();
        await socket.close();
      });
      expect(
        isConnectionError(await errorOf(http.get(uri(server.port)))),
        isFalse,
      );
    });

    test('the server redirects forever', () async {
      final server = await serve((socket) async {
        socket.write(
          'HTTP/1.1 302 Found\r\nLocation: /secret\r\n'
          'Content-Length: 0\r\nConnection: close\r\n\r\n',
        );
        await socket.flush();
        await socket.close();
      });
      final error = await errorOf(http.get(uri(server.port)));
      expect(error, isA<http.ClientException>());
      expect(isConnectionError(error), isFalse);
    });

    test('the certificate is not valid', () {
      expect(
        isConnectionError(
          const HandshakeException(
            'Handshake error in client',
            OSError('CERTIFICATE_VERIFY_FAILED'),
          ),
        ),
        isFalse,
      );
    });

    test('the storage answered, or AuthPass is wrong', () {
      expect(isConnectionError(LoadFileException('500')), isFalse);
      expect(isConnectionError(StorageConflictException('')), isFalse);
      expect(isConnectionError(StateError('offline')), isFalse);
      expect(isConnectionError(const FormatException()), isFalse);
    });
  });

  test('knows when a storage has a problem itself', () {
    expect(isServerTrouble(StorageServerException(503)), isTrue);
    expect(isServerTrouble(DetailedApiRequestError(500, 'synthetic')), isTrue);
    expect(isServerTrouble(OAuthTokenException('', status: 503)), isTrue);
    for (final other in [
      OAuthTokenException('', status: 400),
      OAuthTokenException(''),
      DetailedApiRequestError(404, 'synthetic'),
      DetailedApiRequestError(null, 'synthetic'),
      LoadFileException('500'),
      StorageUnreachableException('Test Drive', const SocketException('')),
      StateError('503'),
    ]) {
      expect(isServerTrouble(other), isFalse, reason: '$other');
    }
    expect([499, 500, 599, 600].map(isServerErrorStatus), [
      false,
      true,
      true,
      false,
    ]);
  });

  test('a browser does not tell why there was no answer', () {
    final error = http.ClientException('Failed to fetch');
    expect(isConnectionError(error, isWeb: true), isTrue);
    expect(
      isConnectionError(http.RequestAbortedException(), isWeb: true),
      isFalse,
    );
  });

  test('a storage tells its name, but no address', () async {
    final provider = _Provider();
    await expectLater(
      provider.reach<void>(
        () => throw const SocketException('Failed host lookup: secret.example'),
      ),
      throwsA(
        isA<StorageUnreachableException>()
            .having((e) => e.storageName, 'storageName', 'Test Drive')
            .having((e) => '$e', 'text', isNot(contains('secret'))),
      ),
    );
    final other = LoadFileException('500');
    await expectLater(
      provider.reach<void>(() => throw other),
      throwsA(same(other)),
    );
    expect(await provider.reach(() async => 1), 1);
  });
}
