import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'group.dart';

Future<void> serve(Socket client) async {
  try {
    if (!await acceptLauncher(client)) {
      return;
    }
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
    final server = await bindGroupSocket();
    server.listen(serve);
    status = 'S1 listening on ${server.address.address}';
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
