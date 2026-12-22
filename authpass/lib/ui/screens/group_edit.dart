import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/app_bar_menu.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/group_list.dart';
import 'package:authpass/ui/widgets/icon_selector.dart';
import 'package:authpass/ui/widgets/lock_activity.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:flutter/material.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:provider/provider.dart';

class GroupEditScreen extends StatefulWidget {
  const GroupEditScreen({
    super.key,
    required this.group,
    this.recovered = false,
  });

  final bool recovered;

  static MaterialPageRoute<void> route(KdbxGroup group) =>
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/group_edit/'),
        builder: (_) => GroupEditScreen(group: group),
      );

  final KdbxGroup group;

  @override
  _GroupEditScreenState createState() => _GroupEditScreenState();
}

class _GroupEditScreenState extends State<GroupEditScreen>
    with
        StreamSubscriberMixin<GroupEditScreen>,
        TaskStateMixin<GroupEditScreen>,
        KdbxObjectSavableStateMixin<GroupEditScreen> {
  @override
  var formKey = GlobalKey<FormState>();
  Object? _displayedRevision;

  @override
  KdbxFile get file => widget.group.file;

  @override
  KdbxGroup get kdbxObject => widget.group;

  @override
  void initState() {
    super.initState();
    if (widget.recovered) {
      onFormChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (widget.group.isRemovedByMerge) {
      return removedObjectScreen(loc.successfullyDeletedGroup);
    }
    final revision = context.read<KdbxBloc>().backgroundRevision(file);
    if (!identical(_displayedRevision, revision) && !isFormDirty) {
      // Recreate the form fields as well as the group's text controller.
      _displayedRevision = revision;
      formKey = GlobalKey<FormState>();
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(loc.editGroupScreenTitle),
        actions: [
          ...?!isDirty
              ? null
              : [
                  IconButton(
                    icon: const Icon(Icons.save),
                    onPressed: saveCallback,
                  ),
                ],
          AppBarMenu.createOverflowMenuButton(context),
        ],
      ),
      body: SingleChildScrollView(
        child: SafeArea(
          top: false,
          child: GroupEdit(
            key: ObjectKey(formKey),
            group: widget.group,
            formKey: formKey,
            onChanged: onFormChanged,
          ),
        ),
      ),
    );
  }
}

class GroupEdit extends StatefulWidget {
  const GroupEdit({
    super.key,
    required this.group,
    this.formKey,
    this.onChanged,
  });

  final KdbxGroup group;
  final GlobalKey<FormState>? formKey;
  final VoidCallback? onChanged;

  @override
  _GroupEditState createState() => _GroupEditState();
}

class _GroupEditState extends State<GroupEdit> {
  Iterable<String?> _breadcrumbNames() =>
      widget.group.breadcrumbs.map((e) => e.name.get());

  final _nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _nameController.text = widget.group.name.get()!;
    _nameController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _nameController.text.length,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _saveIcon(SelectedIcon icon) {
    icon.when(
      predefined: (predefined) {
        widget.group.customIcon = null;
        widget.group.icon.set(predefined);
      },
      custom: (custom) {
        widget.group.customIcon = custom;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Form(
      key: widget.formKey,
      onChanged: widget.onChanged,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            IconSelectorFormField(
              initialValue: SelectedIcon.fromObject(widget.group),
              onSaved: (icon) {
                if (icon != null) {
                  _saveIcon(icon);
                }
              },
              onChanged: _saveIcon,
              kdbxFile: widget.group.file,
            ),
            const SizedBox(height: 8),
            EntryMetaInfo(
              label: loc.entryInfoGroup,
              value: _breadcrumbNames().join(CharConstants.chevronRight),
              onTap: widget.group.parent?.let(
                (parent) => () async {
                  final file = widget.group.file;
                  final newGroupList = await Navigator.of(context).push(
                    GroupListFlat.route(
                      {parent},
                      groupListMode: GroupListMode.singleSelect,
                      rootGroup: file.body.rootGroup,
                    ),
                  );
                  final newGroup = newGroupList?.first;
                  if (newGroup != null) {
                    final oldGroup = parent;
                    file.move(widget.group, newGroup);
                    // ignore: use_build_context_synchronously
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          loc.movedEntryToGroup(newGroup.name.get().toString()),
                        ),
                        action: SnackBarAction(
                          label: loc.undoButtonLabel,
                          onPressed: () {
                            file.move(widget.group, oldGroup);
                          },
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              maxLines: null,
              controller: _nameController,
              decoration: InputDecoration(
                //        fillColor: const Color(0xfff0f0f0),
                filled: true,
                prefixIcon: const Icon(Icons.label),
                labelText: loc.editGroupGroupNameLabel,
              ),
              keyboardType: TextInputType.text,
              //    controller: controller,
              //    onSaved: onSaved,
              autofocus: true,
              onSaved: (value) {
                widget.group.name.set(value);
              },
              onChanged: (value) {
                AndroidPopupSession.userEdit();
                context.read<LockActivity?>()?.userEdit();
                widget.group.name.set(value);
              },
            ),
          ],
        ),
      ),
    );
  }
}
