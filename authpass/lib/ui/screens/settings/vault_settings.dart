import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Leads to the details of the open vaults and to AuthPass Cloud.
class VaultSettings extends StatelessWidget {
  const VaultSettings({
    super.key,
    required this.onVaultSelected,
    required this.onCloudAttachments,
  });

  final ValueChanged<FileSource> onVaultSelected;

  /// Leads to [SettingsPage.cloudAttachments].
  final VoidCallback onCloudAttachments;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final appData = context.watch<AppData>();
    final vaults = context.watch<OpenedKdbxFiles>().values;
    final cloudSignIn = cloudSignInAction(context);
    return Column(
      children: [
        if (vaults.isNotEmpty) ...[
          for (final vault in vaults) ...[
            ListTile(
              leading: VaultMark(vault: vault),
              title: Text(loc.placesVaultDetails(vault.fileSource.displayName)),
              subtitle: Text(vault.fileSource.location(loc)),
              onTap: () => onVaultSelected(vault.fileSource),
            ),
          ],
          ListTile(
            leading: const Icon(AppIcons.openFile),
            title: Text(loc.menuItemOpenAnotherFile),
            onTap: () => openAnotherVault(context),
          ),
          if (cloudSignIn != null) ...[
            ListTile(
              leading: Icon(cloudSignIn.icon),
              title: Text(cloudSignIn.title),
              onTap: cloudSignIn.onSelected,
            ),
          ],
        ],
        SwitchListTile(
          secondary: const Icon(AppIcons.attachment),
          title: Text(loc.preferenceAuthPassCloudAttachmentTitle),
          subtitle: Text(loc.preferenceAuthPassCloudAttachmentSubtitle),
          value: appData.authPassCloudAttachmentsOrDefault,
          onChanged: (value) {
            context.read<Analytics>().events.trackPreferences(
              setting: 'authPassCloudAttachments',
              to: '$value',
            );
            context.read<AppDataBloc>().update(
              (builder, data) => builder.authPassCloudAttachments = value,
            );
          },
        ),
        if (hasMail(context)) ...[
          ListTile(
            leading: const Icon(AppIcons.cloud),
            title: Text(loc.cloudAttachmentsTitle),
            subtitle: Text(loc.cloudAttachmentsSubtitle),
            trailing: const Icon(AppIcons.chevronRight),
            onTap: onCloudAttachments,
          ),
        ],
      ],
    );
  }
}
