import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Large mail services with a name which is long enough to recognize it with a
/// typo.
@NonNls
const _services = [
  'gmail.com',
  'googlemail.com',
  'hotmail.com',
  'outlook.com',
  'yahoo.com',
  'icloud.com',
  'proton.me',
  'protonmail.com',
  'fastmail.com',
  't-online.de',
];

/// These exist, although they look like one of [_services] with a typo.
@NonNls
const _others = ['mail.com', 'email.com', 'ymail.com', 'cloud.com'];

/// What somebody probably meant with [email], or null if it looks right. Only
/// knows typos in the domain of large mail services.
@NonNls
String? emailWithoutTypo(String email) {
  final at = email.lastIndexOf('@');
  if (at <= 0) {
    return null;
  }
  final domain = email.substring(at + 1).toLowerCase();
  if (_services.contains(domain) || _others.contains(domain)) {
    return null;
  }
  for (final service in _services) {
    if (_isOneTypoAway(domain, service)) {
      return '${email.substring(0, at)}@$service';
    }
  }
  return null;
}

/// Whether one letter is missing, too much or another one, or two are swapped.
bool _isOneTypoAway(String typed, String right) {
  if ((typed.length - right.length).abs() > 1) {
    return false;
  }
  var start = 0;
  while (start < typed.length &&
      start < right.length &&
      typed[start] == right[start]) {
    start++;
  }
  var typedEnd = typed.length;
  var rightEnd = right.length;
  while (typedEnd > start &&
      rightEnd > start &&
      typed[typedEnd - 1] == right[rightEnd - 1]) {
    typedEnd--;
    rightEnd--;
  }
  final wrong = typed.substring(start, typedEnd);
  final missing = right.substring(start, rightEnd);
  return wrong.length <= 1 && missing.length <= 1 ||
      wrong.length == 2 &&
          missing.length == 2 &&
          wrong[0] == missing[1] &&
          wrong[1] == missing[0];
}
