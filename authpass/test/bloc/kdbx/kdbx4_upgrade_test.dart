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

  test('accepts both spellings of booleans', () async {
    // AuthPass wrote them in lower case before kdbx 2.9.
    final file = await format.read(original, credentials);
    final expires = login(file).times.node.getElement('Expires')!;
    final digest = KdbxContentDigest.of(file);
    for (final spelling in ['true', 'True']) {
      expires.innerText = spelling;
      expect(digest.differences(KdbxContentDigest.of(file)), isEmpty);
    }
    expires.innerText = 'False';
    expect(digest.differences(KdbxContentDigest.of(file)), {'Entry'});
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

  test('converts a database without compression', () async {
    final uncompressed = await createKdbx3Fixture(compressed: false);
    final converted = await convertToKdbx4(format, uncompressed, credentials);
    expect(converted.entryCount, 2);
    final file = await format.read(converted.bytes, credentials);
    expect(file.header.version, greaterThanOrEqualTo(KdbxVersion.V4));
  });

  test('keeps data added by KDBX 4.1 and protected empty fields', () async {
    final source = await format.read(original, credentials);
    final meta = source.body.meta;
    final icon = meta.customIcons.keys.first!;
    meta.setCustomIconName(icon, 'Synthetic icon');
    meta.customData['dated'] = 'value';
    source.body.rootGroup.groups.first.tags.set('a;b');
    login(source)
      ..setString(KdbxKey('Protected'), ProtectedValue.fromString(''))
      ..qualityCheck = false;
    final bytes = await source.save();
    expect((await format.read(bytes, credentials)).header.version.major, 3);

    final converted = await convertToKdbx4(format, bytes, credentials);
    final file = await format.read(converted.bytes, credentials);
    expect(file.header.version, KdbxVersion.V4_1);
    expect(file.body.meta.customIcons[icon]!.name, 'Synthetic icon');
    expect(file.body.meta.customData.lastModificationTime('dated'), isNotNull);
    expect(file.body.rootGroup.groups.first.tags.get(), 'a;b');
    expect(login(file).qualityCheck, isFalse);
    expect(
      login(file).getString(KdbxKey('Protected')),
      ProtectedValue.fromString(''),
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
