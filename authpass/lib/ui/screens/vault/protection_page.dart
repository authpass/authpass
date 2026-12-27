import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/vault/vault_format.dart';
import 'package:authpass/ui/widgets/choice_tile.dart';
import 'package:authpass/ui/widgets/kdbx4_upgrade_dialog.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:intl/intl.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('protection_page');

/// What [VaultProtection] costs on this device, and a stronger or lighter one.
class ProtectionPage extends StatefulWidget {
  const ProtectionPage({
    super.key,
    required this.file,
    required this.fileSource,
  });

  final KdbxFile file;
  final FileSource fileSource;

  @override
  State<ProtectionPage> createState() => _ProtectionPageState();
}

class _ProtectionPageState extends State<ProtectionPage>
    with FutureTaskStateMixin {
  /// How long this device needs. That does not change while AuthPass runs.
  static final _times = <VaultProtection, Duration>{};

  /// What to go back to, until AuthPass or the vault is closed.
  static final _before = Expando<VaultProtection>();

  /// More can be too much for the memory of an old phone.
  static const _mostForPhones = 64 * VaultProtection.mebibyte;

  /// Settings with more work than this are not tried out. It would take too
  /// long, and on the web nothing else happens meanwhile.
  static const _mostToMeasure = 1024 * VaultProtection.mebibyte;

  VaultProtection? _chosen;
  bool _unableToMeasure = false;
  bool _measuring = false;

  VaultProtection? get _current => VaultProtection.of(widget.file);

  /// Suggests [VaultProtection.standard], but never less than there is now.
  VaultProtection? get _selected {
    final current = _current;
    return _chosen ??
        (current != null && current.reaches(VaultProtection.standard)
            ? current
            : VaultProtection.standard);
  }

  @override
  void initState() {
    super.initState();
    // On the web this blocks the page, which should be there first.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_measure()));
  }

  Future<void> _measure() async {
    if (_measuring ||
        _unableToMeasure ||
        widget.file.header.version < KdbxVersion.V4) {
      return;
    }
    _measuring = true;
    final kdbxBloc = context.read<KdbxBloc>();
    try {
      // A save would make it look slower.
      while (mounted && task == null) {
        final next =
            {
                  ?_current,
                  VaultProtection.light,
                  VaultProtection.standard,
                  ?_selected,
                }
                .where(
                  (protection) =>
                      protection.work <= _mostToMeasure &&
                      !_times.containsKey(protection),
                )
                .firstOrNull;
        if (next == null) {
          break;
        }
        _times[next] = await kdbxBloc.measureProtection(next);
        if (mounted) {
          setState(() {});
          await WidgetsBinding.instance.endOfFrame;
        }
      }
    } catch (error, stackTrace) {
      // Not enough memory, for example. Saving would fail as well.
      _logger.warning('Unable to measure.', error, stackTrace);
      if (mounted) {
        setState(() => _unableToMeasure = true);
      }
    } finally {
      _measuring = false;
    }
  }

  void _choose(VaultProtection? protection) {
    if (protection != null) {
      setState(() => _chosen = protection);
      unawaited(_measure());
    }
  }

  Future<void> _use(VaultProtection protection) async {
    final loc = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final kdbxBloc = context.read<KdbxBloc>();
    final file = widget.file;
    final current = _current;
    await asyncRunTask((progress) async {
      var saveAgain = true;
      while (saveAgain) {
        saveAgain = false;
        try {
          await kdbxBloc.saveFile(file, updateProtection: protection);
          _before[file] = current;
          messenger.showSnackBar(
            SnackBar(content: Text(loc.vaultProtectionSaved)),
          );
        } catch (error, stackTrace) {
          if (error is StorageException) {
            _logger.warning('Unable to save.', error, stackTrace);
          } else {
            _logger.severe('Unable to save.', error, stackTrace);
          }
          if (mounted) {
            saveAgain = await DialogUtils.showSaveError(context, error);
          } else {
            messenger.showSnackBar(
              SnackBar(content: Text(loc.errorWhileSavingTitle)),
            );
          }
        }
      }
    }, label: loc.saving);
    if (mounted) {
      setState(() => _chosen = null);
      unawaited(_measure());
    }
  }

  Future<void> _upgrade() async {
    await offerKdbx4Upgrade(
      context,
      kdbxBloc: context.read<KdbxBloc>(),
      file: widget.file,
      runWithProgress: (task, label) =>
          asyncRunTask((progress) => task(), label: label),
    );
    if (mounted) {
      setState(() {});
      unawaited(_measure());
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return ProgressOverlay(
      task: task,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(loc.vaultProtectionIntro, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 16),
            if (widget.file.header.version < KdbxVersion.V4) ...[
              Text(loc.vaultProtectionUpgrade),
              const SizedBox(height: 16),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: PrimaryButton(
                  large: false,
                  onPressed: task == null ? _upgrade : null,
                  child: Text(loc.databaseKdbxUpgradeVersion(KdbxVersion.V4)),
                ),
              ),
            ] else ...[
              ..._choices(loc, theme),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _choices(AppLocalizations loc, ThemeData theme) {
    final current = _current;
    final selected = _selected;
    final before = _before[widget.file];
    final levels = {
      VaultProtection.light: (
        name: loc.vaultProtectionLight,
        hint: loc.vaultProtectionLightHint,
      ),
      VaultProtection.standard: (
        name: loc.vaultProtectionStandard,
        hint: loc.vaultProtectionStandardHint,
      ),
    };
    final canSave = widget.fileSource.supportsWrite;
    final isRecommended =
        current == null || !current.reaches(VaultProtection.standard);
    return [
      if (!levels.containsKey(current)) ...[
        _Level(
          name: loc.vaultProtectionNow,
          lines: [
            current == null ? loc.vaultProtectionOld : _values(loc, current),
            ?_time(loc, current),
          ],
        ),
      ],
      RadioGroup<VaultProtection>(
        groupValue: selected,
        onChanged: task == null && canSave ? _choose : (_) {},
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(key: level, value: (:name, :hint))
                in levels.entries) ...[
              _Level(
                value: level,
                isSelected: level == selected,
                enabled: canSave,
                name: name,
                note: level == current
                    ? loc.vaultProtectionInUse
                    : level == VaultProtection.standard && isRecommended
                    ? loc.vaultProtectionRecommended
                    : null,
                lines: [
                  hint,
                  ?_work(loc, level, current),
                  ?_time(loc, level),
                ],
              ),
            ],
          ],
        ),
      ),
      if (canSave) ...[
        ExpansionTile(
          // Without it, this reads the scroll position of the page.
          key: const PageStorageKey('own-values'), // NON-NLS
          tilePadding: const EdgeInsets.symmetric(horizontal: 4),
          shape: const Border(),
          title: Text(loc.vaultProtectionOwn),
          children: _ownValues(loc, selected ?? VaultProtection.standard),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            PrimaryButton(
              large: false,
              onPressed: task == null && selected != null && selected != current
                  ? () => _use(selected)
                  : null,
              child: Text(
                selected == current
                    ? loc.vaultProtectionInUse
                    : switch (levels[selected]) {
                        (:final name, hint: _) => loc.vaultProtectionUse(name),
                        null => loc.vaultProtectionUseValues,
                      },
              ),
            ),
            if (before != null && before != current) ...[
              TextButton(
                onPressed: task == null ? () => _use(before) : null,
                child: Text(loc.vaultProtectionBack),
              ),
            ],
          ],
        ),
      ] else ...[
        const SizedBox(height: 8),
        Text(loc.databaseDoesNotSupportSaving),
      ],
      const SizedBox(height: 16),
      Text(
        loc.vaultProtectionNote,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ];
  }

  List<Widget> _ownValues(AppLocalizations loc, VaultProtection selected) {
    final VaultProtection(:memory, :rounds, :threads) = selected;
    final time = _time(loc, selected);
    final work = _work(loc, selected, _current);
    // What another program chose has to be there, too.
    List<Choice<int>> choices(
      Set<int> values,
      String Function(int value) label,
    ) => [
      for (final value in values.toList()..sort()) ...[
        Choice(value, label(value)),
      ],
    ];
    void change({int? memory, int? rounds, int? threads}) => _choose(
      VaultProtection(
        memory: memory ?? selected.memory,
        rounds: rounds ?? selected.rounds,
        threads: threads ?? selected.threads,
      ),
    );
    const mebibyte = VaultProtection.mebibyte;
    return [
      ChoiceTile<int>(
        icon: AppIcons.memory,
        title: loc.vaultFormatMemory,
        help: loc.vaultProtectionMemoryHelp,
        value: memory,
        choices: choices({
          19 * mebibyte,
          32 * mebibyte,
          64 * mebibyte,
          128 * mebibyte,
          256 * mebibyte,
          memory,
        }, VaultFormat.memory),
        onChanged: (value) => change(memory: value),
      ),
      ChoiceTile<int>(
        icon: AppIcons.refresh,
        title: loc.vaultFormatRounds,
        help: loc.vaultProtectionRoundsHelp,
        value: rounds,
        choices: choices({2, 3, 4, 5, 10, 20, rounds}, _number),
        onChanged: (value) => change(rounds: value),
      ),
      ChoiceTile<int>(
        icon: AppIcons.threads,
        title: loc.vaultFormatThreads,
        help: loc.vaultProtectionThreadsHelp,
        value: threads,
        choices: choices({1, 2, 4, threads}, _number),
        onChanged: (value) => change(threads: value),
      ),
      if (time != null || work != null || !_unableToMeasure) ...[
        ListTile(
          leading: const Icon(AppIcons.time),
          title: Text(
            time ??
                (_unableToMeasure && work != null
                    ? work
                    : loc.vaultProtectionMeasuring),
          ),
          subtitle: work == null || (time == null && _unableToMeasure)
              ? null
              : Text(work),
        ),
      ],
      if (memory > _mostForPhones) ...[
        ListTile(
          leading: Icon(
            AppIcons.warning,
            color: Theme.of(context).colorScheme.warning,
          ),
          title: Text(loc.vaultProtectionMemoryWarning),
        ),
      ],
    ];
  }

  String _number(int value) =>
      NumberFormat.decimalPattern(_locale).format(value);

  String get _locale => Localizations.localeOf(context).toString();

  String _values(AppLocalizations loc, VaultProtection protection) =>
      loc.vaultProtectionValues(
        VaultFormat.memory(protection.memory),
        protection.rounds,
      );

  /// Compared with [current], which can be another method.
  String? _work(
    AppLocalizations loc,
    VaultProtection protection,
    VaultProtection? current,
  ) {
    if (current == null || current.work == 0 || protection == current) {
      return null;
    }
    if (!current.isEnough &&
        protection.isEnough &&
        protection.work <= current.work) {
      return loc.vaultProtectionMoreMemory;
    }
    final times = protection.work / current.work;
    // Only the threads differ, or it is not worth a number.
    if (times == 1) {
      return null;
    }
    return times < 1
        ? loc.vaultProtectionLess
        : loc.vaultProtectionWork(
            (NumberFormat.decimalPattern(
              _locale,
            )..maximumFractionDigits = times < 10 ? 1 : 0).format(times),
          );
  }

  /// Null until this device has done it once.
  String? _time(AppLocalizations loc, VaultProtection? protection) {
    const standard = VaultProtection.standard;
    final measured = _times[standard];
    final time =
        _times[protection] ??
        (protection != null &&
                protection.work > _mostToMeasure &&
                measured != null
            ? measured * (protection.work / standard.work)
            : null);
    if (time == null) {
      return null;
    }
    const tenth = Duration(milliseconds: 100);
    final format = NumberFormat.decimalPatternDigits(
      locale: _locale,
      decimalDigits: 1,
    );
    return time < tenth
        ? loc.vaultProtectionFast(format.format(0.1))
        : loc.vaultProtectionTime(
            format.format(
              time.inMilliseconds / Duration.millisecondsPerSecond,
            ),
          );
  }
}

/// One of the settings, or without a [value] what is there now.
class _Level extends StatelessWidget {
  const _Level({
    this.value,
    this.isSelected = false,
    this.enabled = true,
    required this.name,
    this.note,
    required this.lines,
  });

  final VaultProtection? value;
  final bool isSelected;
  final bool enabled;
  final String name;

  /// Beside the name, for example that it is recommended.
  final String? note;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          name,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (note case final note?) ...[
          Text(
            note,
            style: theme.textTheme.labelLarge?.copyWith(color: colors.primary),
          ),
        ],
      ],
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines) ...[
          Text(line),
        ],
      ],
    );
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: isSelected ? colors.surfaceContainer : colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isSelected ? colors.primary : colors.outlineVariant,
          width: isSelected ? 2 : 1,
        ),
      ),
      child: switch (value) {
        final value? => RadioListTile<VaultProtection>(
          value: value,
          enabled: enabled,
          title: title,
          subtitle: body,
        ),
        null => ListTile(
          leading: const Icon(AppIcons.time),
          title: title,
          subtitle: body,
        ),
      },
    );
  }
}
