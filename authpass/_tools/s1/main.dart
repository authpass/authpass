import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'group.dart';

// Retain the lock for the process lifetime, including while accepting clients.
late final RandomAccessFile _lock;

Future<void> serve(Socket client) async {
  try {
    if (!trustedPeer(client, runtime: false)) {
      return;
    }
    client.add([0]);
    await client.flush();
    // The launcher connects before Dart validates Chrome's input. EOF is
    // normal when that input is invalid or Chrome disconnects.
    await for (final request in client.timeout(const Duration(seconds: 4))) {
      if (request.length == 1 &&
          request.single == 1 &&
          trustedPeer(client, runtime: true)) {
        client.add([2]);
        await client.flush();
        stderr.writeln('S1 app pid=$pid pong');
      }
      return;
    }
  } on Exception catch (error) {
    stderr.writeln('S1 client: $error');
  } finally {
    client.destroy();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final String status;
  try {
    final address = groupSocket();
    final path = address.address;
    stderr.writeln('S1 app pid=$pid bind $path');
    _lock = File('$path.lock').openSync(mode: FileMode.append);
    _lock.lockSync(FileLock.exclusive);
    if (FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.unixDomainSock) {
      File(path).deleteSync();
    }
    final server = await ServerSocket.bind(address, 0);
    server.listen(serve);
    status = 'S1 listening on $path';
  } catch (error) {
    // A competing copy must never register its helper against another
    // Runner's listener. That Runner only trusts its own nested helper.
    stderr.writeln('S1 bind failed: $error');
    exit(1);
  }
  stderr.writeln(status);
  runApp(Center(child: Text(status, textDirection: TextDirection.ltr)));
  await const MethodChannel('authpass/s1').invokeMethod<void>('ready');
}
