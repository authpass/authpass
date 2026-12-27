import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:material_ui/material_ui.dart';

/// Validator which reports [message] for the value which was just rejected as
/// the master password ([invalidValue]).
///
/// An empty password is a valid candidate too (a database can be locked with an
/// empty password), so unlike `SValidator.invalidValue` this does not skip
/// empty input. Otherwise a rejected empty password shows no error at all.
FormFieldValidator<String> invalidPasswordValidator({
  required String? Function() invalidValue,
  required String message,
}) => (value) {
  final invalid = invalidValue();
  return invalid != null && (value ?? CharConstants.empty) == invalid
      ? message
      : null;
};

/// Password input field which by default is obscured, but displays
/// a suffix icon to change it to make it visible.
class PasswordInputField extends StatefulWidget {
  const PasswordInputField({
    super.key,
    required this.labelText,
    this.semanticsLabel,
    this.autofocus = true,
    this.focusNode,
    this.validator,
    this.onEditingComplete,
    this.onFieldSubmitted,
    this.onChanged,
    this.controller,
    this.autovalidateMode,
    this.textInputAction,
    this.canReveal = true,
    this.decoration = const InputDecoration(),
    this.style,
    this.scrollPadding = const EdgeInsets.all(20),
  });

  final TextInputAction? textInputAction;

  /// Whether to have the button which shows the password.
  final bool canReveal;

  /// Gets the [labelText] and the button.
  final InputDecoration decoration;
  final TextStyle? style;

  /// How much around the field has to stay visible above the keyboard.
  final EdgeInsets scrollPadding;

  final FocusNode? focusNode;
  final bool autofocus;
  final String labelText;

  /// Read by a screen reader instead of [labelText].
  final String? semanticsLabel;
  final FormFieldValidator<String>? validator;
  final VoidCallback? onEditingComplete;
  final ValueChanged<String>? onFieldSubmitted;
  final ValueChanged<String>? onChanged;
  final TextEditingController? controller;
  final AutovalidateMode? autovalidateMode;

  @override
  _PasswordInputFieldState createState() => _PasswordInputFieldState();
}

class _PasswordInputFieldState extends State<PasswordInputField> {
  bool _obscureText = true;

  @override
  void didUpdateWidget(PasswordInputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _obscureText = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SecretTextField(
      child: TextFormField(
        autofocus: widget.autofocus,
        focusNode: widget.focusNode,
        controller: widget.controller,
        onFieldSubmitted: widget.onFieldSubmitted,
        textInputAction: widget.textInputAction,
        scrollPadding: widget.scrollPadding,
        decoration: widget.decoration.copyWith(
          label: Text(
            widget.labelText,
            semanticsLabel: widget.semanticsLabel,
            overflow: TextOverflow.ellipsis,
          ),
          suffixIcon: widget.canReveal
              ? IconButton(
                  icon: _obscureText
                      ? const Icon(AppIcons.visible)
                      : const Icon(AppIcons.hidden),
                  onPressed: () {
                    setState(() {
                      _obscureText = !_obscureText;
                    });
                  },
                  tooltip: loc.passwordPlainText,
                )
              : null,
        ),
        autocorrect: false,
        autovalidateMode: widget.autovalidateMode,
        obscureText: _obscureText,
        style: AuthPassTheme.monoStyle.merge(widget.style),
        validator: widget.validator,
        onEditingComplete: widget.onEditingComplete,
        onChanged: (value) {
          AndroidPopupSession.userEdit();
          widget.onChanged?.call(value);
        },
        contextMenuBuilder: SecretTextField.contextMenu,
      ),
    );
  }
}
