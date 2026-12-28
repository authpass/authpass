import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:authpass/utils/image_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('has the picture on one page, and finds all its parts', () {
    final gray = Uint8List.fromList([0, 80, 160, 200, 240, 255]);
    final pdf = pdfOfGrayPage(gray, width: 3, height: 2);
    final text = latin1.decode(pdf);

    expect(text, startsWith('%PDF-1.4\n'));
    expect(text, endsWith('%%EOF\n'));
    expect(text, contains('/Width 3 /Height 2'));

    // Programs read it from the end.
    final start = int.parse(
      RegExp(r'startxref\n(\d+)\n').firstMatch(text)!.group(1)!,
    );
    expect(text.substring(start), startsWith('xref\n0 6\n'));
    final offsets = RegExp(
      r'^(\d{10}) 00000 n $',
      multiLine: true,
    ).allMatches(text).map((match) => int.parse(match.group(1)!)).toList();
    expect(offsets, hasLength(5));
    for (final (index, offset) in offsets.indexed) {
      expect(text.substring(offset), startsWith('${index + 1} 0 obj\n'));
    }

    final length = int.parse(
      RegExp(r'/FlateDecode /Length (\d+)').firstMatch(text)!.group(1)!,
    );
    final stream = text.indexOf('stream\n', offsets[3]) + 'stream\n'.length;
    expect(
      const ZLibDecoder().decodeBytes(pdf.sublist(stream, stream + length)),
      gray,
    );
  });

  test('needs one byte for each pixel', () {
    expect(
      () => pdfOfGrayPage(Uint8List(5), width: 3, height: 2),
      throwsArgumentError,
    );
  });
}
