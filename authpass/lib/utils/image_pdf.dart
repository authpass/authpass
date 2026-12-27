import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// A PDF with one page of A4 which is filled by a picture.
///
/// [gray] has one byte for each pixel, row by row, from 0 for black to 255 for
/// white. As a picture, the page can have all scripts without any fonts.
@NonNls
Uint8List pdfOfGrayPage(
  Uint8List gray, {
  required int width,
  required int height,
}) {
  if (gray.length != width * height) {
    throw ArgumentError.value(gray.length, 'gray.length');
  }
  // In points, of which 72 are an inch.
  const pageSize = '595.28 841.89';
  final [pageWidth, pageHeight] = pageSize.split(' ');
  final picture = const ZLibEncoder().encodeBytes(gray);
  final content = ascii.encode(
    'q $pageWidth 0 0 $pageHeight 0 0 cm /Page Do Q',
  );
  final out = BytesBuilder();
  final offsets = <int>[];
  void write(String text) => out.add(ascii.encode(text));
  void object(String dictionary, [List<int>? stream]) {
    offsets.add(out.length);
    write('${offsets.length} 0 obj\n$dictionary\n');
    if (stream != null) {
      write('stream\n');
      out.add(stream);
      write('\nendstream\n');
    }
    write('endobj\n');
  }

  write('%PDF-1.4\n');
  // Says that this isn't text.
  out.add([0x25, 0xe2, 0xe3, 0xcf, 0xd3, 0x0a]);
  object('<< /Type /Catalog /Pages 2 0 R >>');
  object('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  object(
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $pageSize] '
    '/Resources << /XObject << /Page 4 0 R >> >> /Contents 5 0 R >>',
  );
  object(
    '<< /Type /XObject /Subtype /Image /Width $width /Height $height '
    '/ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /FlateDecode '
    '/Length ${picture.length} >>',
    picture,
  );
  object('<< /Length ${content.length} >>', content);
  final start = out.length;
  write('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    write('${'$offset'.padLeft(10, '0')} 00000 n \n');
  }
  write(
    'trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R >>\n'
    'startxref\n$start\n%%EOF\n',
  );
  return out.takeBytes();
}
