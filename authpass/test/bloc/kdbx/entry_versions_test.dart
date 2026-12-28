import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/passkey_fixture.dart';

void main() {
  const password = FieldPart(KdbxKeyCommon.PASSWORD);
  final pin = FieldPart(KdbxKey('Support PIN'));
  final start = DateTime.utc(2026, 5, 11, 9);

  late KdbxFile file;
  late KdbxEntry entry;

  DateTime day(int day) => start.add(Duration(days: day));

  /// Changes the entry on [day] and saves it, unless it stays [unsaved].
  void change(
    int onDay,
    void Function(KdbxEntry entry) change, {
    bool unsaved = false,
  }) {
    withClock(Clock.fixed(day(onDay)), () {
      change(entry);
      if (!unsaved) {
        file.markClean(file.dirtyObjects);
      }
    });
  }

  void setPassword(int onDay, String value, {bool unsaved = false}) => change(
    onDay,
    (entry) => entry.setString(
      KdbxKeyCommon.PASSWORD,
      ProtectedValue.fromString(value),
    ),
    unsaved: unsaved,
  );

  String? textOf(KdbxEntry entry, FieldPart part) =>
      entry.getString(part.key)?.getText();

  List<String?> earlier(FieldPart part) => [
    for (final value in entry.earlierValues(part)) ...[
      textOf(value.version, part),
    ],
  ];

  setUp(() {
    withClock(Clock.fixed(start), () {
      file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
    });
    setPassword(0, 'first');
  });

  test('has nothing earlier for a new entry', () {
    expect(entry.earlierValues(password), isEmpty);
    expect(entry.versions, [entry]);
  });

  test('has the earlier passwords, the last one first', () {
    setPassword(10, 'second');
    // Not a new password.
    change(15, (e) => e.setString(KdbxKeyCommon.URL, PlainValue('a.example')));
    setPassword(20, 'third');

    final values = entry.earlierValues(password);
    expect(earlier(password), ['second', 'first']);
    expect([for (final v in values) v.until], [day(20), day(10)]);
    expect([for (final v in values) v.since], [day(10), day(0)]);
  });

  test('has each value once, and not the current one', () {
    setPassword(1, 'second');
    setPassword(2, 'first');
    setPassword(3, 'second');
    setPassword(4, 'third');
    setPassword(5, 'first');
    expect(earlier(password), ['third', 'second']);
  });

  test('puts versions in order which a merge added at the end', () {
    setPassword(1, 'second');
    setPassword(2, 'third');
    final versions = entry.history.toList();
    entry.history
      ..clear()
      ..addAll(versions.reversed);
    expect(earlier(password), ['second', 'first']);
  });

  test('does not know since when, if the versions before are gone', () {
    setPassword(1, 'second');
    setPassword(2, 'third');
    entry.history.removeAt(0);
    expect(entry.earlierValues(password).single.since, isNull);
  });

  test('ignores whether a value is protected', () {
    change(1, (e) => e.setString(pin.key, PlainValue('4417')));
    change(2, (e) => e.setString(pin.key, ProtectedValue.fromString('4417')));
    expect(earlier(pin), isEmpty);
  });

  test('has the value of a removed field', () {
    change(1, (e) => e.setString(pin.key, PlainValue('4417')));
    change(2, (e) => e.removeString(pin.key));
    expect(earlier(pin), ['4417']);
    expect(EntryPart.of(entry.versions), {password, pin});
  });

  test('brings back a password, and takes that back again', () {
    setPassword(1, 'second');
    final version = entry.earlierValues(password).single.version;
    late TreeChange back;
    change(2, (e) => back = TreeChange.useAgain(e, version, [password]));
    expect(textOf(entry, password), 'first');
    expect(earlier(password), ['second']);
    expect(entry.earlierValues(password).single.until, day(2));

    change(3, (_) => expect(back.undo(), isTrue));
    expect(textOf(entry, password), 'second');
    expect(earlier(password), ['first']);
  });

  test('keeps the current password, even if it was never saved', () {
    setPassword(1, 'second');
    setPassword(2, 'unsaved', unsaved: true);
    final version = entry.earlierValues(password).last.version;
    change(3, (e) => TreeChange.useAgain(e, version, [password]));
    expect(textOf(entry, password), 'first');
    expect(earlier(password), contains('unsaved'));
  });

  test('leaves alone what was changed again before undoing', () {
    setPassword(1, 'second');
    final version = entry.earlierValues(password).single.version;
    late TreeChange back;
    change(2, (e) => back = TreeChange.useAgain(e, version, [password]));
    setPassword(3, 'third');
    expect(back.undo(), isFalse);
    expect(textOf(entry, password), 'third');
  });

  test('does nothing if the value is the same', () {
    final before = entry.copyAsVersion();
    expect(TreeChange.useAgain(entry, before, [password]).isEmpty, isTrue);
    expect(entry.isDirty, isFalse);
  });

  test('brings back a passkey with all of its fields', () {
    final passkey = generatePasskey();
    change(1, (e) => KdbxPasskey.write(e, passkey));
    change(2, (e) {
      KdbxPasskey.fields.forEach(e.removeString);
    });
    expect(KdbxPasskey.isPresent(entry), isFalse);

    final version = entry.earlierValues(const PasskeyPart()).single.version;
    change(3, (e) => TreeChange.useAgain(e, version, [const PasskeyPart()]));
    expect(KdbxPasskey.read(entry)?.credentialId, passkey.credentialId);
    expect(
      entry.getString(KdbxPasskey.privateKey),
      isA<ProtectedValue>(),
    );
  });

  test('brings back a code together with its settings', () {
    change(1, (e) {
      e
        ..setString(
          KdbxTotp.seed,
          ProtectedValue.fromString('GEZDGNBVGY3TQOJQ'),
        )
        ..setString(KdbxTotp.settings, PlainValue('60;8'));
    });
    const url = 'otpauth://totp/x?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    change(2, (e) {
      e
        ..removeString(KdbxTotp.seed)
        ..removeString(KdbxTotp.settings)
        ..setString(KdbxTotp.otp, ProtectedValue.fromString(url));
    });
    final version = entry.earlierValues(const CodePart()).single.version;
    change(3, (e) => TreeChange.useAgain(e, version, [const CodePart()]));
    expect(entry.getString(KdbxTotp.otp), isNull);
    expect(KdbxTotp.read(entry)?.digits, 8);
  });

  test('brings back an attachment which was replaced', () {
    final part = AttachmentPart(KdbxKey('ticket.pdf'));
    void attach(KdbxEntry e, int byte) => e.createBinary(
      isProtected: false,
      name: 'ticket.pdf',
      bytes: Uint8List.fromList([byte]),
    );
    change(1, (e) => attach(e, 1));
    change(2, (e) {
      e.removeBinary(part.name);
      attach(e, 2);
    });
    final version = entry.earlierValues(part).single.version;
    late TreeChange back;
    change(3, (e) => back = TreeChange.useAgain(e, version, [part]));
    expect(entry.binaryEntries, hasLength(1));
    expect(entry.getBinary(part.name)?.value, [1]);
    expect(back.undo(), isTrue);
    expect(entry.getBinary(part.name)?.value, [2]);
  });

  test('copes with values which are no text', () {
    final damaged = ProtectedValue.fromBinary(Uint8List.fromList([0xff, 0xfe]));
    setPassword(1, 'second');
    change(
      2,
      (e) => e
        ..removeString(KdbxKeyCommon.PASSWORD)
        ..setString(KdbxKeyCommon.PASSWORD, damaged),
    );
    final version = entry.earlierValues(password).last.version;
    late TreeChange back;
    change(3, (e) => back = TreeChange.useAgain(e, version, [password]));
    expect(textOf(entry, password), 'first');
    expect(back.undo(), isTrue);
    expect(password.isSame(entry, version), isFalse);
  });

  test('saves and reads what was brought back', () async {
    setPassword(1, 'second');
    final version = entry.earlierValues(password).single.version;
    change(
      2,
      (e) => TreeChange.useAgain(e, version, [password]),
      unsaved: true,
    );
    final read = await KdbxFormat().read(
      await file.save(),
      kdbx3FixtureCredentials(),
    );
    final again = read.body.rootGroup.entries.single;
    expect(textOf(again, password), 'first');
    expect(
      textOf(again.earlierValues(password).single.version, password),
      'second',
    );
  });
}
