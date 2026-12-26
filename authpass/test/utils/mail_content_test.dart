import 'package:authpass/utils/mail_content.dart';
import 'package:enough_mail/enough_mail.dart';
import 'package:flutter_test/flutter_test.dart';

MailContent _plain(String text, {String subject = 'Hello'}) => MailContent.read(
  MimeMessage.parseFromText(
    [
      'From: Example <no-reply@example.com>',
      'Subject: $subject',
      'Content-Type: text/plain; charset=utf-8',
      'Content-Transfer-Encoding: 8bit',
      '',
      ...text.split('\n'),
    ].join('\r\n'),
  ),
  subject: subject,
);

MailContent _html(String html, {String subject = 'Hello'}) => MailContent.read(
  MimeMessage.parseFromText(
    [
      'From: Example <no-reply@example.com>',
      'Subject: $subject',
      'Content-Type: text/html; charset=utf-8',
      'Content-Transfer-Encoding: 8bit',
      '',
      html,
    ].join('\r\n'),
  ),
  subject: subject,
);

Future<LoadedMail> _load(String type, String text) => readMail(
  [
    'From: Example <no-reply@example.com>',
    'Content-Type: $type; charset=utf-8',
    'Content-Transfer-Encoding: 8bit',
    '',
    text,
  ].join('\r\n'),
  subject: 'Your code',
);

