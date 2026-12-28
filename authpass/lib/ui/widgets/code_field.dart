import 'dart:math';

import 'package:authpass/theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Typing a code from an email, with a box for each digit.
///
/// The text field lies on top of the boxes and shows nothing itself, so that
/// pasting and the suggestions of the system work as always.
class CodeField extends StatelessWidget {
  const CodeField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.length,
    required this.label,
    this.hasError = false,
    this.readOnly = false,
    this.isCentered = true,
    required this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// How many digits the code has.
  final int length;

  /// For screen readers.
  final String label;
  final bool hasError;
  final bool readOnly;

  /// Otherwise the boxes begin where text does.
  final bool isCentered;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmitted;

  static const _maxBoxWidth = 48.0;
  static const _gap = 6.0;

  /// In the email there is a space after every third digit, and the last group
  /// can have four.
  static bool _startsGroup(int index, int length) =>
      index > 0 && index % 3 == 0 && length - index >= 3;

  @override
  Widget build(BuildContext context) {
    // Digits go from left to right in every language.
    final alignment = isCentered
        ? MainAxisAlignment.center
        : switch (Directionality.of(context)) {
            TextDirection.ltr => MainAxisAlignment.start,
            TextDirection.rtl => MainAxisAlignment.end,
          };
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          ExcludeSemantics(
            child: ListenableBuilder(
              listenable: Listenable.merge([controller, focusNode]),
              builder: (context, _) => _boxes(context, alignment),
            ),
          ),
          Positioned.fill(child: _field(context)),
        ],
      ),
    );
  }

  Widget _boxes(BuildContext context, MainAxisAlignment alignment) {
    final colors = Theme.of(context).colorScheme;
    final text = controller.text;
    final height = max(56, MediaQuery.textScalerOf(context).scale(26) * 1.6);
    return Row(
      mainAxisAlignment: alignment,
      children: [
        for (var i = 0; i < length; i++) ...[
          if (i > 0) ...[
            SizedBox(width: _startsGroup(i, length) ? 2.5 * _gap : _gap),
          ],
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: _maxBoxWidth),
              height: height.toDouble(),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  width: 2,
                  color: hasError
                      ? colors.error
                      : focusNode.hasFocus && i == text.length
                      ? colors.primary
                      : Colors.transparent,
                ),
              ),
              child: FittedBox(
                child: Text(
                  i < text.length ? text[i] : '', // NON-NLS
                  style: TextStyle(
                    fontFamily: AuthPassTheme.monoFontFamily,
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    color: hasError ? colors.error : colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _field(BuildContext context) => TextSelectionTheme(
    data: const TextSelectionThemeData(
      selectionColor: Colors.transparent,
      selectionHandleColor: Colors.transparent,
    ),
    child: Semantics(
      label: label,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: true,
        readOnly: readOnly,
        showCursor: false,
        expands: true,
        maxLines: null,
        style: const TextStyle(color: Colors.transparent),
        decoration: const InputDecoration(
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          contentPadding: EdgeInsets.zero,
        ),
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [CodeInputFormatter(length)],
        onChanged: onChanged,
        onSubmitted: (_) => onSubmitted?.call(),
      ),
    ),
  );
}

/// Only keeps the digits, also if somebody pastes a sentence with the code.
class CodeInputFormatter extends TextInputFormatter {
  CodeInputFormatter(this.length);

  final int length;

  @NonNls
  late final _code = RegExp('(?<!\\d)(?:\\d\\s?){$length}(?!\\d)');

  @NonNls
  static final _other = RegExp(r'\D');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = _code.firstMatch(newValue.text)?.group(0) ?? newValue.text;
    final digits = text.replaceAll(_other, ''); // NON-NLS
    final code = digits.substring(0, min(length, digits.length));
    return code == newValue.text
        ? newValue
        : TextEditingValue(
            text: code,
            selection: TextSelection.collapsed(offset: code.length),
          );
  }
}
