import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

@NonNls
const _channel = MethodChannel('app.authpass/misc');

/// Lets tests run the code for Android on a computer.
@visibleForTesting
bool? debugSecretClipboardIsAndroid;

bool get _isAndroid =>
    debugSecretClipboardIsAndroid ?? AuthPassPlatform.isAndroid;

/// Copies a password, a code or another value which nobody else should see.
///
/// Android 13 and later show a preview of what was copied. This hides the
/// [text] there, which Flutter's [Clipboard] can't do. Everywhere else it is
/// the same as [Clipboard.setData].
///
/// If Android fails to copy, this fails too. It must not fall back to showing
/// the text.
Future<void> copySecret(String text) => _isAndroid
    ? _channel.invokeMethod<void>(nonNls('copySecret'), text)
    : Clipboard.setData(ClipboardData(text: text));

/// Copies [text] with [copySecret] if it [isSecret].
Future<void> copyText(String text, {required bool isSecret}) =>
    isSecret ? copySecret(text) : Clipboard.setData(ClipboardData(text: text));

/// Goes around a text field which can show a secret, and makes copying a part
/// of its text from the menu or with a shortcut use [copySecret].
///
/// The field needs [contextMenu] as its `contextMenuBuilder`, because Flutter's
/// menu copies by itself. So do the actions of a screen reader, and a copy
/// button of the keyboard on the screen. Android still shows those copies.
class SecretTextField extends StatelessWidget {
  const SecretTextField({super.key, this.isSecret = true, required this.child});

  final bool isSecret;
  final Widget child;

  /// Whether [field] is inside of a [SecretTextField] with a secret.
  static bool contains(EditableTextState field) =>
      field.context
          .findAncestorWidgetOfExactType<SecretTextField>()
          ?.isSecret ??
      false;

  static Widget contextMenu(BuildContext context, EditableTextState field) {
    // The rest is what a text field does by default.
    if (SystemContextMenu.isSupportedByField(field)) {
      return SystemContextMenu.editableText(editableTextState: field);
    }
    if (!_isAndroid || !contains(field)) {
      return AdaptiveTextSelectionToolbar.editableText(
        editableTextState: field,
      );
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: field.contextMenuAnchors,
      buttonItems: [
        for (final item in field.contextMenuButtonItems) ...[
          switch (item.type) {
            ContextMenuButtonType.copy => item.copyWith(
              onPressed: () => _copySelection(field, .toolbar, cut: false),
            ),
            ContextMenuButtonType.cut => item.copyWith(
              onPressed: () => _copySelection(field, .toolbar, cut: true),
            ),
            _ => item,
          },
        ],
      ],
    );
  }

  /// Does what [EditableTextState.copySelection] and
  /// [EditableTextState.cutSelection] do on Android.
  static Future<void> _copySelection(
    EditableTextState field,
    SelectionChangedCause cause, {
    required bool cut,
  }) async {
    final value = field.textEditingValue;
    final selection = value.selection;
    if (!selection.isValid ||
        selection.isCollapsed ||
        cut && field.widget.readOnly) {
      return;
    }
    await copySecret(selection.textInside(value.text));
    if (!field.mounted) {
      return;
    }
    final isToolbar = cause == SelectionChangedCause.toolbar;
    if (isToolbar) {
      field.hideToolbar(cut);
    }
    // The text may have changed meanwhile. A keyboard keeps the selection.
    if (field.textEditingValue != value || !cut && !isToolbar) {
      return;
    }
    field.userUpdateTextEditingValue(
      cut
          ? value.replaced(selection, CharConstants.empty)
          : value.copyWith(
              selection: TextSelection.collapsed(offset: selection.end),
            ),
      cause,
    );
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      // From a keyboard.
      if (_isAndroid && isSecret) ...{
        CopySelectionTextIntent: _CopySecretSelectionAction(),
      },
    },
    child: child,
  );
}

class _CopySecretSelectionAction extends Action<CopySelectionTextIntent> {
  @override
  Object? invoke(CopySelectionTextIntent intent) {
    final field = primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    // Flutter doesn't copy hidden text either.
    if (field == null || field.widget.obscureText) {
      return null;
    }
    return SecretTextField._copySelection(
      field,
      intent.cause,
      cut: intent.collapseSelection,
    );
  }
}
