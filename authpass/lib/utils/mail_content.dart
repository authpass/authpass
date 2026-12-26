import 'package:authpass/utils/constants.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:collection/collection.dart';
import 'package:enough_mail/enough_mail.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// What somebody wants from a mail: its text, and above all the code or the
/// link for which it was sent.
class MailContent {
  MailContent._({
    required this.text,
    required this.html,
    required this.from,
    required this.date,
    required this.attachments,
    required this.code,
    required this.link,
  });

  factory MailContent.read(MimeMessage mail, {required String subject}) {
    final html = _notBlank(mail.decodeTextHtmlPart());
    final designed = html == null ? null : _HtmlText.read(html);
    final plain = _notBlank(mail.decodeTextPlainPart());
    final text = (plain ?? designed?.text ?? CharConstants.empty)
        .replaceAll(nonNls('\r'), CharConstants.empty)
        .trim();
    final lines = _lines(text);
    return MailContent._(
      text: text,
      html: html,
      from: mail
          .decodeHeaderMailAddressValue(MailConventions.headerFrom)
          ?.firstOrNull,
      date: mail.decodeHeaderDateValue(MailConventions.headerDate),
      attachments: mail.findContentInfo(
        disposition: ContentDisposition.attachment,
      ),
      code: _findCode(subject.trim(), lines),
      link: _findLink([
        ...?designed?.links,
        if (designed == null || designed.links.isEmpty) ...[
          ..._textLinks(lines),
        ],
      ]),
    );
  }

  /// Without any design. Made from [html] if the mail has nothing else.
  final String text;

  /// The version with a design, if there is one.
  final String? html;

  /// Who wrote this, as far as they say. Everybody can claim to be somebody
  /// else.
  final MailAddress? from;
  final DateTime? date;
  final List<ContentInfo> attachments;

  /// The code to type in somewhere, without spaces.
  final String? code;

  /// Where the mail wants somebody to confirm something or to sign in.
  final Uri? link;

  /// [code] in groups, which are easier to read.
  static String groupCode(@NonNls String code) =>
      switch (_onlyDigits.hasMatch(code) ? code.length : 0) {
        6 => nonNls('${code.substring(0, 3)} ${code.substring(3)}'),
        8 => nonNls('${code.substring(0, 4)} ${code.substring(4)}'),
        _ => code,
      };

  static final _onlyDigits = RegExp(r'^\d+$'); // NON-NLS
}

/// Whether [host] belongs to one of the [websites] of an entry. Null if those
/// or the host say nothing about it.
bool? belongsToWebsites(@NonNls String host, Iterable<String> websites) {
  final matcher = CredentialMatcher.instance;
  final domain = matcher.registrableDomain(host);
  final domains = websites.map(matcher.registrableDomain).nonNulls.toSet();
  return domain == null || domains.isEmpty ? null : domains.contains(domain);
}

/// Whether [address] looks like one of those who run the [websites] of an
/// entry. The same name in another country is no reason to warn.
bool? senderBelongsToWebsites(
  @NonNls String address,
  Iterable<String> websites,
) {
  final host = domainOf(address);
  final belongs = belongsToWebsites(host, websites);
  if (belongs != false) {
    return belongs;
  }
  final matcher = CredentialMatcher.instance;
  String? name(String url) =>
      matcher.registrableDomain(url)?.split(nonNls('.')).first;
  return websites.map(name).contains(name(host));
}

/// What is after the @.
String domainOf(@NonNls String address) =>
    address.substring(address.lastIndexOf(nonNls('@')) + 1);

String? _notBlank(String? text) =>
    text == null || text.trim().isEmpty ? null : text;

List<String> _lines(String text) => text
    .split(CharConstants.newLine)
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();

final _url = RegExp(r'https?://[^\s<>"]+'); // NON-NLS

// Codes

/// Digits, also in two groups. Not a part of a longer number, an amount, a
/// date, a time or a phone number.
final _digits = RegExp(
  nonNls(
    r'(?<![\w.,/#+@=&€$£])(?<![€$£] )(?<!\d[ \u00a0:-])'
    r'(\d{3}[ \u00a0-]\d{3}|\d{4}[ \u00a0-]\d{4}|\d{4,8})'
    r'(?![\w/@%€$£]|[.,:-]\d|[ \u00a0]\d\d)'
    r'(?!\s*(?:%|€|\$|£|EUR\b|USD\b|GBP\b|minute|min\b|hour|second|day|Minute|'
    r'Stunde|Sekunde|Tag))',
  ),
);

/// Capital letters with digits.
final _mixed = RegExp(
  nonNls(
    r'(?<![\w.,/#+@=&-])(?=[A-Z-]*\d)(?=[\d-]*[A-Z])'
    r'([A-Z\d]{5,10}|[A-Z\d]{3,5}-[A-Z\d]{3,5})(?![\w/@-]|\.\w)',
  ),
);

