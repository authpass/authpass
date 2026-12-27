import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/groups/group_picker.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/widgets/icon_selector.dart';
import 'package:authpass/utils/predefined_icons.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

extension GroupLookIcon on GroupLook {
  SelectedIcon get selectedIcon {
    final customIcon = this.customIcon;
    return customIcon != null
        ? SelectedIcon.custom(customIcon)
        : SelectedIcon.predefined(icon ?? KdbxIcon.Folder);
  }

  GroupLook withIcon(SelectedIcon selected) => selected.map(
    predefined: (it) => (name: name, icon: it.icon, customIcon: null),
    custom: (it) => (name: name, icon: icon, customIcon: it.custom),
  );
}

/// What somebody did with the form of a group. Nothing changed yet.
sealed class GroupFormResult {
  const GroupFormResult();
}

class GroupFormSaved extends GroupFormResult {
  const GroupFormSaved(this.look, this.parent);

  final GroupLook look;
  final KdbxGroup parent;
}

class GroupFormTrash extends GroupFormResult {
  const GroupFormTrash();
}

/// Asks for the name, the icon and the place of a group. For a new one,
/// [group] is null, and [contents] are what will be in it.
Future<GroupFormResult?> showGroupForm(
  BuildContext context, {
  required String title,
  required GroupLook look,
  required KdbxGroup parent,
  KdbxGroup? group,
  List<KdbxObject> contents = const [],
  required String submitLabel,
}) => showGroupSheet(
  context,
  routeName: '/groupForm',
  builder: (context) => _GroupForm(
    title: title,
    look: look,
    parent: parent,
    group: group,
    contents: contents,
    submitLabel: submitLabel,
  ),
);

class _GroupForm extends StatefulWidget {
  const _GroupForm({
    required this.title,
    required this.look,
    required this.parent,
    required this.group,
    required this.contents,
    required this.submitLabel,
  });

  final String title;
  final GroupLook look;
  final KdbxGroup parent;
  final KdbxGroup? group;
  final List<KdbxObject> contents;
  final String submitLabel;

  @override
  State<_GroupForm> createState() => _GroupFormState();
}

class _GroupFormState extends State<_GroupForm> {
  late GroupLook _look = widget.look;
  late KdbxGroup _parent = widget.parent;
  late final _name = TextEditingController(text: widget.look.name)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.look.name.length,
    );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isNotEmpty) {
      Navigator.of(context).pop(
        GroupFormSaved(
          (name: name, icon: _look.icon, customIcon: _look.customIcon),
          _parent,
        ),
      );
    }
  }

  Future<void> _chooseIcon() async {
    final icon = await IconSelectorDialog.show(
      context,
      initialSelection: _look.selectedIcon,
      kdbxFile: widget.parent.file,
    );
    if (icon != null && mounted) {
      setState(() => _look = _look.withIcon(icon));
    }
  }

  Future<void> _chooseParent() async {
    final picked = await showGroupPicker(
      context,
      file: widget.parent.file,
      title: AppLocalizations.of(context).pickParentTitle,
      objects: [?widget.group, ...widget.contents],
      chosen: _parent,
    );
    if (picked case PickedGroup(:final group) when mounted) {
      setState(() => _parent = group);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final files = context.watch<OpenedKdbxFiles>();
    final parentName = GroupPlace(_parent).name(loc, files);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GroupSheetTitle(widget.title),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 14,
                  children: [
                    IconButton.filledTonal(
                      style: IconButton.styleFrom(
                        fixedSize: const Size.square(56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        backgroundColor: colors.primaryContainer,
                        foregroundColor: colors.onPrimaryContainer,
                      ),
                      tooltip: loc.groupIconLabel,
                      onPressed: _chooseIcon,
                      icon: _look.selectedIcon.map(
                        predefined: (it) => PredefinedIcons.iconFor(
                          it.icon,
                        ).widget(size: 24, color: colors.onPrimaryContainer),
                        custom: (it) => Image.memory(
                          it.custom.data,
                          width: 24,
                          height: 24,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _name,
                        autofocus: true,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: loc.groupNameLabel,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        // Keeps the keyboard while there is no name.
                        onEditingComplete: _submit,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  leading: const Icon(AppIcons.folder),
                  title: Text(loc.groupParentLabel),
                  subtitle: Text(
                    _parent.parent == null
                        ? loc.groupParentTop(parentName)
                        : parentName,
                  ),
                  trailing: const Icon(AppIcons.chevronRight),
                  onTap: _chooseParent,
                ),
                if (widget.group != null) ...[
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: const Icon(AppIcons.delete),
                    iconColor: colors.error,
                    textColor: colors.error,
                    title: Text(loc.trashAction),
                    onTap: () =>
                        Navigator.of(context).pop(const GroupFormTrash()),
                  ),
                ],
              ],
            ),
          ),
        ),
        GroupSheetActions(
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(loc.cancel),
            ),
            ValueListenableBuilder(
              valueListenable: _name,
              builder: (context, name, _) => FilledButton(
                onPressed: name.text.trim().isEmpty ? null : _submit,
                child: Text(widget.submitLabel),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
