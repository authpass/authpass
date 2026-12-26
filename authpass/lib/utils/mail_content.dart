import 'package:authpass/utils/constants.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:collection/collection.dart';
import 'package:enough_mail/enough_mail.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show HtmlParser;
// Only this can stop the parser.
// ignore: implementation_imports
import 'package:html/src/token.dart' show StartTagToken;
// ignore: implementation_imports
import 'package:html/src/tokenizer.dart' show HtmlTokenizer;
// ignore: implementation_imports
import 'package:html/src/treebuilder.dart' show TreeBuilder;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// A mail and what [MailContent] found in it.
typedef LoadedMail = ({MimeMessage mime, MailContent content});

/// Instead of what went wrong, which can quote the mail.
class UnreadableMail implements Exception {
  const UnreadableMail();
}

/// Reads what the server sent. Everybody can write a mail which takes long to
/// understand, so this doesn't happen on the thread of the user interface, and
/// stops trying after [limit].
Future<LoadedMail> readMail(
  @NonNls String source, {
  required String subject,
  Duration limit = const Duration(seconds: 5),
}) async {
  try {
    return await compute(_read, (source, subject)).timeout(limit);
  } catch (_) {
    // Neither the code nor the design, but maybe it can be read.
  }
  try {
    return await compute(_readSimple, source).timeout(limit);
  } catch (_) {
    throw const UnreadableMail();
  }
}

LoadedMail _readSimple(String source) {
  final mime = MimeMessage.parseFromText(source);
  return (mime: mime, content: MailContent.simple(mime));
}

LoadedMail _read((String, String) mail) {
  final (source, subject) = mail;
  final mime = MimeMessage.parseFromText(source);
  return (mime: mime, content: MailContent.read(mime, subject: subject));
}

/// What somebody wants from a mail: its text, and above all the code or the
/// link for which it was sent.
class MailContent {
  MailContent._({
    required this.text,
    required this.html,
    required this.from,
    required this.attachments,
    required this.code,
    required this.link,
  });

  factory MailContent.read(MimeMessage mail, {required String subject}) {
    final source = _notBlank(mail.decodeTextHtmlPart());
    final body = source == null ? null : _parse(source);
    final html = body == null ? null : source;
    final designed = body == null ? null : _HtmlText.read(body);
    final plain = _notBlank(mail.decodeTextPlainPart());
    final text = _readable(plain ?? designed?.text ?? _withoutTags(source));
    final lines = _lines(text);
    return MailContent._(
      text: text,
      html: html,
      from: _from(mail),
      attachments: _attachments(mail),
      code: _findCode(subject.trim(), lines),
      link: _findLink([
        ...?designed?.links,
        if (designed == null || designed.links.isEmpty) ...[
          ..._textLinks(lines),
        ],
      ]),
    );
  }

  /// Only the text, which takes no time to find.
  factory MailContent.simple(MimeMessage mail) => MailContent._(
    text: _readable(
      _notBlank(mail.decodeTextPlainPart()) ??
          _withoutTags(mail.decodeTextHtmlPart()),
    ),
    html: null,
    from: _from(mail),
    attachments: _attachments(mail),
    code: null,
    link: null,
  );

  static String? _withoutTags(String? html) => html == null
      ? null
      : _withoutHidden(html)
            .replaceAll(_tag, CharConstants.space)
            .replaceAll(_HtmlText._spaces, CharConstants.space);

  static String _readable(String? text) => _first(
    (text ?? CharConstants.empty)
        .replaceAll(nonNls('\r'), CharConstants.empty)
        .trim(),
    maxText,
  );

  /// Longer texts are cut, because showing them takes too long.
  static const maxText = 100000;

  static MailAddress? _from(MimeMessage mail) => mail
      .decodeHeaderMailAddressValue(MailConventions.headerFrom)
      ?.firstOrNull;

  static List<ContentInfo> _attachments(MimeMessage mail) =>
      mail.findContentInfo(disposition: ContentDisposition.attachment);

  /// Without any design. Made from [html] if the mail has nothing else.
  final String text;

  /// Whether there is more than [text] has.
  bool get isCut => text.length >= maxText;

  /// The version with a design, if there is one.
  final String? html;

