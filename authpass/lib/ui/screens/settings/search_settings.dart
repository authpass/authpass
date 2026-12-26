import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class SearchSettings extends StatelessWidget {
  const SearchSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final appData = context.watch<AppData>();
    final appDataBloc = context.read<AppDataBloc>();
    final defaultFields = CommonFields.defaultSearchFields
        .map((field) => field.key)
        .join(CharConstants.comma);
    return Column(
      children: [
        ListTile(
          leading: const Icon(AppIcons.search),
          title: Text(loc.preferencesSearchFields),
          subtitle: Text(appData.searchFields ?? defaultFields),
          onTap: () async {
            final value = (await SimplePromptDialog(
              title: loc.preferencesSearchFieldPromptTitle,
              labelText: loc.preferencesSearchFieldPromptLabel,
              initialValue: appData.searchFields ?? CharConstants.empty,
              helperText: loc.preferencesSearchFieldPromptHelp(
                CharConstants.star,
                defaultFields,
              ),
            ).show(context))?.trim();
            if (value != null) {
              await appDataBloc.update(
                (builder, data) =>
                    builder.searchFields = value.isEmpty ? null : value,
              );
            }
          },
        ),
        if (KeyboardHandler.supportsSystemWideShortcuts) ...[
          SwitchListTile(
            secondary: const Icon(AppIcons.computer),
            title: Text(loc.preferenceEnableSystemWideShortcuts),
            subtitle: Text(loc.preferenceEnableSystemWideShortcutsHelp),
            value: appData.systemWideShortcuts,
            onChanged: (value) {
              context.read<Analytics>().events.trackPreferences(
                setting: 'systemWideShortcuts',
                to: '$value',
              );
              appDataBloc.update(
                (builder, data) => builder.systemWideShortcuts = value,
              );
            },
          ),
        ],
      ],
    );
  }
}
