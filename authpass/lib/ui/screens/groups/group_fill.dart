import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/entry_search.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Lets the user choose which entries of [file] belong in the group with this
/// [name]. Null if they chose none.
Future<List<KdbxEntry>?> showGroupFill(
  BuildContext context, {
  required KdbxFile file,
  required String name,
  KdbxGroup? group,
  bool isNew = false,
}) => showGroupSheet(
  context,
  routeName: '/fillGroup',
  isTall: true,
  builder: (context) =>
      _GroupFill(file: file, name: name, group: group, isNew: isNew),
);

class _GroupFill extends StatefulWidget {
  const _GroupFill({
    required this.file,
    required this.name,
    required this.group,
    required this.isNew,
  });

  final KdbxFile file;
  final String name;
  final KdbxGroup? group;
  final bool isNew;

  @override
  State<_GroupFill> createState() => _GroupFillState();
}

class _GroupFillState extends State<_GroupFill> {
  final _search = TextEditingController();
  final Set<KdbxEntry> _chosen = {};
  late final List<EntryViewModel> _entries = [
    for (final entry in GroupActions.entriesFor(
      widget.file,
      widget.group,
    )) ...[
      EntryViewModel(entry, context.read<KdbxBloc>()),
    ],
  ]..sort();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _tile(EntryViewModel vm) {
    final loc = AppLocalizations.of(context);
    final entry = vm.entry;
    final username = entry.getString(KdbxKeyCommon.USER_NAME);
    final group = entry.parent;
    final detail = [
      // Somebody can have made it a secret.
      if (username is PlainValue) ...[?username.getText()?.nullIfBlank()],
      if (group != null && group.parent != null) ...[
        groupPath(loc, group).join(CharConstants.chevronRight),
      ],
    ].join(CharConstants.middleDot);
    return CheckboxListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      secondary: EntryAvatar(vm: vm),
      title: Text(vm.label?.nullIfBlank() ?? loc.unnamedEntryPlaceholder),
      subtitle: detail.isEmpty ? null : Text(detail),
      value: _chosen.contains(entry),
      onChanged: (isChosen) => setState(() {
        if (isChosen == true) {
          _chosen.add(entry);
        } else {
          _chosen.remove(entry);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final query = _search.text.trim();
    // A merge can delete some while this is open.
    final entries = _entries.where((vm) => vm.entry.isInTree).toList();
    final shown = query.isEmpty
        ? entries
        : EntrySearch(
            query,
            fields: context.read<AppData>().searchFields,
          ).filter(entries);
    final root = widget.file.body.rootGroup;
    final ungrouped = shown.where((vm) => vm.entry.parent == root).toList();
    final others = shown.where((vm) => vm.entry.parent != root).toList();
    final rows = [
      for (final (title, vms) in [
        (loc.fillUngrouped, ungrouped),
        (loc.fillOther, others),
      ]) ...[
        if (vms.isNotEmpty) ...[
          () => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: GroupSheetHeading(title),
          ),
          for (final vm in vms) ...[
            () => _tile(vm),
          ],
        ],
      ],
      if (shown.isEmpty) ...[
        () => Padding(
          padding: const EdgeInsets.all(24),
          child: Text(loc.searchNoResults, textAlign: TextAlign.center),
        ),
      ],
    ];
    final chosen = _chosen.where((entry) => entry.isInTree).toList();
    return Column(
      children: [
        GroupSheetTitle(loc.fillTitle(widget.name)),
        GroupSheetSearch(
          controller: _search,
          hint: loc.fillSearch,
          onChanged: (_) => setState(() {}),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) => rows[index](),
          ),
        ),
        GroupSheetActions(
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(widget.isNew ? loc.fillLeaveEmpty : loc.cancel),
            ),
            FilledButton(
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(chosen),
              child: Text(loc.fillMove(chosen.length)),
            ),
          ],
        ),
      ],
    );
  }
}
