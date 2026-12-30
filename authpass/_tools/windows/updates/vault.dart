import 'dart:io';

import 'package:kdbx/kdbx.dart';

import '../../../test/util/kdbx3_fixture.dart';

/// Synthetic data for the disposable Windows upgrade scenario.
Future<void> main(List<String> args) async {
  final vault = File(args[1]);
  if (args.first == 'create') {
    await vault.create(exclusive: true);
    await vault.writeAsBytes(await createKdbx3Fixture());
  }
  await KdbxFormat().read(await vault.readAsBytes(), kdbx3FixtureCredentials());
}