final _codeWord = RegExp(
  nonNls(
    r'codes?\b|verification|one[- ]time|\botp\b|\bpin\b|\btan\b|einmal|'
    r'bestätigung|c[oó]digo|codice|vérification|verificatie|koodi|\bkod\b|'
    r'\bkód\b|код|пароль|验证码|驗證碼|代码|コード|認証|인증',
  ),
  caseSensitive: false,
);

/// These have nothing to do with signing in.
final _otherCode = RegExp(
  nonNls(
    r'(?:post|postal|zip|area|country|error|source|qr|bar|promo|discount|'
    r'coupon)[ -]?codes?|codes? of conduct',
  ),
  caseSensitive: false,
);

bool _isAboutCode(String text) =>
    _codeWord.hasMatch(text.replaceAll(_otherCode, CharConstants.space));

/// What belongs to another number, or to another kind of code.
final _otherNumber = RegExp(
  nonNls(
    r'order|bestell|invoice|rechnung|factur|fattura|track|sendung|customer|'
    r'kunden|phone|telefon|\btel\b|\bfax|ticket|\bcase\b|reference|referenz|'
    r'booking|buchung|reservation|account n|konton|postcode|postal|'
    r'\bzip\b|zipcode|\bplz\b|promo|coupon|voucher|discount|gutschein|rabatt|'
    r'country code|error code|©|copyright',
  ),
  caseSensitive: false,
);

/// The end of a line which leads to a code.
final _announcesCode = RegExp(
  nonNls(
    r'(?:codes?|c[oó]digo|codice|koodi|код)\W*(?:is|ist|lautet|est|es|è)?\W*$',
  ),
  caseSensitive: false,
);

final _year = RegExp(r'^(?:19|20)\d\d$'); // NON-NLS

String? _findCode(String subject, List<String> body) {
  final lines = [
    subject,
    ...body.map((line) => line.replaceAll(_url, CharConstants.space).trim()),
  ].where((line) => line.isNotEmpty).toList();
  final aboutCode = _isAboutCode(subject);
  String? best;
  // Less than this can be any number.
  var bestScore = 2;
  for (final (index, line) in lines.indexed) {
    for (final pattern in [_digits, _mixed]) {
      for (final match in pattern.allMatches(line)) {
        final value = match[1]!;
        final before = line.substring(0, match.start);
        final after = line.substring(match.end);
        final previous = lines.sublist(index < 2 ? 0 : index - 2, index);
        final alone = !_hasWords(before) && !_hasWords(after);
        final lead = alone
            ? previous.lastOrNull ?? CharConstants.empty
            : before;
        if (_otherNumber.hasMatch(_last(lead, 30))) {
          continue;
        }
        final int near;
        if (_isAboutCode(_last(before, 80)) ||
            _isAboutCode(_first(after, 80))) {
          near = 3;
        } else if (previous.any(_isAboutCode)) {
          near = 2;
        } else {
          near = 0;
        }
        if (near == 0 && !(alone && aboutCode)) {
          continue;
        }
        if (pattern == _mixed && !alone && !_announcesCode.hasMatch(before)) {
          continue;
        }
        final score =
            near +
            (alone ? 2 : 0) +
            (aboutCode ? 1 : 0) +
            (value.length >= 6 ? 1 : 0) -
            (_year.hasMatch(value) ? 3 : 0);
        if (score > bestScore) {
          bestScore = score;
          best = pattern == _digits
              ? value.replaceAll(RegExp(nonNls(r'\D')), CharConstants.empty)
              : value;
        }
      }
    }
  }
  return best;
}

final _word = RegExp(r'[\p{L}\p{N}]', unicode: true); // NON-NLS

bool _hasWords(String text) => _word.hasMatch(text);

String _last(String text, int length) =>
    text.length > length ? text.substring(text.length - length) : text;

String _first(String text, int length) =>
    text.length > length ? text.substring(0, length) : text;

// Links

typedef _Link = ({String label, Uri uri});

final _actionWord = RegExp(
  nonNls(
    r'verif|confirm|activat|reset|sign[- ]?in\b|log[- ]?in\b|magic|unlock|'
    r'approve|bestätig|aktivier|zurücksetz|anmeld|einlogg|vérifi|réinitial|'
    r'connexion|connecter|restablec|iniciar|conferm|attiva|reimposta|accedi|'
    r'bevestig|activeer|inlogg|vahvista|aktivoi|kirjaudu|подтверд|підтверд|'
    r'активир|активув|сброс|войти|увійти|确认|確認|验证|驗證|重置|登录|登錄',
  ),
  caseSensitive: false,
);

