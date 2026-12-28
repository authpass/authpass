import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/widgets/copy_button.dart';
import 'package:authpass/utils/password_generator.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Lets the user choose a new password for the form below, which stays as it
/// is without one.
Future<String?> showPasswordGenerator(BuildContext context) =>
    showModalBottomSheet<String>(
      context: context,
      routeSettings: const RouteSettings(name: '/passwordGenerator'),
      // Over all columns. Only there it gets the keyboard.
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        top: false,
        child: GeneratePassword(onUse: Navigator.of(context).pop),
      ),
    );

class PasswordGeneratorScreen extends StatelessWidget {
  const PasswordGeneratorScreen({super.key});

  static Route<void> route() => MaterialPageRoute(
    settings: const RouteSettings(name: '/passwordGenerator'),
    builder: (context) => const PasswordGeneratorScreen(),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context).navGenerator)),
    body: SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: const GeneratePassword(),
        ),
      ),
    ),
  );
}

/// Makes passwords until one is taken. The next one starts with the same
/// settings.
class GeneratePassword extends StatefulWidget {
  const GeneratePassword({super.key, this.onUse});

  /// Takes the password. Null if there is only the clipboard to take it.
  final ValueChanged<String>? onUse;

  @override
  State<GeneratePassword> createState() => _GeneratePasswordState();
}

class _GeneratePasswordState extends State<GeneratePassword> {
  static const _maxSliderLength = 40;

  /// The settings of the last password, wherever it was made.
  PasswordRecipe? _stored;

  /// What this one asked to store, until that arrives.
  final _remembered = <PasswordRecipe>[];
  late PasswordRecipe _recipe;
  late String _password;