  /// Who wrote this, as far as they say. Everybody can claim to be somebody
  /// else.
  final MailAddress? from;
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

/// The [text] of a sender without characters which change its direction. They
/// can make one address, or one kind of file, look like another.
String withoutDirections(@NonNls String text) =>
    text.replaceAll(_directions, CharConstants.empty);

final _directions = RegExp(
  r'[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]', // NON-NLS
);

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

/// A code is near the top, and never in the middle of a long paragraph.
const _maxCodeLines = 300;
const _maxCodeLine = 500;

String? _findCode(String subject, List<String> body) {
  final lines = [
    _first(subject, _maxCodeLine),
    ...body
        .take(_maxCodeLines)
        .map(
          (line) => _first(
            line.replaceAll(_url, CharConstants.space).trim(),
            _maxCodeLine,
          ),
        ),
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
        if (pattern == _mixed &&
            !alone &&
            !_announcesCode.hasMatch(_last(before, 40))) {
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

/// What is in [text] just before [end].
String _before(String text, int end, int length) =>
    text.substring(end > length ? end - length : 0, end);

String _first(String text, int length) =>
    text.length > length ? text.substring(0, length) : text;

// Links

typedef _Link = ({String label, Uri uri});

/// One mail can have thousands of links in a line, or in each other.
const _maxLabel = 300;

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

@NonNls
const _endOfSentence = '.,;:!?)]';

String _withoutEndOfSentence(@NonNls String link) {
  var end = link.length;
  while (end > 0 && _endOfSentence.contains(link[end - 1])) {
    end--;
  }
  return link.substring(0, end);
}

/// The links in a plain text, with what is written before them.
Iterable<_Link> _textLinks(List<String> lines) sync* {
  for (final (index, line) in lines.indexed) {
    for (final match in _url.allMatches(line)) {
      final uri = _webAddress(_withoutEndOfSentence(match[0]!));
      if (uri == null) {
        continue;
      }
      final before = _before(line, match.start, _maxLabel).trim();
      yield (
        label: before.isEmpty && index > 0
            ? _last(lines[index - 1], _maxLabel)
            : before,
        uri: uri,
      );
    }
  }
}

final _tag = RegExp(r'</?[a-zA-Z][^<>]*>'); // NON-NLS

/// The start and the end of what is no text.
final _hiddenStart = RegExp(
  r'<(?:!--|(style|script)\b)', // NON-NLS
  caseSensitive: false,
);
final _commentEnd = RegExp('-->'); // NON-NLS
final _styleEnd = RegExp('</style', caseSensitive: false); // NON-NLS
final _scriptEnd = RegExp('</script', caseSensitive: false); // NON-NLS

/// Without comments, styles and scripts, also if they are not closed.
String _withoutHidden(String html) {
  final buffer = StringBuffer();
  var position = 0;
  while (true) {
    final start = _hiddenStart.allMatches(html, position).firstOrNull;
    buffer.write(html.substring(position, start?.start));
    if (start == null) {
      return buffer.toString();
    }
    final end = switch (start[1]?.toLowerCase()) {
      null => _commentEnd,
      'style' => _styleEnd, // NON-NLS
      _ => _scriptEnd,
    }.allMatches(html, start.end).firstOrNull;
    if (end == null) {
      return buffer.toString();
    }
    // The rest of the end tag is not text either.
    buffer.write(CharConstants.space);
    final close = html.indexOf(nonNls('>'), end.start);
    if (close < 0) {
      return buffer.toString();
    }
    position = close + 1;
  }
}

/// The parser takes very long for these, and nobody writes them.
final _longName = RegExp(
  r'</?[a-zA-Z][^\s/>]{100}|<![a-zA-Z][^>]{1000}', // NON-NLS
);

/// Null if it takes too long to read [html] or to show it. This reads it in the
/// same way as the widget which shows it, because other ways lead to another
/// tree.
List<dom.Node>? _parse(String html) {
  if (_longName.hasMatch(html)) {
    return null;
  }
  try {
    return HtmlParser(
      _LimitedTokenizer(html),
      tree: _LimitedTree(),
    ).parseFragment().nodes;
  } on _TooLarge {
    return null;
  }
}

class _TooLarge implements Exception {
  const _TooLarge();
}

/// Stops before all the tags take too long. For each, the parser can look at
/// every element which is open, also if nothing comes of it.
class _LimitedTokenizer extends HtmlTokenizer {
  _LimitedTokenizer(super.doc) : super(parseMeta: false);

  static const _maxWork = 3000000;

  int _work = 0;

  @override
  bool moveNext() {
    _work += 1 + parser!.tree.openElements.length;
    if (_work > _maxWork) {
      throw const _TooLarge();
    }
    return super.moveNext();
  }
}

/// Stops at limits which real newsletters don't reach. A short mail can have
/// millions of elements, because the parser repeats those which are not closed.
class _LimitedTree extends TreeBuilder {
  _LimitedTree() : super(true);

  static const _maxElements = 20000;
  static const _maxDepth = 250;

  int _elements = 0;

  @override
  dom.Element insertElement(StartTagToken token) {
    if (++_elements > _maxElements || openElements.length > _maxDepth) {
      throw const _TooLarge();
    }
    return super.insertElement(token);
  }
}

/// The text of a mail which has only a designed version.
class _HtmlText {
  _HtmlText._();

  factory _HtmlText.read(List<dom.Node> nodes) {
    final text = _HtmlText._();
    nodes.forEach(text._visit);
    return text;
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

  static String _label(dom.Element link) {
    final buffer = StringBuffer();
    void add(dom.Node node) {
      if (buffer.length > _maxLabel) {
        return;
      }
      if (node is dom.Text) {
        buffer.write(_first(node.data, _maxLabel));
      } else if (node is dom.Element && node.localName == nonNls('img')) {
        buffer
          ..write(CharConstants.space)
          ..write(node.attributes[nonNls('alt')] ?? CharConstants.empty)
          ..write(CharConstants.space);
      } else {
        node.nodes.forEach(add);
      }
    }

    add(link);
    return buffer.toString().replaceAll(_spaces, CharConstants.space).trim();
  }
}