final _otherLink = RegExp(
  nonNls(
    r'unsubscribe|opt[- ]?out|abmeld|abbestell|désabonn|desinscri|darse de baja|'
    r'disiscri|uitschrijv|preferences|einstellungen|privacy|datenschutz|terms|'
    r'support|help|hilfe|contact|kontakt|imprint|impressum|view in browser|'
    r'im browser|отписаться|відписатися|not you|didn.t (?:request|sign|create)',
  ),
  caseSensitive: false,
);

Uri? _findLink(List<_Link> links) {
  Uri? best;
  var bestScore = 0;
  for (final (:label, :uri) in links) {
    if (_otherLink.hasMatch(label) || _otherLink.hasMatch(uri.path)) {
      continue;
    }
    final score =
        (_actionWord.hasMatch(label) ? 2 : 0) +
        (_actionWord.hasMatch(uri.path) ? 1 : 0);
    if (score > bestScore) {
      bestScore = score;
      best = uri;
    }
  }
  return best;
}

Uri? _webAddress(String? link) {
  final uri = Uri.tryParse(link?.trim() ?? CharConstants.empty);
  return uri != null &&
          (uri.isScheme(nonNls('https')) || uri.isScheme(nonNls('http'))) &&
          uri.host.isNotEmpty
      ? uri
      : null;
}

final _endOfSentence = RegExp(r'[.,;:!?)\]]+$'); // NON-NLS

/// The links in a plain text, with what is written before them.
Iterable<_Link> _textLinks(List<String> lines) sync* {
  for (final (index, line) in lines.indexed) {
    for (final match in _url.allMatches(line)) {
      final uri = _webAddress(
        match[0]!.replaceFirst(_endOfSentence, CharConstants.empty),
      );
      if (uri == null) {
        continue;
      }
      final before = line.substring(0, match.start).trim();
      yield (
        label: before.isEmpty && index > 0 ? lines[index - 1] : before,
        uri: uri,
      );
    }
  }
}

/// The text of a mail which has only a designed version.
class _HtmlText {
  _HtmlText._();

  factory _HtmlText.read(String html) {
    final result = _HtmlText._();
    final body = html_parser.parse(html).body;
    if (body != null) {
      result._visit(body);
    }
    return result;
  }

  static final Set<String> _hidden = nonNls({
    'script',
    'style',
    'head',
    'title',
    'noscript',
    'template',
  });
  static final Set<String> _paragraphs = nonNls({
    'p',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'ul',
    'ol',
    'table',
    'blockquote',
    'pre',
    'hr',
  });
  static final Set<String> _blocks = nonNls({
    'div',
    'li',
    'tr',
    'section',
    'article',
    'header',
    'footer',
    'center',
  });
  static final _notShown = RegExp(
    r'display\s*:\s*none|visibility\s*:\s*hidden', // NON-NLS
    caseSensitive: false,
  );
  // Also what newsletters put behind their hidden preview.
  static final _spaces = RegExp(
    r'[\s\u00a0\u00ad\u034f\u200b-\u200f\u2007\ufeff]+', // NON-NLS
  );

  final _buffer = StringBuffer();
  final links = <_Link>[];

  String get text => _buffer
      .toString()
      .split(CharConstants.newLine)
      .map((line) => line.trim())
      .join(CharConstants.newLine)
      .replaceAll(RegExp(nonNls(r'\n{3,}')), nonNls('\n\n'))
      .trim();

  void _visit(dom.Node node) {
    if (node is dom.Text) {
      _buffer.write(node.data.replaceAll(_spaces, CharConstants.space));
      return;
    }
    if (node is! dom.Element) {
      return;
    }
    final name = node.localName;
    if (_hidden.contains(name) ||
        _notShown.hasMatch(
          node.attributes[nonNls('style')] ?? CharConstants.empty,
        )) {
      return;
    }
    final end = switch (name) {
      _ when _paragraphs.contains(name) => nonNls('\n\n'),
      _ when _blocks.contains(name) => CharConstants.newLine,
      'td' || 'th' => CharConstants.space, // NON-NLS
      _ => CharConstants.empty,
    };
    _buffer.write(end);
    switch (name) {
      case 'br': // NON-NLS
        _buffer.write(CharConstants.newLine);
      case 'a': // NON-NLS
        if (_webAddress(node.attributes[nonNls('href')]) case final uri?) {
          links.add((label: _label(node), uri: uri));
        }
    }
    node.nodes.forEach(_visit);
    _buffer.write(end);
  }

  static String _label(dom.Element link) => [
    link.text,
    ...link
        .querySelectorAll(nonNls('img'))
        .map((image) => image.attributes[nonNls('alt')] ?? CharConstants.empty),
  ].join(CharConstants.space).replaceAll(_spaces, CharConstants.space).trim();
}