  /// Takes a while for a long password, so only once for each.
  (String, PasswordRating?)? _rated;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stored = Provider.of<AppData>(context).passwordRecipe;
    // Everything else in there must not replace the password.
    if (stored == _stored) {
      return;
    }
    final isFirst = _stored == null;
    _stored = stored;
    // Storing takes a moment, in which the user can have chosen something
    // else already.
    final own = _remembered.indexOf(stored);
    if (own >= 0) {
      _remembered.removeRange(0, own + 1);
      return;
    }
    if (isFirst || stored != _recipe) {
      _recipe = stored;
      _password = stored.generate();
    }
  }

  void _change(PasswordRecipe recipe) {
    if (recipe != _recipe) {
      setState(() {
        _recipe = recipe;
        _password = recipe.generate();
      });
    }
  }

  void _remember() {
    if (_recipe == (_remembered.lastOrNull ?? _stored)) {
      return;
    }
    final recipe = _recipe;
    _remembered.add(recipe);
    context.read<AppDataBloc>().update(
      (b, appData) => b
        ..passwordGeneratorWords = recipe.isWords
        ..passwordGeneratorLength = recipe.length
        ..passwordGeneratorCharacterSets.replace(
          recipe.characterSets.map(CharacterSet.characterSetIdFor),
        ),
    );
  }

  Future<void> _typeLength() async {
    final length = await showDialog<int>(
      context: context,
      routeSettings: const RouteSettings(name: '/dialog/passwordLength'),
      builder: (_) => _LengthDialog(length: _recipe.length),
    );
    if (length != null && mounted) {
      _change(_recipe.copyWith(length: length));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final isWords = _recipe.isWords;
    if (_rated?.$1 != _password) {
      _rated = (_password, PasswordRating.of(_password));
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PasswordPanel(password: _password),
          const SizedBox(height: 14),
          PasswordStrengthDisplay(strength: _rated!.$2, compact: true),
          const SizedBox(height: 18),
          _Buttons(
            first: switch (widget.onUse) {
              null => CopyButton(
                text: _password,
                isSecret: true,
                onCopied: _remember,
                style: _Buttons.style,
              ),
              final onUse => FilledButton.icon(
                style: _Buttons.style,
                icon: const Icon(AppIcons.check, size: 20),
                label: Text(loc.generatorUse),
                onPressed: () {
                  _remember();
                  onUse(_password);
                },
              ),
            },
            second: FilledButton.tonalIcon(
              style: _Buttons.style,
              icon: const Icon(AppIcons.generate, size: 20),
              label: Text(loc.generatorAnother),
              onPressed: () => setState(() => _password = _recipe.generate()),
            ),
          ),
          const SizedBox(height: 18),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size(0, 48)),
            ),
            segments: [
              ButtonSegment(value: false, label: Text(loc.generatorCharacters)),
              ButtonSegment(value: true, label: Text(loc.generatorWords)),
            ],
            selected: {isWords},
            onSelectionChanged: (selected) =>
                _change(_recipe.copyWith(isWords: selected.single)),
          ),
          const SizedBox(height: 14),
          if (isWords) ...[
            Text(loc.generatorWordsHint),
          ] else ...[
            ..._buildLength(loc),
            _buildSwitch(loc.characterSetNumeric, CharacterSet.numeric),
            const Divider(height: 1),
            _buildSwitch(
              loc.characterSetSpecial,
              CharacterSet.specialCharacters,
            ),
            const Divider(height: 1),
            _buildLetters(loc),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildLength(AppLocalizations loc) {
    final theme = Theme.of(context);
    final length = _recipe.length;
    final sliderLength = length.clamp(
      PasswordRecipe.minLength,
      _maxSliderLength,
    );
    return [
      Row(
        children: [
          Expanded(
            child: ExcludeSemantics(
              child: Text(loc.length, style: theme.textTheme.titleMedium),
            ),
          ),
          Tooltip(
            message: loc.customLength,
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: _typeLength,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    length.toString(),
                    style: AuthPassTheme.monoStyle.merge(
                      theme.textTheme.titleMedium?.copyWith(
                        fontFamily: AuthPassTheme.monoFontFamily,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                        decorationStyle: TextDecorationStyle.dashed,
                        decorationColor: theme.colorScheme.outline,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      MergeSemantics(
        child: Semantics(
          label: loc.length,
          child: Slider(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            value: sliderLength.toDouble(),
            min: PasswordRecipe.minLength.toDouble(),
            max: _maxSliderLength.toDouble(),
            divisions: _maxSliderLength - PasswordRecipe.minLength,
            // Also asked for the next values. A typed length can be more than
            // the slider shows.
            semanticFormatterCallback: (value) =>
                (value.round() == sliderLength ? length : value.round())
                    .toString(),
            onChanged: (value) =>
                _change(_recipe.copyWith(length: value.round())),
          ),
        ),
      ),
      const SizedBox(height: 6),
    ];
  }

  Widget _buildSwitch(String label, CharacterSet set) {
    final sets = _recipe.characterSets;
    final isOn = sets.contains(set);
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      value: isOn,
      // There has to be something left to choose from.
      onChanged: isOn && sets.length == 1
          ? null
          : (value) => _change(
              _recipe.copyWith(
                characterSets: value ? {...sets, set} : sets.difference({set}),
              ),
            ),
    );
  }

  /// Only few websites need something else than the default.
  Widget _buildLetters(AppLocalizations loc) {
    final sets = _recipe.characterSets;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      shape: const Border(),
      collapsedShape: const Border(),
      title: Text(loc.generatorLetters),
      initiallyExpanded:
          !sets.contains(CharacterSet.alphabetAsciiLowerCase) ||
          !sets.contains(CharacterSet.alphabetAsciiUpperCase) ||
          sets.contains(CharacterSet.alphabetUmlauts),
      children: [
        _buildSwitch(
          loc.characterSetLowerCase,
          CharacterSet.alphabetAsciiLowerCase,
        ),
        _buildSwitch(
          loc.characterSetUpperCase,
          CharacterSet.alphabetAsciiUpperCase,
        ),
        _buildSwitch(loc.characterSetUmlauts, CharacterSet.alphabetUmlauts),
      ],
    );
  }
}

/// The password in large letters, with other colors for what is easy to mix up
/// with a letter.
class _PasswordPanel extends StatelessWidget {
  const _PasswordPanel({required this.password});

  final String password;

  @NonNls
  static final _parts = RegExp(r'(\d+)|([^\p{L}\d]+)', unicode: true);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final spans = <TextSpan>[];
    password.splitMapJoin(
      _parts,
      onMatch: (match) {
        spans.add(
          TextSpan(
            text: match[0],
            style: TextStyle(
              color: match[1] == null ? colors.error : colors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
        return match[0]!;
      },
      onNonMatch: (letters) {
        spans.add(TextSpan(text: letters));
        return letters;
      },
    );
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).generatorPassword,
      value: password,
      excludeSemantics: true,
      child: Container(
        // Two lines, so that nothing below moves with the usual lengths.
        constraints: const BoxConstraints(minHeight: 108, maxHeight: 220),
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          // No higher than the password needs.
          heightFactor: 1,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            // Passwords are read from left to right in every language.
            child: Text.rich(
              TextSpan(children: spans),
              textDirection: TextDirection.ltr,
              style: AuthPassTheme.monoStyle.copyWith(
                fontSize: 22,
                height: 1.5,
                color: colors.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two buttons next to each other, or below each other for large text.
class _Buttons extends StatelessWidget {
  const _Buttons({required this.first, required this.second});

  final Widget first;
  final Widget second;

  static final style = FilledButton.styleFrom(minimumSize: const Size(0, 48));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 280
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 10), second],
          )
        : Row(
            children: [
              Expanded(child: first),
              const SizedBox(width: 10),
              Expanded(child: second),
            ],
          ),
  );
}

/// Asks for a length, which can be longer than the slider allows.
class _LengthDialog extends StatefulWidget {
  const _LengthDialog({required this.length});

  final int length;

  @override
  State<_LengthDialog> createState() => _LengthDialogState();
}

class _LengthDialogState extends State<_LengthDialog> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    final text = widget.length.toString();
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
  }

  /// Null if it isn't allowed.
  int? get _length => switch (int.tryParse(_controller.text)) {
    final length?
        when length >= PasswordRecipe.minLength &&
            length <= PasswordRecipe.maxLength =>
      length,
    _ => null,
  };

  void _submit() {
    if (_length case final length?) {
      Navigator.of(context).pop(length);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final materialLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      title: Text(loc.customLength),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(5),
        ],
        decoration: InputDecoration(
          labelText: loc.length,
          helperText: loc.generatorLengthRange(
            PasswordRecipe.minLength,
            PasswordRecipe.maxLength,
          ),
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(materialLoc.cancelButtonLabel),
        ),
        TextButton(
          onPressed: _length == null ? null : _submit,
          child: Text(materialLoc.okButtonLabel),
        ),
      ],
    );
  }
}
