import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/ui/screens/group_list.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class PasswordListDrawer extends StatefulWidget {
  const PasswordListDrawer({
    super.key,
    required this.initialSelection,
    required this.selectionChanged,
  });

  final Set<KdbxGroup?> initialSelection;
  final void Function(Set<KdbxGroup> selection) selectionChanged;

  @override
  _PasswordListDrawerState createState() => _PasswordListDrawerState();
}

class _PasswordListDrawerState extends State<PasswordListDrawer> {
  bool initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!initialized) {
      context.read<Analytics>().events.trackDrawerOpen();
      initialized = true;
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: theme.colorScheme.primaryContainer,
          elevation: 2,
          //          padding: const EdgeInsets.all(16),
          child: Container(
            padding:
                const EdgeInsets.all(16) +
                MediaQuery.of(context).padding.onlyTop,
            alignment: Alignment.bottomLeft,
            child: Text(
              Env.AuthPass,
              style: theme.textTheme.displaySmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ),
        Expanded(
          child: GroupListBuilder(
            rootGroup: null,
            builder: (context, groups) => GroupFilterFlatList(
              groups: groups,
              initialSelection: widget.initialSelection,
              selectionChanged: widget.selectionChanged,
            ),
          ),
        ),
      ],
    );
  }
}
