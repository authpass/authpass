import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Where a value begins. This depends on what it says and not on the language
/// of the app. Otherwise a mark at its end would move to the front, as soon as
/// the two are written in opposite directions.
TextDirection valueDirection(String text) =>
    Bidi.startsWithRtl(text) ? TextDirection.rtl : TextDirection.ltr;

/// All values stay on the side of their labels.
TextAlign valueAlign(BuildContext context) =>
    switch (Directionality.of(context)) {
      TextDirection.ltr => TextAlign.left,
      TextDirection.rtl => TextAlign.right,
    };

/// In place of a hidden value. Says nothing about how long it is.
class HiddenValue extends StatelessWidget {
  const HiddenValue({super.key, this.size});

  final double? size;

  @override
  Widget build(BuildContext context) => Text(
    nonNls('•') * 12,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.clip,
    semanticsLabel: AppLocalizations.of(context).entryValueHidden,
    style: AuthPassTheme.monoStyle.copyWith(fontSize: size, height: 1.1),
  );
}

/// A revealed value. Its characters are always in the order in which they are
/// typed, whatever they are.
class SecretText extends StatelessWidget {
  const SecretText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textDirection: TextDirection.ltr,
    textAlign: valueAlign(context),
    style: AuthPassTheme.monoStyle.merge(style),
  );
}
