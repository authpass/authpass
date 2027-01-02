import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/android_timeouts.dart';
import 'package:authpass/ui/widgets/choice_tile.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// When the vaults lock, and what others can see.
class SecuritySettings extends HookWidget {
  const SecuritySettings({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final env = context.watch<Env>();
    final appData = context.watch<AppData>();
    final appDataBloc = context.read<AppDataBloc>();
    final analytics = context.read<Analytics>();
    final quickUnlock = context.read<KdbxBloc>().quickUnlockStorage;
    final supportsQuickUnlock = useFuture(
      // Once, because every answer builds this again.
      useMemoized(quickUnlock.supportsBiometricKeyStore, [quickUnlock]),
      initialData: quickUnlock.supportsBiometricKeystoreAlready,
    );
    return Column(
      children: [
        if (AndroidPopupSession.isLauncher) ...[
          const AndroidTimeouts(),
        ],
        if (AuthPassPlatform.isMacOS) ...[
          ChoiceTile<IdleTimeout>(
            icon: AppIcons.lockTimer,
            title: loc.idleLockTitle,
            help: loc.macIdleLockHelp,
            value: appData.idleTimeout,
            choices: [
              for (final option in IdleTimeout.values) ...[
                Choice(
                  option,
                  option == IdleTimeout.never
                      ? loc.lockNever
                      : loc.timeoutMinutes(option.storedMinutes),
                ),
              ],
            ],
            onChanged: (option) => appDataBloc.update(
              (builder, data) => builder.idleLockMinutes = option.storedMinutes,
            ),
          ),
        ],
        // iOS cannot stop a screenshot the user takes, only the one the system
        // takes for the app switcher. The setting is shared all the same —
        // what it means to the user is "do not show my passwords to anything
        // that photographs the screen".
        if (AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS) ...[
          SwitchListTile(
            secondary: const Icon(AppIcons.screenshots),
            title: Text(loc.preferenceAllowScreenshots),
            value: !appData.secureWindowOrDefault,
            onChanged: (value) {
              appDataBloc.update(
                (builder, data) => builder.secureWindow = !value,
              );
              analytics.events.trackPreferences(
                setting: 'allowScreenshots',
                to: '$value',
              );
            },
          ),
        ],
        if (context.watch<OpenedKdbxFiles>().values.isNotEmpty) ...[
          ListTile(
            leading: const Icon(AppIcons.lock),
            title: Text(loc.lockAllFiles),
            onTap: () => lockVaults(context),
          ),
        ],
        if (supportsQuickUnlock.data == true || AuthPassPlatform.isIOS) ...[
          ListTile(
            leading: const Icon(AppIcons.biometric),
            title: Text(loc.clearQuickUnlock),
            subtitle: Text(loc.clearQuickUnlockSubtitle),
            onTap: () => _clearQuickUnlock(context),
          ),
        ],
        SwitchListTile(
          secondary: const Icon(AppIcons.website),
          title: Text(loc.preferenceDynamicLoadIcons),
          subtitle: Text(
            loc.preferenceDynamicLoadIconsSubtitle(
              context.watch<CommonFields>().url.displayName,
            ),
          ),
          value:
              appData.fetchWebsiteIcons ??
              env.featureFetchWebsiteIconEnabledByDefault,
          onChanged: (value) {
            analytics.events.trackPreferences(
              setting: 'fetchWebsiteIcons',
              to: '$value',
            );
            appDataBloc.update(
              (builder, data) => builder.fetchWebsiteIcons = value,
            );
          },
        ),
        UsageStatisticsTile(analytics: analytics),
        if (env.diacDefaultDisabled) ...[
          SwitchListTile(
            secondary: const Icon(AppIcons.info),
            title: Text(loc.diacOptIn),
            subtitle: Text(loc.diacOptInSubtitle),
            value: appData.diacOptIn == true,
            onChanged: (value) {
              appDataBloc.update((builder, data) => builder.diacOptIn = value);
            },
          ),
        ],
      ],
    );
  }

  Future<void> _clearQuickUnlock(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    final kdbxBloc = context.read<KdbxBloc>();
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: loc.clearQuickUnlockSubtitle,
        content: loc.clearQuickUnlockConfirm,
        positiveButtonText: loc.clearQuickUnlockAction,
      ),
    );
    if (!confirmed || !context.mounted || !await confirmLeavingEdit(context)) {
      return;
    }
    await kdbxBloc.closeAllFiles(clearQuickUnlock: true);
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(loc.clearQuickUnlockSuccess)));
    await SelectFileScreen.navigate(context);
  }
}

class UsageStatisticsTile extends HookWidget {
  const UsageStatisticsTile({required this.analytics, super.key});

  final Analytics analytics;

  @override
  Widget build(BuildContext context) {
    final enabled = useValueListenable(analytics.enabled);
    final saving = useState(false);
    final retryValue = useState<bool?>(null);
    if (enabled == null) {
      return const SizedBox.shrink();
    }
    final loc = AppLocalizations.of(context);

    Future<void> change(bool value) async {
      saving.value = true;
      var saved = false;
      try {
        await analytics.setEnabled(value);
        saved = true;
      } catch (_) {
        // The sender stays off until a successful save.
      } finally {
        if (context.mounted) {
          retryValue.value = saved ? null : value;
          saving.value = false;
        }
      }
    }

    return SwitchListTile(
      title: Text(loc.shareUsageStatistics),
      subtitle: Text(
        retryValue.value != null
            ? loc.usagePreferenceSaveFailed
            : loc.shareUsageStatisticsDetails,
      ),
      value: enabled,
      onChanged: saving.value ? null : change,
      secondary: retryValue.value != null
          ? IconButton(
              tooltip: MaterialLocalizations.of(context).saveButtonLabel,
              icon: const Icon(AppIcons.save),
              onPressed: saving.value ? null : () => change(retryValue.value!),
            )
          : const Icon(AppIcons.statistics),
    );
  }
}
