import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/utils/image_pdf.dart';
import 'package:material_ui/material_ui.dart';

/// Something on the sheet: what is known, or lines to write it on.
class PaperField {
  const PaperField(this.label, {this.value, this.lines = 0});

  final String label;
  final String? value;
  final int lines;
}

/// What is on the sheet of paper for a vault. Never the master password, which
/// belongs on it with a pen.
class PaperSheet {
  const PaperSheet({
    required this.heading,
    required this.fields,
    required this.howTo,
  });

  factory PaperSheet.of(SetupProgress progress, AppLocalizations loc) {
    final source = progress.vault.fileSource;
    final isElsewhere = !SetupProgress.isOnlyHere(source);
    return PaperSheet(
      heading: loc.paperHeading,
      fields: [
        PaperField(loc.paperVault, value: source.displayName),
        // Somebody who reads this has lost the device. So "this phone" would
        // not help, and there is room for the place of a copy.
        PaperField(
          loc.paperWhere,
          value: isElsewhere ? source.storageName(loc) : null,
          lines: isElsewhere ? 0 : 1,
        ),
        if (isElsewhere) ...[
          PaperField(loc.paperAccount, lines: 1),
        ],
        PaperField(loc.paperPassword, lines: 2),
      ],
      howTo: loc.paperHowTo(loc.setupOpen),
    );
  }

  final String heading;
  final List<PaperField> fields;
  final String howTo;

  /// The sheet for a printer.
  Future<Uint8List> toPdf(TextDirection textDirection) async {
    // A4 with 200 dots per inch.
    const width = 1654;
    const height = 2339;
    final recorder = ui.PictureRecorder();
    _paint(
      Canvas(recorder)..scale(width / _pageSize.width),
      textDirection,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    final ByteData pixels;
    try {
      pixels = (await image.toByteData())!;
    } finally {
      image.dispose();
    }
    final gray = Uint8List(width * height);
    for (var i = 0; i < gray.length; i++) {
      // Everything on it is gray, so all colors are the same.
      gray[i] = pixels.getUint8(4 * i);
    }
    return pdfOfGrayPage(gray, width: width, height: height);
  }

  /// A4 in points.
  static const _pageSize = Size(595, 842);
  static const _margin = 64.0;
  static const _ink = Color(0xff202020);
  static const _lightInk = Color(0xff606060);

  void _paint(Canvas canvas, TextDirection textDirection) {
    canvas.drawColor(Colors.white, BlendMode.src);
    final contentWidth = _pageSize.width - 2 * _margin;
    var y = _margin;

    void text(String text, double size, {Color? color, FontWeight? weight}) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: AuthPassTheme.fontFamily,
            fontSize: size,
            height: 1.35,
            color: color ?? _ink,
            fontWeight: weight,
          ),
        ),
        textDirection: textDirection,
      )..layout(minWidth: contentWidth, maxWidth: contentWidth);
      painter.paint(canvas, Offset(_margin, y));
      y += painter.height;
      painter.dispose();
    }

    text(heading, 26, weight: FontWeight.w700);
    y += 28;
    for (final field in fields) {
      text(field.label, 12, color: _lightInk);
      if (field.value case final value?) {
        y += 2;
        text(value, 17, weight: FontWeight.w600);
      }
      for (var line = 0; line < field.lines; line++) {
        // Enough to write by hand.
        y += 40;
        canvas.drawLine(
          Offset(_margin, y),
          Offset(_pageSize.width - _margin, y),
          Paint()
            ..color = _lightInk
            ..strokeWidth = 0.8,
        );
      }
      y += 26;
    }
    text(howTo, 13);
  }
}

/// The sheet on the screen. Paper is white, also in the dark.
class PaperSheetView extends StatelessWidget {
  const PaperSheetView({super.key, required this.sheet});

  final PaperSheet sheet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: PaperSheet._lightInk,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              sheet.heading,
              style: theme.textTheme.titleLarge?.copyWith(
                color: PaperSheet._ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            for (final field in sheet.fields) ...[
              Text(field.label, style: small),
              if (field.value case final value?) ...[
                Text(
                  value,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: PaperSheet._ink,
                  ),
                ),
              ],
              for (var line = 0; line < field.lines; line++) ...[
                const SizedBox(height: 30),
                const Divider(height: 1, color: PaperSheet._lightInk),
              ],
              const SizedBox(height: 14),
            ],
            Text(
              sheet.howTo,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: PaperSheet._ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
