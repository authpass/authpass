import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/practise.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/second_place_screen.dart';
import 'package:authpass/ui/widgets/setup_card.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// What is done and what is left for the vaults which were created here.
class SetupSettings extends StatelessWidget {
  const SetupSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final kdbxBloc = context.watch<KdbxBloc>();
    return SetupProgressBuilder(
      builder: (context, vaults) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              loc.setupPageLead,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final vault in vaults) ...[
            if (vaults.length > 1) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    vault.vault.fileSource.displayName,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
            ],
            for (final setupTask in vault.tasks) ...[
              _TaskTile(
                task: setupTask,
                progress: vault,
                onTap: () => startSetupTask(context, vault, setupTask),
              ),
            ],
            // Who types it each time doesn't have to practise.
            if (kdbxBloc.openedWithQuickUnlock.contains(vault.vault)) ...[
              _PractiseTile(progress: vault),
            ],
          ],
        ],
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.task,
    required this.progress,
    required this.onTap,
  });

  final SetupTask task;
  final SetupProgress progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final isDone = progress.done.contains(task);
    // Later changes are not in a copy. And paper gets lost.
    final copySavedAt =
        task == SetupTask.place &&
            SetupProgress.isOnlyHere(progress.vault.fileSource)
        ? progress.setup.copySavedAt
        : null;
    final canRepeat = copySavedAt != null || task == SetupTask.paper;
    final (icon, title, text) = switch (task) {
      SetupTask.login => (
        AppIcons.key,
        loc.setupPartLogin,
        loc.setupLoginTitle,
      ),
      SetupTask.autofill => (
        AppIcons.autofill,
        loc.setupPartAutofill,
        loc.setupAutofillText(thisDevice),
      ),
      SetupTask.place => (
        AppIcons.cloud,
        loc.setupPartPlace,
        onlyHereText(loc),
      ),
      SetupTask.paper => (
        AppIcons.paper,
        loc.setupPartPaper,
        loc.setupPaperHint,
      ),
    };
    return ListTile(
      leading: _TileIcon(icon: icon, isDone: isDone),
      title: Text(title),
      subtitle: Text(
        copySavedAt != null
            ? loc.setupPlaceCopy(
                MaterialLocalizations.of(
                  context,
                ).formatMediumDate(copySavedAt.toLocal()),
              )
            : isDone
            ? loc.setupDone
            : text,
      ),
      trailing: isDone && !canRepeat ? null : const Icon(AppIcons.chevronRight),
      onTap: isDone && !canRepeat ? null : onTap,
    );
  }
}

/// Whether AuthPass asks for the master password now and then.
class _PractiseTile extends StatelessWidget {
  const _PractiseTile({required this.progress});

  final SetupProgress progress;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final SetupProgress(:setup, :vault) = progress;
    final isOn = !(setup.practiseOff ?? false);
    return SwitchListTile(
      secondary: _TileIcon(
        icon: AppIcons.memorize,
        isDone: (setup.practised ?? 0) > 0,
      ),
      title: Text(loc.practisePart),
      subtitle: Text(
        !isOn
            ? loc.practiseNever
            : Practise.isDue(setup, clock.now())
            ? loc.practiseSoon
            : loc.practiseNext(
                MaterialLocalizations.of(
                  context,
                ).formatShortDate(Practise.nextAt(setup).toLocal()),
              ),
      ),
      value: isOn,
      onChanged: (value) => context.read<AppDataBloc>().updateSetup(
        vault.fileSource.uuid,
        (b) => b.practiseOff = !value,
      ),
    );
  }
}

class _TileIcon extends StatelessWidget {
  const _TileIcon({required this.icon, required this.isDone});

  final IconData icon;
  final bool isDone;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isDone
            ? colors.surfaceContainerHighest
            : colors.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: SizedBox.square(
        dimension: 40,
        child: Icon(
          isDone ? AppIcons.check : icon,
          size: 20,
          color: isDone ? colors.success : colors.onPrimaryContainer,
        ),
      ),
    );
  }
}