void main() {
  group('does not take long for', () {
    final numbers = 'code 123456 ' * 40000;
    final nested = '${'<div>' * 60000}Text${'</div>' * 60000}';
    for (final (name, type, text) in [
      ('a long line', 'text/plain', numbers),
      ('many lines', 'text/plain', numbers.replaceAll(' code', '\ncode')),
      ('open brackets', 'text/html', '<a' * 200000),
      ('nested elements', 'text/html', nested),
      ('hidden nesting', 'text/html', '${'<div></b>' * 5000}Text'),
      ('many elements', 'text/html', '<b>Text</b>' * 50000),
      ('nesting behind a bracket', 'text/html', '${'< <div>' * 60000}Text'),
      (
        'nesting in an attribute',
        'text/html',
        '${'<i a="></i>">' * 30000}Text',
      ),
      (
        'formatting which is repeated',
        'text/html',
        '<p>${[
          for (var number = 0; number < 2000; number++) ...['<b a=$number>'],
        ].join()}${'<p>Text' * 20000}',
      ),
      ('a long attribute', 'text/html', 'Text<b ${'x' * 400000}'),
      ('a long style', 'text/html', '<b style="${'display ' * 50000}">Text'),
      ('a link with dots', 'text/plain', 'https://example.com/${'.' * 90000}a'),
      ('almost a code', 'text/plain', 'code${'.' * 400}x A1B2C\n' * 1000),
      (
        'text about codes',
        'text/plain',
        '${'code${'.' * 30}' * 14}A1B2C\n' * 800,
      ),
      ('links', 'text/plain', 'https://' * 60000),
      ('links in a line', 'text/plain', 'https://a.b/c?d ' * 30000),
      (
        'links in each other',
        'text/html',
        '${'<a href="https://a.b/c"><table>' * 200}${'Text ' * 60000}',
      ),
      ('nested tables', 'text/html', '${'<div><table>' * 3900}Text'),
      (
        'ends of what never started',
        'text/html',
        '${'<div>' * 240}Text${'</li></dd></h1></form></body></html>' * 13900}',
      ),
      (
        'a long kind of document',
        'text/html',
        '<!DOCTYPE ${'x' * 400000}>Text',
      ),
      ('open comments', 'text/html', 'Text${'<!-- <style>' * 40000}'),
    ]) {
      test(name, () async {
        final watch = Stopwatch()..start();
        final (mime: _, :content) = await _load(type, text);
        printOnFailure('${watch.elapsed}');
        expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
        expect(content.text, isNotEmpty);
        expect(content.text.length, lessThanOrEqualTo(MailContent.maxText));
      });
    }
  });

  test('keeps the design of a large newsletter', () async {
    const open = '<table><tr><td>';
    const close = '</td></tr></table>';
    const item =
        '$open<a href="https://shop.example/a"><img alt="Shoe"></a>'
        '<p style="color:red"><b>Shoe</b> for <span>9</span></p>$close';
    final (mime: _, :content) = await _load(
      'text/html',
      '<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" '
          '"http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd"><html>'
          '<head><title>News</title><style>p { margin: 0 }</style></head><body>'
          '${open * 12}${item * 400}${close * 12}</body></html>',
    );
    expect(content.html, isNotNull);
    expect(content.text, startsWith('Shoe for 9'));
    expect(content.text, isNot(contains('margin')));
  });

  test('leaves styles out of a mail which is too large for a design', () async {
    final (mime: _, :content) = await _load(
      'text/html',
      '<style>p { margin: 0 }</style><!-- <b>secret</b> -->Hello '
          '${'<b>Text</b>' * 30000}',
    );
    expect(content.html, isNull);
    expect(content.text, startsWith('Hello Text'));
  });

  test('reads a mail beside the user interface', () async {
    final (:mime, :content) = await _load('text/plain', 'Your code: 482913');
    expect(content.code, '482913');
    expect(content.from?.email, 'no-reply@example.com');
    expect(content.isCut, isFalse);
    expect(mime.decodeTextPlainPart(), contains('482913'));
  });

  test('shows the text of a mail which nests too much', () async {
    final (mime: _, :content) = await _load(
      'text/html',
      '${'<div>' * 3000}Read this${'</div>' * 3000}',
    );
    expect(content.text, 'Read this');
    expect(content.html, isNull);
  });

  test('removes what turns a text around', () {
    expect(withoutDirections('photo\u202Egpj.exe'), 'photogpj.exe');
  });

  group('finds the code', () {
    for (final (text, code) in [
      ('Your verification code is 482913.', '482913'),
      ('482913 is your code. It expires in 10 minutes.', '482913'),
      ('Enter this code to sign in:\n\n482 913\n\nBye', '482913'),
      ('Your code: 482-913', '482913'),
      ('Security code\n4821\nIt is valid for 1440 minutes.', '4821'),
      ('Dein Bestätigungscode lautet 48291376', '48291376'),
      ('Tu código es 482913', '482913'),
      ('Ваш код: 482913', '482913'),
      ('您的验证码是 482913', '482913'),
      ('G-482913 is your Google verification code.', '482913'),
      ('Your code is K7P2QX', 'K7P2QX'),
      ('Use this code:\nAB12-CD34\n', 'AB12-CD34'),
      ('Use code 482913 to confirm your order 7718234.', '482913'),
      ('Your code is 482913.\n\n© 2026 Example, 90210 Beverly Hills', '482913'),
      ('Code 2041 confirms it is you.\nOr use 482913 as the code.', '482913'),
    ]) {
      test(text.split('\n').first, () => expect(_plain(text).code, code));
    }

    test('in the subject', () {
      final mail = _plain('Hi!', subject: '482913 is your login code');
      expect(mail.code, '482913');
    });

    test('which only the subject announces', () {
      final mail = _plain('Hi!\n\n482913\n\nBye', subject: 'Your login code');
      expect(mail.code, '482913');
    });
  });

  group('finds no code in', () {
    for (final text in [
      'Thank you for your order 482913.',
      'Your order number:\n482913',
      'Your discount code: SAVE20',
      'Discount code:\nSAVE20',
      'We moved to 1200 Main Street, postal code 90210.',
      'Call +43 660 123 456 for a new code.',
      'The code changes on 2026-12-26 at 14:3015.',
      'The code of conduct has 1200 € of fines.',
      'Happy new year 2026 from the Code Club!',
      'See https://example.com/code/482913 for more.',
      'Meeting ID 482913',
    ]) {
      test(text.split('\n').first, () => expect(_plain(text).code, isNull));
    }
  });

  test('groups a code', () {
    expect(MailContent.groupCode('482913'), '482 913');
    expect(MailContent.groupCode('48291376'), '4829 1376');
    expect(MailContent.groupCode('4821'), '4821');
    expect(MailContent.groupCode('K7P2QX'), 'K7P2QX');
  });

  group('finds the link', () {
    test('after what it is for', () {
      final mail = _plain(
        'Hi\nTo confirm your address open this link:\n'
        'https://example.com/c?t=1.\n'
        'Unsubscribe: https://example.com/verify/off\n',
      );
      expect(mail.link, Uri.parse('https://example.com/c?t=1'));
      expect(mail.code, isNull);
    });

    test('of a button', () {
      final mail = _html(
        '<a href="https://example.com">Example</a>'
        '<a href="https://example.com/x1"><b>Reset</b> password</a>'
        '<a href="https://example.com/reset/unsubscribe">Unsubscribe</a>',
      );
      expect(mail.link, Uri.parse('https://example.com/x1'));
    });

    test('unless it leads nowhere special', () {
      expect(_plain('News: https://example.com/news').link, isNull);
      expect(_html('<a href="javascript:verify()">Verify</a>').link, isNull);
    });
  });

  test('reads the text of a designed mail', () {
    final mail = _html(
      '<html><head><title>No</title><style>p { color: red }</style></head>'
      '<body><div style="display:none">Preview</div>'
      '<table><tr><td><h1>Hi  Ada</h1></td></tr>'
      '<tr><td>Your&nbsp;code</td></tr><tr><td><b>482 913</b></td></tr></table>'
      '<p>Bye<br>Example</p><script>x()</script></body></html>',
    );
    expect(mail.text, 'Hi Ada\n\nYour code\n\n482 913\n\nBye\nExample');
    expect(mail.code, '482913');
    expect(mail.from?.email, 'no-reply@example.com');
    expect(mail.html, isNotNull);
  });

  test('tells who does not belong to a website', () {
    const sites = ['https://www.example.co.uk/login', 'not a website'];
    expect(belongsToWebsites('mail.example.co.uk', sites), isTrue);
    expect(belongsToWebsites('example.com', sites), isFalse);
    expect(belongsToWebsites('example.com', const []), isNull);
    expect(belongsToWebsites('localhost', sites), isNull);

    expect(senderBelongsToWebsites('a@id.example.co.uk', sites), isTrue);
    expect(senderBelongsToWebsites('a@example.com', sites), isTrue);
    expect(senderBelongsToWebsites('a@example-shop.com', sites), isFalse);
    expect(senderBelongsToWebsites('"a@example.co.uk"@bad.com', sites), false);
    expect(senderBelongsToWebsites('a@example.com', const ['x']), isNull);
  });
}
