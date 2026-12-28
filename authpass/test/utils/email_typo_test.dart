import 'package:authpass/utils/email_typo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds typos in large mail services', () {
    for (final (typed, meant) in [
      ('alex@gmial.com', 'alex@gmail.com'),
      ('alex@gmal.com', 'alex@gmail.com'),
      ('alex@gmaill.com', 'alex@gmail.com'),
      ('alex@gnail.com', 'alex@gmail.com'),
      ('alex@gmail.con', 'alex@gmail.com'),
      ('alex@gmail.co', 'alex@gmail.com'),
      ('alex@gmailcom', 'alex@gmail.com'),
      ('Alex.B@GMIAL.com', 'Alex.B@gmail.com'),
      ('alex@outlok.com', 'alex@outlook.com'),
      ('alex@icluod.com', 'alex@icloud.com'),
      ('alex@t-onlin.de', 'alex@t-online.de'),
    ]) {
      expect(emailWithoutTypo(typed), meant, reason: typed);
    }
  });

  test('leaves everything else alone', () {
    for (final email in [
      'alex@gmail.com',
      'alex@Gmail.com',
      'alex@googlemail.com',
      'alex@mail.com',
      'alex@email.com',
      'alex@ymail.com',
      'alex@cloud.com',
      'alex@example.com',
      'alex@gmx.at',
      'alex@yahoo.co.uk',
      'alex@hotmail.fr',
      'alex@mail.gmail.com',
      'alex',
      '@gmial.com',
      'alex@',
      '',
    ]) {
      expect(emailWithoutTypo(email), isNull, reason: email);
    }
  });
}
