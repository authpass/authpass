import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Why a file is no table which can be imported.
enum CsvProblem {
  /// Not a text file, or not one in Unicode. The encoding is never guessed,
  /// because a wrong guess changes passwords.
  notText,

  /// There are no rows below the column names.
  empty,

  /// The quotes or the number of columns are wrong in [CsvException.line].
  malformed,
}

/// Has nothing of the content of the file, so that it can be logged.
class CsvException implements Exception {
  const CsvException(this.problem, {this.line});

  final CsvProblem problem;

  /// Where the row starts, counted from 1 like in a text editor.
  final int? line;

  @NonNls
  @override
  String toString() => 'CsvException{${problem.name}, line: $line}';
}

/// The rows of a CSV file. Every value is exactly the text in the file, never
/// trimmed or read as a number, because it can be a password.
class CsvTable {
  CsvTable._(this.columns, this.rows, this._records);

  /// Throws a [CsvException] for a file which cannot be read without guessing.
  factory CsvTable.decode(Uint8List bytes) => CsvTable.parse(_decode(bytes));

  factory CsvTable.parse(String text) {
    final records = _Reader(
      text,
      _separatorOf(text),
      hasEscapes: text.trimLeft().startsWith(_keePassColumns),
    ).read();
    if (records.length < 2) {
      throw const CsvException(CsvProblem.empty);
    }
    final columns = records.first.values;
    return CsvTable._(
      columns,
      [
        for (final record in records.skip(1)) ...[
          _fit(record, columns.length),
        ],
      ],
      records.sublist(1),
    );
  }

  /// The first row.
  final List<String> columns;

  /// Each has as many values as there are [columns].
  final List<List<String>> rows;

  /// The [rows] as they are in the file.
  final List<_Record> _records;

  /// Whether there is nothing but spaces and separators in a row.
  static bool isBlank(List<String> values) =>
      values.every((value) => value.trim().isEmpty);

  /// Throws a [CsvException] if a row ends before the column at [index]. It is
  /// most likely the next line of a note which was not quoted.
  void requireColumn(int index) {
    for (final record in _records) {
      if (record.values.length <= index && !isBlank(record.values)) {
        throw CsvException(CsvProblem.malformed, line: record.line);
      }
    }
  }

  /// Empty values at the end can be missing. More values than columns mean that
  /// a separator was not quoted, so nobody knows which value is cut in two.
  @NonNls
  static List<String> _fit(_Record record, int length) {
    final values = record.values;
    if (values.skip(length).any((value) => value.isNotEmpty)) {
      throw CsvException(CsvProblem.malformed, line: record.line);
    }
    return [
      ...values.take(length),
      for (var i = values.length; i < length; i++) ...[
        '',
      ],
    ];
  }
}

String _decode(Uint8List bytes) {
  final String text;
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    text = _decodeUtf16(bytes, Endian.little);
  } else if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    text = _decodeUtf16(bytes, Endian.big);
  } else {
    try {
      // Also drops a byte order mark.
      text = utf8.decode(bytes);
    } on FormatException {
      // It has the bytes, so it must not get any further.
      throw const CsvException(CsvProblem.notText);
    }
  }
  // Half of a pair in UTF-16 would become another character when it is stored.
  if (text.contains(nonNls('\u0000')) ||
      text.runes.any((rune) => rune >= 0xD800 && rune <= 0xDFFF)) {
    throw const CsvException(CsvProblem.notText);
  }
  return text;
}

String _decodeUtf16(Uint8List bytes, Endian endian) {
  if (bytes.length.isOdd) {
    throw const CsvException(CsvProblem.notText);
  }
  final data = ByteData.sublistView(bytes, 2);
  return String.fromCharCodes([
    for (var i = 0; i < data.lengthInBytes; i += 2) ...[
      data.getUint16(i, endian),
    ],
  ]);
}

/// How a file of KeePass starts. It is the only one known to write `\"` and
/// `\\` for a quote and a backslash. Anywhere else, a backslash is just that.
/// The rest of its columns is not needed to recognize it.
@NonNls
const _keePassColumns = '"Account","Login Name","Password"';

const _backslash = 0x5C;
const _quote = 0x22;
const _cr = 0x0D;
const _lf = 0x0A;
const _comma = 0x2C;
const _semicolon = 0x3B;
const _tab = 0x09;

/// The one which is used most often between the column names.
int _separatorOf(String text) {
  final counts = {_comma: 0, _semicolon: 0, _tab: 0};
  var quoted = false;
  for (final unit in text.trimLeft().codeUnits) {
    if (unit == _quote) {
      quoted = !quoted;
    } else if (!quoted) {
      if (unit == _cr || unit == _lf) {
        break;
      }
      if (counts[unit] case final count?) {
        counts[unit] = count + 1;
      }
    }
  }
  final most = counts.values.reduce(math.max);
  return counts.entries.firstWhere((entry) => entry.value == most).key;
}

typedef _Record = ({int line, List<String> values});

class _Reader {
  _Reader(this.text, this.separator, {required this.hasEscapes});

  final String text;
  final int separator;

  /// Whether a backslash inside of quotes belongs to the next character.
  final bool hasEscapes;

  int _position = 0;
  int _line = 1;

  bool get _atEnd => _position >= text.length;
  int get _next => text.codeUnitAt(_position);
  bool get _atLineBreak => !_atEnd && (_next == _cr || _next == _lf);

  /// Without blank lines.
  List<_Record> read() {
    final records = <_Record>[];
    while (!_atEnd) {
      if (_atLineBreak) {
        _skipLineBreak();
        continue;
      }
      final line = _line;
      final values = [_readValue(line)];
      while (!_atEnd && _next == separator) {
        _position++;
        values.add(_readValue(line));
      }
      records.add((line: line, values: values));
    }
    return records;
  }

  /// LastPass is known to end lines with two carriage returns and a line feed.
  void _skipLineBreak() {
    final start = _position;
    while (!_atEnd && _next == _cr) {
      _position++;
    }
    if (!_atEnd && _next == _lf) {
      _position++;
      _line++;
    } else {
      _line += _position - start;
    }
  }

  /// Stops at the separator, line break or end after the value.
  String _readValue(int line) {
    if (_atEnd || _next != _quote) {
      // A quote further inside is part of the value.
      final start = _position;
      while (!_atEnd && _next != separator && !_atLineBreak) {
        _position++;
      }
      final value = text.substring(start, _position);
      if (value.trimLeft().startsWith(nonNls('"'))) {
        // With spaces before the quote, nobody knows whether it is part of the
        // value.
        throw CsvException(CsvProblem.malformed, line: line);
      }
      return value;
    }
    _position++;
    final value = StringBuffer();
    var start = _position;
    while (!_atEnd) {
      final unit = _next;
      _position++;
      if (unit == _lf) {
        _line++;
      } else if (hasEscapes && unit == _backslash) {
        value.write(text.substring(start, _position - 1));
        if (_atEnd || (_next != _backslash && _next != _quote)) {
          break;
        }
        start = _position;
        _position++;
      } else if (unit == _quote) {
        value.write(text.substring(start, _position - 1));
        if (!_atEnd && _next == _quote) {
          // Two quotes stand for one.
          start = _position;
          _position++;
          continue;
        }
        if (_atEnd || _next == separator || _atLineBreak) {
          return value.toString();
        }
        break;
      }
    }
    // The quote was never closed, or there is text after it.
    throw CsvException(CsvProblem.malformed, line: line);
  }
}
