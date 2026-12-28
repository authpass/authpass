import 'package:clock/clock.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// A code which AuthPass Cloud sent, to confirm something about the account. The
/// [secret] must never be logged.
class CloudAccountCode {
  const CloudAccountCode({
    required this.secret,
    required this.length,
    required this.expiresAt,
  });

  /// The code only works together with it.
  final String secret;
  final int length;
  final DateTime expiresAt;

  bool get hasRunOut => !clock.now().isBefore(expiresAt);
}

/// What somebody typed, and the request it belongs to.
typedef TypedCloudCode = ({CloudAccountCode sent, String code});

/// Why AuthPass Cloud doesn't do something with the account.
enum CloudAccountRefusal {
  wrongCode,

  /// The code had its time.
  expired,

  /// The code was used, replaced, or tried too often.
  ended,

  /// This device signed in with a link, so it can't do that without a code from
  /// the address of the account.
  deviceWithoutCode,

  /// The new address has an account of its own.
  addressInUse,
}

class CloudAccountRefusedException implements Exception {
  const CloudAccountRefusedException(
    this.reason, {
    this.isCurrentAddress = false,
    this.triesLeft = 0,
  });

  final CloudAccountRefusal reason;

  /// Whether it is about the code from the address of the account, and not the
  /// one from a new address.
  final bool isCurrentAddress;

  /// Only for [CloudAccountRefusal.wrongCode].
  final int triesLeft;

  @NonNls
  @override
  String toString() => 'CloudAccountRefusedException{${reason.name}}';
}
