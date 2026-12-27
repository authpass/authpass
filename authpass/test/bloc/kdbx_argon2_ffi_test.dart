import 'dart:io';
import 'dart:typed_data';

import 'package:argon2_ffi/argon2_ffi.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/bloc/kdbx_argon2_ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

void main() {
  test('opens what the implementation in Dart saved, and the other way '
      'round', () async {
    final native = KdbxFormat(FlutterArgon2());
    final dart = KdbxFormat();
    Credentials credentials() => Credentials(ProtectedValue.fromString('test'));

    for (final (from, to) in [(native, dart), (dart, native)]) {
      final file = from.create(credentials(), 'Vault');
      file.body.rootGroup.name.set('Known');
      final opened = await to.read(await file.save(), credentials());
      expect(opened.body.rootGroup.name.get(), 'Known');
    }
  });

  test('saves and opens with the protection of a new vault', () async {
    final format = KdbxFormat(FlutterArgon2());
    final file = format.create(
      Credentials(ProtectedValue.fromString('test')),
      'Vault',
    );
    VaultProtection.standard.applyTo(file);
    final bytes = await file.save();
    await format.read(bytes, Credentials(ProtectedValue.fromString('test')));
    await expectLater(
      format.read(bytes, Credentials(ProtectedValue.fromString('other'))),
      throwsA(isA<KdbxInvalidKeyException>()),
    );
  });

  test('never saves with a key which is not one', () async {
    final file = KdbxFormat(
      FlutterArgon2(),
    ).create(Credentials(ProtectedValue.fromString('test')), 'Vault');
    // Argon2 needs at least 8 KiB.
    const VaultProtection(memory: 1024, rounds: 2).applyTo(file);
    await expectLater(file.save(), throwsA(isA<Argon2Exception>()));
  });

  test(
    'says if there is not enough memory',
    () async {
      const twoTebibytes = 0x7fffffff;
      await expectLater(
        FlutterArgon2().argon2Async(
          Argon2Arguments(
            Uint8List(32),
            Uint8List(32),
            twoTebibytes,
            2,
            32,
            1,
            0,
            0x13,
          ),
        ),
        throwsA(isA<NotEnoughMemoryException>()),
      );
    },
    skip: Platform.isLinux
        ? false
        : 'Others can promise any amount, and run out of it later.',
  );

  test('throws in place of a wrong key', () async {
    final salt = Uint8List(4);
    await expectLater(
      FlutterArgon2().argon2Async(
        Argon2Arguments(Uint8List(32), salt, 1024, 2, 32, 1, 0, 0x13),
      ),
      throwsA(isA<Argon2Exception>()),
    );
  });
}
