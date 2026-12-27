import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/text_sort.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Where something should go.
sealed class PickedTarget {
  const PickedTarget();
}

class PickedGroup extends PickedTarget {
  const PickedGroup(this.group);

  final KdbxGroup group;
}

/// Into a group which doesn't exist yet.
class PickedNewGroup extends PickedTarget {
  const PickedNewGroup(this.name);

  /// What somebody searched for, which may be the name for it.
  final String name;
}

/// Lets the user choose a group of [file] for [objects].
///
/// With [chosen] this is about the place of a group instead, so there is
/// nothing to create here.
Future<PickedTarget?> showGroupPicker(
  BuildContext context, {
  required KdbxFile file,
  required String title,
  required List<KdbxObject> objects,
  List<KdbxGroup> recent = const [],
  KdbxGroup? chosen,
}) => showGroupSheet(
  context,
  routeName: '/pickGroup',
  isTall: true,
  builder: (context) => _GroupPicker(
    file: file,
    title: title,
    objects: objects,
    recent: recent,
    chosen: chosen,
  ),
);

class _GroupPicker extends StatefulWidget {
  const _GroupPicker({
    required this.file,
    required this.title,
    required this.objects,
    required this.recent,
    required this.chosen,
  });

  final KdbxFile file;
  final String title;
  final List<KdbxObject> objects;
  final List<KdbxGroup> recent;
  final KdbxGroup? chosen;

  @override
  State<_GroupPicker> createState() => _GroupPickerState();
}

class _GroupPickerState extends State<_GroupPicker> {
  final _search = TextEditingController();

  /// With fewer groups, all of them are visible at once.
  static const _fewGroups = 5;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _canCreate => widget.chosen == null;

  /// Every group which can be a target, with how deep it is in the vault.
  Iterable<({KdbxGroup group, int level})> _tree(
    KdbxGroup group, [
    int level = 0,
  ]) sync* {
    yield (group: group, level: level);
    for (final child in sortedGroups(group)) {
      if (child != widget.file.recycleBin && !widget.objects.contains(child)) {
        yield* _tree(child, level + 1);
      }
    }
  }

  bool _isHere(KdbxGroup group) =>
      _canCreate && widget.objects.every((object) => object.parent == group);

  void _pick(PickedTarget target) => Navigator.of(context).pop(target);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final files = context.watch<OpenedKdbxFiles>();
    final vault = files.values
        .where((vault) => vault.kdbxFile == widget.file)
        .firstOrNull;
    final tree = _tree(widget.file.body.rootGroup).toList();
    final targets = tree.map((item) => item.group).toSet();
    final query = _search.text.trim();
    final folded = foldForSorting(query);
    final found = [
      for (final (:group, level: _) in tree) ...[
        if (group.parent != null &&
            foldForSorting(groupName(loc, group)).contains(folded)) ...[
          group,
        ],
      ],
    ];
    final recent = [
      if (tree.length - 1 > _fewGroups) ...[
        ...widget.recent.where(
          (group) => targets.contains(group) && !_isHere(group),
        ),
      ],
    ];

    Widget tile(KdbxGroup group, {int level = 0, bool showsPath = false}) {
      final isHere = _isHere(group);
      final path = showsPath
          ? groupPath(loc, group.parent!).join(CharConstants.chevronRight)
          : null;
      return PlaceTile(
        icon: group.parent == null && vault != null
            ? VaultMark(vault: vault)
            : GroupIcon(group: group),
        name: GroupPlace(group).name(loc, files),
        detail: path?.nullIfBlank(),
        level: level,
        selected: group == widget.chosen,
        onTap: isHere ? null : () => _pick(PickedGroup(group)),
        trailing: isHere
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(loc.pickHere, style: theme.textTheme.bodySmall),
              )
            : null,
      );
    }

    final rows = [
      if (_canCreate) ...[
        PlaceTile(
          icon: Icon(AppIcons.newFolder, color: theme.colorScheme.primary),
          name: query.isEmpty ? loc.placesNewGroup : loc.pickNewNamed(query),
          isAction: true,
          onTap: () => _pick(PickedNewGroup(query)),
        ),
      ],
      if (query.isNotEmpty) ...[
        if (found.isEmpty && !_canCreate) ...[
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(loc.searchNoResults, textAlign: TextAlign.center),
          ),
        ],
        for (final group in found) ...[
          tile(group, showsPath: true),
        ],
      ] else ...[
        if (recent.isNotEmpty) ...[
          GroupSheetHeading(loc.pickRecent),
          for (final group in recent) ...[
            tile(group, showsPath: group.parent != null),
          ],
          GroupSheetHeading(loc.pickAll),
        ],
        for (final (:group, :level) in tree) ...[
          tile(group, level: level),
        ],
      ],
    ];
    return Column(
      children: [
        GroupSheetTitle(widget.title),
        if (tree.length - 1 > _fewGroups) ...[
          GroupSheetSearch(
            controller: _search,
            hint: loc.pickSearch,
            // On a phone the keyboard would cover the groups.
            autofocus: MainLayout.of(context) != MainLayout.phone,
            onChanged: (_) => setState(() {}),
            onSubmitted: () {
              final target = found
                  .where((group) => !_isHere(group))
                  .firstOrNull;
              if (query.isNotEmpty && target != null) {
                _pick(PickedGroup(target));
              }
            },
          ),
        ],
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            itemCount: rows.length,
            itemBuilder: (context, index) => rows[index],
          ),
        ),
        if (files.length > 1 && vault != null && _canCreate) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Text(
              loc.pickOneVault(vault.fileSource.displayName),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
