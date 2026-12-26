import 'package:authpass/ui/widgets/authpass_scrollbar.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

/// One of the values which a setting can have.
@immutable
class Choice<T> {
  const Choice(this.value, this.label, {this.detail});

  final T value;
  final String label;
  final String? detail;
}

/// A setting with a few possible values. It shows the current one, and all of
/// them when it is tapped.
class ChoiceTile<T> extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.icon,
    required this.title,
    this.help,
    required this.value,
    required this.choices,
    required this.onChanged,
  });

  final IconData icon;
  final String title;

  /// Explains the setting above its values.
  final String? help;
  final T value;

  /// Has to contain [value].
  final List<Choice<T>> choices;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(
      choices.firstWhere((choice) => choice.value == value).label,
    ),
    onTap: () async {
      // Null means that nothing was chosen. The value itself can be null too.
      final choice = await showDialog<Choice<T>>(
        context: context,
        builder: (_) => _ChoiceDialog(tile: this),
      );
      if (choice != null && choice.value != value && context.mounted) {
        onChanged(choice.value);
      }
    },
  );
}

class _ChoiceDialog<T> extends HookWidget {
  const _ChoiceDialog({required this.tile});

  final ChoiceTile<T> tile;

  @override
  Widget build(BuildContext context) {
    final ChoiceTile(:title, :help, :value, :choices) = tile;
    final selected = choices.indexWhere((choice) => choice.value == value);
    final selectedKey = useMemoized(GlobalKey.new);
    useEffect(() {
      // It can be far down, for example a language.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = selectedKey.currentContext;
        if (context != null) {
          Scrollable.ensureVisible(context, alignment: 0.5);
        }
      });
      return null;
    }, const []);
    return AlertDialog(
      title: Text(title),
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      content: AuthPassScrollbar(
        maybePrimary: true,
        builder: (context, scrollController) => SingleChildScrollView(
          controller: scrollController,
          child: RadioGroup<int>(
            groupValue: selected,
            onChanged: (index) => Navigator.of(
              context,
            ).pop(index == null ? null : choices[index]),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (help != null) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                    child: Text(help),
                  ),
                ],
                for (final (index, choice) in choices.indexed) ...[
                  RadioListTile<int>(
                    key: index == selected ? selectedKey : null,
                    value: index,
                    // Choosing the same again closes the dialog, too.
                    toggleable: true,
                    title: Text(choice.label),
                    subtitle: choice.detail == null
                        ? null
                        : Text(choice.detail!),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
      ],
    );
  }
}
