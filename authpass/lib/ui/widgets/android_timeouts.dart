import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

class AndroidTimeouts extends StatefulWidget {
  const AndroidTimeouts({super.key});

  @override
  State<AndroidTimeouts> createState() => _AndroidTimeoutsState();
}

class _AndroidTimeoutsState extends State<AndroidTimeouts> {
  late final _load = AndroidPopupSession.timeouts();
  int? _idle;
  int? _reuse;

  @override
  @NonNls
  Widget build(BuildContext context) => FutureBuilder(
    future: _load,
    builder: (context, snapshot) {
      final values = snapshot.data;
      if (values == null) {
        return const SizedBox.shrink();
      }
      final loc = AppLocalizations.of(context);
      final idle = _idle ?? values['idle']! as int;
      final reuse = _reuse ?? values['reuse']! as int;

      Widget tile(bool inactivity) {
        final title = inactivity ? loc.idleLockTitle : loc.reuseTitle;
        final current = inactivity ? idle : reuse;
        final options =
            values[inactivity ? 'idleOptions' : 'reuseOptions']!
                as List<Object?>;
        String label(int seconds) => switch (seconds) {
          -1 => loc.lockNever,
          0 => inactivity ? loc.lockImmediately : loc.reuseDisabled,
          30 => loc.timeoutHalfMinute,
          _ => loc.timeoutMinutes(seconds ~/ 60),
        };
        return ListTile(
          leading: Icon(inactivity ? AppIcons.lockTimer : AppIcons.timer),
          title: Text(title),
          subtitle: Text(label(current)),
          onTap: () async {
            final choice = await showDialog<int>(
              context: context,
              builder: (context) => SimpleDialog(
                title: Text(title),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
                    child: Text(inactivity ? loc.idleLockHelp : loc.reuseHelp),
                  ),
                  for (final option in options.cast<int>()) ...[
                    ListTile(
                      selected: current == option,
                      leading: Icon(
                        current == option
                            ? AppIcons.selected
                            : AppIcons.unselected,
                      ),
                      title: Text(label(option)),
                      onTap: () => Navigator.pop(context, option),
                    ),
                  ],
                ],
              ),
            );
            if (!context.mounted || choice == null || choice == current) {
              return;
            }
            final newIdle = inactivity ? choice : idle;
            final newReuse = inactivity ? reuse : choice;
            final ok = await AndroidPopupSession.setTimeouts(newIdle, newReuse);
            if (!context.mounted) {
              return;
            }
            if (!ok) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(loc.timeoutUpdateFailed)),
              );
              return;
            }
            setState(() {
              _idle = newIdle;
              _reuse = newReuse;
            });
          },
        );
      }

      return Column(children: [tile(true), tile(false)]);
    },
  );
}
