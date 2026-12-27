import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/setup_card.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:material_ui/material_ui.dart';

/// What is done and what is left for the vaults which were created here.
class SetupSettings extends StatefulWidget {
  const SetupSettings({super.key});

  @override
  State<SetupSettings> createState() => _SetupSettingsState();
}

class _SetupSettingsState extends State<SetupSettings>
    with FutureTaskStateMixin {
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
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
          if (task != null) ...[
            const LinearProgressIndicator(),
          ],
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
                onTap: task != null
                    ? null
                    : () => startSetupTask(
                        context,
                        vault,
                        setupTask,
                        run: (saving) => asyncRunTask(
                          (progress) => saving,
                          label: loc.saving,
                        ),
                      ),
              ),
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
    final colors = Theme.of(context).colorScheme;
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
        loc.setupAutofillText,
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
      leading: DecoratedBox(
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
      ),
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
