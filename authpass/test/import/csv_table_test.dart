import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/import/csv_table.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Matcher throwsProblem(CsvProblem problem, {int? line}) => throwsA(
    isA<CsvException>()
        .having((e) => e.problem, 'problem', problem)
        .having((e) => e.line, 'line', line),
  );

  group('values', () {
    // Everything here is a possible password.
    for (final value in [
      '007123',
      '1234567890123456789012',
      '1e5',
      '1.50',
      '-0',
      '+4312345',
      '0x1F',
      'NaN',
      'true',
      ' lead and trail ',
      'a"b',
      "'x'",
      r'\n',
      '=1+1',
      'pässwörd 🔑',
    ]) {
      test('keeps $value', () {
        final table = CsvTable.parse('name,password\nA,$value\n');
        expect(table.rows, [
          ['A', value],
        ]);
      });
    }

    test('keeps separators, quotes and line breaks in quotes', () {
      final table = CsvTable.parse(
        'name,notes,password\r\n"A, Inc.","one\r\ntwo","a""b,c"""\r\nB,"",""\r\n',
      );
      expect(table.rows, [
        ['A, Inc.', 'one\r\ntwo', 'a"b,c"'],
        ['B', '', ''],
      ]);
    });
  });

  group('rows', () {
    for (final (name, lineBreak) in [
      ('LF', '\n'),
      ('CR LF', '\r\n'),
      ('CR', '\r'),
      ('CR CR LF', '\r\r\n'),
      ('blank lines', '\n\n'),
    ]) {
      test('end with $name', () {
        final table = CsvTable.parse(
          ['a,b', '1,2', '3,4', ''].join(lineBreak),
        );
        expect(table.columns, ['a', 'b']);
        expect(table.rows, [
          ['1', '2'],
          ['3', '4'],
        ]);
      });
    }

    test('can end without a line break', () {
      expect(CsvTable.parse('a,b\n1,').rows, [
        ['1', ''],
      ]);
    });

    test('can miss empty values at the end', () {
      expect(CsvTable.parse('a,b,c\n1').rows, [
        ['1', '', ''],
      ]);
    });

    test('can have empty values too many', () {
      expect(CsvTable.parse('a,b\n1,2,,').rows, [
        ['1', '2'],
      ]);
    });
  });

  group('separator', () {
    for (final (name, separator) in [
      ('comma', ','),
      ('semicolon', ';'),
      ('tab', '\t'),
    ]) {
      test('can be a $name', () {
        final table = CsvTable.parse(
          'name${separator}password\nA$separator"x${separator}y"\n',
        );
        expect(table.columns, ['name', 'password']);
        expect(table.rows, [
          ['A', 'x${separator}y'],
        ]);
      });
    }

    test('others are part of the value', () {
      expect(CsvTable.parse('name;password\nA;x,y\t').rows, [
        ['A', 'x,y\t'],
      ]);
      expect(CsvTable.parse('name,password\nA,x;;;y').rows, [
        ['A', 'x;;;y'],
      ]);
    });

    test('is not taken from a quoted column name', () {
      expect(CsvTable.parse('"a;b;c",d\n1,2').columns, ['a;b;c', 'd']);
    });
  });

  group('encoding', () {
    const text = 'name,password\nCafé,ü🔑\n';

    void expectDecoded(List<int> bytes) {
      final table = CsvTable.decode(Uint8List.fromList(bytes));
      expect(table.columns, ['name', 'password']);
      expect(table.rows, [
        ['Café', 'ü🔑'],
      ]);
    }

    List<int> utf16(Endian endian) {
      final units = '\uFEFF$text'.codeUnits;
      final data = ByteData(units.length * 2);
      for (final (i, unit) in units.indexed) {
        data.setUint16(i * 2, unit, endian);
      }
      return data.buffer.asUint8List();
    }

    test('UTF-8', () => expectDecoded(utf8.encode(text)));
    test(
      'UTF-8 with a byte order mark',
      () => expectDecoded(utf8.encode('\uFEFF$text')),
    );
    test('UTF-16 little endian', () => expectDecoded(utf16(Endian.little)));
    test('UTF-16 big endian', () => expectDecoded(utf16(Endian.big)));

    test('UTF-16 with half of a character', () {
      final bytes = [
        0xFF,
        0xFE,
        for (final unit in 'name,password\nA,ab\uD83Dcd'.codeUnits) ...[
          unit & 0xFF,
          unit >> 8,
        ],
      ];
      expect(
        () => CsvTable.decode(Uint8List.fromList(bytes)),
        throwsProblem(CsvProblem.notText),
      );
    });

    test('is never guessed', () {
      expect(
        () => CsvTable.decode(latin1.encode('name,password\nCafé,x')),
        throwsProblem(CsvProblem.notText),
      );
      expect(
        () => CsvTable.decode(Uint8List.fromList([0x50, 0, 0x4B, 3])),
        throwsProblem(CsvProblem.notText),
      );
    });
  });

  group('refuses', () {
    test('a file without rows', () {
      for (final text in [
        '',
        ' ',
        '\n\n',
        'name,password',
        'name,password\n',
      ]) {
        expect(
          () => CsvTable.parse(text),
          throwsProblem(CsvProblem.empty),
          reason: jsonEncode(text),
        );
      }
    });

    test('a quote which is never closed', () {
      expect(
        () => CsvTable.parse('a,b\n1,2\n3,"4\n5,6\n'),
        throwsProblem(CsvProblem.malformed, line: 3),
      );
    });

    test('text after a closing quote', () {
      expect(
        () => CsvTable.parse('a,b\n"x\ny",1\n1,"2"3\n'),
        throwsProblem(CsvProblem.malformed, line: 4),
      );
    });

    test('a space before a quote', () {
      expect(
        () => CsvTable.parse('a,b\n1, "2"\n'),
        throwsProblem(CsvProblem.malformed, line: 2),
      );
    });

    test('a backslash which KeePass would have doubled', () {
      expect(
        () => CsvTable.parse(
          '"Account","Login Name","Password","Web Site","Comments"\r\n'
          r'"A","","a\b","",""',
        ),
        throwsProblem(CsvProblem.malformed, line: 2),
      );
    });

    test('a row which ends too early', () {
      final table = CsvTable.parse('a,b,c\n1,2\n \n3\n')..requireColumn(0);
      expect(
        () => table.requireColumn(1),
        throwsProblem(CsvProblem.malformed, line: 4),
      );
    });

    test('a separator which should have been quoted', () {
      expect(
        () => CsvTable.parse('name,password\nA,sec,ret\n'),
        throwsProblem(CsvProblem.malformed, line: 2),
      );
    });

    test('without the content in the error', () {
      try {
        CsvTable.parse('name,password\nA,"secret');
        fail('It should not be read.');
      } on CsvException catch (e) {
        expect(e.toString(), isNot(contains('secret')));
      }
    });
  });
}
