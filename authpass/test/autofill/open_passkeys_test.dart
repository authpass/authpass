import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

void main() {
  test('only a passkey outside of the recycle bin counts', () {
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Synthetic',
    );
    final root = file.body.rootGroup;
    final entry = KdbxEntry.create(file, root)
      ..setString(KdbxKeyCommon.TITLE, PlainValue('Example'));
    root.addEntry(entry);
    expect(OpenPasskeys.isAnyIn([]), isFalse);
    expect(OpenPasskeys.isAnyIn([file]), isFalse);

    entry.setString(KdbxPasskey.relyingParty, PlainValue('example.com'));
    expect(OpenPasskeys.isAnyIn([file]), isTrue);

    file.deleteEntry(entry);
    expect(OpenPasskeys.isAnyIn([file]), isFalse);
  });
}
