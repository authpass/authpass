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

/// Somebody signed in to an account which was deleted. It is still there for some
/// days, and only comes back if they want that.
class DeletedCloudAccount {
  const DeletedCloudAccount({
    required this.key,
    required this.signedInAt,
    required this.email,
    required this.erasedAt,
    required this.vaults,
    required this.mailAddresses,
  });

  /// Only good for deciding about the account. Must never be logged.
  final String key;

  /// When the email for signing in was sent.
  final DateTime signedInAt;

  /// Personal data, must never be logged.
  final String? email;

  /// Nothing is left of it after that.
  final DateTime erasedAt;
  final int vaults;
  final int mailAddresses;
}

/// It is too late to decide about the account: a deleted one was taken back or
/// erased already, or one which should stay is closed.
class CloudAccountGoneException implements Exception {
  const CloudAccountGoneException();

  @NonNls
  @override
  String toString() => 'CloudAccountGoneException{}';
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
