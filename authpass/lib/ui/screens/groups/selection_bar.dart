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
    return Material(
      color: colors.primaryContainer,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, end: 12),
            child: Row(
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
                FilledButton(
                  onPressed: objects.isEmpty
                      ? null
                      : () => isTrash
                            ? actions.restore(objects)
                            : actions.pickAndMove(objects),
                  child: Text(
                    isTrash
                        ? loc.restoreFromRecycleBinAction
                        : loc.selectionMove,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
