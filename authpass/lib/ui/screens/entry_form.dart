import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/ui/widgets/shortcut/shortcuts.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The box around a value in the form of an entry.
InputDecoration entryBoxDecoration({Widget? prefixIcon, Widget? suffixIcon}) =>
    InputDecoration(
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      contentPadding: EntryValueBox.padding,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
    );

/// The box around a value, with buttons at its end.
class EntryValueBox extends StatelessWidget {
  const EntryValueBox({
    super.key,
    required this.child,
    this.trailing = const [],
    this.focusNode,
  });

  /// Belongs around the text in the [child], so that the whole box can be
  /// tapped.
  static const padding = EdgeInsets.symmetric(horizontal: 14, vertical: 15);

  final Widget child;
  final List<Widget> trailing;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: focusNode ?? const AlwaysStoppedAnimation(null),
    builder: (context, child) => InputDecorator(
      isFocused: focusNode?.hasFocus ?? false,
      decoration: entryBoxDecoration().copyWith(
        contentPadding: EdgeInsets.zero,
      ),
      child: child,
    ),
    child: Row(
      children: [
        Expanded(child: child),
        // A click on these must not take the focus from the text, which would
        // hide a password before the click arrives.
        TextFieldTapRegion(
          child: Row(mainAxisSize: MainAxisSize.min, children: trailing),
        ),
        const SizedBox(width: 4),
      ],
    ),
  );
}

/// Makes a new password.
class EntryGenerateButton extends StatelessWidget {
  const EntryGenerateButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final tooltip = AuthPassShortcut.tooltip<GeneratePasswordIntent>(
      context,
      loc.generatePassword,
    );
    // Large text would leave no space for the password.
    if (MediaQuery.textScalerOf(context).scale(10) > 13) {
      return IconButton.filledTonal(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: const Icon(AppIcons.generate),
      );
    }
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: FilledButton.tonalIcon(
        icon: const Icon(AppIcons.generate, size: 18),
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        label: Text(loc.entryFormGenerate),
      ),
    );
  }
}

/// A label, and below it the value it belongs to.
class EntryFormPart extends StatelessWidget {
  const EntryFormPart({
    super.key,
    required this.label,
    required this.child,
    this.leading,
    this.trailing,
    this.onRename,
  });

  final String label;

  /// Makes the label a button, if the user chose the name.
  final VoidCallback? onRename;

  /// For example, a handle to drag the part.
  final Widget? leading;

  /// For example, a menu.
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              ?leading,
              Expanded(
                child: onRename == null
                    // The value says it as well.
                    ? ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 10, bottom: 8),
                          child: Text(label, style: theme.textTheme.labelLarge),
                        ),
                      )
                    : Align(
                        alignment: AlignmentDirectional.centerStart,
                        // By itself, or it would be one with whatever is
                        // around the part, as large as all of it.
                        child: Semantics(
                          container: true,
                          button: true,
                          child: Tooltip(
                            message: AppLocalizations.of(context).fieldRename,
                            child: InkWell(
                              onTap: onRename,
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Text(
                                  label,
                                  style: theme.textTheme.labelLarge?.copyWith(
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
              ),
              ?trailing,
            ],
          ),
        ),
        child,
      ],
    );
  }
}

/// A box which can be tapped, for example to choose another value.
class EntryPickBox extends StatelessWidget {
  const EntryPickBox({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    required this.child,
    this.trailing = AppIcons.chevronRight,
  });

  final String label;
  final IconData icon;

  /// Tells what tapping it does.
  final IconData trailing;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: entryBoxDecoration(
              prefixIcon: Icon(icon),
              suffixIcon: onTap == null ? null : Icon(trailing),
            ),
            child: DefaultTextStyle.merge(
              // The text size of the other fields.
              style: Theme.of(context).textTheme.bodyLarge,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The title above several parts of the form.
class EntryFormHeader extends StatelessWidget {
  const EntryFormHeader(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 4),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

/// Where a field can be dropped to give it the place of the field [fieldKey].
class EntryFieldDropTarget extends StatelessWidget {
  const EntryFieldDropTarget({
    super.key,
    required this.fieldKey,
    required this.order,
    required this.onDrop,
    required this.child,
  });

  final KdbxKey fieldKey;

  /// All fields which can be moved, in their order.
  final List<KdbxKey> order;
  final ValueChanged<KdbxKey> onDrop;
  final Widget child;

  @override
  Widget build(BuildContext context) => DragTarget<KdbxKey>(
    onWillAcceptWithDetails: (details) =>
        details.data != fieldKey && order.contains(details.data),
    onAcceptWithDetails: (details) => onDrop(details.data),
    builder: (context, candidates, _) {
      final dragged = candidates.firstOrNull;
      final comesFromBelow =
          dragged != null && order.indexOf(dragged) > order.indexOf(fieldKey);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          if (dragged != null) ...[
            Positioned(
              left: 0,
              right: 0,
              top: comesFromBelow ? 0 : null,
              bottom: comesFromBelow ? null : -6,
              height: 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Drags the field [fieldKey] to an [EntryFieldDropTarget].
///
/// Only a card with the name moves with the finger. The field stays where it
/// is, because it would lose a text which isn't saved yet.
class EntryFieldDragHandle extends StatefulWidget {
  const EntryFieldDragHandle({super.key, required this.fieldKey});

  final KdbxKey fieldKey;

  @override
  State<EntryFieldDragHandle> createState() => _EntryFieldDragHandleState();
}

class _EntryFieldDragHandleState extends State<EntryFieldDragHandle> {
  EdgeDraggingAutoScroller? _scroller;

  void _update(DragUpdateDetails details) {
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable == null) {
      return;
    }
    if (_scroller?.scrollable != scrollable) {
      _scroller?.stopAutoScroll();
      _scroller = EdgeDraggingAutoScroller(scrollable, velocityScalar: 20);
    }
    _scroller!.startAutoScrollIfNecessary(
      Rect.fromCenter(center: details.globalPosition, width: 1, height: 96),
    );
  }

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Screen readers use the menu of the field instead.
    return ExcludeSemantics(
      child: Draggable<KdbxKey>(
        data: widget.fieldKey,
        axis: Axis.vertical,
        maxSimultaneousDrags: 1,
        onDragUpdate: _update,
        onDragEnd: (_) => _scroller?.stopAutoScroll(),
        feedback: Material(
          elevation: 6,
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260, minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.drag, color: colors.onPrimaryContainer),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      widget.fieldKey.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        childWhenDragging: _Grip(color: colors.primary),
        child: const MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: _Grip(),
        ),
      ),
    );
  }
}

class _Grip extends StatelessWidget {
  const _Grip({this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 32,
    height: 48,
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Icon(AppIcons.drag, color: color),
    ),
  );
}

/// Dots of always the same number, which don't tell the length of a value.
class EntryHiddenValue extends StatelessWidget {
  const EntryHiddenValue({super.key});

  @override
  Widget build(BuildContext context) => Text(
    nonNls('\u2022') * 10,
    maxLines: 1,
    overflow: TextOverflow.clip,
    softWrap: false,
    style: AuthPassTheme.monoStyle,
  );
}
