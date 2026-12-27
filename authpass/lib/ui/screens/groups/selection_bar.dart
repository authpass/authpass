import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

/// What can be done with everything that is selected, below the list.
class SelectionBar extends StatelessWidget {
  const SelectionBar({
    super.key,
    required this.navigation,
    required this.shown,
  });

  /// Without large text, and without the gestures of the system below it.
  static const double height = 72;

  final AppNavigation navigation;

  /// What the list shows right now. The rest was selected elsewhere.
  final List<KdbxObject> shown;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selection = navigation.selection;
    final elsewhere = selection.difference(shown.toSet()).length;
    final hasAll = shown.isNotEmpty && shown.every(selection.contains);
    final objects = TreeChange.topmost(selection);
    final isTrash =
        objects.isNotEmpty &&
        objects.every((object) => object.isInRecycleBin());
    final actions = GroupActions.of(context);
    final mainLabel = isTrash
        ? loc.restoreFromRecycleBinAction
        : loc.selectionMove;
    final onMain = objects.isEmpty
        ? null
        : () =>
              isTrash ? actions.restore(objects) : actions.pickAndMove(objects);
    double widthOf(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    // Some languages have long words for these. The space around them, and the
    // two buttons with an icon, take the rest.
    final neededWidth =
        200 +
        widthOf(
          loc.selectionCount(selection.length),
          theme.textTheme.titleSmall,
        ) +
        widthOf(loc.selectionAll, theme.textTheme.labelLarge) +
        widthOf(mainLabel, theme.textTheme.labelLarge);
    return Material(
      color: colors.primaryContainer,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: height),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, end: 12),
            child: LayoutBuilder(
              builder: (context, constraints) => Row(
                children: [
                  IconButton(
                    icon: const Icon(AppIcons.close),
                    color: colors.onPrimaryContainer,
                    tooltip: loc.selectionStop,
                    onPressed: navigation.stopSelecting,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            loc.selectionCount(selection.length),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                          if (elsewhere > 0) ...[
                            Text(
                              loc.selectionElsewhere(elsewhere),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onPrimaryContainer,
                    ),
                    onPressed: shown.isEmpty
                        ? null
                        : () => hasAll
                              ? navigation.deselect(shown)
                              : navigation.select(shown),
                    child: Text(loc.selectionAll),
                  ),
                  IconButton(
                    icon: Icon(
                      isTrash ? AppIcons.deleteForever : AppIcons.delete,
                    ),
                    color: colors.onPrimaryContainer,
                    tooltip: isTrash ? loc.deleteForGood : loc.trashAction,
                    onPressed: objects.isEmpty
                        ? null
                        : () => isTrash
                              ? actions.deleteForGood(objects)
                              : actions.trash(objects),
                  ),
                  const SizedBox(width: 4),
                  if (constraints.maxWidth < neededWidth) ...[
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        foregroundColor: colors.onPrimary,
                      ),
                      icon: Icon(isTrash ? AppIcons.restore : AppIcons.moveTo),
                      tooltip: mainLabel,
                      onPressed: onMain,
                    ),
                  ] else ...[
                    FilledButton(onPressed: onMain, child: Text(mainLabel)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
