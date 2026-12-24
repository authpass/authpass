import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:xml/xml.dart';

import '../../util/kdbx3_fixture.dart';

/// Changes the upgraded file right before it is written, the way a bug in the
/// conversion would.
class _FaultyFormat extends KdbxFormat {
  _FaultyFormat(this.fault);

  final void Function(KdbxFile file) fault;

  @override
  Future<T> save<T>(KdbxFile file, FileSaveCallback<T> saveBytes) {
    if (file.header.version >= KdbxVersion.V4) {
      fault(file);
    }
    return super.save(file, saveBytes);
  }
}

void main() {
  final format = KdbxFormat();
  final credentials = kdbx3FixtureCredentials();
  late Uint8List original;

  setUpAll(() async {
    original = await createKdbx3Fixture();
  });

  final checkFailed = throwsA(
    isA<Kdbx4UpgradeException>().having(
      (e) => e.failure,
      'failure',
      Kdbx4UpgradeFailure.checkFailed,
    ),
  );

  KdbxEntry login(KdbxFile file) =>
      file.body.rootGroup.getAllEntries().singleWhere(
        (entry) => entry.getString(KdbxKeyCommon.TITLE)?.getText() == 'Login',
      );

  test('the fixture is a KDBX 3 file with something of everything', () async {
    final file = await format.read(original, credentials);
    expect(file.header.version, lessThan(KdbxVersion.V4));
    expect(login(file).history, isNotEmpty);
    expect(login(file).binaryEntries, hasLength(2));
    expect(file.body.meta.customIcons, isNotEmpty);
    expect(file.body.node.toXmlString(), contains('<DeletedObject>'));
  });

  test('converts a database and keeps its contents', () async {
    final converted = await convertToKdbx4(format, original, credentials);
    expect(converted.entryCount, 2);

    final file = await format.read(converted.bytes, credentials);
    expect(file.header.version, greaterThanOrEqualTo(KdbxVersion.V4));
    final entry = login(file);
    expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'new password');
    expect(
      entry.history.first.getString(KdbxKeyCommon.PASSWORD)!.getText(),
      'old password',
    );
    expect(entry.getBinary(KdbxKey('a.txt'))!.value, utf8.encode('file a'));
  });

  test('accepts dates in the format of KDBX 4', () async {
    // Untouched dates are still written as text by kdbx 2.8.
    final converted = await convertToKdbx4(
      _FaultyFormat((file) {
        final times = login(file).times;
        times.creationTime.set(times.creationTime.get(), force: true);
      }),
      original,
      credentials,
    );
    final file = await format.read(converted.bytes, credentials);
    final created = login(file).times.node.getElement('CreationTime')!;
    expect(created.innerText, isNot(contains(':')));
  });

  test('accepts the spelling of booleans in KeePass', () async {
    // Versions of kdbx after 2.8 correct it when they save a file.
    for (final spelling in ['true', 'True']) {
      final converted = await convertToKdbx4(
        _FaultyFormat((file) {
          login(file).times.node.getElement('Expires')!.innerText = spelling;
        }),
        original,
        credentials,
      );
      expect(converted.entryCount, 2);
    }
  });

  test('needs the same credentials to read the result', () async {
    await expectLater(
      convertToKdbx4(
        format,
        original,
        Credentials(ProtectedValue.fromString('wrong')),
      ),
      checkFailed,
    );
  });

  test('refuses a file which could not be opened any more', () async {
    // kdbx 2.8 writes KDBX 4 without compression, but does not read it.
    final uncompressed = await createKdbx3Fixture(compressed: false);
    await format.read(uncompressed, credentials);
    await expectLater(
      convertToKdbx4(format, uncompressed, credentials),
      checkFailed,
    );
  });

  group('notices a changed', () {
    final faults = <String, void Function(KdbxFile file)>{
      'password': (file) => login(
        file,
      ).setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('x')),
      'protection of a field': (file) => login(
        file,
      ).setString(KdbxKeyCommon.PASSWORD, PlainValue('new password')),
      'custom field': (file) => login(file).removeString(KdbxKey('Custom')),
      'attachment': (file) => login(file).removeBinary(KdbxKey('a.txt')),
      'history': (file) => login(file).history.clear(),
      'date': (file) => login(
        file,
      ).times.creationTime.set(DateTime.utc(2001, 2, 3, 4, 5, 7)),
      'expiry': (file) => login(file).times.expires.set(false),
      'icon': (file) => login(file).icon.set(KdbxIcon.Apple),
      'custom icon': (file) => login(file).customIconUuid.set(null),
      'entry data': (file) => login(file).customData['plugin'] = 'x',
      'database data': (file) => file.body.meta.customData['plugin'] = 'x',
      'database name': (file) => file.body.meta.databaseName.set('x'),
      'group name': (file) => file.body.rootGroup.groups.first.name.set('x'),
      'place of an entry': (file) =>
          file.move(login(file), file.body.rootGroup),
      'number of entries': (file) => file.deletePermanently(login(file)),
      'deleted object': (file) =>
          file.ctx.addDeletedObject(KdbxUuid.random(), DateTime.utc(2020)),
    };
    for (final MapEntry(key: name, value: fault) in faults.entries) {
      test(name, () async {
        await expectLater(
          convertToKdbx4(_FaultyFormat(fault), original, credentials),
          checkFailed,
        );
      });
    }
  });

  test('never logs contents', () async {
    final logs = <String>[];
    final subscription = Logger.root.onRecord.listen(
      (record) => logs.add('${record.message} ${record.error}'),
    );
    addTearDown(subscription.cancel);
    await expectLater(
      convertToKdbx4(
        _FaultyFormat(
          (file) => login(
            file,
          ).setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('x')),
        ),
        original,
        credentials,
      ),
      checkFailed,
    );
    expect(logs, contains(contains('differs from the original: {Entry}')));
    expect(logs, everyElement(isNot(contains('password'))));
    expect(logs, everyElement(isNot(contains('Login'))));
  });
}
