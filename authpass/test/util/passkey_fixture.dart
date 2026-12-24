import 'dart:typed_data';

import 'package:authpass_passkey/passkey.dart';

/// A synthetic passkey with a new random key.
Passkey generatePasskey({String username = 'jane'}) => Passkey.generate(
  relyingParty: 'example.com',
  username: username,
  userHandle: Uint8List.fromList([1, 2, 3]),
  algorithms: const [-7],
);
